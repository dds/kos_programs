"""Source-driven independent cutoff fixtures; not the kOS scheduler or KSP.
Run: python3 -B scripts/check_burn_watchdog.py
"""
import math
import json
from types import SimpleNamespace as NS
import check_landing_guidance as ks
from check_launch_and_staging import body
from check_runtime_contracts import KList

SOURCE=(ks.ROOT/'lib/maneuver.ks').read_text()
CUTOFF=(ks.ROOT/'lib/thrust_cutoff.ks').read_text()
ks.SOURCES+='\n'+SOURCE+'\n'+CUTOFF.replace('UNLOCK THROTTLE.', 'fixture_unlock("throttle").')


def fixture(fixed=False,cap=100,acc=10):
    env=ks.environment()
    ship=NS(THRUST=0,MASS=1,FACING=NS(FOREVECTOR=ks.Vec((1,0,0))),
            CONTROL=NS(PILOTMAINTHROTTLE=1))
    env.update(SHIP=ship,ABORT=False,_nf=math.isfinite,_sma=lambda: acc,
               LEX=lambda *xs: dict(zip(xs[::2],xs[1::2])),yieldToPrompt=lambda: None,
               fixture_unlock=lambda _: None,stateGet=lambda *args: 'XING',
               stateSet=lambda *args: None)
    for name in ('_burnImpulseThrottle','thrustCutoff'):
        env[name]=lambda *args,name=name: ks.call(name,env,*args)
    control=dict(reason='',rem=-1,time=0,lastTick=0,tickDt=.02,output=0,
                 bestRem=-1,fixed=fixed,heartbeat=0,impulseTime=0,
                 captureDv=0,bridgeStart=-1,bridgeImpulse=0,
                 impulse=0,lastAcc=0,impulseCap=cap)
    nd=NS(DELTAV=ks.Vec((500,0,0)))  # Deliberately frozen residual.
    def command(value):
        return ks.call('_burnNodeThrottle',env,nd,ks.Vec((1,0,0)),value,control)
    return env,control,nd,command


def check_capture_pointing():
    # 4A1-Mun-Lander2.2, boot 011. At the first excursion the vessel
    # was rotating at 0.20 rad/s. It resumed at 61.9 degrees after timeout.
    source=body(SOURCE,'executeManeuver')
    gate=source[source.index('IF slewGuardActive AND NOT fixedBurnVector'):source.index('LOCK STEERING TO steerVec.',source.index('IF slewGuardActive AND NOT fixedBurnVector'))]
    reacquire=source[source.index('IF ae <= BURN_ALIGN_REACQUIRE_DEG AND avNow'):source.index('                WAIT 0.05.',source.index('IF ae <= BURN_ALIGN_REACQUIRE_DEG AND avNow'))]
    for fixed in (False,True):
        env,_,_,_=fixture(fixed)
        env.update(slewGuardActive=True,curAe=63.1,avNow=.2,fixedBurnVector=fixed,
                   bvSlew=11.1,bvOk=True,pauseReason='',throttleCmd=1)
        ks.run(ks.parse(gate),env)
        assert env['throttleCmd']==0 and env['pauseReason']=='attitude-divergence'
        for angle,rate,valid,slew,allowed in [
                (61.9,.303,True,0,False),(6,0,True,0,False),(4.2,.325,True,1,True),
                (1,.6,True,0,False),(1,0,False,0,fixed),(1,0,True,100,fixed)]:
            env.update(ae=angle,avNow=rate,bvOk=valid,bvSlew=slew,now=10.1,pauseStart=0,
                       reacquired=False,burnAbort='',remNow=71.1,_fs=lambda *_:'0',
                       mLogError=lambda *_:None,HUDTEXT=lambda *_:None,RED=0,ROUND=lambda n,p:str(round(n,p)))
            env['SHIP'].ORBIT=NS(ECCENTRICITY=.78)
            try:ks.run(ks.parse(reacquire),env)
            except ks.Broken:pass
            assert env['reacquired']==allowed and bool(env['burnAbort'])!=allowed
            assert env['throttleCmd']==0
    print('PASS: 4A1 early capture pauses immediately at 63 degrees and cannot resume at 62 degrees on a timer')


