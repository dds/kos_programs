"""Exercise the Minmus return search with independent finite SOI propagation."""
import math
from types import SimpleNamespace as NS
from check_mun_trace import saved_orbit,encounter,fixture,ROOT,bind,Orbit,V,cross,dot
from check_rendezvous import Node

def flight(phase=0,mirror=-1):
    env,saved,rows=fixture()
    home=env['KERBIN'];moon=env['BODY']('Minmus');via=env['BODY']('Mun')
    home.ATM.EXISTS=True;home.ROTATIONANGLE=0;home.ROTATIONPERIOD=21549;home.HASBODY=False
    for m in (moon,via):
        m.HASBODY=True;m.ATM=NS(EXISTS=False);m.ANGULARVEL=V((0,.001,0))
    via.ORBIT=saved_orbit(home,12e6,0,1.7,0,0,0,0)
    moon.ORBIT=saved_orbit(home,47e6,0,.9,0,6,78,38)
    moon.SOIRADIUS=2247428
    ship=env['SHIP'];ship.ORBIT=saved_orbit(moon,75000,.0002,.25,0,0,0,0)
    ship.PERIAPSIS=ship.ORBIT.PERIAPSIS;ship.APOAPSIS=ship.ORBIT.APOAPSIS
    ship.MASS=2;ship.AVAILABLETHRUST=40;ship.DELTAV=NS(VACUUM=2000)
    ship.ENGINES=[NS(THROTTLELOCK=False,AVAILABLETHRUST=40,THRUSTLIMIT=100,IGNITION=True,FLAMEOUT=False)]
    saved.update(mission_id='kerbin_return',phase='ESCAPE',target='KERBIN',launch_time=1)
    env.update(BODY=lambda name:dict(Mun=via,Minmus=moon,Kerbin=home)[str(name)],
        BURN_STAGE_LIMIT=1,ESCAPE_PE=46000,CAPTURE_PE=46000,RETURN_ESCAPE_PE_TOLERANCE=500,
        MCC_RETURN_RESERVE_DV=50,MCC_RETURN_DV_CAP=150,MCC_AEROBRAKE_SAFE_PE_MIN=45500,
        MCC_AEROBRAKE_SAFE_PE_MAX=46500,BURN_MIN_FULL_THRUST_SECONDS=2,CORE=NS(PART=NS(UID=12)),
        ESCAPE_KSC_TARGET=1,RETURN_MUN_ASSIST=1,xferSeq=env['LIST']('ESCAPE','COAST','MCC','SAMPLE_ENTRY'),
        mLogSummary=rows.append,mLogError=rows.append,fixture_delegate=lambda f:f,FLOOR=math.floor)
    env['TIME'].SECONDS=1000+phase
    ship.__class__=type("RelativeVessel",(type(ship),),dict(POSITION=property(lambda s:moon.POSITION+V(s.ORBIT.state(env["TIME"].SECONDS)[0]))))
    for m in (via,moon):
        p,v=m.ORBIT.state(env['TIME'].SECONDS);m.POSITION=V(p);m.VELOCITY=NS(ORBIT=V(v))
    for lib in ('return_mcc_config','conic_time','arrival_policy','assist_route','return_escape','flyby_coast','mun_return'):
        code=(ROOT/f'lib/{lib}.ks').read_text().replace('REBOOT.', 'fixture_reboot().').replace('ADD nd.','fixture_add(nd).').replace('ADD flightNode.','fixture_add(flightNode).')
        bind(env,code.replace('IF DEFINED MUN_RETURN_READY','IF TRUE'))
    class Depart(Node):
        @property
        def ORBIT(self):
            assert self.alive
            now=env['TIME'].SECONDS
            p,v=map(V,ship.ORBIT.state(self.TIME))
            v+=v.NORMALIZED*self.PROGRADE+cross(p,v).NORMALIZED*mirror*self.NORMAL
            a=moon.MU/(v.MAG**2-2*moon.MU/p.MAG)
            ev=cross(v,cross(p,v))/moon.MU-p.NORMALIZED
            e=ev.MAG
            x=ev.NORMALIZED;y=cross(cross(p,v).NORMALIZED,x)
            if a <= 0: return NS(HASNEXTPATCH=False)
            H=math.acosh((1+moon.SOIRADIUS/a)/e)
            h=math.asinh(dot(p,v)/(e*math.sqrt(a*moon.MU)))
            t=self.TIME+(e*(math.sinh(H)-math.sinh(h))-H+h)*math.sqrt(a**3/moon.MU)
            u,w=map(V,moon.ORBIT.state(t))
            q=u+a*((e-math.cosh(H))*x+math.sqrt(e*e-1)*math.sinh(H)*y)
            vel=w+math.sqrt(moon.MU/a)/(e*math.cosh(H)-1)*(-math.sinh(H)*x+math.sqrt(e*e-1)*math.cosh(H)*y)
            first=NS(BODY=moon,PERIAPSIS=a*(e-1)-moon.RADIUS,ECCENTRICITY=e,HASNEXTPATCH=False)
            if dot(vel,vel)>2*home.MU/q.MAG:return first
            path=Orbit(home,q,vel,t)
            first.HASNEXTPATCH=True;first.NEXTPATCH=path;first.NEXTPATCHETA=t-now
            def date(orb):
                orb.ETA=NS(PERIAPSIS=orb.epoch+(-orb.mean%(2*math.pi))*orb.PERIOD/(2*math.pi)-now)
            date(path)
            path.POSITION=V(path.state(now)[0]);path.VELOCITY=NS(ORBIT=V(path.state(now)[1]))
            if path.PERIAPSIS+home.RADIUS>=12e6:return first
            lo=t;hi=now+path.ETA.PERIAPSIS
            for _ in range(40):
                mid=(hi+lo)/2
                if V(path.state(mid)[0]).MAG>12e6:lo=mid
                else:hi=mid
            result=encounter(path,via,t,hi,now)
            if result:
                end,pp,vv=result
                if vv.MAG**2 < 2*home.MU/pp.MAG:
                    path.NEXTPATCH.HASNEXTPATCH=True
                    path.NEXTPATCH.NEXTPATCH=Orbit(home,pp,vv,end)
                    date(path.NEXTPATCH.NEXTPATCH)
            return first
    env['NODE']=lambda *args:Depart(env,*args)
    return env,saved,rows


