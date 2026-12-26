"""Recorded escape cutoff + independent parent conic; not a native reflight."""
import copy
import json
import math
import re
from types import SimpleNamespace as NS

import check_orbit_burn_recovery as orbit
import check_survey_orbit as physics
from check_relay_constellation import invoke
from check_espoir_fleet import Items,Text,native
from check_codebase import ROOT,dependency_tables,closure,command_entrypoint_errors

HANDOFF=(ROOT/'lib/escape_handoff.ks').read_text().replace('LIST BODIES IN bodies.','SET bodies TO fixture_bodies().')
HANDOFF=HANDOFF.replace('IF DEFINED SHAPE_MIN_PE','IF fixture_shape_floor_defined()')
ESCAPE=(ROOT/'lib/return_escape.ks').read_text().replace('IF DEFINED MUN_RETURN_READY','IF FALSE').replace('REMOVE nd.','fixture_remove(nd).')
COMMAND=(ROOT/'cmd/escaperecover.ks').read_text().replace('RUNPATH("1:/lib/boot_lib").','fixture_boot().')
COMMAND=COMMAND.replace('RUNPATH("0:/lib/escape_handoff.ks").','fixture_refresh().')
COMMAND=COMMAND.replace('RUNPATH("0:/lib/return_escape.ks").','fixture_refresh().')
STATE=(ROOT/'lib/state.ks').read_text()
BUDGET=(ROOT/'lib/return_mcc_config.ks').read_text()
MCC=(ROOT/'lib/maneuver_mcc.ks').read_text()


def fixture(mode='SHAPE'):
    env,ship,state,node,events,world=orbit.fixture('ESCAPE')
    parent=NS(NAME=Text('Kerbin'),RADIUS=600000,MU=3.5316e12,SOIRADIUS=84159286,
              ATM=NS(EXISTS=True,HEIGHT=70000),HASBODY=True,BODY=NS(NAME=Text('Sun')))
    origin=ship.BODY;origin.HASBODY=True;origin.BODY=parent
    rp=3620000;ra=12000000
    speed=math.sqrt(parent.MU*(2/ra-2/(rp+ra)))
    conic=physics.Orbit(parent,(ra,0,0),(0,speed,0),5649140)
    patch=NS(BODY=parent,PERIAPSIS=conic.PERIAPSIS,APOAPSIS=conic.APOAPSIS,
             ECCENTRICITY=conic.ECCENTRICITY,HASNEXTPATCH=False)
    ship.ORBIT=NS(ECCENTRICITY=.9149,HASNEXTPATCH=True,NEXTPATCH=patch)
    state.update(phase=Text('ESCAPE'),mission_id=Text('goto'),launch_time=5642520,
        burn_mission_id=Text('goto'),burn_launch_time=5642520,burn_status=Text('interrupted'),
        burn_node_time=5649086.15,burn_start_time=5649082.2,burn_abort_time=5649093.8,
        burn_dv=169.097883,burn_abort_residual=.591772374)
    state['last_burn_report']=Text('STATS last-burn phase=ESCAPE body=Mun ut=5649093.42 '
        'plannedDv=169.097883 thrustDv=169.350808 impulseCap=170.789 residual=0.591772374 '
        'residualLimit=0.05 reason=live-vector-passed-target cutoffFault=residual-outside-tolerance '
        'shutdownAttempted=False thrustStopped=True')
    node.TIME=state['burn_node_time'];node.DELTAV.MAG=.591772374
    node.ISTYPE=lambda kind:kind=='Node'
    env.update(RETURN_MUN_ASSIST=0,BODY=origin,TIME=NS(SECONDS=5649140),ESCAPE_RESIDUAL_RECOVERY_DV=1,
        SHAPE_MIN_PE=80000,ESCAPE_PE=3020000,REENTRY_PE=30000,RETURN_ESCAPE_PE_TOLERANCE=1000,
        xferSeq=Items([Text('ESCAPE'),Text('COAST'),Text(mode),Text('DONE')]),
        fixture_bodies=lambda:Items([origin,parent]),getTarget=lambda *_:parent.NAME,
        fixture_shape_floor_defined=lambda:True)
    env['SEQUENCE']=env['xferSeq']
    for source in (HANDOFF,ESCAPE):
        for name in re.findall(r'(?:LOCAL|GLOBAL) FUNCTION (\w+)',source):
            env[name]=lambda *args,name=name,source=source:invoke(source,name,env,*args)
    def forbidden(*_):raise AssertionError('flown escape was planned/executed again')
    env.update(_planReturnEscape=forbidden,executeManeuver=forbidden)
    return env,ship,state,node,events,world,patch,parent


