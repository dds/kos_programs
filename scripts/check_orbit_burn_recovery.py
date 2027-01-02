"""Native capture scalars + real phase/cleanup code, not a KSP reflight."""
import copy
import json
import math
import re
from types import SimpleNamespace as NS

import check_relay_constellation as harness
from check_codebase import ROOT, function_body, dependency_tables, closure
from check_espoir_fleet import Items, Text, native, profile

RECOVERY=(ROOT/'lib/orbit_burn_recovery.ks').read_text()
BURN=(ROOT/'lib/maneuver.ks').read_text().replace('REMOVE NEXTNODE.','fixture_remove(NEXTNODE).')
CAPTURE=(ROOT/'lib/capture.ks').read_text()
SHAPE=(ROOT/'lib/orbit_shape.ks').read_text().replace('REMOVE NEXTNODE.','fixture_remove(NEXTNODE).')


class Record(harness.Record):
    def ADD(self,key,value):
        assert not self.HASKEY(key)
        self[key]=value


def fixture(phase='CAPTURE'):
    bdy=NS(NAME=Text('Mun'),RADIUS=200000,SOIRADIUS=2429559,ATM=NS(EXISTS=False,HEIGHT=0))
    ship=NS(BODY=bdy,STATUS=Text('ORBITING'),PERIAPSIS=13700,APOAPSIS=1737000,
        THRUST=0,CONTROL=NS(MAINTHROTTLE=0,PILOTMAINTHROTTLE=0),
        ORBIT=NS(ECCENTRICITY=.8012,HASNEXTPATCH=False),DELTAV=NS(VACUUM=3290))
    report=Text('STATS last-burn phase='+phase+' body=Mun ut=5187836.9 plannedDv=87.325495 '
        'thrustDv=87.432952 impulseCap=88.199 residual=0.23022048 residualLimit=0.05 '
        'reason=live-vector-passed-target cutoffFault=residual-outside-tolerance '
        'shutdownAttempted=False thrustStopped=True')
    state=dict(phase=Text(phase),mission_id=Text('mun_contract_survey_return'),launch_time=native(5156306),
        burn_phase=Text(phase),burn_body=Text('Mun'),burn_node_time=5187829.9,
        burn_pending=Text('true'),burn_started=Text('true'),burn_start_time=5187827.4,
        burn_abort_time=5187837.3,burn_dv=87.325495,burn_abort_reason=Text('residual-outside-tolerance'),
        burn_abort_residual=.23022048,last_burn_report=report,shape_budget_id=Text('Mun:5156306'),shape_budget_spent=25)
    node=NS(TIME=5187829.9,DELTAV=NS(MAG=.23022048));events=[];world=dict(cutoff=True)
    env=dict(SHIP=ship,KUNIVERSE=NS(ACTIVEVESSEL=ship,TIMEWARP=NS(ISSETTLED=True)),
        TIME=NS(SECONDS=5187840),ABORT=False,WARP=0,phaseShouldYield=False,BURN_RESUME_REQUESTED=True,
        HASNODE=True,NEXTNODE=node,ALLNODES=Items([node]),ORBIT_RESIDUAL_RECOVERY_DV=.25,
        LIST=lambda *xs:Items(xs),LEXICON=lambda *xs:Record(zip(xs[::2],xs[1::2])),
        MIN=min,MAX=max,ABS=abs,ROUND=round,_fs=lambda n,p:Text(str(round(n,p))),
        stateGet=lambda k,d='':state.get(str(k),d),stateGetNum=lambda k,d=0:state.get(str(k),d),
        stateRemove=lambda k:state.pop(str(k),None),fixture_wait=lambda _:None,
        fixture_text=Text,mLog=lambda row:events.append(str(row)),mLogWarn=lambda row:events.append(str(row)),
        mLogSummary=lambda row:events.append(str(row)),mLogError=lambda row:events.append(str(row)),
        thrustCutoffOk=lambda:world['cutoff'],yieldToPrompt=lambda:events.append('hold'),
        CAPTURE_RESERVE_DV=1200,CAPTURE_MIN_PE=13000,CAPTURE_MAX_PE=17000,CAPTURE_ACCEPT_BOUND=0,
        TARGET_AP=1737680,missionTargetBody=lambda:bdy,midcourseClearReviewAlarm=lambda:None,
        orbitSummary=lambda:None,nextPhase=lambda _:events.append('advance'),MAX_RETRIES=5,
        xferSeq=Items([Text('CAPTURE'),Text('SHAPE'),Text('SCIENCE_OPS')]))
    def put(key,value):
        json.dumps(value);state[str(key)]=copy.deepcopy(value)
    def remove(nd):
        assert nd is node and env['NEXTNODE'] is node,'foreign node removal'
        env['HASNODE']=False;env['ALLNODES'].clear();events.append('remove')
    env.update(stateSet=put,fixture_remove=remove)
    for source,names in ((RECOVERY,re.findall(r'(?:LOCAL|GLOBAL) FUNCTION (\w+)',RECOVERY)),
                         (BURN,['maneuverBurnInterrupted','maneuverAcceptHandoff','_ren','_cpb']),
                         (CAPTURE,['_captureRecoverResidual','_captureUnflownNode','phaseCapture'])):
        for name in names:env[name]=lambda *args,source=source,name=name:harness.invoke(source,name,env,*args)
    def forbidden(*_):raise AssertionError('recovery repeated capture planning/execution')
    env.update(planCapture=forbidden,executeManeuver=forbidden)
    return env,ship,state,node,events,world


