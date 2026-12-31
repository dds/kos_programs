"""Execute the PARK handoff and direct controller against synthetic Kerbin flights."""
from math import sqrt, sin, cos, radians, degrees, atan2, pi
from types import SimpleNamespace as NS

import check_landing_guidance as ks
from check_codebase import ROOT, function_body, dependency_tables, closure
from check_deorbit_geometry import Vec, dot
from check_runtime_contracts import KList, run


LAUNCH, CORE, CIRC = [(ROOT/f'lib/{name}.ks').read_text()
                      for name in ('launch','launch_core','launch_circ')]
ks.SOURCES += '\n'+LAUNCH+CORE+CIRC


def check_owner():
    deps,_,_ = dependency_tables((ROOT/'lib/dependencies.ks').read_text())
    for root,excluded in [('launch','ascent'),('ascent','launch')]:
        libs=closure([root],deps)
        assert {'launch_core','launch_circ'} <= libs
        assert not {excluded,'maneuver','maneuver_plan'} & libs
    ship=NS(BODY=NS(NAME='Kerbin',ATM=NS(HEIGHT=70000)))
    env=dict(LAUNCH_KOS_CIRC=1,SHIP=ship,RECOVERY_PE=-1,launchSeq=KList(['LAUNCH','PARK']),
             PARKING_ALT=105000,EXTEND_ALT=76000,FAIRING_ALT=72000,FAIRING_COAST_ALT=74000)
    for override,expected in [({},True),({'PARKING_ALT':83000},True),({'PARKING_ALT':73500},False),
                              ({'RECOVERY_PE':27500},False),({'LAUNCH_KOS_CIRC':0},False),
                              ({'launchSeq':KList(['LAUNCH','SUBORBIT'])},False)]:
        assert ks.call('_useKosParking',dict(env,**override))==expected
    launch=function_body(LAUNCH,'launchAtmospheric')
    assert launch.index('SET asc:SKIPCIRCULARIZATION') < launch.index('SET asc:ENABLED TO TRUE')
    assert 'stateSet("launch_kos_circ",_useKosParking()).' in launch
    assert 'SET asc:SKIPCIRCULARIZATION TO stateGet("launch_kos_circ",FALSE).' in launch
    print('PASS: direct Kerbin insertion, legacy/low/suborbital/recovery choices and split launch dependencies')