def check_recorded_cutoff_and_later_soi():
    for deleted in (False,True):
        env,ship,state,node,events,_,patch,parent=fixture();before=state.copy()
        if deleted:env['HASNODE']=False;env['ALLNODES'].clear()
        env['phaseEscape']()
        assert events[-1]=='advance' and not env['HASNODE'] and 'hold' not in events
        assert 'burn_pending' not in state and state['last_burn_report']==before['last_burn_report']
        assert state['shape_budget_spent']==25 and state['escape_burn_handoff']['RESIDUAL']==.591772374
        assert 'accept-achieved-escape' in state['last_burn_handoff']
        assert abs(patch.PERIAPSIS-3020000)<1e-7 and abs(patch.APOAPSIS-11400000)<1e-7
        # A receipt replay after crossing the SOI validates the new current
        # Kerbin orbit, never tries a solar departure or repeats the Mun burn.
        ship.BODY=parent;ship.ORBIT=patch;env['BODY']=parent
        env['phaseEscape']();assert events[-1]=='advance'
    print('PASS: recorded169.097883m/s escape with0.591772374m/s normal-stop tail accepts independently reconstructed safe Kerbin conic, preserves raw cutoff/budgets and resumes before/after SOI with no second burn')


def check_fault_and_ownership_matrix():
    changes={
        'large':lambda e,s,st,n,w,p:st.update(burn_abort_residual=1.00001),
        'fraction':lambda e,s,st,n,w,p:st.update(burn_dv=20),
        'nan':lambda e,s,st,n,w,p:st.update(burn_abort_residual=math.nan),
        'disabled':lambda e,s,st,n,w,p:e.update(ESCAPE_RESIDUAL_RECOVERY_DV=0),
        'mission':lambda e,s,st,n,w,p:st.update(burn_mission_id=Text('other')),
        'launch':lambda e,s,st,n,w,p:st.update(burn_launch_time=1),
        'not-started':lambda e,s,st,n,w,p:st.update(burn_started=Text('false')),
        'wrong-phase':lambda e,s,st,n,w,p:st.update(burn_phase=Text('XING')),
        'bad-origin':lambda e,s,st,n,w,p:st.update(burn_body=Text('Duna')),
        'bad-status':lambda e,s,st,n,w,p:st.update(burn_status=Text('paused')),
        'future-abort':lambda e,s,st,n,w,p:st.update(burn_abort_time=1e10),
        'old-start':lambda e,s,st,n,w,p:st.update(burn_start_time=1),
        'impulse':lambda e,s,st,n,w,p:st.update(last_burn_report=Text(st['last_burn_report'].replace('live-vector-passed-target','live-impulse-limit'))),
        'shutdown':lambda e,s,st,n,w,p:st.update(last_burn_report=Text(st['last_burn_report'].replace('shutdownAttempted=False','shutdownAttempted=True'))),
        'not-stopped':lambda e,s,st,n,w,p:st.update(last_burn_report=Text(st['last_burn_report'].replace('thrustStopped=True','thrustStopped=False'))),
        'abort':lambda e,s,st,n,w,p:e.update(ABORT=True),
        'warp':lambda e,s,st,n,w,p:e.update(WARP=1),
        'thrust':lambda e,s,st,n,w,p:setattr(s,'THRUST',.1),
        'pilot':lambda e,s,st,n,w,p:setattr(s.CONTROL,'PILOTMAINTHROTTLE',.1),
        'inactive':lambda e,s,st,n,w,p:setattr(e['KUNIVERSE'],'ACTIVEVESSEL',NS()),
        'foreign-retry':lambda e,s,st,n,w,p:setattr(n,'TIME',n.TIME+60),
        'tail-enlarged':lambda e,s,st,n,w,p:setattr(n.DELTAV,'MAG',1.001),
        'multiple':lambda e,s,st,n,w,p:e['ALLNODES'].append(NS()),
        'not-escaping':lambda e,s,st,n,w,p:setattr(s.ORBIT,'HASNEXTPATCH',False),
        'impact':lambda e,s,st,n,w,p:setattr(p,'PERIAPSIS',-1),
        'atmosphere':lambda e,s,st,n,w,p:setattr(p,'PERIAPSIS',79999),
        'unbound':lambda e,s,st,n,w,p:setattr(p,'ECCENTRICITY',1),
        'soi-edge':lambda e,s,st,n,w,p:setattr(p,'APOAPSIS',100000000),
        'next-encounter':lambda e,s,st,n,w,p:setattr(p,'HASNEXTPATCH',True),
        'no-correction':lambda e,s,st,n,w,p:e.update(xferSeq=Items([Text('ESCAPE'),Text('COAST'),Text('DONE')])),
        'wrong-target':lambda e,s,st,n,w,p:e.update(getTarget=lambda *_:Text('Duna')),
        'cutoff':lambda e,s,st,n,w,p:w.update(cutoff=False),
    }
    for fault,change in changes.items():
        env,ship,state,node,events,world,patch,_=fixture();change(env,ship,state,node,world,patch)
        before=copy.deepcopy(state)
        assert not env['returnEscapeRecover'](env['xferSeq']),fault
        assert state==before and env['HASNODE'] and not events,fault
    for fault in ('node','mission','orbit'):
        env,ship,state,node,events,_,patch,_=fixture();before=copy.deepcopy(state)
        def change():
            if fault=='node':node.TIME+=1
            if fault=='mission':state['mission_id']=Text('other')
            if fault=='orbit':patch.PERIAPSIS=79999
            return True
        env['thrustCutoffOk']=change
        assert not env['returnEscapeRecover'](env['xferSeq']) and env['HASNODE']
        assert 'escape_burn_handoff' not in state and not events
    print(f'PASS: {len(changes)} cutoff/provenance/ownership/actual-parent-orbit/route/idle faults retain node/state; late node, mission and orbit changes cannot authorize cleanup')