def check_reported_capture_reboot_and_immediate_handoff():
    for deleted in (False,True):
        env,_,state,_,events,_=fixture();before=state.copy()
        if deleted:env['HASNODE']=False;env['ALLNODES'].clear()
        env['phaseCapture']()
        assert events[-1]=='advance' and not env['HASNODE'] and 'hold' not in events
        assert state['last_burn_report']==before['last_burn_report']
        assert state['shape_budget_spent']==25 and 'burn_pending' not in state and 'burn_started' not in state
        assert 'accept-achieved-orbit' in state['last_burn_handoff']
        assert state['orbit_burn_recovery']['RESIDUAL']==.23022048
        # Receipt replay proves the captured orbit, not another capture burn.
        assert env['_captureRecoverResidual'](env['SHIP'].BODY)
    env,ship,state,node,events,_=fixture()
    env.update(HASNODE=False);env['ALLNODES'].clear()
    state.clear();state.update(phase=Text('CAPTURE'),mission_id=Text('mun_contract_survey_return'),launch_time=native(5156306))
    ship.STATUS=Text('ESCAPING');ship.ORBIT.ECCENTRICITY=1.2509;ship.APOAPSIS=-2117300
    saved=fixture()[2];calls=[]
    def plan(*_):env['HASNODE']=True;env['ALLNODES'].append(node);calls.append('plan');return node
    def burn():
        calls.append('burn');state.update(saved)
        ship.STATUS=Text('ORBITING');ship.ORBIT.ECCENTRICITY=.8012;ship.APOAPSIS=1737000
        return False
    env.update(planCapture=plan,executeManeuver=burn)
    env['phaseCapture']()
    assert calls==['plan','burn'] and events[-1]=='advance' and not env['HASNODE']
    print('PASS: exact native87.325495/0.23022048m/s capture accepts its achieved13.7x1737km orbit at reboot or immediate cutoff, preserves raw failure evidence/budgets and never repeats insertion')