def check_mun_return():
    for mirror in (-1,1):
        env,saved,rows=flight(mirror=mirror)
        ctx=env['munReturnSearch'](162)
        early,ksc=ctx['early'],ctx['ksc']
        assert 0 < ctx['count'] <= 96 and not ctx['stop'] and not env['HASNODE']
        assert 0 < early['dv'] <= 127 and early['stamp'][0] < ksc['stamp'][0]
        assert 45500 <= early['pe'] <= 46500 and early['viaPe'] >= 25000
        assert ksc['miss'] < early['miss'] and 45500 <= ksc['pe'] <= 46500
        assert early['stamp'][2]*mirror < 0
    print('PASS: finite-SOI Minmus departure on both normal conventions, cost floor, earliest and KSC choices')
    nd=env['NODE'](*early['stamp'])
    env['fixture_add'](nd)
    saved['mun_return_flight']=early
    assert env['_mrIgnition'](nd)
    for key,value in [('launch_time',2),('phase','MCC'),('mission_id','other')]:
        was=saved[key];saved[key]=value
        assert not env['_mrIgnition'](nd)
        saved[key]=was
    env['STAGE'].DELTAV.VACUUM=early['dv']+9
    assert not env['_mrIgnition'](nd)
    env['STAGE'].DELTAV.VACUUM=500
    nd.NORMAL+=.01
    assert not env['_mrIgnition'](nd)
    nd.NORMAL-=.01
    events=[]
    ship=env['SHIP']
    def burn(_,check):
        assert check(nd)
        events.append('burn')
        patch=nd.ORBIT
        env['fixture_remove'](nd)
        ship.ORBIT=patch
        return True
    def coast(dest,label):
        assert dest==ship.ORBIT.NEXTPATCH.BODY
        events.append(str(dest.NAME))
        ship.ORBIT=ship.ORBIT.NEXTPATCH
        env['ETA']=ship.ORBIT.ETA
        return True
    ship.ALTITUDE=11e6;ship.VERTICALSPEED=-50
    env.update(executeManeuver=burn,thrustCutoffOk=lambda:True,flybyCross=coast,
        bootLibBandForPhase=lambda x,_:x,stateSaveReloadState=lambda _,phase,band:events.append((phase,band)),
        fixture_reboot=lambda:events.append('reboot'))
    assert env['munReturnResume'](early)
    assert events==['burn','Kerbin','Mun','Kerbin',('MCC','MCC'),'reboot'],(events,rows)
    print('PASS: identity, stage fuel and node rechecks; one burn and three validated SOI transitions to MCC')
    env,saved,rows=flight(mirror=mirror)
    ship=env['SHIP']
    nd=env['NODE'](*early['stamp'])
    env['fixture_add'](nd)
    parent=nd.ORBIT.NEXTPATCH
    env['fixture_remove'](nd)
    assert env['_mrApproach'](parent,early)
    parent.NEXTPATCH.PERIAPSIS=24999
    assert not env['_mrApproach'](parent,early)
    parent.HASNEXTPATCH=False
    ship.ORBIT=NS(BODY=ship.BODY,HASNEXTPATCH=True,NEXTPATCH=parent)
    plan=early.COPY
    plan['status']='outbound'
    env.update(flybyCross=lambda *_:events.append('unsafe'))
    assert env['munReturnResume'](plan)
    assert events[-1]=='reboot' and 'check-cutoff-trajectory' in str(rows)
    for change in ('abort','edit','deadline'):
        env,saved,rows=flight()
        def interrupt(dt):
            if not env['HASNODE']:return
            if change=='abort':env['ABORT']=True
            if change=='edit':env['NEXTNODE'].NORMAL+=.01
            if change=='deadline':env['KUNIVERSE'].REALTIME+=91
        env['fixture_wait']=interrupt
        ctx=env['munReturnSearch'](162)
        assert ctx['count']==1 and ctx['stop']==(change!='deadline')
        assert env['HASNODE']==(change=='edit')
    print('PASS: lost encounter inhibits coast, abort and time limit clean up, operator edits retained')