def check_mcc_corridor_and_immediate_failure_hold():
    for pe,accepted in ((52000,True),(53000,True),(54000,True),(51999,False),(54001,False)):
        env,_,state,_,events,_,patch,_=fixture('MCC');env['ESCAPE_PE']=53000;patch.PERIAPSIS=pe
        assert env['returnEscapeRecover'](env['xferSeq'])==accepted
    # Exercise the real planner/executor boundary. Once a burn has actually
    # started, failure is never converted into another escape-plan attempt.
    for actual_safe in (True,False):
        env,ship,state,node,events,_,patch,_=fixture();saved=state.copy();calls=[]
        node.PROGRADE=169;node.NORMAL=node.RADIALOUT=0
        for key in list(state):
            if key.startswith('burn_'):state.pop(key)
        env['HASNODE']=False;env['ALLNODES'].clear();ship.ORBIT.HASNEXTPATCH=False
        def plan(*_):
            calls.append('plan');env['HASNODE']=True;env['ALLNODES'].append(node);return node
        def burn():
            calls.append('burn');state.update(saved);ship.ORBIT.HASNEXTPATCH=True
            if not actual_safe:patch.PERIAPSIS=79999
            return False
        env.update(_planReturnEscape=plan,executeManeuver=burn,_targetPatch=lambda *_:NS(PERIAPSIS=3020000))
        env['phaseEscape']()
        assert calls==['plan','burn']
        assert events[-1]==('advance' if actual_safe else 'hold')
        assert env['HASNODE']==(not actual_safe)
    print('PASS: atmospheric-return MCC keeps its original52–54km corridor; actual ESCAPE failure either reconciles the safe achieved orbit or holds its tail after exactly one plan/burn, without a26m/s retry')