def check_guard_matrix():
    changes={
        'large':lambda e,s,st,n,w:st.update(burn_abort_residual=.2500001),
        'fraction':lambda e,s,st,n,w:st.update(burn_dv=1),
        'nan':lambda e,s,st,n,w:st.update(burn_abort_residual=math.nan),
        'impulse-limit':lambda e,s,st,n,w:st.update(last_burn_report=Text(st['last_burn_report'].replace('live-vector-passed-target','live-impulse-limit'))),
        'rebound':lambda e,s,st,n,w:st.update(last_burn_report=Text(st['last_burn_report'].replace('live-vector-passed-target','live-residual-rebound'))),
        'shutdown':lambda e,s,st,n,w:st.update(last_burn_report=Text(st['last_burn_report'].replace('shutdownAttempted=False','shutdownAttempted=True'))),
        'not-stopped':lambda e,s,st,n,w:st.update(last_burn_report=Text(st['last_burn_report'].replace('thrustStopped=True','thrustStopped=False'))),
        'alignment':lambda e,s,st,n,w:st.update(burn_abort_reason=Text('stage-alignment-failed')),
        'wrong-burn-mission':lambda e,s,st,n,w:st.update(burn_mission_id=Text('other')),
        'wrong-burn-launch':lambda e,s,st,n,w:st.update(burn_launch_time=100),
        'old-start':lambda e,s,st,n,w:st.update(burn_start_time=1),
        'future-abort':lambda e,s,st,n,w:st.update(burn_abort_time=1e10),
        'disabled':lambda e,s,st,n,w:e.update(ORBIT_RESIDUAL_RECOVERY_DV=0),
        'bad-phase':lambda e,s,st,n,w:st.update(burn_phase=Text('XING')),
        'report-body':lambda e,s,st,n,w:st.update(last_burn_report=Text(st['last_burn_report'].replace('body=Mun','body=Duna'))),
        'abort':lambda e,s,st,n,w:e.update(ABORT=True),
        'warp':lambda e,s,st,n,w:e.update(WARP=1),
        'thrust':lambda e,s,st,n,w:setattr(s,'THRUST',.1),
        'pilot':lambda e,s,st,n,w:setattr(s.CONTROL,'PILOTMAINTHROTTLE',.1),
        'unbound':lambda e,s,st,n,w:setattr(s.ORBIT,'ECCENTRICITY',1),
        'impact':lambda e,s,st,n,w:setattr(s,'PERIAPSIS',-1),
        'floor':lambda e,s,st,n,w:setattr(s,'PERIAPSIS',12999),
        'ceiling':lambda e,s,st,n,w:setattr(s,'PERIAPSIS',17001),
        'escape':lambda e,s,st,n,w:setattr(s.ORBIT,'HASNEXTPATCH',True),
        'soi-ap':lambda e,s,st,n,w:setattr(s,'APOAPSIS',3000000),
        'fuel':lambda e,s,st,n,w:setattr(s.DELTAV,'VACUUM',1199),
        'foreign-node':lambda e,s,st,n,w:setattr(n,'TIME',n.TIME+1),
        'new-large-tail':lambda e,s,st,n,w:setattr(n.DELTAV,'MAG',.251),
        'cutoff-recheck':lambda e,s,st,n,w:w.update(cutoff=False),
        'other-vessel':lambda e,s,st,n,w:setattr(e['KUNIVERSE'],'ACTIVEVESSEL',NS()),
    }
    for fault,change in changes.items():
        env,ship,state,node,events,world=fixture();change(env,ship,state,node,world);before=state.copy()
        assert not env['_captureRecoverResidual'](ship.BODY),fault
        assert state==before and env['HASNODE'] and not events,fault
    for phase in ('XING','BPLANE','MCC','ESCAPE','LAND_PREP'):
        env,_,state,_,_,_=fixture(phase)
        assert not env['orbitBurnRecover'](Text(phase),10000,-1)
    env,ship,state,node,events,_=fixture()
    def changed_during_verification():node.TIME+=1;return True
    env['thrustCutoffOk']=changed_during_verification;before=state.copy()
    assert not env['_captureRecoverResidual'](ship.BODY) and state==before and env['HASNODE']
    print(f'PASS: {len(changes)} fault/ownership/provenance/fuel/native-orbit guards preserve the node and strict report; recovery cannot approve departures, arrival corrections, entry or landing preparation')