def check_handoff():
    for case in ('normal','climbing','reboot','complete','abort','node','pending','wrong-ap',
                 'failed-cutoff','no-thrust','no-burn','escaped','timeout'):
        events=[]
        ship=NS(BODY=NS(ATM=NS(HEIGHT=70000,EXISTS=True)),ORBIT=NS(ECCENTRICITY=.3,HASNEXTPATCH=False),
                APOAPSIS=105000,PERIAPSIS=-75100,ALTITUDE=76000,Q=0,VERTICALSPEED=100,AVAILABLETHRUST=110,THRUST=0)
        asc=NS(ENABLED=case!='reboot')
        clock=NS(SECONDS=0)
        if case in ('climbing','timeout'):ship.ALTITUDE=50000
        if case=='complete':ship.PERIAPSIS=104950
        if case=='wrong-ap':ship.APOAPSIS=125000
        if case=='no-thrust':ship.AVAILABLETHRUST=0
        if case=='escaped':ship.ORBIT.HASNEXTPATCH=True
        def wait(dt):
            clock.SECONDS += 600 if case=='timeout' else dt
            if case=='climbing' and clock.SECONDS>=1:ship.ALTITUDE=76000
        def cutoff(release=True):
            assert not asc.ENABLED
            events.append(('cut',release))
            return case!='failed-cutoff'
        def insert():
            assert events==[('cut',False),'armed'] and env['_parkOwnsThrust']
            ks.call('resumeAtmosphericAscent',env)
            assert not asc.ENABLED
            events.append('insert')
            ship.PERIAPSIS=104900
            return case!='no-burn'
        def state(key,d):
            return {'launch_kos_circ':True,'burn_pending':'true' if case=='pending' else 'false'}.get(key,d)
        env=dict(SHIP=ship,KUNIVERSE=NS(ACTIVEVESSEL=ship),PARKING_ALT=105000,ABORT=case=='abort',
                 TIME=clock,ADDONS=NS(MJ=NS(AVAILABLE=True,ASCENT=asc)),HASNODE=case=='node',
                 ETA=NS(APOAPSIS=90),stateGet=state,_parkingResume=lambda:ks.call('_parkingResume',env),stateGetNum=lambda *_:1,fixture_wait=wait,
                 thrustCutoffOk=cutoff,armAscentStaging=lambda:events.append('armed'),
                 ascentCircularize=insert,launchSeq=[],_stagingArmed=True,
                 _parkingControllerHandoff=lambda:ks.call('_parkingControllerHandoff',env),
                 _isParkingOrbitStable=lambda:ks.call('_isParkingOrbitStable',env),
                 atmosphericParkingReady=lambda:ks.call('atmosphericParkingReady',env),
                 atmosphericInsertion=lambda:run(function_body(LAUNCH,'atmosphericInsertion'),env),
                 stateRemove=events.append,orbitSummary=lambda:None,_logParkingPlaneResult=lambda:None,
                 _jettisonAbortTower=lambda:events.append('tower'),nextPhase=lambda _:events.append('advance'),
                 yieldToPrompt=lambda:events.append('hold'))
        run(function_body(CORE,'phaseParking').replace('WAIT UNTIL _isParkingOrbitStable() OR ABORT.','legacy().'),env)
        assert not env['_stagingArmed']
        if case in ('normal','climbing','reboot','complete'):
            assert events[-5:]==[('cut',True),'launch_circ_plan','launch_kos_circ','tower','advance'],(case,events)
            assert events.count('insert')==int(case!='complete')
        else:
            assert events[-1]=='hold' and 'advance' not in events and 'tower' not in events,(case,events)
            assert ('insert' in events)==(case=='no-burn')
        if case=='climbing':assert 1<=clock.SECONDS<2
        if case=='timeout':assert 600<=clock.SECONDS<601
    print('PASS: climb, reboot, already circular, no MJ restart on staging, no handoff on cutoff/context/node/late/engine faults')


def node_env(env,can_plan=True):
    class StatePlan(dict):
        @property
        def COPY(self):return StatePlan(self)
    state={}
    ship=env['SHIP']
    def node(ut,rad,nrm,pro):
        return NS(TIME=ut,RADIALOUT=rad,NORMAL=nrm,PROGRADE=pro,BURNVECTOR=Vec((0,-pro,0)),
                  ORBIT=NS(BODY=ship.BODY,HASNEXTPATCH=False,PERIAPSIS=ship.APOAPSIS,APOAPSIS=ship.APOAPSIS))
    def add(nd):
        assert not env['HASNODE']
        env.update(HASNODE=True,NEXTNODE=nd,ALLNODES=KList([nd]))
    def remove(nd):
        assert env['NEXTNODE'] is nd and ship.THRUST==0
        env.update(HASNODE=False,NEXTNODE=None,ALLNODES=KList())
    env.update(CAREER=lambda:NS(CANMAKENODES=can_plan),NODE=node,fixture_add=add,fixture_remove=remove,
               stateSet=lambda k,v:state.update({k:StatePlan(v)}),stateGet=state.get,stateGetNum=lambda *_:17,
               launchParkingMatches=lambda plan:ks.call('launchParkingMatches',env,plan),
               launchParkingForecast=lambda plan:ks.call('launchParkingForecast',env,plan),
               launchParkingNode=lambda ut,dv:ks.call('launchParkingNode',env,ut,dv),
               _parkingResume=lambda:ks.call('_parkingResume',env))


