"""Cutoff/settling boundary and explicit SHAPE recovery; source fixtures, not KSP."""
import math
import re
from types import SimpleNamespace as NS

import check_landing_guidance as ks
from check_codebase import ROOT, function_body
from check_burn_watchdog import fixture as governor_fixture, SOURCE

RETRY = (ROOT/'cmd/shaperetry.ks').read_text()


def execute(source, env):
    for name,value in re.findall(r'PARAMETER (\w+) IS "([^"]*)"\.',source):env.setdefault(name,value)
    source = re.sub(r'PARAMETER [^.]+\.', '', source)
    def strip(nodes):
        return [(text, strip(yes), strip(no)) for text, yes, no in nodes
                if not text.startswith('PRINT ')]
    try:
        ks.run(strip(ks.parse(source)), env)
    except ks.Returned as result:
        return result.value


def final_guard(env, residual, reason='live-node-trim', cutoff_rem=.00099, fault='', rebound=False):
    fn = function_body(SOURCE, 'executeManeuver')
    guard = fn[fn.index('LOCAL finalResidualLimit'):fn.index('// Compact evidence')]
    state = {}
    env.update(res=residual, liveCutoff=dict(reason=reason, rem=cutoff_rem),
               burnAbort=fault, burnAbortDetail='', burnCompleteReason=reason,
               fixedBurnVector=False, dra=rebound,
               stateSet=lambda key, value: state.update({key:value}),
               _fs=lambda number, places: str(round(number, places)))
    env['_burnFinalResidualLimit'] = lambda cutoff: execute(
        function_body(SOURCE, '_burnFinalResidualLimit'), dict(env, cutoff=cutoff))
    execute(guard, env)
    return env['burnAbort'], env['finalResidualLimit'], state


def check_latched_trim_after_settling():
    for residual, accepted in ((.001000001, True), (.0012, True), (.001499999, True),
                               (.0015, True), (.001500001, False), (.01, False)):
        env, cutoff, node, command = governor_fixture(acc=.8, cap=.08)
        env['BURN_TRIM_ABS_COMPLETE_DV'] = .001
        node.DELTAV = ks.Vec((.00099, 0, 0))
        assert command(1) == 0 and cutoff['reason'] == 'live-node-trim'
        # The real governor stays OFF despite later node drift during the
        # physical cutoff verification; classify that later sample separately.
        env['TIME'].SECONDS += .25
        node.DELTAV = ks.Vec((residual, 0, 0))
        assert command(1) == 0
        fault, limit, state = final_guard(env, residual, cutoff_rem=cutoff['rem'])
        assert limit == .0015
        assert (fault == '') == accepted, (residual, fault)
        assert bool(state) == (not accepted)
    print('PASS: real governor latches valid0.001 trim; actual final guard accepts bounded settling up to0.0015 but rejects larger residuals, without reignition')


def check_completion_evidence_and_faults():
    env, _, _, _ = governor_fixture()
    env['BURN_TRIM_ABS_COMPLETE_DV'] = .001
    for reason, sample in (('', .00099), ('live-thrust-axis-trim', .00099),
                           ('live-vector-passed-target', .00099), ('live-residual-rebound', .00099),
                           ('live-impulse-limit', .00099), ('live-command-stale', .00099),
                           ('live-node-trim', -1), ('live-node-trim', math.nan),
                           ('live-node-trim', math.inf), ('live-node-trim', .00101)):
        fault, limit, _ = final_guard(env, .0012, reason, sample)
        assert limit == .001 and fault == 'residual-outside-tolerance', (reason, sample)
    for original in ('thrust-after-cutoff', 'live-operator-abort', 'invalid-node-residual', 'live-command-stale'):
        fault, _, _ = final_guard(env, .0012, fault=original)
        assert fault == original
    assert final_guard(env, .0012, rebound=True)[0] == 'dv-rebound'
    env['BURN_TRIM_ABS_COMPLETE_DV'] = .05
    assert final_guard(env, .0509, cutoff_rem=.049)[0] == ''
    assert final_guard(env, .0511, cutoff_rem=.049)[0] == 'residual-outside-tolerance'
    assert final_guard(env, .0509, reason='live-thrust-axis-trim', cutoff_rem=.049)[0] == 'residual-outside-tolerance'
    fn = function_body(SOURCE, 'executeManeuver')
    assert fn.index('LOCAL cutoffCheck IS _burnVerifyCutoff()') < fn.index('LOCAL finalResidualLimit')
    assert fn.index('SET burnAbort TO "residual-outside-tolerance"') < fn.index('stateSet("last_burn_report"')
    assert '_fs(liveCutoff["rem"],9)' in fn and '_fs(finalResidualLimit,9)' in fn
    print('PASS: no allowance for missing/invalid/axis/reversal/rebound evidence; forced-cutoff/watchdog/invalid-data faults survive; allowance caps at0.001 and report records final failure with9-place residuals')


