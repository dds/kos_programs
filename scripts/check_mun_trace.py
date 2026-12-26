"""Replay the 4A1 survey using independently propagated finite SOI patches."""
import math
from types import SimpleNamespace as NS

from check_mun_assist import fixture, ROOT, bind, V, Orbit
from check_rendezvous import Node
from check_survey_orbit import propagate
from check_deorbit_geometry import cross, dot, exclude


def saved_orbit(center, radius, ecc, mean, epoch, inc, lan, aop):
    i,o,w=map(math.radians,(inc,lan,aop))
    u=V((math.cos(o),0,math.sin(o)))
    v=V((-math.sin(o)*math.cos(i),math.sin(i),math.cos(o)*math.cos(i)))
    axes=tuple(u*math.cos(w)+v*math.sin(w)),tuple(v*math.cos(w)-u*math.sin(w))
    return Orbit(center,*propagate(center.MU,radius,ecc,mean,epoch,*axes,epoch),epoch)


def encounter(parent, moon, lo, hi, now):
    # Bracket the inbound crossing, then reflect the incoming state about
    # the line of apsides. The reference uses its own propagation and root.
    def relative(ut):
        p,v=parent.state(ut)
        q,w=moon.ORBIT.state(ut)
        return V(p)-V(q),V(v)-V(w)
    if relative(lo)[0].MAG<=moon.SOIRADIUS or relative(hi)[0].MAG>moon.SOIRADIUS:return None
    for _ in range(36):
        mid=(lo+hi)/2
        if relative(mid)[0].MAG>moon.SOIRADIUS:lo=mid
        else:hi=mid
    p,v=relative(hi)
    h=cross(p,v)
    axis=cross(v,h)/moon.MU-p.NORMALIZED
    e=axis.MAG
    a=moon.MU/(v.MAG**2-2*moon.MU/p.MAG)
    anomaly=math.acosh((p.MAG/a+1)/e)
    dt=(e*math.sinh(anomaly)-anomaly)*math.sqrt(a**3/moon.MU)
    pe=a*(e-1)-moon.RADIUS
    exit_ut=hi+2*dt
    post_p,post_v=moon.ORBIT.state(exit_ut)
    peri=axis.NORMALIZED
    post_p=V(post_p)+2*dot(p,peri)*peri-p
    post_v=V(post_v)-2*dot(v,peri)*peri+v
    parent.HASNEXTPATCH=True
    parent.NEXTPATCHETA=hi-now
    parent.NEXTPATCH=NS(BODY=moon,PERIAPSIS=pe,ECCENTRICITY=e,POSITION=p+moon.POSITION,
        VELOCITY=NS(ORBIT=v),INCLINATION=math.degrees(math.acos(dot(h.NORMALIZED,moon.ANGULARVEL.NORMALIZED))),
        ETA=NS(PERIAPSIS=hi+dt-now),HASNEXTPATCH=False,NEXTPATCHETA=exit_ut-now)
    return exit_ut,post_p,post_v