def check_cleanup_crash_receipt_and_context():
    class PowerLoss(Exception):pass
    for where in ('before-remove','after-remove','mid-markers'):
        env,ship,state,node,events,_=fixture();remove=env['fixture_remove'];drop=env['stateRemove']
        def crash_remove(nd):
            if where=='before-remove':raise PowerLoss()
            remove(nd)
            if where=='after-remove':raise PowerLoss()
        def crash_drop(key):
            drop(key)
            if where=='mid-markers' and key=='burn_phase':raise PowerLoss()
        env.update(fixture_remove=crash_remove,stateRemove=crash_drop)
        try:env['_captureRecoverResidual'](ship.BODY)
        except PowerLoss:pass
        else:raise AssertionError('crash checkpoint not reached')
        assert 'orbit_burn_recovery' in state
        # Fresh invocation models restored serialized state, with no executing
        # call stack or volatile "success" flag surviving the reboot.
        serialized=native(json.loads(json.dumps(state)));state.clear();state.update(serialized)
        env.update(fixture_remove=remove,stateRemove=drop)
        env['phaseCapture']()
        assert events[-1]=='advance' and not env['HASNODE']
        state['mission_id']=Text('other')
        assert not env['_captureRecoverResidual'](ship.BODY)
    env,_,state,node,_,_=fixture()
    assert env['_captureRecoverResidual'](env['SHIP'].BODY)
    # A genuinely new executor plan invalidates the old accepted intent.
    state.update(burn_status='interrupted',burn_abort_reason='live-impulse-limit',burn_abort_residual=33.2)
    report=state['last_burn_report']
    harness.invoke(BURN,'_mpb',env,node,1,env['TIME'].SECONDS+100)
    assert not any(k.startswith('burn_abort_') or k=='burn_status' for k in state)
    assert state['last_burn_report']==report
    assert 'orbit_burn_recovery' not in state and state['burn_mission_id']==state['mission_id']
    print('PASS: durable mission/body/launch/phase receipt survives three cleanup power-loss checkpoints without replaying capture; new burns invalidate it and record mission provenance')


def check_shape_remeasure_and_library_isolation():
    from check_shape_precision import phase_fixture, execute
    from check_shape_minimum import Lex
    for reaches_goal in (True,False):
        env,targets,removed,events=phase_fixture();calls=[];count=[0]
        def plan(_):
            if count[0]:return 0
            env.update(HASNODE=True,NEXTNODE=NS(ETA=1000,DELTAV=NS(MAG=20)))
            return Lex(node=env['NEXTNODE'],label='set-ap')
        def burn():count[0]+=1;return False
        def recover(_):env['HASNODE']=False;calls.append('recover');return True
        env.update(shapeNextBurn=plan,executeManeuver=burn,_shapeReserveBurn=lambda _:True,
            _shapeRecoverResidual=recover,shapeConverged=lambda _:bool(count[0] and reaches_goal),
            shapeErrors=lambda _:Lex(AP=0 if reaches_goal else 10000))
        execute('_runShapePhase',env)
        assert calls==['recover'] and events.count('advance')==int(reaches_goal)
        assert ('hold' in events)==(not reaches_goal)
    # The phase adapter must apply its actual floor and fuel reserve.
    env,ship,state,node,events,_=fixture('SHAPE')
    env.update(SHAPE_RESERVE_DV=650,SHAPE_BURN_TOLERANCE=-1,_peFloor=lambda:13000)
    env['_shapeRecoverResidual']=lambda label:harness.invoke(SHAPE,'_shapeRecoverResidual',env,label)
    assert env['_shapeRecoverResidual'](Text('SHAPE'))
    # Cleanup may already have removed the interruption markers when a new
    # manual node appears. Do not let SHAPE's ordinary replan delete it.
    foreign=NS(TIME=node.TIME+100,DELTAV=NS(MAG=5))
    env.update(HASNODE=True,NEXTNODE=foreign);env['ALLNODES'].append(foreign)
    before=state.copy();nremoved=events.count('remove')
    assert harness.invoke(SHAPE,'_shapeInterruptedHold',env,Text('SHAPE'))
    assert env['NEXTNODE'] is foreign and events.count('remove')==nremoved and state==before
    deps,phases,bands=dependency_tables((ROOT/'lib/dependencies.ks').read_text())
    assert 'orbit_burn_recovery' in closure(phases['shape']+phases['capture'],deps)
    for phase in ('xing','bplane','refine_bplane','aerobrake'):
        assert 'orbit_burn_recovery' not in closure(phases[phase],deps),phase
    for band,contents in bands.items():
        if 'bplane' in contents or 'aerobrake' in contents or 'xing' in contents:
            roots=[lib for phase in contents for lib in phases.get(phase,[])]
            assert 'orbit_burn_recovery' not in closure(roots,deps),band
    print('PASS: recovered SHAPE remeasures the real orbit, advances only on original goal convergence, preserves budget/floor admission, and does not add the recovery provider to departure/BPLANE/entry bands')