def check_handoff_diagnostic_after_cutoff():
    import json
    for residual,reason in ((.054309281,'live-node-trim'),(.07379429,'live-thrust-axis-trim')):
        original=f'STATS last-burn residual={residual} reason={reason} cutoffFault=residual-outside-tolerance thrustStopped=True'
        state=dict(phase='XING',burn_phase='XING',burn_pending='true',burn_started='true',
            burn_node_time=1000,burn_abort_reason='residual-outside-tolerance',
            burn_abort_residual=residual,last_burn_report=original)
        events=[]
        node=NS(TIME=1000)
        env=dict(TIME=NS(SECONDS=5035221.4),BURN_RESUME_REQUESTED=True,HASNODE=True,NEXTNODE=node,
            stateGet=state.get,stateGetNum=state.get,
            stateSet=lambda key,value:state.update({key:value}),stateRemove=lambda key:state.pop(key,None),
            LIST=lambda *xs:xs,_fs=lambda value,places:str(round(value,places)),fixture_wait=lambda _:None)
        def remove(nd):
            assert nd is node;env['HASNODE']=False;events.append('remove')
        env['fixture_remove']=remove
        ren=function_body(SOURCE,'_ren').replace('REMOVE NEXTNODE.','fixture_remove(NEXTNODE).')
        env['_ren']=lambda ntm:execute(ren,dict(env,ntm=ntm))
        env['_cpb']=lambda reason:execute(function_body(SOURCE,'_cpb'),dict(env,reason=reason))
        def summary(row):
            assert 'burn_pending' not in state and 'burn_started' not in state and not env['HASNODE']
            events.append(row)
        env['capture_summary']=summary
        handoff=function_body(SOURCE,'maneuverAcceptHandoff').replace('mLogSummary(outcome).','capture_summary(outcome).')
        execute(handoff,env)
        assert not env['BURN_RESUME_REQUESTED'] and events[0]=='remove'
        assert state['last_burn_report']==original
        restored=json.loads(json.dumps(state)) # Fresh boot retains both distinct outcomes.
        assert restored['last_burn_handoff']==events[-1]
        assert 'accept-live-trajectory' in events[-1] and str(residual) in events[-1]
        assert 'burnPending=false burnStarted=false' in events[-1]
        # The report is explanatory only: the existing strict residual gate
        # still fails the two exact native post-cutoff residuals.
        governor,_,_,_=governor_fixture();governor['BURN_TRIM_ABS_COMPLETE_DV']=.05
        assert final_guard(governor,residual,reason,.048679966)[0]=='residual-outside-tolerance'
        state['burn_phase']='SHAPE';before=state.copy();events.clear()
        execute(handoff,env)
        assert state==before and not events # Foreign phase gets no false disposition.
        executor=function_body(SOURCE,'executeManeuver')
        fragment=executor[executor.index('stateRemove("last_burn_handoff")'):executor.index('mLogWarn(burnReport)')]
        execute(fragment,dict(env,burnReport='next cutoff'))
        assert state['last_burn_report']=='next cutoff' and 'last_burn_handoff' not in state
    assert 'stateGet("last_burn_handoff"' in (ROOT/'cmd/burnreport.ks').read_text()
    print('PASS: exact native0.054309281/0.07379429 residuals retain strict failure evidence; accepted live-trajectory cleanup emits/persists a later disposition, survives reboot and clears on the next cutoff without changing admission')