def replay(fault='',later=False,phase_drift=0):
    env,saved,rows=fixture()
    s=env['SHIP'];k=s.BODY
    k.HASBODY=False
    k.ATM.EXISTS=True
    mun=env['BODY']('Mun');dest=env['BODY']('Minmus')
    for moon in (mun,dest):
        moon.HASBODY=True
        moon.POSITION=V((100,0,200))
        moon.ANGULARVEL=V((0,.001,0))
    dest.SOIRADIUS=2247428
    mun.ORBIT=saved_orbit(k,12e6,0,1.7,0,0,0,0)
    dest.ORBIT=saved_orbit(k,47e6,0,.9,0,6,78,38)
    if fault.startswith('rotate'):
        # UT 7780083. Use the opposite spin pole to exercise the other
        # polar aim and measure inclination from that pole on both moons.
        mun.ANGULARVEL=dest.ANGULARVEL=V((0,-.001,0))
        s.ORBIT=saved_orbit(k,684916.49514404393,.00016568567723763,3.45384340006119,7779982.525664817,
                            6.000281711954746,79.3014785883488,323.8142239691274)
        s.ORBIT.INCLINATION=6.000281711954746
        now=7780083.
    elif fault.startswith('seed-'):
        # Save 13 s after the model stalled on its fourth move at UT 7779369.
        s.ORBIT=saved_orbit(k,684929.6378801039,.00019002144963598,1.5646335756376055,7779382.4856782285,
                            6.000290934975049,79.30168473459253,318.0784918026081)
        s.ORBIT.INCLINATION=6.000290934975049
        now=7779382.
    elif fault=='latest':
        # Last saved orbit before the UT 7778911 no-improving-step trace.
        s.ORBIT=saved_orbit(k,684942.76291007618,.00016553028972712128,3.3406380233383297,7777993.1961728996,
                            6.0002204179136855,79.301816484754681,312.43111707675695)
        s.ORBIT.INCLINATION=6.0002204179136855
        now=7778911.
    elif phase_drift:
        # Lander2 save just before the first 37-probe iteration limit.
        s.ORBIT=saved_orbit(k,684952.00941957114,.00018615981889,2.00034061482,7777570.8961823,
                            6.0002419743,79.30202502,309.01150038)
        s.ORBIT.INCLINATION=6.0002419743
        now=7777649.
    elif later:
        s.ORBIT=saved_orbit(k,684991.42758394626,.00018303852578128429,2.2852053273383937,7775769.2362226089,
                            6.000142825769,79.3021067014,310.49599955)
        s.ORBIT.INCLINATION=6.000142825769
        now=7776070.836
    else:
        s.ORBIT=saved_orbit(k,684994.5665257,.0001870814863,5.05764978495,7772802.51766,
                            6.000151596,79.30162589,308.19841948)
        s.ORBIT.INCLINATION=6.000151596
        now=7772821.45766
    env['TIME'].SECONDS=now
    saved.update(vehicle='4A1',mission_id='minmus_lander')
    env.update(action='trace',departUt=7824652.6,munUt=7845165.4,arrivalUt=8103811.3,
               VXCL=exclude,fixture_load=lambda _:None)
    if fault=='late':env['departUt']=now+599
    if fault=='existing':env['HASNODE']=True
    if fault=='abort':env['ABORT']=True
    if fault in ('pending','started','foreign','pilot'):
        saved.update(launch_time=7772349,burn_launch_time=7772349,burn_phase='XING',burn_body='Kerbin',
                     burn_mission_id=saved['mission_id'],burn_pending='true',burn_started='false',
                     burn_node_time=7777511.19,burn_dv=917.36028)
        if fault=='started':saved['burn_started']='true'
        if fault=='foreign':saved['burn_launch_time']-=1
        if fault=='pilot':s.CONTROL=NS(MAINTHROTTLE=0,PILOTMAINTHROTTLE=.1)
    original=saved.copy()
    made=[]
    class Patched(Node):
        @property
        def PROGRADE(self):
            return self.pro

        @PROGRADE.setter
        def PROGRADE(self,value):
            self.pro=value
            self.epoch=getattr(self,'writes',0)

        @property
        def DELTAV(self):
            dv=super().DELTAV
            if getattr(self,'late_error',0):
                error,self.late_error=self.late_error,0
                return dv+V((error,0,0))
            if fault.startswith('tick') and dv.MAG>1:
                # UT 7777481. Model the relative readback independently
                # of the patch, with a perpendicular offset at the logged norm.
                side=cross(dv,V((0,1,0))).NORMALIZED
                if fault=='tick-bad-write':
                    return dv+side*.01052
                if self.epoch!=self.writes:
                    error=.1 if fault=='tick-large' else .0105227298586765
                    return dv+error*side
                return dv+2.18013405086177e-7*side
            if fault=='radial' and self.writes==1 and self.RADIALOUT==1 and not getattr(self,'sampled',False):
                self.sampled=True
                return dv*1.00069600875195
            if fault=='shrinking' and dv.MAG>1:
                # The logged error norms do not identify the directions.
                # Replay them on one axis with a stable bias after tick two.
                bias=.0732627007742043
                if self.epoch>=2:bias+=.00952179892188711
                return dv+V((bias,0,0))
            if fault in ('skew','retry-edit','large','drift'):
                # A slightly non-orthogonal radial axis biases a dot-product
                # projection. A changing readback cannot be corrected reliably.
                if fault=='drift':
                    if dv.MAG<=1:return dv
                    return dv+V((.15 if self.epoch==1 else -.15,0,0))
                scale=.01 if fault=='large' else .0002
                return dv+V((scale*self.RADIALOUT,0,0))
            return dv

        @property
        def ORBIT(self):
            assert self.alive
            if fault.startswith('tick'):
                # The stored impulse is the component vector at write time.
                orb=Node(env,self.TIME,self.RADIALOUT,self.NORMAL,self.PROGRADE).ORBIT
            else:
                orb=super().ORBIT
            outgoing=encounter(orb,mun,self.TIME,env['munUt'],now)
            if not outgoing or fault=='truncated':return orb
            hit=orb.NEXTPATCH
            if fault=='frame':hit.POSITION*=2
            if fault in ('impact','tick-impact'):hit.PERIAPSIS=-1
            t,p,v=outgoing
            hit.HASNEXTPATCH=True
            if v.MAG**2>=2*k.MU/p.MAG:
                hit.NEXTPATCH=NS(BODY=k,HASNEXTPATCH=False)
            else:
                post=hit.NEXTPATCH=Orbit(k,p,v,t)
                encounter(post,dest,env['arrivalUt']-40000,env['arrivalUt'],now)
            return orb
    def node(*args):
        nd=Patched(env,*args)
        nd.writes=0
        made.append(nd)
        return nd
    # Rotate the whole coordinate frame independently of any change in
    # parking phase. The native patch and the unit node axes rotate too.
    def turn(angle):
        def rotate(vec):
            x,y,z=vec
            return (math.cos(angle)*x-math.sin(angle)*z,y,math.sin(angle)*x+math.cos(angle)*z)
        for orbit in (mun.ORBIT,dest.ORBIT,s.ORBIT):
            orbit.p,orbit.qq=rotate(orbit.p),rotate(orbit.qq)
    def tick(delay):
        if fault.startswith('rotate'):
            duration=.04 if env['HASNODE'] else .06
            if fault=='rotate-jump' and env['HASNODE']:turn(.2)
            else:turn(-duration*2*math.pi/21549.425)

        if fault=='sync-abort' and delay==0:env['ABORT']=True
        if phase_drift:
            if fault=='latest' and not made:
                # Extra motion while fitting the model, before native probing.
                s.ORBIT.mean+=math.copysign(1500/684942.76,phase_drift)
            # Approximate the changing prediction at fixed departure UT.
            # One tick per attached wait, five for removal and solver work.
            ticks=1 if env['HASNODE'] else 2 if delay==0 else 3
            s.ORBIT.mean+=ticks*phase_drift/2270
        if env['HASNODE']:
            env['NEXTNODE'].writes+=1
            if fault=='retry-edit' and env['NEXTNODE'].writes==3:env['NEXTNODE'].NORMAL+=1
            if fault=='tick-edit' and env['NEXTNODE'].writes==2:env['NEXTNODE'].NORMAL+=1
            if fault=='edited':env['NEXTNODE'].NORMAL+=1
            if fault=='link':env['HOMECONNECTION'].ISCONNECTED=False
            if fault=='timeout':env['KUNIVERSE'].REALTIME+=125
    env.update(NODE=node,fixture_wait=tick)
    for name in ('arrival_policy','assist_route','mun_trace'):
        bind(env,(ROOT/f'lib/{name}.ks').read_text().replace('ADD nd.', 'fixture_add(nd).'))
    if fault.startswith('rotate'):
        model=env['_mtModel']
        def advance(*args):
            # Model calculations span ticks without explicit WAITs in kOS.
            turn(-.06*2*math.pi/21549.425)
            return model(*args)
        env['_mtModel']=advance
    if fault.startswith('seed-'):
        step=env['_mtStep']
        steps=0
        def stalled(ctx,*args):
            nonlocal steps
            change=step(ctx,*args)
            if ctx['model']:
                steps+=1
                if steps==4:
                    if fault=='seed-reverse':return -change
                    if fault=='seed-long':return 4*change
            return change
        env['_mtStep']=stalled
    if fault in ('overshoot','bad-direction','persistent'):
        # Exercise the original native search when the analytic seed is unavailable.
        env['_mtEllipse']=lambda *args:0
        step=env['_mtStep']
        def too_far(ctx,offset,row,axes,polish,h):
            change=step(ctx,offset,row,axes,polish,h)
            if fault!='overshoot':
                if ctx['count']==8 or (fault=='persistent' and ctx['count']==15):
                    return -0.1*change
                return change
            return 4*change if ctx['count']==16 else change
        env['_mtStep']=too_far
    env['_cmdMunassist']()
    assert saved==original
    return env,rows,made


