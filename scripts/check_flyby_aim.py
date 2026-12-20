"""Replay Espoir B2 with two-body conics. No live KSP or maneuver execution."""
from check_sample_return import solar_fixture, bind, V, ROOT, Record
from check_survey_orbit import source_call
from check_espoir_fleet import Map, profile
import check_survey_orbit as s
import math
from types import SimpleNamespace as NS
from math import sin,cos,radians

AIM=(ROOT/'lib/flyby_aim.ks').read_text().replace("mLog","aimLog")
ARRIVAL=(ROOT/'lib/arrival_bplane.ks').read_text().replace('ADD nd.', 'fixture_add(nd).')

sun=NS(MU=1.1723328e18,NAME='Sun')
target=NS(MU=1.6860938e11,NAME='Moho',RADIUS=250000,BODY=sun,SOIRADIUS=9646663,ORBIT=NS(PERIOD=2215754))
def state(a,e,inc,lan,arg,m,epoch,t):
    def axis(w):
        x,y,z=map(radians,(lan,inc,w))
        return (cos(x)*cos(z)-sin(x)*sin(z)*cos(y),sin(x)*cos(z)+cos(x)*sin(z)*cos(y),sin(y)*sin(z))
    return s.propagate(sun.MU,a,e,m,epoch,axis(arg),axis(arg+90),t)
# Post-recovery save, UT 6107941.84. Cartesian axes here are right-handed.
t0=6107941.8389563281
orb=s.Orbit(sun,*state(9939225403.7959938,.38506616250389242,.158966509660687,
                        237.31962692753393,348.53553799072284,3.595752857727415,t0,t0),t0)
def relative(nd,t):
    r,v=(nd.ORBIT if nd else orb).state(t)
    p,w=state(5263138304,.2,7,70,15,3.14,0,t)
    return s.add(r,s.mul(p,-1)),s.add(v,s.mul(w,-1))
def ca(nd):
    t=6107035+2617707
    for k in range(7):
        r,v=relative(nd,t)
        t-=s.dot(r,v)/s.dot(v,v)
    return t,s.norm(r)
def measure(nd,_):
    t,d=ca(nd)
    if d>=target.SOIRADIUS:return 0
    for j in range(10):
        r,v=relative(nd,t)
        t-=s.dot(r,v)/s.dot(v,v)+math.sqrt(max(0,(s.dot(r,v)/s.dot(v,v))**2+(target.SOIRADIUS**2-s.dot(r,r))/s.dot(v,v)))
    h=s.cross(r,v)
    vi=s.dot(v,v)-2*target.MU/s.norm(r)
    b=s.norm(h)/math.sqrt(vi)
    scale=target.MU/vi
    pe=math.hypot(scale,b)-scale-target.RADIUS
    ev=s.add(s.mul(s.cross(v,h),1/target.MU),s.mul(s.unit(r),-1))
    u=s.mul(ev,1/s.dot(ev,ev))
    shat=s.add(u,s.mul(s.unit(s.cross(h,ev)),math.sqrt(1-s.dot(u,u))))
    bhat=s.unit(s.cross(shat,h))
    that=s.unit(s.cross(shat,(0,0,1)))
    # The outbound radius mirrors the entry radius across the line of apsides.
    # The radial component of velocity reverses under time reversal.
    ehat=s.unit(ev)
    def mirror(x):
        return s.add(s.mul(ehat,2*s.dot(x,ehat)),s.mul(x,-1))
    a=target.MU/vi
    ecc=s.norm(ev)
    anomaly=math.acosh((target.SOIRADIUS/a+1)/ecc)
    tof=2*(ecc*math.sinh(anomaly)-anomaly)*math.sqrt(a**3/target.MU)
    p,w=state(5263138304,.2,7,70,15,3.14,0,t+tof)
    outgoing=s.Orbit(sun,swap(s.add(p,mirror(r))),swap(s.add(w,s.mul(mirror(v),-1))),t+tof)
    return Map(out=outgoing,pe=pe,bt=b*s.dot(bhat,that),br=b*s.dot(bhat,s.cross(shat,that)),bMag=b,vinf2=vi,patch=NS(PERIAPSIS=pe),entryUt=t)

def swap(p):
    return V((p[0],p[2],p[1]))