def check_review():
    # A second independent conic, a direct burn to 46 km with no intervening moon.
    direct=(2680,0,0,159.22109946608543)
    ctx=None
    for choice in ('1','2','3','4','none'):
        env,saved,rows=flight()
        nd=env['NODE'](*direct)
        env['fixture_add'](nd)
        assert abs(nd.ORBIT.NEXTPATCH.PERIAPSIS-46000)<1
        class Keys:
            value='2'
            HASCHAR=property(lambda self:bool(self.value))
            def GETCHAR(self):
                key,self.value=self.value,''
                return key
        keys=Keys()
        def tick(dt):
            if dt==.2:
                assert not env['HASNODE'] and choice!='none'
                keys.value=choice
        if ctx:
            if choice=='none':ctx['early']=ctx['ksc']=0
            env['munReturnSearch']=lambda dv:ctx
        else:
            search=env['munReturnSearch']
            def remember(dv):
                nonlocal ctx
                ctx=search(dv)
                return ctx
            env['munReturnSearch']=remember
        approved=[]
        env.update(fixture_wait=tick,TERMINAL=NS(INPUT=keys),munReturnResume=lambda plan:approved.append(plan) or True)
        handled=env['munReturnReview'](nd)
        assert not nd.alive and handled==(choice not in ('1','none'))
        if choice in ('1','none'):
            assert tuple(env['rendezvousStamp'](env['NEXTNODE']))==direct
        elif choice=='4':assert not env['HASNODE']
        else:
            key='early' if choice=='2' else 'ksc'
            assert approved==[ctx[key]] and env['_mrIgnition'](env['NEXTNODE'])
        if not approved:assert 'mun_return_flight' not in saved
    print('PASS: operator review ignores buffered input, restores direct, binds both assists or stops node-free')

if __name__=='__main__':
    check_mun_return()
    check_review()