def lander():
    env,ship,state,node,events,world=fixture('SHAPE')
    mission=Text('minmus_contract_lander_return')
    env.update(profile(mission))
    ship.BODY.NAME=Text('Minmus');ship.BODY.RADIUS=60000;ship.BODY.SOIRADIUS=2247428
    ship.PERIAPSIS=14970;ship.APOAPSIS=15154;ship.DELTAV.VACUUM=2190
    ship.ORBIT.ECCENTRICITY=.0012;ship.ORBIT.INCLINATION=89.98;ship.ORBIT.LAN=105.17
    env['TIME'].SECONDS=6007639
    node.TIME=6007635.725;node.DELTAV.MAG=.050056509
    state.update(mission_id=mission,burn_mission_id=mission,burn_body=ship.BODY.NAME,
        launch_time=5811352,burn_launch_time=5811352,burn_node_time=node.TIME,
        burn_start_time=6007634.7,burn_abort_time=6007638.9,burn_dv=1.65111475654369,
        burn_abort_residual=node.DELTAV.MAG,shape_budget_spent=1.65111475654369,
        last_burn_report=Text('STATS last-burn phase=SHAPE body=Minmus ut=6007638.62 '
            'plannedDv=1.651115 thrustDv=1.60035 impulseCap=1.701 residual=0.050056509 '
            'residualLimit=0.05 reason=live-thrust-axis-trim cutoffFault=residual-outside-tolerance '
            'shutdownAttempted=False thrustStopped=True'))
    env.update(SHAPE_LOCAL_BODY="",BURN_TRIM_ABS_COMPLETE_DV=.05,MAX_SHAPE_BURNS=5,
        _targetSummary=lambda _:Text(''),_errorSummary=lambda _:Text(''),
        _shipNormal=lambda:ship.ORBIT.INCLINATION,planeNormalFromIncLan=lambda inc,lan:inc,
        VANG=lambda a,b:abs(a-b),_angDiff=lambda a,b:a-b)
    for name in ('shapeTargetsWithPrefix','shapeTargets','shapeErrors','shapeConverged',
                 '_shapeRecoverResidual','_shapeInterruptedHold','_peFloor','_shapePlanningReady','_runShapePhase'):
        env[name]=lambda *args,name=name:harness.invoke(SHAPE,name,env,*args)
    return env,ship,state,node,events,world