def check_replay(later=False):
    env,rows,made=replay(later=later)
    assert 'result=polar-encounter' in rows[-1] and 'nodeFree=True' in rows[-1],rows
    metrics=dict(word.split('=',1) for word in rows[-2].split() if '=' in word)
    assert 289000<float(metrics['munPe'])<290000
    assert 14500<=float(metrics['minmusPe'])<=15000 and abs(float(metrics['inc'])-90)<.5
    assert abs(float(metrics['departureDv'])-(863.91 if later else 863.7))<.1 and 960<float(metrics['totalDv'])<964
    assert 1<len(made)<=37 and all(not n.alive for n in made) and not env['HASNODE']
    print('PASS: 4A1 Lander2 replay reaches a polar Minmus encounter via the Mun and removes all temporary nodes')


def check_latest():
    for drift in (0,.0148,-.0148):
        env,rows,made=replay('latest',phase_drift=drift)
        assert 'result=polar-encounter' in rows[-1] and 'nodeFree=True' in rows[-1],rows
        assert len(made)<=12 and not env['HASNODE'] and all(not n.alive for n in made)
        model,first=(dict(word.split('=',1) for word in line.split() if '=' in word) for line in rows[1:3])
        assert 0<int(model['steps'])<=7 and float(model['exitError'])<.02
        if not drift:
            assert abs(float(first['munPe'])-float(model['munPe']))<.1
            assert abs(float(first['exitError'])-float(model['exitError']))<1e-5
        else:
            assert float(rows[-1].split('maxDepartureShiftM=')[1].split()[0])>1000
    print('PASS: UT 7778911 orbit and simulated drift converge in at most 12 native probes')