def check_lander2_shallow_return():
    from check_codebase import function_body
    from check_minmus_kolniya import execute
    for case in ('minmus','kerbin','no-node','no-time','low-fuel','cap','too-deep',
                 'missed-entry','other-target','wrong-route','already-entering','invalid-soi'):
        env,ship,state,node,events,_,patch,parent=fixture('MCC')
        ship.BODY.NAME=state['burn_body']=Text('Minmus')
        state.update(mission_id=Text('kerbin_return'),burn_mission_id=Text('kerbin_return'),
            launch_time=5954811,burn_launch_time=5954811,burn_node_time=5956273.37034273,
            burn_start_time=5956251.9467,burn_abort_time=5956296.7148,
            burn_dv=161.711753,burn_abort_residual=.210716466,
            last_burn_report=Text('STATS last-burn phase=ESCAPE body=Minmus ut=5956296.01 '
                'plannedDv=161.711753 thrustDv=162.134445 impulseCap=163.329 residual=0.210716466 '
                'residualLimit=0.05 reason=live-vector-passed-target cutoffFault=residual-outside-tolerance '
                'shutdownAttempted=False thrustStopped=True'))
        env.update(ESCAPE_PE=52000,CAPTURE_PE=52000,MCC_AEROBRAKE_SAFE_PE_MIN=52000,
            MCC_AEROBRAKE_SAFE_PE_MAX=53000,MCC_RETURN_RESERVE_DV=50,MCC_RETURN_DV_CAP=150,
            SQRT=math.sqrt,returnMccBudget=lambda:invoke(BUDGET,'returnMccBudget',env))
        env['xferSeq'].insert(3,Text('AEROBRAKE'))
        env['TIME'].SECONDS=5956407
        node.TIME=state['burn_node_time'];node.DELTAV.MAG=.210716466
        ship.ORBIT.NEXTPATCHETA=9287
        ship.ORBIT.ECCENTRICITY=3.2133
        patch.PERIAPSIS=58036.969;patch.APOAPSIS=46638992;patch.ECCENTRICITY=.972522
        patch.ETA=NS(PERIAPSIS=200000)
        if case in ('kerbin','already-entering'):
            ship.ORBIT=patch;env['BODY']=ship.BODY=parent;ship.ALTITUDE=46e6
        if case=='already-entering':ship.ALTITUDE=69000
        if case=='no-node':env['HASNODE']=False;env['ALLNODES'].clear()
        if case=='no-time':patch.ETA.PERIAPSIS=ship.ORBIT.NEXTPATCHETA+599
        if case=='invalid-soi':ship.ORBIT.NEXTPATCHETA=math.nan
        if case=='low-fuel':ship.DELTAV.VACUUM=50.1
        if case=='cap':env['MCC_RETURN_DV_CAP']=0
        if case=='too-deep':patch.PERIAPSIS=48000
        if case=='missed-entry':patch.PERIAPSIS=70000
        if case=='other-target':env['CAPTURE_PE']=30000
        if case=='wrong-route':env['xferSeq'].remove('MCC')
        before=copy.deepcopy(state)
        env['phaseEscape']()
        if case not in ('minmus','kerbin','no-node'):
            assert events[-1]=='hold' and state==before and env['HASNODE'],case
            continue
        assert events[-1]=='advance' and not env['HASNODE'] and 'burn_pending' not in state
        assert state['last_burn_report']==before['last_burn_report']
        # Actual COAST calls the SOI owner, then MCC must still acquire Pe.
        env.update(missionTargetBody=lambda:parent,enterSolarCoast=lambda *_:None,
            waitForSOI=lambda target:events.append(('wait',target.NAME)))
        invoke(orbit.CAPTURE,'phaseCoast',env)
        assert events[-2:]==[('wait','Kerbin'),'advance']
        env.update(target=parent,targetPe=52000,patch=patch,
            _mccAerobrakeSafePeMin=lambda *_:52000,_mccAerobrakeSafePeMax=lambda *_:53000)
        owner=function_body(MCC,'_mccReturn')
        execute(owner[owner.index('LOCAL lower IS'):owner.index('newtonTarget(')],env)
        assert env['aimPe']==52250 and env['tolerance']==250
        for pe,ok in ((58036.969,False),(51999,False),(52250,True)):
            patch.PERIAPSIS=pe
            assert invoke(MCC,'_mccAerobrakePatchSafe',env,patch,parent,52000)==ok
    print('PASS: Lander2 0.210716466m/s residual hands 58.037km Pe to COAST/MCC before or after SOI, without accepting it for entry')


