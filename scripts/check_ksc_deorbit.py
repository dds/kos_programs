"""Exercise the legacy profile handoff with synthetic Kerbin/Trajectories data."""
import re
from types import SimpleNamespace as NS

import check_atmo_deorbit as atmo
import check_entry_landing as entry
from check_codebase import ROOT, closure, dependency_tables, function_body
from check_espoir_kerbin import kerbin
from check_minmus_kolniya import execute
from check_runtime_contracts import run
from check_surface_return import read_settings

KSC = (ROOT/'lib/ksc_deorbit.ks').read_text()
REVIEW = (ROOT/'lib/landing_review.ks').read_text()
DEPS = (ROOT/'lib/dependencies.ks').read_text()


def check_binding():
    deps, phases, _ = dependency_tables(DEPS)
    loaded = closure(phases['ksc_deorbit'], deps)
    assert {'ksc_deorbit','descent','atmo_deorbit','deorbit_burn','coast_wait'} <= loaded
    assert not {'deorbit_targeting','landing_prediction','maneuver'} & loaded
    from check_espoir_science import run as call
    conditional=(ROOT/'lib/mission_type.ks').read_text()
    for band in ('KSC_DEORBIT','DESCENT'):
        for checkout in (False,True):
            extra=call(conditional,'missionTypeConditionalRoots',dict(bandKey=band,LIST=atmo.KList,
                       SEQUENCE=atmo.KList(['ALTITUDE_CHECK'] if checkout else [])))
            libs=closure(phases[band.lower()]+extra,deps)
            assert ('capsule_release' in libs)==checkout and 'aerobrake' not in libs
            if checkout:
                assert {'onion_checkout','entry_wait','aerobrake_ap_math','aerobrake_config','thrust_cutoff'}<=libs
    assert 'capsule_release' in closure(phases['sample_entry'],deps)
    source = function_body(DEPS,'dependencyBindPhase')
    source = re.sub(r'DEFINED (\w+)',r'available("\1")',source)
    source = re.sub(r'(\w+)@',r'"\1"',source)
    for present in (False,True):
        bindings = {}
        run(source,dict(phaseName='KSC_DEORBIT',phaseMap=bindings,
            available=lambda key: present and key=='KSC_DEORBIT_LOADED',
            phaseMapSet=lambda table,k,v:table.update({k:v})))
        assert bindings == ({'KSC_DEORBIT':'phaseKscDeorbit','DESCENT':'phaseDescent'} if present else {})
    print('PASS: KSC deorbit and chute descent bind together, absent provider holds, vacuum solver stays out')


def fixture(profile='FR3/point_landing'):
    env,ship,state,events,nodes,world = atmo.fixture()
    kerbin(ship)
    env.update(read_settings((ROOT/f'missions/{profile}.ks').read_text(),read_settings(KSC,{},'GLOBAL')))
    ship.PERIAPSIS = ship.APOAPSIS = env['PARKING_ALT']
    ship.ORBIT.INCLINATION = env.get('LAUNCH_INCLINATION',0)
    ship.AVAILABLETHRUST = 2
    state.update(phase='KSC_DEORBIT',mission_id=env['MISSION_ID'],orbit_start_time=1050)
    state.pop('landing_site_context')
    env['STAGE'].DELTAV.VACUUM = 80
    env.update(TARGET_LOCK=0,launchSeq=atmo.KList(env['SEQUENCE']),getTarget=lambda:'Kerbin',
        landingReviewOrbitSafe=lambda *args:entry.call(REVIEW,'landingReviewOrbitSafe',env,*args),
        _kscStay=lambda:entry.call(KSC,'_kscStay',env),EVA_BIOMES=env.get('EVA_BIOMES',''),
        kacEnsureAlarm=lambda name,ut,note:events.append(('alarm',ut)) or 'kac',
        enterSolarCoast=lambda *args:events.append('solar') or 1,
        DELETEALARM=lambda key:events.append(('clear',key)))
    env['ADDONS'].SCANSAT=NS(AVAILABLE=False)
    def wait(body,end,poll,alarm,ref,health,stay):
        assert body == ship.BODY and health and stay and alarm=='kac'
        env['TIME'].SECONDS=end
    env['waitUntilOrSOI']=wait
    # Keep the real entry guards, fit, preflight and ownership checks.
    env['_atmoPasses']=lambda ctx:atmo.KList([entry.Map(UT=5500,DIST=0)])
    node=env['NODE']
    def trial(*args):
        nd=node(*args)
        nd.ORBIT.PERIAPSIS=world.get('pe',30000)
        return nd
    def burn(nd,lat,lng,before,allow_stage):
        assert not allow_stage and before.CALL(nd,lat,lng)
        assert (lat,lng)==(env['TARGET_LAT'],env['TARGET_LNG'])
        events.append('burn')
        if world.get('failed'):return False
        env['fixture_remove'](nd)
        ship.PERIAPSIS=world.get('actual',30000)
        return True
    def advance(seq):
        state['phase']=seq[seq.index(state['phase'])+1]
        events.append('advance')
    env.update(NODE=trial,executeDeorbitNode=burn,nextPhase=advance)
    def phase():
        execute(function_body(KSC,'phaseKscDeorbit').replace(
            'WAIT UNTIL KUNIVERSE:TIMEWARP:ISSETTLED OR ABORT.','fixture_settle().'),env)
    return phase,env,ship,state,events,nodes,world