def check_node():
    ship=NS(BODY=NS(ATM=NS(HEIGHT=70000)),APOAPSIS=105000)
    env=dict(SHIP=ship,KUNIVERSE=NS(ACTIVEVESSEL=ship),PARKING_ALT=105000,HASNODE=False,
             TIME=NS(SECONDS=10),fixture_wait=lambda dt:None)
    node_env(env)
    create=env['launchParkingNode']
    plan=create(500,140)
    nd=env['NEXTNODE']
    assert plan['NODE'] is nd and env['_parkingResume']()
    assert create(500.1,140.1)['NODE'] is nd and len(env['ALLNODES'])==1
    for field in ('TIME','PROGRADE','NORMAL','RADIALOUT'):
        old=getattr(nd,field)
        setattr(nd,field,old+.1)
        assert not env['launchParkingMatches'](plan) and not create(500,140)
        setattr(nd,field,old)
    env['stateGet']('launch_circ_plan')['STARTED']=True
    assert not env['_parkingResume']()
    env['stateGet']('launch_circ_plan')['STARTED']=False
    assert not create(510,140) and not create(500,145)
    nd.ORBIT.PERIAPSIS=65000
    assert not create(500,140)
    env['TIME'].SECONDS=501
    assert not env['_parkingResume']()
    env['HASNODE']=False
    assert not env['launchParkingMatches'](plan)
    print('PASS: unflown node survives reboot, stale, edited, removed and unsafe nodes rejected')