def fixture():
    env,saved,home=solar_fixture()
    sun.RADIUS=env['SUN'].RADIUS
    sun.POSITION=V((0,0,0))
    home.BODY=sun
    home.ORBIT=s.Orbit(sun,*map(swap,state(13599840256,0,0,0,0,3.14,0,0)),0)
    ship=env['SHIP']
    ship.ORBIT=orb
    logs=[]
    holds=[]
    alarms=[]
    clock=env['TIME']
    baseline=measure(None,target)
    clock.SECONDS=baseline['entryUt']-1308000
    orb.HASNEXTPATCH=True
    orb.NEXTPATCH=NS(BODY=target)
    def update(_):
        if not env['HASNODE']:return
        nd=env['NEXTNODE']
        post=nd.ORBIT
        m=measure(nd,target)
        post.HASNEXTPATCH=bool(m)
        if not m:return
        post.NEXTPATCHETA=m['entryUt']-clock.SECONDS
        post.NEXTPATCH=NS(BODY=target,HASNEXTPATCH=True,NEXTPATCH=m['out'],
                          NEXTPATCHETA=m['out'].epoch-clock.SECONDS)
    def at(body,t):
        arc=env['NEXTNODE'].ORBIT.NEXTPATCH.NEXTPATCH if body is ship else body.ORBIT
        assert t>=arc.epoch
        return arc.state(t)
    env.update(_bplaneCreateCorrectionNode=lambda *args:source_call(ARRIVAL,'_bplaneCreateCorrectionNode',env,*args),
               BPLANE_LEAD=300,BPLANE_EXISTING_NODE_MIN_ETA=30,MIN_EXEC_DV=.3,SOI_BUFFER_TIME=120,
               arrivalBurnSeconds=lambda dv:dv/4+2,arrivalCorrectionLead=lambda _:300,
               findArrivalPatch=lambda *_:baseline)
    bind(env,AIM)
    bind(env,(ROOT/"lib/solar_assist.ks").read_text())
    eve=NS(MU=8.1717302e12,RADIUS=700000,SOIRADIUS=85109365,ATM=NS(EXISTS=True,HEIGHT=90000),BODY=sun)
    eve.ORBIT=s.Orbit(sun,*map(swap,state(9832684544,.01,2.1,15,0,3.14,0,0)),0)
    env.update(ARCSIN=lambda x:math.degrees(math.asin(x)),SUN=sun,COS=lambda x:cos(radians(x)),SIN=lambda x:sin(radians(x)),NODE=lambda *a:s.Node(env,*a),measureArrival=measure,
        BPLANE_PE_TOL=2000,BPLANE_ARRIVAL_MODE='FLYBY',BPLANE_PE_ONLY=1,BPLANE_REQUIRE_PLANE=0,
        FLYBY_RETURN_SEARCH=1,BURN_PROTECT_TAG='science_decoupler',
        _aimHardware=lambda:Map(capsule='c',release='s',fuel=1368),
        BODYEXISTS=lambda name:name=="Eve",BODY=lambda name:home if name=="Kerbin" else eve,_bplaneCoastEncounter=lambda *_:baseline,arrivalGoalPolicyOk=lambda *_:True,
        arrivalPatchPeUt=lambda hit,t:(t+clock.SECONDS+hit.NEXTPATCHETA)/2,
        POSITIONAT=lambda b,t:V(at(b,t)[0]),VELOCITYAT=lambda b,t:NS(ORBIT=V(at(b,t)[1])),
        fixture_wait=update,fixture_settle=lambda:None,aimLog=logs.append,aimLogSummary=logs.append,
        aimLogError=logs.append,yieldToPrompt=lambda:holds.append(True),
        kacEnsureAlarm=lambda label,t,note:alarms.append(t) or 'wake',DELETEALARM=alarms.append,
        waitUntilOrSOI=lambda b,t,*_:setattr(clock,'SECONDS',t),enterSolarCoast=lambda *_:1,
        bplaneLeastSquares=lambda *a:source_call(ARRIVAL,'bplaneLeastSquares',env,*a))
    return env,saved,logs,alarms,holds


def check_b2():
    env,saved,logs,alarms,holds=fixture()
    assert abs(measure(None,target)['pe']-82271)<10
    nd=env['flybyReturnAim'](target,25000,50,.3)
    assert nd and abs(nd.TIME-8638271)<1
    assert 4.9<nd.DELTAV.MAG<5.1 and abs(measure(nd,target)['pe']-25000)<500
    assert env['NEXTNODE'] is nd and not saved and not holds
    assert abs(alarms[0]-8637371)<1 and alarms[1:]==['wake']
    rows=[row for row in logs if 'flyby-return angle=' in row]
    assert len(rows)==8 and 'selected angle=90' in logs[-1],logs
    assert any('advisory=Eve' in row for row in logs),logs
    for tail in (-.01,.01):
        scale=1-tail/nd.DELTAV.MAG
        flown=s.Node(env,nd.TIME,nd.RADIALOUT*scale,nd.NORMAL*scale,nd.PROGRADE*scale)
        assert 23000<measure(flown,target)['pe']<27000
    print('PASS: B2 replay recovers 82.27 km, compares eight orientations, forecasts Eve separately, '
          'selects ~5.02 m/s and retains 23–27 km with ±0.01 m/s along-burn error')