def check_receipt_reboot_command_and_band():
    class PowerLoss(Exception):pass
    for where in ('before-remove','after-remove','mid-markers'):
        env,_,state,node,events,_,_,_=fixture();remove=env['fixture_remove'];drop=env['stateRemove']
        def crash_remove(nd):
            if where=='before-remove':raise PowerLoss()
            remove(nd)
            if where=='after-remove':raise PowerLoss()
        def crash_drop(key):
            drop(key)
            if where=='mid-markers' and key=='burn_phase':raise PowerLoss()
        env.update(fixture_remove=crash_remove,stateRemove=crash_drop)
        try:env['returnEscapeRecover'](env['xferSeq'])
        except PowerLoss:pass
        else:raise AssertionError('crash point missed')
        serialized=native(json.loads(json.dumps(state)));state.clear();state.update(serialized)
        env.update(fixture_remove=remove,stateRemove=drop)
        env['phaseEscape']();assert events[-1]=='advance' and not env['HASNODE']
    env,_,state,_,events,_,_,_=fixture();env['phaseShouldYield']=True
    env.update(fixture_boot=lambda:None,fixture_refresh=lambda:events.append('refresh'),
        bootPreamble=lambda:None,bootLibLoad=lambda _:None,
        bootApplyMissionConfig=lambda *_:True,HOMECONNECTION=NS(ISCONNECTED=True),
        stateSaveReloadState=lambda *args:invoke(STATE,'stateSaveReloadState',env,*args),
        phaseBandForPhase=lambda _:Text('XFER_ARRIVE'),fixture_settle=lambda:None)
    state['vehicle']=Text('Espoir')
    invoke(COMMAND,'_cmdEscapeRecover',env)
    assert state['phase']=='COAST' and not env['HASNODE'] and 'burn_pending' not in state
    assert env['phaseShouldYield'] # Manual recovery does not restart the phase runner.
    assert events.count('refresh')==2
    # An old buggy planner's future26m/s retry is not the stopped169m/s
    # escape tail. The command preserves it, the report and the held phase.
    state.clear();state.update(fixture()[2]);events.clear()
    env['HASNODE']=True;env['NEXTNODE'].TIME+=60
    env['NEXTNODE'].DELTAV.MAG=26.2;env['ALLNODES'].append(env['NEXTNODE'])
    before=copy.deepcopy(state)
    invoke(COMMAND,'_cmdEscapeRecover',env)
    assert state==before and env['HASNODE'] and events==['refresh','refresh']
    assert not command_entrypoint_errors((ROOT/'cmd/escaperecover.ks').read_text())
    deps,phases,_=dependency_tables((ROOT/'lib/dependencies.ks').read_text())
    assert {'escape_handoff','return_mcc_config'} <= closure(phases['escape'],deps)
    assert not {'orbit_shape','arrival_bplane','landing_main'}&closure(phases['escape'],deps)
    print('PASS: receipt survives three cleanup power-loss points; actual archive command checkpoints COAST without burning, and ESCAPE retains a small independent recovery provider')