def check_capture_transition():
    # Mun C1.10 boot 008. The node jumped while measured thrust and
    # gravity-corrected velocity independently recorded about 43 m/s.
    planned=271.076876
    executor=body(SOURCE,'executeManeuver')
    setup=ks.parse(executor[executor.index('LOCAL captureDv IS'):executor.index('LOCAL priorIpu IS')])
    sample=ks.parse(executor[executor.index('LOCAL remNow IS'):executor.index('LOCAL intRem IS')])
    def start(phase='CAPTURE',ecc=1.2276,normal=0,resuming=False):
        env,guard,node,command=fixture(cap=273.788,acc=12.4)
        ship=env['SHIP']
        ship.BODY='Mun'
        ship.ORBIT=NS(ECCENTRICITY=ecc)
        node.ORBIT=NS(BODY='Mun',PERIAPSIS=13600,ECCENTRICITY=.003,HASNEXTPATCH=False)
        node.NORMAL=normal
        node.RADIALOUT=0
        node.PROGRADE=-planned
        node.ETA=11
        node.DELTAV=ks.Vec((271.0828,0,0))
        env.update(stateGet=lambda *_:phase,nd=node,ETA=NS(PERIAPSIS=11),bdv=planned,
                   fixedBurnVector=False,resuming=resuming,liveCutoff=guard,
                   VANG=lambda a,b:math.degrees(math.acos(ks.dot(a.NORMALIZED,b.NORMALIZED))))
        ks.run(setup,env)
        guard.update(captureDv=env['captureDv'],impulse=43.128029,bestRem=228.2)
        ship.ORBIT.ECCENTRICITY=1.00001386
        node.DELTAV=ks.Vec((251.049184074,0,0))
        return env,guard,node,command
    for kwargs in (dict(phase='SHAPE'),dict(ecc=.99),dict(resuming=True),dict(normal=1)):
        env,guard,node,command=start(**kwargs)
        assert guard['captureDv']==0 and command(1)==0 and guard['reason']=='live-residual-rebound'
    env,guard,node,command=start()
    assert command(1)==1 and command(0)==0 and guard['captureDv']==0
    env,guard,node,command=start()
    assert guard['captureDv']==planned and command(1)==1 and guard['bridgeStart']==0
    node.DELTAV=ks.Vec((263.152611952,0,0))
    env.update(appliedDv=43.252293,throttleCmd=1,burnAbort='')
    ks.run(sample,env)
    assert env['crossing'] and abs(env['remNow']-227.948847)<1e-6 and env['throttleCmd']==1
    env['appliedDv']=41
    try:ks.run(sample,env)
    except ks.Broken:pass
    assert env['throttleCmd']==0 and env['burnAbort']=='capture-impulse-disagreement'
    for i in range(1,6):
        env['TIME'].SECONDS=i*.02
        guard.update(heartbeat=i*.02,lastAcc=12.4)
        env['SHIP'].THRUST=12.4
        assert command(1)==1
    env['SHIP'].ORBIT.ECCENTRICITY=.993
    node.DELTAV=ks.Vec((planned-guard['impulse'],0,0))
    assert command(1)==1 and guard['captureDv']==0
    node.DELTAV=ks.Vec((250,0,0))
    assert command(1)==0 and guard['reason']=='live-residual-rebound'
    for fault,reason in [('late','live-capture-timeout'),('impulse','live-capture-timeout'),
                         ('bound','live-residual-rebound'),('off-axis','live-residual-rebound'),
                         ('reversed','live-vector-passed-target'),('nan','live-node-invalid'),
                         ('abort','live-operator-abort'),('stale','live-command-stale')]:
        env,guard,node,command=start()
        assert command(1)==1
        if fault=='late':env['TIME'].SECONDS=guard['heartbeat']=1.01
        if fault=='impulse':
            guard['impulse']+=5.01
            guard['bestRem']-=5.01
        if fault=='bound':env['SHIP'].ORBIT.ECCENTRICITY=.98
        if fault=='off-axis':env['SHIP'].FACING.FOREVECTOR=ks.Vec((0,1,0))
        if fault=='reversed':node.DELTAV=-node.DELTAV
        if fault=='nan':node.DELTAV=ks.Vec((math.nan,0,0))
        if fault=='abort':env['ABORT']=True
        if fault=='stale':env['TIME'].SECONDS=1.02
        assert command(1)==0 and guard['reason']==reason,(fault,guard)
        assert command(1)==0
    print('PASS: C1.10 capture bridges one near-parabolic spike only, restores live rebound protection and latches cutoff on unsafe telemetry')