def check_return_window():
    env,_,_,_,_=fixture()
    home=env['KERBIN']
    # Replay the selected side, then give the independent full search only
    # the resulting solar orbit, without the dates from the comparison.
    env['TIME'].SECONDS=8637371.302638603
    nd=env['NODE'](env['TIME'].SECONDS+900,0,0,0)
    env['fixture_add'](nd)
    ctx=Record(ship=env['SHIP'],node=nd,target=target,pe=25000,cap=50,
            stamp=env['rendezvousStamp'](nd),deadline=nd.TIME-300)
    base=measure(nd,target)
    assert env['_aimResponse'](ctx,base) and env['_aimSide'](ctx,base,90)
    arc=measure(nd,target)['out']
    ref,_,_=solar_fixture()
    ref['SUN']=sun
    ref['SHIP'].ORBIT=arc
    ref['TIME'].SECONDS=arc.epoch+400
    plan=ref['_solarSearch'](home)
    assert 820<plan['cost']<850 and plan['cost']+60<1368
    assert 29000000<plan['depart']<31000000
    print('PASS: post-encounter SOLAR_RETURN independently finds ~838 m/s including Kerbin capture')


def check_faults():
    for fault in ('disabled','untagged','impact','pending','changed','abort','occupied','low-fuel',
                  'unaffordable','deadline','tiny','weak','singular','foreign','late','wrong-frame'):
        env,saved,logs,alarms,holds=fixture()
        if fault=='disabled':env['FLYBY_RETURN_SEARCH']=0
        if fault=='untagged':env['_aimHardware']=lambda:0
        if fault=='impact':env['_bplaneCoastEncounter'](target)['patch'].PERIAPSIS=-1
        if fault=='pending':saved['flyby_aim_pending']=True
        if fault=='occupied':env['fixture_add'](env['NODE'](9000000,0,1,0))
        if fault=='low-fuel':env['STAGE'].DELTAV.VACUUM=1
        if fault=='late':env['TIME'].SECONDS=8723000
        if fault=='singular':env['measureArrival']=lambda *_:measure(None,target)
        if fault=='wrong-frame':env['VELOCITYAT']=lambda *_:NS(ORBIT=V((0,0,0)))
        if fault in ('unaffordable','tiny','weak'):
            def price(ctx,home):
                cost=1000 if ctx['angle']==0 else dict(unaffordable=480,tiny=900,weak=980)[fault]
                return Map(cost=cost,depart=2e7,duration=2e6,dv=cost-300,capture=300)
            env['_aimReturn']=price
            if fault=='unaffordable':
                env['_aimHardware']=lambda:Map(capsule='c',release='s',fuel=500)
            if fault=='tiny':
                # Every rotated option below the same shared maneuver floor.
                env['_aimSide']=lambda *_:[0,0,0]
        if fault in ('changed','abort','deadline'):
            update=env['fixture_wait']
            def change(t):
                update(t)
                if not env['HASNODE']:return
                if fault=='changed':env['NEXTNODE'].NORMAL=100
                if fault=='abort':env['ABORT']=True
                if fault=='deadline':env['TIME'].SECONDS+=610
            env['fixture_wait']=change
        if fault=='foreign':
            def take(key,val):
                saved[str(key)]=val
                env['fixture_add'](env['NODE'](9000000,0,10,0))
            env['stateSet']=take
        assert not env['flybyReturnAim'](target,25000,50,.3),fault
        assert env['HASNODE']==(fault in ('changed','occupied','foreign')),fault
        assert bool(holds)==(fault in ('changed','pending','occupied','abort','foreign')),fault
        if fault=='changed':assert env['NEXTNODE'].NORMAL==100 and saved['flyby_aim_pending']
        if fault in ('disabled','untagged','impact','pending','occupied','late'):assert not alarms
    print('PASS: no unsafe or unaffordable rotation, live node edits and pending searches retain operator control')


def check_handoff():
    import check_midcourse as mid
    from check_codebase import function_body
    assert profile('moho_flyby')['FLYBY_RETURN_SEARCH']==1
    env,state,events,_,body,_=mid.retry_environment()
    state['phase']='REFINE_BPLANE'
    node=NS()
    env.update(FLYBY_HAS_AIM=True,BPLANE_PE_ONLY=1,REFINE_BPLANE_MAX_BURNS=1,
        _bplaneCurrentCorridorOk=lambda *_:True,_bplaneTrimCap=lambda *_:50,
        flybyReturnAim=lambda *_:events.append(('aim',)) or node,
        bplaneCorrectionAllowed=lambda nd,*_:events.append(('admit',nd)) or True,
        _bplaneReserveCorrection=lambda nd,*_:events.append(('reserve',nd)),
        _bplaneClearCoastTimes=lambda:None,_bplaneExecuteCorrection=lambda:events.append(('burn',)) or True,
        _bplaneFinishPeRecovery=lambda *_:events.append(('recheck',)))
    mid.run(function_body(mid.SOURCE,'phaseRefineBplane'),env)
    assert [e for e in events if e[0] in ('aim','admit','reserve','burn','recheck')]==[
        ('aim',),('admit',node),('reserve',node),('burn',),('recheck',)]
    print('PASS: preferred flyby enters ordinary arrival admission, reservation, burn and recheck even with valid Pe')


if __name__=='__main__':
    check_b2()
    check_return_window()
    check_faults()
    check_handoff()