def check_kerbin():
    phase,env,ship,state,events,nodes,world=fixture()
    assert not env['landingReviewOrbitSafe']() and env['landingReviewOrbitSafe'](1000)
    phase()
    assert state['phase']=='DESCENT' and events.count('burn')==1 and not nodes,events
    assert state['atmo_deorbit_plan']['phase']=='KSC_DEORBIT'
    state.update(phase='KSC_DEORBIT',deorbit_burn_started='true')
    env['ADDONS'].TR.AVAILABLE=False
    phase()
    assert state['phase']=='DESCENT' and events.count('burn')==1
    for fault in ('foreign','pending','aborted','wrong-body','wrong-ship','pilot','fuel','missing-chutes',
                  'too-low','unreachable','oversize','no-tr','no-hit','unsafe-pe','failed','no-entry','cutoff',
                  'profile-reserve','profile-power'):
        phase,env,ship,state,events,nodes,world=fixture()
        if fault=='foreign':atmo.context(env)
        if fault=='pending':state['burn_pending']='true'
        if fault=='aborted':env['ABORT']=True
        if fault=='wrong-body':ship.BODY.NAME='Duna'
        if fault=='wrong-ship':env['KUNIVERSE'].ACTIVEVESSEL=NS()
        if fault=='pilot':ship.CONTROL.PILOTMAINTHROTTLE=1
        if fault=='fuel':env['STAGE'].DELTAV.VACUUM=5
        if fault=='profile-reserve':env['ENTRY_LANDING_RESERVE_DV']=200
        if fault=='profile-power':env['ENTRY_LANDING_REQUIRE_POWER']=1
        if fault=='missing-chutes':ship.PARTS=[]
        if fault=='too-low':ship.PERIAPSIS=70500
        if fault=='unreachable':env['TARGET_LAT']=40
        if fault=='oversize':env['TARGET_TOLERANCE']=15001
        if fault=='no-tr':env['ADDONS'].TR.AVAILABLE=False
        if fault=='no-hit':world['lost']=True
        if fault=='unsafe-pe':world['pe']=15000
        if fault=='failed':world['failed']=True
        if fault=='no-entry':world['actual']=73500
        if fault=='cutoff':env['thrustCutoffOk']=lambda:False
        phase()
        assert state['phase']=='KSC_DEORBIT' and 'advance' not in events,(fault,events)
        assert events.count('burn')==int(fault in ('failed','no-entry','cutoff')),(fault,events)
        if fault=='foreign':assert len(nodes)==1 and 'remove' not in events
        if fault=='failed':
            assert len(nodes)==1
            state['atmo_deorbit_plan']['phase']='ATMO_DEORBIT'
            phase()
            assert len(nodes)==1 and events.count('burn')==1
            state['atmo_deorbit_plan']['phase']='KSC_DEORBIT'
            world['failed']=False
            phase()
            assert state['phase']=='DESCENT' and events.count('burn')==2 and not nodes
    print('PASS: 73.5 km point return, retained entry without reburn, wrong phase, foreign nodes, control, Pe, chutes, fuel and cutoff guards')


def check_tundra_return():
    phase,env,ship,state,events,nodes,world=fixture('4A1/kerbin_tundra_north')
    ship.PERIAPSIS=ship.APOAPSIS=env['DEPART_AP']
    env['STAGE'].DELTAV.VACUUM=140
    world['pe']=env['REENTRY_PE']
    env.update(checkoutReturnReady=lambda:False)
    phase()
    assert 'burn' not in events and not nodes
    env.update(checkoutReturnReady=lambda:True)
    phase()
    assert events.count('burn')==1 and state['phase']=='DESCENT' and not nodes,events
    print('PASS: Tundra KSC return uses the parking pass solver and requires checkout verification')