def check_frozen_node():
    for fixed in (False,True):
        env,control,nd,command=fixture(fixed)
        delivered=0
        dt=.02
        previous=0
        for i in range(3000):
            env['TIME'].SECONDS=i*dt
            control['heartbeat']=i*dt
            env['SHIP'].THRUST=previous*10
            delivered+=env['SHIP'].THRUST*dt
            previous=command(1)
            if control['reason']: break
        assert control['reason']=='live-impulse-limit'
        assert 99.9<=delivered<=100.02, delivered
        nd.DELTAV=ks.Vec((600,0,0))
        assert command(1)==0
        print(f'PASS: frozen node, fixed={fixed}: independent cutoff at {delivered:.4f} m/s')


def check_heartbeat_abort_staging():
    for fixed in (False,True):
        env,control,nd,command=fixture(fixed)
        assert command(1)>0
        env['TIME'].SECONDS=1.02
        env['SHIP'].THRUST=10
        assert command(1)==0 and control['reason']=='live-command-stale'
        control['heartbeat']=1.02
        assert command(1)==0
        env,control,nd,command=fixture(fixed)
        env['ABORT']=True
        assert command(1)==0 and control['reason']=='live-operator-abort'
        env,control,nd,command=fixture(fixed)
        env['SHIP'].THRUST=float('nan')
        assert command(1)==0 and control['reason']=='live-thrust-invalid'
    env,control,nd,command=fixture()
    # Intentional zero-throttle staging is allowed to take longer than the
    # heartbeat timeout, while the impulse budget survives the engine change.
    control.update(impulse=30,lastAcc=0)
    env['TIME'].SECONDS=30
    assert command(0)==0 and not control['reason'] and control['impulse']==30
    env['_sma']=lambda: 2
    env['SHIP'].MASS=2
    control['heartbeat']=30
    assert command(1)>0
    env['TIME'].SECONDS=30.02
    env['SHIP'].THRUST=4
    command(1)
    assert 30<control['impulse']<30.1
    # Multiple lock evaluations at the same UT must not invent impulse.
    before=control['impulse']
    command(1)
    assert control['impulse']==before
    print('PASS: stale-loop and ABORT latch in both modes; invalid thrust; staging preserves impulse; same-UT sampling')