def simulate(ap,pe,acc,stage=False,fault='',can_plan=True):
    # Plan from the coast ellipse, integrate two-body motion from ignition
    # with velocity Verlet, constant mass per stage and limited steering rate.
    radius,mu=600000,3.5316e12
    a=radius+(ap+pe)/2
    ecc=(ap-pe)/(2*a)
    clock=NS(SECONDS=0)
    ship=NS(BODY=NS(ATM=NS(EXISTS=True,HEIGHT=70000),RADIUS=radius,MU=mu),
            APOAPSIS=ap,PERIAPSIS=pe,ALTITUDE=76000,MASS=1,THRUST=0,VERTICALSPEED=120,
            AVAILABLETHRUST=acc,MAXTHRUST=acc,ORBIT=NS(PERIOD=2*pi*sqrt(a**3/mu),SEMIMAJORAXIS=a,ECCENTRICITY=ecc,HASNEXTPATCH=False),
            FACING=NS(FOREVECTOR=Vec((0,-1,0))),UP=NS(),VELOCITY=NS(),CONTROL=NS(PILOTMAINTHROTTLE=0))
    def update():
        ship.UP.VECTOR=r.NORMALIZED
        ship.ALTITUDE=r.MAG-radius
        ship.VELOCITY.ORBIT=v
        sma=1/(2/r.MAG-dot(v,v)/mu)
        e=sqrt(max(0,1-(r[0]*v[1]-r[1]*v[0])**2/(sma*mu)))
        ship.PERIAPSIS,ship.APOAPSIS=sma*(1-e)-radius,sma*(1+e)-radius
    r=v=None
    def coast(ut,dv,target,plan,mode):
        nonlocal r,v
        assert env['HASNODE']==can_plan and (mode=='node')==can_plan
        if can_plan:
            nd=env['NEXTNODE']
            assert nd.TIME==120 and nd.PROGRADE==dv and nd.RADIALOUT==nd.NORMAL==0
            assert abs(ut+dv/(2*acc)-nd.TIME)<1e-5
        clock.SECONDS=ut
        mean=pi+(ut-env['ETA'].APOAPSIS)*sqrt(mu/a**3)
        E=mean
        for _ in range(6):E-=(E-ecc*sin(E)-mean)/(1-ecc*cos(E))
        r=a*Vec((cos(E)-ecc,sqrt(1-ecc**2)*sin(E),0))
        v=sqrt(mu*a)/r.MAG*Vec((-sin(E),sqrt(1-ecc**2)*cos(E),0))
        update()
        if fault=='late':clock.SECONDS+=6
        if fault=='drift':nd.ORBIT.PERIAPSIS-=8000
        return True
    def angle(x,y):
        return degrees(atan2(abs(x[0]*y[1]-x[1]*y[0]),dot(x,y)))
    samples=[]
    def step(dt):
        nonlocal r,v
        if r is None or not env['HASNODE'] and can_plan:
            clock.SECONDS+=dt
            return
        elapsed=clock.SECONDS-env['igniteUt']
        if stage:
            ship.AVAILABLETHRUST=ship.MAXTHRUST=acc if elapsed<4 else 0 if elapsed<4.6 else 12
        if elapsed>=2 and fault=='node':env['NEXTNODE'].NORMAL=1
        aim=env['control']['AIM'].NORMALIZED
        f=ship.FACING.FOREVECTOR
        error=atan2(f[0]*aim[1]-f[1]*aim[0],dot(f,aim))
        turn=max(-radians(8)*dt,min(radians(8)*dt,error))
        ship.FACING.FOREVECTOR=Vec((cos(turn)*f[0]-sin(turn)*f[1],sin(turn)*f[0]+cos(turn)*f[1],0))
        throttle=ks.call('_circSafeThrottle',env,env['throt'],env['control'])
        if angle(ship.FACING.FOREVECTOR,aim)>10:assert throttle==0
        ship.THRUST=throttle*ship.AVAILABLETHRUST
        samples.append(ship.THRUST)
        thrust=ship.FACING.FOREVECTOR*ship.THRUST
        v=v+(thrust-mu*r/r.MAG**3)*dt/2
        r=r+v*dt
        v=v+(thrust-mu*r/r.MAG**3)*dt/2
        update()
        clock.SECONDS+=dt
    env=dict(SHIP=ship,ETA=NS(APOAPSIS=120),PARKING_ALT=ap,ABORT=False,HASNODE=False,WARP=0,
             TIME=clock,KUNIVERSE=NS(ACTIVEVESSEL=ship,TIMEWARP=NS(ISSETTLED=True)),VANG=angle,
             SQRT=sqrt,ROUND=lambda x,n=0:str(round(x,n)),LIST=KList,GREEN=0,HUDTEXT=lambda *_:None,
             _circBurnVec=lambda:ks.call('_circBurnVec',env),_ascentWaitForCircularize=coast,
             _circSafeThrottle=lambda *args:ks.call('_circSafeThrottle',env,*args),
             fixture_lock=lambda _:None,fixture_wait=step,
             ascentStageAttemptPending=lambda:stage,orbitSummary=lambda:None)
    node_env(env,can_plan)
    def cutoff():
        ship.THRUST=0
        samples.append(0)
        return True
    env['thrustCutoffOk']=cutoff
    code=function_body(CIRC,'ascentCircularize').replace('SAS OFF.','').replace('UNLOCK STEERING.','').replace('REMOVE nd.', 'fixture_remove(nd).')
    if fault=='missed':
        ship.VERTICALSPEED=-1
        assert not run(code,env) and not env['HASNODE'] and not samples
        return
    ok=run(code,env)
    assert samples[-1]==0
    if fault:
        if fault=='node':assert env['stateGet']('launch_circ_plan')['STARTED'] and not env['_parkingResume']()
        assert env['HASNODE'] and not ok and (not any(samples) if fault in ('late','drift') else env['control']['REASON']=='insertion-context')
        return
    assert not env['HASNODE'] and ok and ship.PERIAPSIS>=.99*ap and ship.APOAPSIS<1.02*ap,(ap,pe,ship.PERIAPSIS,ship.APOAPSIS,env['control'])
    print(f'PASS: {ap/1000:g} km Ap, initial Pe {pe/1000:g} km, node={can_plan}, stage change={stage}, final {ship.PERIAPSIS/1000:.2f} x {ship.APOAPSIS/1000:.2f} km')


if __name__=='__main__':
    check_owner()
    check_handoff()
    check_node()
    simulate(85000,-75100,12.7,can_plan=False)
    simulate(85000,-75100,12.7)
    simulate(85000,-388300,19.8)
    simulate(105000,-236700,22,True)
    simulate(105000,-236700,22,fault='missed')
    simulate(105000,-236700,22,fault='drift')
    simulate(105000,-236700,22,fault='late')
    simulate(105000,-236700,22,fault='node')