def check_tundra_terrain():
    # 3.11 boot 015 supplied the seed geometry. Terrain and neighbouring
    # Trajectories responses are synthetic because that log omitted both.
    for fault in ('ok','target','all-steep','fuel','takeover','recheck','budget'):
        phase,env,ship,state,events,nodes,world=fixture('4A1/kerbin_tundra_north')
        ship.PERIAPSIS,ship.APOAPSIS=109300,111200
        env['STAGE'].DELTAV.VACUUM=65 if fault=='fuel' else 140
        env['checkoutReturnReady']=lambda:True
        world['pe']=40068.41
        seed=9626049.94
        env['TIME'].SECONDS=9595512.8
        env['_atmoPasses']=lambda ctx:atmo.KList([entry.Map(UT=seed+500,DIST=0)])
        def fit(ctx,epoch,retro):
            if fault=='budget':ctx['TRIALS']=env['ATMO_DEORBIT_TRIALS']-1
            return env['_atmoPut'](ctx,seed,15,-59.48)
        env['_atmoFit']=fit
        samples=[]
        class Forecast:
            AVAILABLE=ISVERTWOTWO=HASIMPACT=True
            TIMETILLIMPACT=property(lambda _:nodes[0].TIME+981.16-env['TIME'].SECONDS)
            def SETTARGET(self,geo):pass
            @property
            def IMPACTPOS(self):
                shift=nodes[0].TIME-seed
                samples.append(shift)
                return NS(LAT=.27395765+.17*shift,LNG=-74.85889658)
        env['ADDONS'].TR=Forecast()
        def terrain(lat,lng,step):
            if lat==env['TARGET_LAT']:return .2 if fault=='target' else 0
            if fault=='takeover':nodes[0].NORMAL=9
            if fault=='all-steep' or (fault=='recheck' and len(samples)>2):return .2
            return .2 if lat>.2 else .01
        env['landingTerrainGrade']=terrain
        phase()
        if fault=='ok':
            plan=state['atmo_deorbit_plan']
            assert plan['ut']==seed-1 and plan['normal']==15 and events.count('burn')==1
            assert samples==[0,-1,-1,-1] and not nodes
        else:
            assert 'burn' not in events and state['phase']=='KSC_DEORBIT'
            if fault=='takeover':assert len(nodes)==1 and nodes[0].NORMAL==9
            elif fault=='recheck':assert len(nodes)==1 and nodes[0].TIME==seed-1
            else:
                assert not nodes
                assert len(samples)==(7 if fault=='all-steep' else 1),(fault,samples)
    print('PASS: 3.11 KSC footprint retries steep impacts only, respects fuel, trial budget, takeover and fresh validation')