def check_physical_cutoff():
    for stuck,shutdown_works in ((False,True),(True,True),(True,False)):
        env,_,_,_=fixture()
        events=[]
        env['SHIP'].THRUST=10
        eng=NS(IGNITION=True,THRUST=10,THROTTLELOCK=False,ALLOWSHUTDOWN=True)
        def shutdown():
            events.append('shutdown')
            if shutdown_works:
                env['SHIP'].THRUST=0
                eng.THRUST=0
        eng.SHUTDOWN=shutdown
        env['SHIP'].ENGINES=[eng]
        def wait(seconds):
            env['TIME'].SECONDS+=seconds
            if not stuck:
                env['SHIP'].THRUST=0
                eng.THRUST=0
        env.update(fixture_wait=wait,fixture_lock=lambda statement: events.append(statement))
        result=ks.call('_burnVerifyCutoff',env)
        assert result['forced']==stuck
        assert result['stopped']==(not stuck or shutdown_works)
        assert events.count('shutdown')==int(stuck)
        assert env['SHIP'].CONTROL.PILOTMAINTHROTTLE==0
        assert env['TIME'].SECONDS<=1.03
    executor=body(SOURCE,'executeManeuver')
    assert 'LOCK THROTTLE TO throttleCmd.' not in executor
    zero=executor.rindex('LOCK THROTTLE TO 0.0.')
    assert zero<executor.index('_burnVerifyCutoff()',zero)<executor.index('UNLOCK THROTTLE.',zero)
    assert executor.index('UNLOCK THROTTLE.',zero)<executor.index('stateSet("last_burn_report"')
    assert 'last_burn_report' not in body(SOURCE,'_cpb')
    for name in ('_burnNodeThrottle','_burnImpulseThrottle'):
        code=body(SOURCE,name)
        assert all(word not in code for word in ('WAIT ', 'mLog(', 'stateSet(', 'SHUTDOWN'))
    print('PASS: verified normal stop; forced engine shutdown; persistent-thrust failure; control cleanup precedes saved report')


def check_shared_cutoff():
    for scenario in ('normal','spool','persistent','unshuttable','solid','rebound','raw-rebound','nan'):
        env,_,_,_=fixture()
        ship=env['SHIP']
        ship.THRUST=10
        engine=NS(IGNITION=True,THRUST=10,THROTTLELOCK=scenario=='solid',
                  ALLOWSHUTDOWN=scenario!='unshuttable')
        idle=NS(IGNITION=False,THRUST=0,THROTTLELOCK=False,ALLOWSHUTDOWN=True)
        ship.ENGINES=[engine,idle]
        events=[]
        saved={}
        unlocked=[False]
        def shutdown():
            events.append('shutdown')
            ship.THRUST=0
            engine.THRUST=0
        engine.SHUTDOWN=shutdown
        idle.SHUTDOWN=lambda: events.append('wrong-engine')
        def wait(dt):
            env['TIME'].SECONDS+=dt
            if scenario in ('normal','spool','rebound','raw-rebound'):
                ship.THRUST=0 if scenario!='spool' or env['TIME'].SECONDS>=.15 else 10
            if scenario=='rebound' and unlocked[0]:
                ship.THRUST=10
                ship.CONTROL.PILOTMAINTHROTTLE=.1
            if scenario=='raw-rebound' and unlocked[0]: ship.CONTROL.MAINTHROTTLE=.1
            engine.THRUST=ship.THRUST
            if scenario=='nan': ship.THRUST=float('nan')
        def lock(statement):
            events.append('zero')
            unlocked[0]=False
        def unlock(_):
            events.append('release')
            unlocked[0]=True
        env.update(fixture_wait=wait,fixture_lock=lock,fixture_unlock=unlock,
                   yieldToPrompt=lambda: events.append('hold'),
                   stateSet=lambda key,value: saved.update({key:value}))
        source=body(CUTOFF,'thrustCutoff').replace('UNLOCK THROTTLE.', 'fixture_unlock("throttle").')
        try:
            ks.run(ks.parse(source),env)
        except ks.Returned as returned:
            check=returned.value
        fault=scenario not in ('normal','spool')
        assert ('hold' in events)==fault,(scenario,events)
        assert check['forced']==fault
        assert check['stopped']==(scenario not in ('unshuttable','solid','nan'))
        assert 'wrong-engine' not in events
        assert events.count('shutdown')==int(scenario in ('persistent','rebound')),(scenario,events)
        assert ship.CONTROL.PILOTMAINTHROTTLE==0 and env['TIME'].SECONDS<=1.05
        assert ship.CONTROL.MAINTHROTTLE==0
        assert saved['last_thrust_cutoff']['stopped']==check['stopped']
        assert saved['last_thrust_cutoff']['rawThrottle']==0
        json.dumps(saved,allow_nan=False)
        if scenario=='nan': assert saved['last_thrust_cutoff']['thrust']=='invalid'
        assert ('release' in events)==(scenario in ('normal','spool','persistent','rebound','raw-rebound'))
    print('PASS: shared cutoff checks release, spool, forced shutdown, solids, pilot/raw rebound, invalid thrust and durable evidence')