def check_achieved_shape_axis_trim():
    for immediate in (True,False):
        env,ship,state,node,events,_=lander()
        before=state.copy()
        if immediate:assert env['_shapeRecoverResidual'](Text('SHAPE'))
        else:
            env['_runShapePhase'](Text('SHAPE'),Text('SHAPE_'))
            assert events[-1]=='advance' and 'hold' not in events
        assert events.count('remove')==1 and not env['HASNODE'] and 'burn_pending' not in state
        assert state['orbit_burn_recovery']['ACHIEVED_TRIM']==.05
        assert all(state[k]==before[k] for k in ('last_burn_report','shape_budget_spent'))
        # Power lost just after writing the receipt. Recheck the live goal.
        env,ship,saved,node,events,_=lander()
        saved['orbit_burn_recovery']=native(json.loads(json.dumps(state['orbit_burn_recovery'])))
        ship.ORBIT.INCLINATION=89.38
        assert not env['_shapeRecoverResidual'](Text('SHAPE')) and env['HASNODE']
        ship.ORBIT.INCLINATION=89.98
        assert env['_shapeRecoverResidual'](Text('SHAPE')) and not env['HASNODE']
    for fault in ('plane','nan','apsis','fuel','fraction','tail','live','precision','reason','disabled','foreign'):
        env,ship,state,node,events,_=lander()
        if fault=='plane':ship.ORBIT.INCLINATION=89.38
        if fault=='nan':ship.ORBIT.INCLINATION=math.nan
        if fault=='apsis':ship.APOAPSIS=16001
        if fault=='fuel':ship.DELTAV.VACUUM=899
        if fault=='fraction':state['burn_dv']=1
        if fault=='tail':state['burn_abort_residual']=.051001
        if fault=='live':node.DELTAV.MAG=.051001
        if fault=='precision':env['SHAPE_BURN_TOLERANCE']=.0499
        if fault=='reason':state['last_burn_report']=Text(state['last_burn_report'].replace('axis-trim','rebound'))
        if fault=='disabled':env['ORBIT_RESIDUAL_RECOVERY_DV']=.05
        if fault=='foreign':node.TIME+=1
        before=state.copy()
        assert not env['_shapeRecoverResidual'](Text('SHAPE')),fault
        assert state==before and env['HASNODE'] and not events,fault
    print('PASS: Minmus Lander3 axis trim at 0.050056509 m/s reconciles only on an achieved SHAPE orbit, including reboot and receipt replay')