def retry_fixture():
    state = dict(phase='SHAPE', burn_phase='SHAPE', burn_body='Minmus',
                 burn_pending='true', burn_started='true', burn_node_time=1000,
                 burn_status='interrupted', burn_abort_reason='residual-outside-tolerance',
                 mission_id='minmus_kolniya_flats_return', shape_budget_spent=25,
                 last_burn_report='valid trim, late residual drift', launch_time=100)
    node = NS(TIME=1000)
    ship = NS(BODY=NS(NAME='Minmus', ATM=NS(EXISTS=False)), STATUS='ORBITING',
              PERIAPSIS=10260, THRUST=0, ORBIT=NS(ECCENTRICITY=.7, HASNEXTPATCH=False),
              CONTROL=NS(MAINTHROTTLE=0, PILOTMAINTHROTTLE=0))
    removed = []
    def remove_prefix(prefix):
        for key in list(state):
            if key.startswith(prefix): del state[key]
    env = dict(SHIP=ship, ABORT=False, HASNODE=True, NEXTNODE=node,mode='interrupted',
               stateGet=state.get, stateGetNum=state.get, stateRemovePrefix=remove_prefix,
               stateSet=lambda k,v:state.update({k:v}),
               fixture_remove=removed.append, fixture_settle=lambda: None)
    env['ready'] = lambda: execute(function_body(RETRY, 'ready'), dict(env))
    return env, state, removed


def retry(env):
    env['hadNode']=env['HASNODE']
    code = function_body(RETRY, 'resetShape')
    code = code.replace('WAIT UNTIL KUNIVERSE:TIMEWARP:ISSETTLED.', 'fixture_settle().')
    code = code.replace('REMOVE NEXTNODE.', 'fixture_remove(NEXTNODE).')
    return execute(code, env)


def check_shape_recovery():
    for has_node in (True, False):
        env, state, removed = retry_fixture()
        env['HASNODE'] = has_node
        before = {key:value for key,value in state.items() if not key.startswith('burn_')}
        assert retry(env)
        assert state == before and len(removed) == int(has_node)
    changes = (
        lambda env,state: state.update(phase='XING'),
        lambda env,state: state.update(burn_phase='CAPTURE'),
        lambda env,state: state.update(burn_body='Mun'),
        lambda env,state: state.update(burn_started='false'),
        lambda env,state: state.update(burn_pending='false'),
        lambda env,state: env.update(ABORT=True),
        lambda env,state: setattr(env['SHIP'], 'STATUS', 'SUB_ORBITAL'),
        lambda env,state: setattr(env['SHIP'], 'PERIAPSIS', -1),
        lambda env,state: setattr(env['SHIP'].ORBIT, 'HASNEXTPATCH', True),
        lambda env,state: setattr(env['SHIP'].ORBIT, 'ECCENTRICITY', 1),
        lambda env,state: setattr(env['SHIP'], 'THRUST', 1),
        lambda env,state: setattr(env['SHIP'].CONTROL, 'MAINTHROTTLE', .1),
        lambda env,state: setattr(env['SHIP'].CONTROL, 'PILOTMAINTHROTTLE', .1),
        lambda env,state: setattr(env['NEXTNODE'], 'TIME', 2000),
        lambda env,state: setattr(env['NEXTNODE'], 'TIME', math.nan),
        lambda env,state: setattr(env['SHIP'].BODY, 'ATM', NS(EXISTS=True, HEIGHT=70000)),
    )
    for change in changes:
        env, state, removed = retry_fixture()
        change(env, state)
        before = dict(state)
        assert not retry(env)
        assert state == before and not removed
    env, state, removed = retry_fixture()
    before = dict(state)
    env['fixture_settle'] = lambda: setattr(env['SHIP'], 'THRUST', 1)
    assert not retry(env) and state == before and not removed
    assert RETRY.index('bootPreamble().') < RETRY.index('stateRemovePrefix("burn_")')
    assert all(token not in RETRY for token in ('executeManeuver(', 'missionOverrideClear(', 'nextPhase(', 'STAGE.'))
    print('PASS: explicit SHAPE retry removes only its matching node/attempt, preserves spent budget/mission/last report, refuses16 unsafe or unrelated cases and rechecks after warp settles; no burn/advance')