def check_command_publication():
    executor=body(SOURCE,'executeManeuver')
    publish=executor.split('ELSE IF rem > BURN_TRIM_ABS_COMPLETE_DV {',1)[1].split('} ELSE {',1)[0]
    # Interrupt the actual publication statements after each operation, as
    # the cooked-control trigger can do. The old code exposed positive
    # throttle while its heartbeat was still from before a long zero hold.
    for fixed in (False, True):
        for remaining in (500, 1):
            env,control,_,command=fixture(fixed)
            env['TIME'].SECONDS=30
            env.update(throttleCmd=0,liveCutoff=control,dt=0,ma=10,rem=remaining)
            assert command(0)==0 and not control['reason']
            for statement in ks.parse(publish):
                ks.run([statement],env)
                command(env['throttleCmd'])
                assert not control['reason'], (fixed,remaining,statement[0],control)
                env['TIME'].SECONDS+=.02
            assert env['throttleCmd']>0 and control['output']>0
            env['TIME'].SECONDS+=1.1
            assert command(env['throttleCmd'])==0
            assert control['reason']=='live-command-stale'
    print('PASS: interleaved ignition/recovery publication starts both modes; genuine stale commands still latch off')


def check_cpu_budget_recovery():
    executor=body(SOURCE,'executeManeuver')
    setup=executor[executor.index('LOCAL priorIpu IS CONFIG:IPU.'):executor.index('LOCAL throttleCmd IS')]
    cleanup=executor[executor.index('SET CONFIG:IPU TO priorIpu.'):executor.index('LOCAL finalResidualLimit')]
    boot=(ks.ROOT/'lib/boot_lib.ks').read_text()
    recovery=ks.parse(body(boot,'bootPreamble'))
    retry=(ks.ROOT/'cmd/transferretry.ks').read_text()
    assert retry.index('bootPreamble().')<retry.index('stateRemovePrefix("burn_")')
    assert setup.index('stateSet("burn_prior_ipu"')<setup.index('SET CONFIG:IPU')
    assert executor.index('SET CONFIG:IPU TO MIN')<executor.index('LOCK THROTTLE TO _burnNodeThrottle')
    zero=executor.rindex('LOCK THROTTLE TO 0.0.')
    release=executor.index('UNLOCK THROTTLE.',zero)
    assert release<executor.index('SET CONFIG:IPU TO priorIpu.')<executor.index('stateSet("last_burn_report"')
    # Every terminal burn result reaches the common physical cutoff and
    # restoration. Early alignment/window refusals occur before the boost.
    running=executor[executor.index('LOCAL priorIpu'):release]
    assert 'RETURN ' not in running
    for initial,floor,expected in ((150,2000,2000),(500,2000,2000),
                                   (2000,2000,2000),(150,3000,2000)):
        saved={}
        loaded=[]
        env=ks.environment()
        env.update(CONFIG=NS(IPU=initial),BURN_MIN_IPU=floor,LIST=lambda *xs:KList(xs),
                   stateSet=lambda key,value: saved.update({key:value}),
                   stateRemove=lambda key: saved.pop(key,None),
                   stateGetNum=lambda key,default: saved.get(key,default),
                   stateGet=lambda key,default: saved.get(key,default),
                   bootLibLoad=loaded.append)
        ks.run(ks.parse(setup),env)
        assert env['CONFIG'].IPU==expected
        assert saved==({'burn_prior_ipu':initial} if initial<expected else {})
        # Normal cutoff restores without changing any watchdog thresholds.
        ks.run(ks.parse(cleanup),env)
        assert env['CONFIG'].IPU==initial and not saved
        # Simulate a crash/reboot before common cutoff, then an ordinary
        # command invocation. Both use the actual bootPreamble source.
        ks.run(ks.parse(setup),env)
        ks.run(recovery,env)
        assert env['CONFIG'].IPU==initial and not saved
        ks.run(recovery,env)
        assert env['CONFIG'].IPU==initial and loaded==['core','core']
    print('PASS: scoped CPU budget capped at 2000; normal cutoff and interrupted boot restore original IPU before retry clears state')