def check_mun_parking_trim():
    from check_burn_watchdog import fixture as governor
    import check_landing_guidance as ks
    planned=.886823
    initial=1.1013
    drift=initial-planned
    acc=planned/2
    executor=function_body(BURN,'executeManeuver')
    init=executor[executor.index('LOCAL ignitionDrift'):executor.index('LOCAL nodeUnstableLogged')]
    for limit,dv,resume,fixed,delta,allowed in (
            (.25,planned,False,False,drift,True),(.25,planned,True,False,drift,False),
            (.25,planned,False,True,drift,False),(0,planned,False,False,drift,False),
            (.25,planned,False,False,.23,False),(.25,planned,False,False,-.1,False),
            (.25,planned,False,False,.01,False),(.25,2,False,False,.15,False)):
        args=dict(resuming=resume,fixedBurnVector=fixed,parkingTrimLimit=limit,bdv=dv,
                  lastNodeRem=dv+delta,MIN=min,BURN_TRIM_ABS_COMPLETE_DV=.05)
        ks.run(ks.parse(init),args)
        assert args['parkingTrim']==allowed,args
    # Reproduce the elevated residual at ignition with the actual live
    # throttle lock, one tick of command latency and a constant thrust axis.
    for early in (False,True):
        env,control,nd,command=governor(acc=acc,cap=planned+.05)
        applied=output=0.
        for tick in range(500):
            now=tick*.02
            env['TIME'].SECONDS=control['heartbeat']=now
            env['SHIP'].THRUST=output*acc
            applied+=output*acc*.02
            nd.DELTAV=ks.Vec((initial-applied,0,0))
            output=command(1)
            if control['reason']:break
            if early and harness.invoke(BURN,'_burnParkingTrimReached',env,planned,drift,.25,
                                        nd.DELTAV.MAG,applied,control['impulse']):break
        if not early:
            assert control['reason']=='live-impulse-limit' and abs(nd.DELTAV.MAG-.165228)<.003
        else:
            assert not control['reason'] and planned<=applied<planned+.005
            assert abs(nd.DELTAV.MAG-drift)<.005
    for residual,applied,impulse in ((drift,.8,.89),(.3,.89,.89),(drift,.88,.88),(drift,.91,.91)):
        assert not harness.invoke(BURN,'_burnParkingTrimReached',env,planned,drift,.25,residual,applied,impulse)

    # Only the planner's small, operational apsis corrections opt in.
    from check_shape_precision import phase_fixture, execute
    from check_shape_minimum import Lex
    for label,operational,dv,expected in (('set-pe',1,planned,(.25,)),('set-ap',1,planned,(.25,)),
                                          ('plane',1,planned,()),('set-ap',0,planned,()),('set-pe',1,2,())):
        env,_,_,_=phase_fixture()
        calls=[]
        def plan(_):
            env.update(HASNODE=True,NEXTNODE=NS(ETA=1208,DELTAV=NS(MAG=dv)))
            return Lex(node=env['NEXTNODE'],label=label)
        env.update(SHAPE_OPERATIONAL_TOLERANCE=operational,SHAPE_BURN_TOLERANCE=.05,
                   ORBIT_RESIDUAL_RECOVERY_DV=.25,shapeNextBurn=plan,
                   shapeErrors=lambda _:Lex(PE=0),shapeConverged=lambda _:bool(calls),
                   _shapeReserveBurn=lambda _:True,executeManeuver=lambda *args:calls.append(args) or True)
        execute('_runShapePhase',env)
        assert calls==[expected],(label,operational,dv,calls)

    for fault in ('none','watchdog','stale','plane','altitude','reserve','foreign','unrestored',
                  'strict','shutdown','excess','disabled','abort','mismatch','thrust'):
        env,ship,state,node,events,_=lander()
        mission=Text('mun_lander_return')
        env.update(profile(mission))
        ship.BODY.NAME=Text('Mun');ship.BODY.RADIUS=200000;ship.BODY.SOIRADIUS=2429559
        ship.PERIAPSIS=14671;ship.APOAPSIS=15189;ship.ORBIT.INCLINATION=90.33
        ship.DELTAV.VACUUM=2886.54
        node.DELTAV.MAG=.214
        state.update(mission_id=mission,burn_mission_id=mission,burn_body=ship.BODY.NAME,
            burn_dv=planned,burn_abort_residual=.214,shape_budget_spent=planned,
            last_burn_report=Text('STATS last-burn phase=SHAPE body=Mun ut=6007638.62 '
                'plannedDv=0.886823 thrustDv=0.8873 impulseCap=0.937 residual=0.214 '
                'residualLimit=0.05 reason=planned-parking-trim cutoffFault=residual-outside-tolerance '
                'shutdownAttempted=False thrustStopped=True'))
        if fault in ('watchdog','stale'):
            reason='live-impulse-limit' if fault=='watchdog' else 'live-command-stale'
            state['burn_abort_reason']=Text(reason)
            state['last_burn_report']=Text(state['last_burn_report'].replace('planned-parking-trim',reason)
                                           .replace('residual-outside-tolerance',reason))
        if fault=='plane':ship.ORBIT.INCLINATION=90.6
        if fault=='altitude':ship.PERIAPSIS=13999
        if fault=='reserve':ship.DELTAV.VACUUM=1899
        if fault=='foreign':node.TIME+=2
        if fault=='unrestored':state['engine_thrust_restore']=Items([1])
        if fault=='strict':env['SHAPE_OPERATIONAL_TOLERANCE']=0
        if fault=='shutdown':state['last_burn_report']=Text(state['last_burn_report'].replace('Attempted=False','Attempted=True'))
        if fault=='excess':node.DELTAV.MAG=.23
        if fault=='disabled':env['ORBIT_RESIDUAL_RECOVERY_DV']=0
        if fault=='abort':env['ABORT']=True
        if fault=='mismatch':state['burn_abort_residual']=.23
        if fault=='thrust':ship.THRUST=.1
        before=state.copy()
        if fault=='none':
            env['_runShapePhase'](Text('SHAPE'),Text('SHAPE_'))
            assert events[-1]=='advance' and events.count('remove')==1 and not env['HASNODE']
            assert state['orbit_burn_recovery']['PARKING_TRIM']
            assert state['last_burn_report']==before['last_burn_report'] and state['shape_budget_spent']==planned
        else:
            assert not env['_shapeRecoverResidual'](Text('SHAPE')),fault
            assert env['HASNODE'] and before==state and not events,fault
    print('PASS: C1.3 coast drift reproduces the impulse trip, an earlier planned trim reconciles only in a verified operational parking orbit')


if __name__=='__main__':
    check_mun_parking_trim()
    check_reported_capture_reboot_and_immediate_handoff()
    check_guard_matrix()
    check_cleanup_crash_receipt_and_context()
    check_shape_remeasure_and_library_isolation()
    check_achieved_shape_axis_trim()