def check_rotating_frame():
    for drift in (0,.001,-.001):
        env,rows,made=replay('rotate',phase_drift=drift)
        assert 'result=polar-encounter' in rows[-1] and not env['HASNODE'],rows
        assert len(made)<=12 and all(not nd.alive for nd in made)
        stats=dict(word.split('=',1) for word in rows[-1].split() if '=' in word)
        assert float(stats['rawShiftM'])>500,rows
        shift=float(stats['maxDepartureShiftM'])
        if drift:assert shift>5,rows
        else:assert shift<.001,rows
    env,rows,made=replay('rotate-jump')
    assert 'result=invalid-preview-frame' in rows[-1] and len(made)==1 and not env['HASNODE'],rows
    print('PASS: rotating UT 7780083 replay removes apparent motion, preserves parking drift and rejects frame jumps')


def check_seed_recovery():
    for fault,field in [('seed-orbit','singles=0'),('seed-long','reduced=1'),('seed-reverse','singles=1')]:
        env,rows,made=replay(fault)
        assert field in rows[1] and 'result=polar-encounter' in rows[-1],rows
        errors=list(map(float,rows[1].split('errors=')[1].split()))
        errors.append(float(rows[1].split('exitError=')[1].split()[0]))
        assert errors[-1]<.02 and all(a>b for a,b in zip(errors,errors[1:])),rows
        assert len(made)<=12 and not env['HASNODE'] and all(not n.alive for n in made)
    print('PASS: saved orbit after UT 7779369 and injected oversized or reversed fourth model steps')


def check_moving_departure():
    for change in (.028,-.028):
        env,rows,made=replay(phase_drift=change)
        assert 'result=polar-encounter' in rows[-1],rows
        assert float(rows[-1].split('maxDepartureShiftM=')[1].split()[0])>200
        assert len(made)<=37 and not env['HASNODE'] and all(not n.alive for n in made)
    env,rows,made=replay('overshoot')
    assert 'result=polar-encounter' in rows[-1] and 'backtracks=0' not in rows[-1],rows
    errors=[float(line.split('exitError=')[1].split()[0]) for line in rows if 'polish=False' in line]
    assert all(a>b for a,b in zip(errors,errors[1:])) and len(made)<=37 and not env['HASNODE']
    env,rows,made=replay('bad-direction')
    assert any('sampleM=7500 retry=True' in row for row in rows),rows
    assert 'result=polar-encounter' in rows[-1] and len(made)<=37 and not env['HASNODE'],rows
    env,rows,made=replay('persistent')
    assert 'result=no-improving-step' in rows[-1] and len(made)==19 and not env['HASNODE'],rows
    env,rows,made=replay('sync-abort')
    assert not made and 'result=context-or-deadline' in rows[-1] and not env['HASNODE']
    print('PASS: changing Lander2 departure states and an oversized correction converge within 37 probes')