def check_interrupted_shape_preserves_node():
    from check_shape_precision import phase_fixture, execute as execute_shape
    from check_shape_minimum import Lex, SOURCE as SHAPE
    for already_interrupted in (True, False):
        env, targets, removed, events = phase_fixture()
        node = NS(DELTAV=NS(MAG=.0234), ETA=1000)
        started = [already_interrupted]
        plans = []
        def burn():
            started[0] = True
            return False
        env.update(HASNODE=not already_interrupted, NEXTNODE=node,
                   maneuverBurnInterrupted=lambda: started[0],
                   shapeErrors=lambda _: Lex(AP=-770, PE=960), shapeConverged=lambda _: False,
                   _shapeReserveBurn=lambda _: True, executeManeuver=burn)
        env['_shapeRecoverResidual']=lambda _:False
        # No existing node when initially planning; the planner attaches it.
        env['HASNODE'] = already_interrupted
        def attach(_):
            plans.append(True)
            env['HASNODE'] = True
            return Lex(node=node, label='set-ap')
        env['shapeNextBurn'] = attach
        env['_shapeInterruptedHold'] = lambda label: execute(
            function_body(SHAPE, '_shapeInterruptedHold'), dict(env, phaseLabel=label))
        execute_shape('_runShapePhase', env)
        assert events == ['hold'] and env['HASNODE'] and not removed
        assert len(plans) == int(not already_interrupted)
        assert env['BURN_TRIM_ABS_COMPLETE_DV'] == .05
        assert env['BURN_TRIM_COMPLETE_MAX_DV'] == .05
    print('PASS: interrupted SHAPE holds at entry and immediately after a failed flown burn, restores precision, retains node, and never spends retry waits or silently replaces the plan')


def check_explicit_unflown_cancel():
    from check_espoir_fleet import Items
    for fault in ('none','drift','deleted','deleted-started','extra','changed','stamped','reversed',
                  'started','default','foreign','mission','launch','dv','pilot','active','missing','interrupted'):
        env,state,removed=retry_fixture();env['mode']='unflown'
        state.update(burn_started='false',burn_status='',burn_mission_id=state['mission_id'],burn_launch_time=100,
            burn_dv=.0151261459,burn_start_time=1000)
        node=env['NEXTNODE'];node.DELTAV=NS(MAG=.0151261459)
        node.RADIALOUT=node.NORMAL=0
        node.PROGRADE=node.DELTAV.MAG
        env.update(LIST=lambda *xs:Items(xs),SQRT=math.sqrt)
        env.update(KUNIVERSE=NS(ACTIVEVESSEL=env['SHIP']),ALLNODES=Items([node]),
            ADDONS=NS(KAC=NS(AVAILABLE=True)),kacShipAlarmName=lambda label:'probe: '+label)
        alarms=[NS(NAME='probe: Burn',TIME=940,ID='owned'),NS(NAME='other: Burn',TIME=940,ID='other'),
            NS(NAME='probe: Enter SOI',TIME=940,ID='soi'),NS(NAME='probe: Burn',TIME=1940,ID='foreign')]
        deleted=[];env.update(LISTALARMS=lambda _:alarms,DELETEALARM=deleted.append)
        if fault=='started':state['burn_started']='true'
        if fault=='default':env['mode']='interrupted'
        if fault=='foreign':node.TIME=2000
        if fault=='mission':state['burn_mission_id']='other'
        if fault=='launch':state['burn_launch_time']=101
        if fault=='dv':node.PROGRADE=1
        if fault=='drift':
            node.PROGRADE=347.68227626466376
            state['burn_dv']=347.6822714675984
            node.DELTAV.MAG=347.69
        if fault=='extra':env['ALLNODES'].append(node)
        if fault in ('deleted','deleted-started','changed'):
            env.update(HASNODE=False,ALLNODES=Items())
            del env['NEXTNODE']
        if fault=='deleted-started':state['burn_started']='true'
        if fault=='changed':env['fixture_settle']=lambda:env.update(HASNODE=True,ALLNODES=Items([node]),NEXTNODE=node)
        if fault=='missing':del state['burn_started']
        if fault=='interrupted':state['burn_status']='interrupted'
        if fault in ('stamped','reversed'):
            state['burn_shape_node']=Items([node.TIME,0,0,node.PROGRADE])
            if fault=='reversed':node.PROGRADE*=-1
        if fault=='pilot':env['SHIP'].CONTROL.PILOTMAINTHROTTLE=.1
        if fault=='active':env['KUNIVERSE'].ACTIVEVESSEL=NS()
        before=state.copy()
        ok=fault in ('none','drift','deleted','stamped')
        assert bool(retry(env))==ok,fault
        if ok:
            assert removed==([] if fault=='deleted' else [node]) and deleted==['owned']
            assert state=={k:v for k,v in before.items() if not k.startswith('burn_')}
        else:assert not removed and not deleted and state==before,fault
    print('PASS: unflown cancellation handles a missing node and live drift, preserves unstamped charges, other alarms and edited nodes')