def check_passive_cpu_and_probe():
    role=(ks.ROOT/'roles/descent_service.ks').read_text()
    main=body(role,'main')
    standby,separated=main.split('mLog("Descent service separated',1)
    # On one vessel the last CPU to update cooked throttle wins. A standby
    # zero lock actively overwrites the primary; releasing our own lock
    # preserves the primary's ownership. Keep zero after separation.
    assert 'UNLOCK THROTTLE.' in standby
    assert 'LOCK THROTTLE TO' not in standby and 'LOCK STEERING TO' not in standby
    assert 'LOCK THROTTLE TO 0.' in separated and 'LOCK STEERING TO RETROGRADE.' in separated
    probe=(ks.ROOT/'lib/burn_check.ks').read_text()
    command=(ks.ROOT/'cmd/burncheck.ks').read_text()
    assert 'bootLibLoad("maneuver")' in command and 'maneuverThrottleCheck()' in command
    for text in (probe,command,body(SOURCE,'maneuverThrottleCheck')):
        for forbidden in ('LOCK THROTTLE TO','LOCK STEERING TO','STAGE.',
                          ':ACTIVATE','executeManeuver(', 'REMOVE ', 'stateSet(',
                          'PILOTMAINTHROTTLE TO','SET CONFIG:'):
            assert forbidden not in text
    probe_body=body(probe,'_burnCheckMain')
    loop=probe_body[probe_body.index('FOR command IN LIST(0, 1)'):]
    nodes=ks.parse(loop)
    # Printing is not part of the probe computation under test.
    def without_print(items):
        return [(statement,without_print(yes),without_print(no))
                for statement,yes,no in items if not statement.startswith('PRINT ')]
    guards=probe_body[probe_body.index('IF NOT HASNODE'):probe_body.index('LOCAL ignitionVec')]
    for present,dv,vector,exits in ((False,0,0,True),(True,0,1,True),
                                   (True,float('nan'),1,True),(True,float('inf'),1,True),
                                   (True,500,0,True),(True,500,1,False)):
        env=dict(HASNODE=present)
        if present:
            env['NEXTNODE']=NS(DELTAV=NS(MAG=dv),BURNVECTOR=NS(MAG=vector))
        returned=False
        try:
            ks.run(without_print(ks.parse(guards)),env)
        except ks.Returned:
            returned=True
        assert returned==exits, (present,dv,vector)
    for delay in (0,.2,1.1):
        env,_,nd,_=fixture()
        results=[]
        def governor(node,vec,value,cutoff):
            env['TIME'].SECONDS+=delay
            output=ks.call('_burnNodeThrottle',env,node,vec,value,cutoff)
            results.append((value,output,cutoff['reason']))
            return output
        env.update(LIST=lambda *xs: list(xs),nd=nd,bdv=500,fixed=False,
                   ignitionVec=ks.Vec((1,0,0)),governorFn=NS(CALL=governor))
        ks.run(without_print(nodes),env)
        assert results[0]==(0,0,'')
        assert results[1][0]==1
        assert (results[1][1]>0)==(delay<=1)
        assert results[1][2]==('live-command-stale' if delay>1 else '')
        assert env['SHIP'].CONTROL.PILOTMAINTHROTTLE==1
    print('PASS: passive service CPU; probe safely returns for missing/invalid nodes and distinguishes stale-command gate')


if __name__=='__main__':
    check_capture_pointing()
    check_capture_transition()
    check_frozen_node()
    check_heartbeat_abort_staging()
    check_physical_cutoff()
    check_shared_cutoff()
    check_command_publication()
    check_cpu_budget_recovery()
    check_passive_cpu_and_probe()