def check_completed_receipt_cannot_block_new_mission():
    for field,value in (('mission_id',Text('new-route')),('launch_time',5649141)):
        env,ship,state,node,events,_,_,_=fixture()
        assert env['returnEscapeRecover'](env['xferSeq'])
        state[field]=value;ship.ORBIT.HASNEXTPATCH=False;ship.ORBIT.ECCENTRICITY=.1
        calls=[]
        env['_planReturnEscape']=lambda *_:calls.append('new-plan') or 0
        env['phaseEscape']()
        assert calls==['new-plan'] and events[-1]=='hold'
        invoke(orbit.BURN,'_mpb',env,node,10,env['TIME'].SECONDS+5)
        assert 'escape_burn_handoff' not in state and state['burn_mission_id']==state['mission_id']
    print('PASS: completed receipt from another mission/launch cannot approve or block a fresh escape; the next actual executor plan invalidates that old receipt')


def check_scheduled_escape():
    for fault in ('ok','late','started','manual','second','edited','wrong-body','wrong-launch',
                  'wrong-mission','abort','thrust','weak','fuel','lost-patch','miss','changed'):
        env,ship,state,node,events,_,patch,parent=fixture('MCC')
        ship.BODY.NAME=Text('Minmus')
        ship.AVAILABLETHRUST=4
        ship.MASS=1
        ship.ORBIT.HASNEXTPATCH=False
        patch.PERIAPSIS=51998
        node.TIME=6239676.766
        node.PROGRADE=node.DELTAV.MAG=166.6945
        node.NORMAL=node.RADIALOUT=0
        node.ORBIT=NS(BODY=ship.BODY,HASNEXTPATCH=True,NEXTPATCH=patch)
        env['ESCAPE_PE']=52000
        env['TIME'].SECONDS=6239629.3
        state.update(mission_id=Text('kerbin_return'),launch_time=6237608)
        for key in list(state):
            if key.startswith('burn_'):state.pop(key)
        env['HASNODE']=False;env['ALLNODES'].clear()
        def plan(*_):
            env['HASNODE']=True;env['ALLNODES'].append(node)
            return node
        def wait():
            invoke(orbit.BURN,'_mpb',env,node,node.DELTAV.MAG,6239655.97)
            raise InterruptedError
        env.update(_planReturnEscape=plan,executeManeuver=wait)
        try:env['phaseEscape']()
        except InterruptedError:pass
        assert state['burn_started']=='false' and 'burn_escape_schedule' in state
        def recheck(*_):
            if fault=='changed':node.NORMAL=1
            return patch
        env.update(_planReturnEscape=lambda *_:events.append('replan') or 0,
                   executeManeuver=lambda:events.append('execute') or True,_targetPatch=recheck)
        if fault=='late':env['TIME'].SECONDS+=22
        if fault=='started':state['burn_started']='true'
        if fault=='manual':state.pop('burn_escape_schedule')
        if fault=='second':env['ALLNODES'].append(node)
        if fault=='edited':node.PROGRADE*=-1
        if fault=='wrong-body':state['burn_body']='Mun'
        if fault=='wrong-launch':state['launch_time']+=1
        if fault=='wrong-mission':state['mission_id']='other'
        if fault=='abort':env['ABORT']=True
        if fault=='thrust':ship.THRUST=1
        if fault=='weak':ship.AVAILABLETHRUST=.5
        if fault=='fuel':ship.DELTAV.VACUUM=150
        if fault=='lost-patch':node.ORBIT.HASNEXTPATCH=False
        if fault=='miss':patch.PERIAPSIS=90000
        env['phaseEscape']()
        assert 'replan' not in events and env['HASNODE'],fault
        assert events.count('execute')==int(fault=='ok'),(fault,events)
        assert events[-1]==('advance' if fault=='ok' else 'hold'),(fault,events)
    print('PASS: Lander 7 scheduled ESCAPE survives reboot exactly once. Foreign, edited, late, unsafe and flown nodes remain held.')


if __name__=='__main__':
    check_scheduled_escape()
    check_recorded_cutoff_and_later_soi()
    check_fault_and_ownership_matrix()
    check_mcc_corridor_and_immediate_failure_hold()
    check_lander2_shallow_return()
    check_receipt_reboot_command_and_band()
    check_completed_receipt_cannot_block_new_mission()