def check_duna_cancel():
    from check_espoir_fleet import Items, Text
    for fault in ('none','missing','foreign','unstamped','flown','edited'):
        env,state,removed=retry_fixture()
        ship=env['SHIP'];ship.BODY.NAME=Text('Duna')
        ship.BODY.ATM=NS(EXISTS=True,HEIGHT=50000);ship.PERIAPSIS=70100
        nd=env['NEXTNODE'];nd.TIME=10155204.5;nd.PROGRADE=347.676620195143
        nd.NORMAL=nd.RADIALOUT=0;nd.DELTAV=NS(MAG=347.6707)
        launch=5026703.38833371
        prior=368.06726586536581
        state.update(burn_started='false',burn_status='',burn_body='Duna',
            mission_id='duna_high_polar',burn_mission_id='duna_high_polar',
            launch_time=launch,burn_launch_time=launch,burn_node_time=nd.TIME,burn_start_time=10155195.8,
            burn_dv=347.6766,burn_shape_node=Items([nd.TIME,0,0,nd.PROGRADE]),
            burn_shape_target='13037417/3861395/90/178.8/123.1',
            shape_budget_id='Duna:'+str(launch),shape_budget_spent=prior+nd.PROGRADE)
        env.update(mode='unflown',KUNIVERSE=NS(ACTIVEVESSEL=ship),ALLNODES=Items([nd]),
            ADDONS=NS(KAC=NS(AVAILABLE=False)),LIST=lambda *xs:Items(xs),SQRT=math.sqrt)
        if fault=='missing':env.update(HASNODE=False,ALLNODES=Items())
        if fault=='foreign':state['shape_budget_id']='Duna:0'
        if fault=='unstamped':del state['burn_shape_node']
        if fault=='flown':state['burn_started']='true'
        if fault=='edited':nd.PROGRADE*=-1
        before=state.copy()
        if fault in ('flown','edited'):
            assert not retry(env) and not removed and state==before
            continue
        assert retry(env)
        expected=prior+nd.PROGRADE-347.6766 if fault in ('none','missing') else prior+nd.PROGRADE
        assert abs(state['shape_budget_spent']-expected)<1e-8
        assert not retry(env) and abs(state['shape_budget_spent']-expected)<1e-8
    print('PASS: Duna 049 cancellation releases only the verified unflown reservation once')


if __name__ == '__main__':
    check_latched_trim_after_settling()
    check_completion_evidence_and_faults()
    check_handoff_diagnostic_after_cutoff()
    check_shape_recovery()
    check_interrupted_shape_preserves_node()
    check_explicit_unflown_cancel()
    check_duna_cancel()