def check_vector_guard():
    env,rows,made=replay('tick',later=True)
    metrics=dict(word.split('=',1) for word in rows[-1].split() if '=' in word)
    assert metrics['result']=='polar-encounter' and not env['HASNODE'],rows
    assert int(metrics['maxAttempts'])==1
    assert abs(float(metrics['maxTickDrift'])-.01052273)<1e-6
    assert float(metrics['maxFinalWriteError'])<1e-6 and float(metrics['maxSettledError'])>.01
    assert all(nd.writes==2 and nd.epoch==1 and not nd.alive for nd in made)
    env,rows,made=replay('tick-edit',later=True)
    assert 'node-ownership-vector' in rows[-1] and env['HASNODE'] and made[0].alive
    assert made[0].epoch==1
    env,rows,made=replay('tick-large',later=True)
    assert 'node-readback-drift' in rows[-1] and not env['HASNODE'] and made[0].writes==2
    env,rows,made=replay('tick-impact',later=True)
    assert 'unsafe-or-missing-mun-exit' in rows[-1] and 'probes=1' in rows[-1] and not env['HASNODE']
    # Same adapter, same drift, no trace context: flight must still reject.
    assert env['nativeVectorNode'](env['departUt'],V((0,0,856.89)))==0
    assert not env['HASNODE'] and not made[-1].alive
    env,rows,made=replay('tick-bad-write',later=True)
    assert 'maxAttempts=2' in rows[-1] and 'result=polar-encounter' in rows[-1]
    assert 'nodeFree=True' in rows[-1] and not env['HASNODE']
    print('PASS: UT 7777481 drift clears the preview in one attempt, large drift and edits stop, genuine write errors require correction')
    for fault,attempts in (('radial',1),('shrinking',3)):
        env,rows,made=replay(fault,later=True)
        metrics=dict(word.split('=',1) for word in rows[-1].split() if '=' in word)
        assert metrics['result']=='polar-encounter' and not env['HASNODE'],rows
        assert int(metrics['maxAttempts'])==attempts and float(metrics['maxFinalWriteError'])<.001
        assert all(nd.writes==attempts+1 and not nd.alive for nd in made)
        if fault=='shrinking':assert abs(float(metrics['maxInitialWriteError'])-.0732627)<1e-6
    env,rows,made=replay('skew',later=True)
    metrics=dict(word.split('=',1) for word in rows[-1].split() if '=' in word)
    assert metrics['result']=='polar-encounter' and not env['HASNODE'],rows
    assert float(metrics['maxInitialWriteError'])>.009 and float(metrics['maxFinalWriteError'])<.001
    assert all(nd.writes==3 and not nd.alive for nd in made)
    for fault,writes in (('large',2),('drift',3),('retry-edit',3)):
        env,rows,made=replay(fault,later=True)
        assert len(made)==1 and made[0].writes==writes and 'probes=0' in rows[-1],rows
        if fault=='retry-edit':
            assert 'node-ownership-vector' in rows[-1] and made[0].alive and env['HASNODE']
        else:
            assert 'node-vector-mismatch' in rows[-1] and 'limit=' in rows[-1] and not env['HASNODE'],rows
    print('PASS: radial readback bias and shrinking errors recover, large or worsening errors stop, edits retain the node')


def check_stops():
    for fault in ('pending','started','foreign','pilot','abort','existing'):
        env,rows,made=replay(fault,later=True)
        assert not made and 'blocked action=trace' in rows[0],fault
        assert any('transferretry.ks' in row for row in rows)==(fault=='pending'),(fault,rows)
        if fault=='pending':assert 'node=False pending=true started=false' in rows[0] and '917.36' in rows[0]
    for fault in ('late','truncated','impact','frame','edited','link','timeout'):
        env,rows,made=replay(fault)
        assert not any('polar-encounter' in row for row in rows),fault
        if fault=='late':assert not made and not rows
        elif fault=='edited':assert made[0].alive and 'nodeFree=False' in rows[-1]
        else:assert len(made)==1 and not made[0].alive and not env['HASNODE'],fault
    print('PASS: unsafe, edited, truncated and interrupted traces never report a successful encounter')


if __name__=='__main__':
    check_replay()
    check_replay(later=True)
    check_latest()
    check_seed_recovery()
    check_rotating_frame()
    check_moving_departure()
    check_vector_guard()
    check_stops()