def check_high_return():
    import math
    for fault in ('ok','altitude','no-hit','outside','changed','fuel','retry','slow','skip','stale','takeover'):
        phase,env,ship,state,events,nodes,world=fixture('4A1/kerbin_checkout')
        ship.APOAPSIS=env['DEPART_AP']
        body=ship.BODY
        body.ROTATIONPERIOD=21549.425
        ra=body.RADIUS+ship.APOAPSIS
        rp=body.RADIUS+ship.PERIAPSIS
        period=2*math.pi*math.sqrt(((ra+rp)/2)**3/body.MU)
        ship.ORBIT.PERIOD=period
        ship.ORBIT.ECCENTRICITY=(ra-rp)/(ra+rp)
        first=env['TIME'].SECONDS+period+10
        env.update(ETA=NS(APOAPSIS=10), checkoutReturnReady=lambda:fault!='altitude')
        env['_atmoPasses']=lambda ctx:(_ for _ in ()).throw(AssertionError("low orbit search"))
        # Derive the post-burn ellipse from energy, independently of the planner.
        def speed_at_ap(pe):
            return math.sqrt(body.MU*(2/ra-2/(ra+body.RADIUS+pe)))
        v=speed_at_ap(ship.PERIAPSIS)
        goal=37500 if fault=='skip' else 41800
        samples=[]
        start=env['TIME'].SECONDS
        if fault=='takeover':
            def edit(dt):
                env['TIME'].SECONDS+=dt
                if env['TIME'].SECONDS-start>1:nodes[0].NORMAL=6
            env['fixture_wait']=edit
        class Drag:
            AVAILABLE=ISVERTWOTWO=True
            @property
            def HASIMPACT(self):
                if fault in ('no-hit','takeover'):return False
                if fault=='slow':return env['TIME'].SECONDS-start>2
                # Keep the skip boundary between the 38.5 and 37.15 km seeds
                # so floating-point roundoff cannot admit the first probe.
                if fault=='skip':return v+nodes[0].PROGRADE < speed_at_ap(38300)
                return True
            TIMETILLIMPACT=property(lambda _:nodes[0].TIME+(8500 if fault=='stale' else 2950)-env['TIME'].SECONDS)
            def SETTARGET(self,geo):assert self.HASIMPACT
            @property
            def IMPACTPOS(self):
                nd=nodes[0]
                assert abs((nd.TIME-first)/period-round((nd.TIME-first)/period))<1e-8
                assert nd.TIME>=first-.01 and nd.RADIALOUT==0
                speed=math.hypot(v+nd.PROGRADE,nd.NORMAL)
                a=1/(2/ra-speed**2/body.MU)
                nd.ORBIT.PERIAPSIS=2*a-ra-body.RADIUS
                samples.append((nd.TIME,nd.ORBIT.PERIAPSIS))
                # The fourth Ap needs a slightly shallower Pe and a plane trim.
                east=360*(first+3*period-nd.TIME)/body.ROTATIONPERIOD+(nd.ORBIT.PERIAPSIS-goal)/500
                north=(nd.NORMAL-4)*.4 if fault!='outside' else 15
                return NS(LAT=env['TARGET_LAT']+north,LNG=env['TARGET_LNG']+east)
        env['ADDONS'].TR=Drag()
        if fault=='fuel':env['STAGE'].DELTAV.VACUUM=33
        world.update(actual=41800,failed=fault in ('changed','retry'))
        phase()
        if fault in ('changed','retry'):
            assert len(nodes)==1 and events.count('burn')==1
            if fault=='changed':nodes[0].PROGRADE+=.3
            world['failed']=False
            phase()
            if fault=='changed':
                assert events.count('burn')==1 and len(nodes)==1 and state['phase']=='KSC_DEORBIT'
                continue
        if fault=='takeover':
            assert len(nodes)==1 and nodes[0].NORMAL==6 and 'burn' not in events
            continue
        if fault in ('ok','retry','slow','skip'):
            assert state['phase']=='DESCENT' and not nodes and events.count('burn')==1+int(fault=='retry'),events
            plan=state['atmo_deorbit_plan']
            if fault=='skip':
                assert abs(samples[0][1]-37150)<.1 and 37000<=samples[-1][1]<38000
            else:
                assert abs(samples[0][1]-40000)<.1 and abs(samples[-1][1]-41800)<500
            assert abs(plan['ut']-first-3*period)<.01 and abs(plan['normal']-4)<.5,(plan,first,period,samples[:10])
            expected=math.hypot(4,v-speed_at_ap(goal))
            assert abs(math.hypot(plan['normal'],plan['prograde'])-expected)<.5
            speed=math.sqrt(body.MU*(2/(body.RADIUS+70000)-2/(ra+body.RADIUS+samples[-1][1])))
            assert 2820<speed<2840
        else:
            assert state['phase']=='KSC_DEORBIT' and 'burn' not in events and not nodes,events
            if fault in ('stale','no-hit'):assert 8<=env['TIME'].SECONDS-start<10 and not samples
    print('PASS: direct 4A1 high-velocity entry, delayed/absent/stale TR, deep seed, rotated pass, Pe/plane refinement and node takeover')


def check_stays():
    profiles=[p for p in (ROOT/'missions').glob('*/*.ks') if '"KSC_DEORBIT"' in p.read_text()]
    assert len(profiles)>=8
    for path in profiles:
        _,env,_,state,events,_,_=fixture(path.parent.name+'/'+path.stem)
        seq=env['launchSeq']
        assert seq[seq.index('KSC_DEORBIT')+1]=='DESCENT'
        assert env['_kscStay']()
        if env['ORBIT_STAY_TIME']:
            assert events==[('alarm',1050+env['ORBIT_STAY_TIME']),'solar',('clear','kac')],events
            assert env['_kscStay']() and len(events)==3
        else:assert not events
    print('PASS: Kerbin profiles retain insertion-relative stays, KAC/solar waits and no duplicate wait after reboot')


if __name__=='__main__':
    check_binding()
    check_kerbin()
    check_high_return()
    check_tundra_return()
    check_tundra_terrain()
    check_stays()
