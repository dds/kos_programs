"""Fixed-site pass forecasts against rotating conics; no KSP/TR runner."""
import math
import re
from types import SimpleNamespace as NS

import numpy as np

import check_deorbit_solver as solver
import check_espoir_fleet as fleet
from check_codebase import ROOT, function_body
from check_runtime_contracts import run, KList, deorbit_node_helpers
from check_deorbit_geometry import evaluate, Geo, Vec


class PassList(KList):
    def REMOVE(self,index):self.pop(index)


def fixture(mun=True, impact_height=0, **orbit):
    oracle=solver.kepler_oracle(mun=mun,inclination=orbit.pop('inclination',90),**orbit)
    now=math.radians(44.593)*oracle.period/(2*math.pi)
    # Start exactly over the chosen latitude. A rotation of all axes puts
    # this synthetic meridian at any desired longitude without changing range.
    oracle.target=oracle.ground(now)
    env,count,trials=solver.environment(lambda ut,retro,normal:oracle(ut,retro,normal,elevation=impact_height))
    env.update(LIST=lambda *xs:PassList(xs),MOD=lambda a,b:a%b,ROUND=round,
               CONSTANT=NS(PI=math.pi),TARGET_DEORBIT_PASS_LOOKAHEAD_ROTATIONS=1)
    env.update(fixture_reset=lambda:setattr(count,'value',0),landingLightActive=lambda:False)
    env['TIME'].SECONDS=now
    env['SHIP'].BODY=NS(NAME='Mun' if mun else 'Minmus',RADIUS=200000 if mun else 60000,
                        ROTATIONPERIOD=138984 if mun else 40400,POSITION=Vec((0,0,0)),
                        ATM=NS(EXISTS=False),MU=6.5138398e10 if mun else 1.7658e9)
    if orbit.get('ike'):
        vars(env['SHIP'].BODY).update(NAME='Ike',RADIUS=130000.,MU=1.85684e10,ROTATIONPERIOD=65517.86)
    env.update(STAGE=NS(DELTAV=NS(VACUUM=1040)),POSITIONAT=lambda ship,t:Vec(oracle.position(t)),
               COS=lambda x:math.cos(math.radians(x)),SIN=lambda x:math.sin(math.radians(x)),
               VANG=lambda a,b:math.degrees(math.acos(np.clip(a.NORMALIZED@b.NORMALIZED,-1,1))))
    env['SHIP'].DELTAV.VACUUM=2137.86
    env['SHIP'].STATUS='ORBITING'
    env['SHIP'].PERIAPSIS=15000
    def ground(ut,*args):
        unit=oracle.ground(ut)
        return dict(VALID=True,UT=ut,ANGLE=math.degrees(math.acos(np.clip(np.dot(unit,oracle.target),-1,1))),
                    LAT=math.degrees(math.asin(np.clip(unit[2],-1,1))),
                    LNG=math.degrees(math.atan2(unit[1],unit[0])))
    env['_targetGroundAngleAt']=ground
    # Physics fixtures omit mixed scalar/string rendering, as for mLog.
    # The separate disk fixture executes the actual rank classification.
    rank_body=re.sub(r'LOCAL rankLine IS .*?180000\.',
                     'LOCAL rankLine IS "fixture rank".',
                     function_body(solver.SOURCE,'_targetDeorbitFixedPasses'),flags=re.S)
    env['_targetDeorbitFixedPasses']=lambda lat,lng,start,period,keep:run(rank_body,
        dict(env,targetLat=lat,targetLng=lng,earliestPass=start,period=period,keepCount=keep))
    return env,oracle,count,trials


def check_ike_sun_ranking():
    env,_,count,_=fixture()
    env.update(fleet.profile('ike_lander')['IKE_MISSION_SETTINGS'])
    env['SHIP'].BODY.NAME='Ike'
    env['SHIP'].BODY.ROTATIONPERIOD=200
    env['SHIP'].ORBIT=NS(ECCENTRICITY=.001)
    # Four closest approaches. The best lit one is occulted, and a 2 deg
    # correction buys much better sunlight than the exact ground track.
    def ground(t,*_):
        i=min(3,int(t/100))
        return dict(UT=t,ANGLE=abs(t-50-100*i)+[0,2,0,16][i],VALID=True)
    def preview(lat,lng,t):
        i=int(t/100)
        return dict(OK=i!=2,SUN=[31,78,90,85][i])
    env.update(_targetGroundAngleAt=ground,landingLightActive=lambda:True,landingPlanningLight=preview)
    passes=env['_targetDeorbitFixedPasses'](0,0,0,100,3)
    assert [p['SUN'] for p in passes]==[78,31,85] and not count.value,passes
    print('PASS: Ike ranks high Sun ahead of modest plane savings without favoring an occulted pass or spending native trials')


def check_ike_powered_pass():
    from check_landing_release import ike_hardware
    from check_landing_light import environment as light_environment
    # Synthetic rotating 25 km orbit and terrain with a fixed Sun and home
    # direction. Duna eclipses have a separate moving-ray regression.
    for cfg,inc,engines,_,_ in ike_hardware():
        env,orbit,count,_=fixture(ike=True,inclination=inc,true_retro=35)
        env.update(cfg,TAN=lambda d:math.tan(math.radians(d)),landingTerrainGrade=lambda *_:0)
        env['TIME'].SECONDS=0
        world=env['SHIP'].BODY
        def geo(la,lo):
            p=Geo(la,lo,world)
            p.TERRAINHEIGHT=0
            return p
        lat,lng=10,14
        orbit.target=geo(lat,lng).ALTITUDEPOSITION(0).NORMALIZED
        env['fixture_geo']=geo
        light=light_environment(rotation=world.ROTATIONPERIOD,sun_longitude=0,kerbin_longitude=-20)
        light.update(cfg)
        light['SHIP'].BODY.NAME='Ike'
        light['SHIP'].BODY.RADIUS=world.RADIUS
        light['TIME'].SECONDS=0
        for key in ('landingRequireKerbin','landingKerbinViewFixed','landingSurfaceOffsetAt',
                    'landingLightActive','landingPlanningLight'):
            env[key]=light[key]
        env['STAGE'].DELTAV.VACUUM=engines['STAGE'].DELTAV.VACUUM
        env['SHIP'].DELTAV.VACUUM=engines['SHIP'].DELTAV.VACUUM
        nodes,lead=staged_forecast(env,orbit,geo,engines)
        lead['TARGET_TOLERANCE']=cfg['TARGET_TOLERANCE']
        env['_targetDeorbitCrossAuthority']=lambda _:1000*cfg['DEORBIT_CROSSTRACK_AUTHORITY_KM']
        result=solver.planner_prefix(env,orbit.period,target_lat=lat,target_lng=lng)
        assert result is None and env['poweredAccepted'] and not nodes and count.value<=64
        solved=env['solved']
        assert 10<abs(solved['NORMAL'])<=110 and env['leadPolicy']['CAPTURE_DIST']<cfg['TARGET_TOLERANCE']
        window=env['landingPlanningLight'](lat,lng,solved['UT']+solved['TTI'],True)
        assert window['OK'] and window['SUN']>70 and window['KERBIN']>=15
    print('PASS: both Ike mass budgets solve a high-Sun polar pass with a turn above the old cap and powered approach reserve')


def check_missed_polar_pass():
    env,oracle,count,_=fixture()
    env['TARGET_DEORBIT_PASS_LOOKAHEAD_ROTATIONS']=0
    old=solver.planner_prefix(env,oracle.period)
    assert old is False and count.value==64
    old_cross=env['closestRejected']['CROSS']
    env,oracle,count,_=fixture()
    start=env['TIME'].SECONDS
    result=solver.planner_prefix(env,oracle.period)
    assert env['acceptedSolution'],(result,count.value,env['closestRejected'])
    assert env['geometry']['UT']>start+8*oracle.period
    assert env['solved']['CROSS']<=250 and abs(env['solved']['NORMAL'])<=10
    assert count.value<=64 and old_cross>10000
    print('PASS: an overhead polar Mun site misses the consecutive-eight-orbit search; ranked passes beyond that horizon solve the same conic footprint inside unchanged cross/normal/trial limits')


def check_minmus_waypoint_horizon():
    # Use the operator's fixed A coordinates on an independent circular polar
    # Minmus conic. This is an adverse synthetic epoch, not the unknown native
    # orbit anomaly/LAN/body-frame orientation from boot036.
    lat,lng=1.460,-42.638
    lat_rad,lng_rad=map(math.radians,(lat,lng))
    def setup():
        env,oracle,count,trials=fixture(False)
        oracle.target=np.array((math.cos(lat_rad)*math.cos(lng_rad),
                                math.cos(lat_rad)*math.sin(lng_rad),math.sin(lat_rad)))
        env['TIME'].SECONDS=10000
        return env,oracle,count,trials
    env,oracle,count,_=setup()
    env['TARGET_DEORBIT_PASS_LOOKAHEAD_ROTATIONS']=0
    solver.planner_prefix(env,oracle.period,target_lat=lat,target_lng=lng,scan_orbits=4,scan_samples=128)
    assert not env['acceptedSolution'] and count.value==64
    for profile in ('minmus_lander','minmus_contract_lander_return'):
        cfg=fleet.profile(profile)
        env,oracle,count,trials=setup()
        env.update({key:cfg[key] for key in ('TARGET_DEORBIT_PASS_LOOKAHEAD_ROTATIONS',
                   'TARGET_DEORBIT_NORMAL_DV_CAP','TARGET_DEORBIT_PREFERRED_CROSSTRACK_KM')})
        solver.planner_prefix(env,oracle.period,target_lat=lat,target_lng=lng,
                              scan_orbits=cfg['TARGET_DEORBIT_SCAN_ORBITS'],
                              scan_samples=cfg['TARGET_DEORBIT_SCAN_SAMPLES'])
        solved=env['solved']
        assert env['acceptedSolution'] and count.value<=64,(profile,solved,count.value)
        assert 10000+4*oracle.period<solved['UT']<10000+2*40400
        assert solved['CROSS']<=250 and 10000<=solved['DOWNFIELD']<=20000
        assert all(abs(trial.get('NORMAL',0))<=cfg['TARGET_DEORBIT_NORMAL_DV_CAP'] for trial in trials)
        assert abs(solved['NORMAL'])<=10
        assert cfg['TARGET_TOLERANCE']==1500 and cfg['TARGET_DEORBIT_MIN_LEAD']==120
    print('PASS: fixed Minmus A waypoint exhausts the old four-orbit horizon; both lander profiles still find a later <250m cross-track solution spending at most 10 m/s normal')


def staged_forecast(env,oracle,geo,engines=None):
    # Use the real two-stage brake predictor on the post-maneuver conic.
    # Saved dry masses and LF/O amounts, with assumed engine performance,
    # successful tagged separation, ideal steering and level terrain.
    from check_landing_range import lead_environment
    from check_landing_release import fixture as engines_fixture
    lead,_,_=lead_environment()
    if engines is None:
        engines,*_=engines_fixture(mass=2.960392,retained=1.186465,transfer_fuel=.935677,lander_fuel=.36)
    stack=engines['landingBrakeStack']()
    ship=engines['SHIP']
    ship.BODY=env['SHIP'].BODY
    ship.ALTITUDE=lead['ALT'].RADAR=25000 if ship.BODY.NAME=='Ike' else 15142
    ship.POSITION=Vec((0,0,0))
    ship.BOUNDS=NS(ABSCENTER=ship.POSITION,EXTENTS=Vec((1,1,5)),BOTTOMALTRADAR=ship.ALTITUDE-5)
    def geo_at(pos):
        return geo(math.degrees(math.asin(pos[2]/pos.MAG)),math.degrees(math.atan2(pos[1],pos[0])))
    ship.BODY.GEOPOSITIONOF=geo_at
    lead.update(SHIP=ship,LATLNG=geo,LANDING_FLEXIBLE_SITE=0,LANDING_RELEASE_AFTER_BRAKE=1,
                lmReleaseBrakeEnvelope=engines['lmReleaseBrakeEnvelope'],
                TARGET_DEORBIT_RESERVE_DV=env['TARGET_DEORBIT_RESERVE_DV'],
                landingBrakeStack=lambda:stack,vesselLandingBrakeStageDv=lambda:engines['STAGE'].DELTAV.VACUUM,
                vesselLandingReserveAcc=lambda:stack['RESERVE_ACC'])
    nodes=[]
    def plan(t,retro,normal):
        node=NS(TIME=t,retro=retro,normal=normal,DELTAV=NS(MAG=math.hypot(retro,normal)))
        nodes.append(node)
        return node
    def read(node,*args):
        return oracle(node.TIME,node.retro,node.normal)
    def forecast(node,la,lo,*args):
        ground=oracle.postburn(node.TIME,node.retro,node.normal)
        node.ORBIT=NS(PERIAPSIS=ground.apses[0],APOAPSIS=ground.apses[1])
        def pos(t):return Vec(ground(t))
        lead.update(lmGroundPositionAt=pos,lmGroundVelocityAt=lambda t:(pos(t)-pos(t-.5))/.5,
                    lmGroundGeoAt=lambda t:geo_at(pos(t)))
        impact=node.TIME+read(node)['TTI']
        lead['ADDONS'].TR.TIMETILLIMPACT=impact
        lead['ADDONS'].TR.IMPACTPOS=geo_at(pos(impact))
        return lead['landingDeorbitLeadPolicy'](node,la,lo,*args)
    env.update(LANDING_POWERED_LEAD=1,landingBrakeStack=lambda:stack,_targetDeorbitCrossAuthority=lambda _:3121,
               landingDeorbitLeadPolicy=forecast,_planRetroNode=plan,_readGeometricDeorbitNode=read,
               fixture_remove_probe=nodes.remove)
    return nodes,lead


def check_c1_timing():
    # Boot 020 pass miss and latitude, saved near-circular orbit and C1
    # hardware. Rotate into the fixture frame. Terrain and TR are synthetic.
    lat=33.4808849368225
    for mirror,side,elev in ((1,1,1600),(-1,1,1600),(1,-1,1000)):
        check_c1_pass(lat, mirror, side*2074, elev)
    print('PASS: C1 rotating Mun fixture shifts the burn on the same pass, measures both normal signs and requires a full staged forecast inside 750 m')


def check_arch_pass():
    # C1.9 boots 013/014. Reconstruct the closest descending pass in the
    # fixture meridian, using a circular orbit and assumed terrain heights.
    for mirror,elev in ((1,4600),(-1,800)):
        check_c1_pass(2.23322288568173, mirror, 10295.62, elev, descending=True)
    print('PASS: Mun Arch replay tests a closer second-rotation pass and a bounded first-rotation turn, both inside 750 m with 40 m/s normal and 64 trials')


def staged_mun_stack(env,orbit,geo,stage_dv,available,stack,cfg):
    from check_landing_braking import call
    env.update(cfg)
    nodes,lead=staged_forecast(env,orbit,geo)
    lead.update(cfg,landingBrakeStack=lambda:stack,vesselLandingBrakeStageDv=lambda:stage_dv,
                vesselLandingReserveAcc=lambda:stack['RESERVE_ACC'],
                lmReleaseBrakeEnvelope=lambda *a:call('lmReleaseBrakeEnvelope',lead,*a))
    lead['SHIP'].MASS=stack['MASS']
    lead['SHIP'].DELTAV.VACUUM=env['SHIP'].DELTAV.VACUUM=available
    env['STAGE'].DELTAV.VACUUM=stage_dv
    env['TIME'].SECONDS=-1000
    env.update(fixture_geo=geo,landingBrakeStack=lambda:stack,_targetDeorbitCrossAuthority=lambda _:2000,
               landingTerrainGrade=lambda *a:0,TAN=lambda a:math.tan(math.radians(a)))
    return nodes


def c1_stack(env,orbit,geo,stage_dv,available):
    stack=dict(VALID=True,MASS=4.147,STAGE=2,RESERVE_ACC=3.77,
               STAGES=KList([dict(THRUST=55.,EXHAUST=2892.9618,FUEL=1.187,DROP=.83825),
                             dict(THRUST=8.,EXHAUST=2843.9285,FUEL=1.,DROP=0.)]))
    return staged_mun_stack(env,orbit,geo,stage_dv,available,stack,fleet.profile('mun_lander_return'))


def check_short_quarter_turn():
    # 4A1-Mun-Lander3.7 boot 012. Replay the measured quarter-turn result.
    # For the new arc, circularize at the saved SMA, rotate to a local
    # meridian and assume level terrain and approximate Torch/Pug performance.
    cfg=solver.read_settings((ROOT/'missions/4A1/mun_lander_return.ks').read_text(),{})
    lat=57.65314548
    for mirror,used in ((1,23),(-1,23),(1,62)):
        env,orbit,count,trials=fixture(inclination=89.64375,parking_radius=211926.94,
                                       mirror=mirror,initial_phase=math.radians(lat),impact_height=3900)
        world=env['SHIP'].BODY
        up=orbit.ground(0)
        lng=math.degrees(math.atan2(up[1],up[0])+4498.3/world.RADIUS/math.cos(math.radians(lat)))
        def geo(la,lo):
            point=Geo(la,lo,world)
            point.TERRAINHEIGHT=3900
            return point
        orbit.target=geo(lat,lng).ALTITUDEPOSITION(0).NORMALIZED
        def contact(ut,retro,normal):
            return orbit(ut,retro,normal,elevation=3900)
        contact.postburn=orbit.postburn
        stack=dict(VALID=True,MASS=5.35,STAGE=3,RESERVE_ACC=18/3.43,
                   STAGES=KList([dict(THRUST=110.,EXHAUST=2780.,FUEL=.746,DROP=1.1745),
                                 dict(THRUST=18.,EXHAUST=3100.,FUEL=1.5,DROP=0.)]))
        nodes=staged_mun_stack(env,contact,geo,419.3,2400,stack,cfg)
        first=env['_targetGroundAngleAt'](.01)
        turn=env['_targetDeorbitWideSeed']
        def measured(ut,*args):
            if not args[-1]:return turn(ut,*args)
            assert abs(ut+orbit.period/4)<1 and count.value==0
            count.value=used
            return solver.impact(-616.125,7.46,-12.24*mirror,6657-15000,8)
        env.update(_targetDeorbitFixedPasses=lambda *a:PassList([first]),
                   _targetDeorbitWideSeed=measured,
                   landingSurfaceOffsetAt=lambda la,lo,t:geo(la,lo+t*360/world.ROTATIONPERIOD).ALTITUDEPOSITION(0))
        result=solver.planner_prefix(env,orbit.period,target_lat=lat,target_lng=lng)
        assert not nodes and count.value<=64
        if used==62:
            assert result is False and not env['acceptedSolution']
            assert all(abs(t['UT']+orbit.period*50/360)>1 for t in trials)
            continue
        assert abs(trials[0]['UT']+orbit.period*50/360)<1
        assert result is None and env['poweredAccepted'] and not env['widePreview']
        assert env['leadPolicy']['CAPTURE_DIST']<=750 and env['solved']['CROSS']<=2000
        assert -80<=env['solved']['NORMAL']*mirror<0 and env['windowsTried']==1
    print('PASS: 4A1 3.7 short quarter turn retries 50 degrees on the same pass with both normal signs and full powered validation, holding without trial room')


def check_c1_pass(lat, mirror, miss, elev, descending=False):
    phase=math.pi-math.radians(lat) if descending else math.radians(lat)
    env,orbit,count,trials=fixture(inclination=90.19532 if descending else 89.79716,
                                   parking_radius=214998.22 if descending else 214997,
                                   mirror=mirror,initial_phase=phase)
    world=env['SHIP'].BODY
    def geo(la,lo):
        point=Geo(la,lo,world)
        point.TERRAINHEIGHT=elev
        return point
    up=orbit.ground(0)
    lng=math.degrees(math.atan2(up[1],up[0])+miss/world.RADIUS/math.cos(math.radians(lat)))
    orbit.target=geo(lat,lng).ALTITUDEPOSITION(0).NORMALIZED
    nodes=c1_stack(env,orbit,geo,969.2 if descending else 975.8,2856.86 if descending else 2225)
    if descending:
        env['TARGET_DEORBIT_NORMAL_DV_CAP']=40  # archived profile
        env.update(landingSurfaceOffsetAt=lambda la,lo,t:geo(la,lo+t*360/world.ROTATIONPERIOD).ALTITUDEPOSITION(0))
        if mirror==1:
            # Model the approaching daylight half of each rotation. Let the
            # actual profile and ground-track survey choose the pass.
            env['TIME'].SECONDS=-96950
            env.update(landingLightActive=lambda:True,landingPlanningLight=lambda la,lo,t,*a:
                       dict(OK=abs((t+69492)%138984-69492)<20000,REASON='fixture',SUN=43,KERBIN=9))
        else:
            # Isolate the logged first pass with the opposite node convention.
            env.update(_targetDeorbitFixedPasses=lambda *a:
                       PassList([dict(UT=.01,ANGLE=math.degrees(miss/world.RADIUS))]))
    else:
        env.update(TARGET_DEORBIT_PASS_LOOKAHEAD_ROTATIONS=0,
                   _findDeorbitGeometryNode=lambda *a:dict(VALID=True,UT=-341,ANGLE=50,LAT=0,LNG=0))
    forecasts=[]
    original=env['landingDeorbitLeadPolicy']
    def record(nd,*args):
        policy=original(nd,*args)
        forecasts.append((nd,policy))
        return policy
    env['landingDeorbitLeadPolicy']=record
    result=solver.planner_prefix(env,orbit.period,target_lat=lat,target_lng=lng,target_pass=0 if descending else 1)
    assert result is None and env['poweredAccepted'] and not nodes
    assert count.value==len(trials)+len(forecasts)<=64
    (first,preview),(last,actual)=forecasts
    assert preview['REASON']=='range-preview' and not preview['VALID']
    assert first.retro==last.retro
    if descending and mirror==1:
        assert 137000<env['rankedPasses'][0]['UT']<138000
        assert env['rankedPasses'][0]['ANGLE']<1.2 and first.TIME>137000
    elif descending:
        assert abs(last.normal)==40
        assert abs(trials[0]['UT']+orbit.period/4)<1 and abs(trials[0]['NORMAL'])>20
        assert 250<last.TIME-first.TIME<450 and count.value<=24
    else:
        assert 120<last.TIME-first.TIME<220
    assert actual['VALID'] and actual['CAPTURE_DIST']<=750 and env['solved']['CROSS']<=2000
    if descending:assert all(abs(t["NORMAL"])<=40 for t in trials)
    elif miss>0:assert -40<=mirror*last.normal<-5
    else:assert first.normal==last.normal


def check_c112_wide_pass():
    # Boots 013/014, first descending pass. Rotate the longitude origin into the
    # fixture frame and approximate the 14.9 x 15.1 km parking orbit as circular.
    # Terrain heights are synthetic. Boot 014 measured the early range jump.
    epoch=7283672.0707553374
    pass_ut=7372222.41071293-epoch
    lat,lng=2.734403,-52.493985
    for mirror,far_height in ((1,None),(-1,None),(1,2540),(-1,0)):
        env,orbit,count,trials=fixture(inclination=90.45479,parking_radius=214994.57,
                                      mirror=mirror,initial_phase=math.radians(177.37016)
                                      -pass_ut*math.sqrt(6.5138398e10/214994.57**3))
        world=env['SHIP'].BODY
        def geo(la,lo):
            point=Geo(la,lo,world)
            point.TERRAINHEIGHT=4350
            return point
        orbit.target=geo(lat,lng).ALTITUDEPOSITION(0).NORMALIZED
        def contact(ut,retro,normal):
            # Boot 014 jumped from 54.364 km long to 3.091 km short.
            # Simulate first contact switching from flats to a near ridge.
            if far_height is None:
                height=2000 if normal*mirror>0 else 0
            elif ut>pass_ut-450:
                height=far_height
            else:
                height=2540 if retro<14.1 else 4640
            return orbit(ut,retro,normal,elevation=height)
        contact.postburn=orbit.postburn
        nodes=c1_stack(env,contact,geo,982.1,2869.78)
        env['TARGET_DEORBIT_NORMAL_DV_CAP']=40  # archived profile
        env['TIME'].SECONDS=(7283762 if far_height is None else 7289284)-epoch
        first=env['_targetGroundAngleAt'](pass_ut)
        assert abs(math.radians(first['ANGLE'])*world.RADIUS-10988)<5
        late=orbit(7372032.757-epoch,85.37,-40*mirror,elevation=2000)
        assert abs(late['CROSS']-2711)<20
        # A raised surface along the wrong branch shortens the ballistic
        # overshoot, so scoring total distance first picks the opposite turn.
        measure=env['_evalGeometricDeorbitNode']
        def terrain(ut,retro,la,lo,lead,aim,normal=0):
            row=measure(ut,retro,la,lo,lead,aim,normal)
            if row['VALID']:
                row.update(contact(ut,retro,normal))
                row['ERR']=row['DOWNFIELD']-aim
            return row
        env.update(_targetDeorbitFixedPasses=lambda *a:PassList([first]),
                   landingSurfaceOffsetAt=lambda la,lo,t:geo(la,lo+t*360/world.ROTATIONPERIOD).ALTITUDEPOSITION(0),
                   _evalGeometricDeorbitNode=terrain)
        result=solver.planner_prefix(env,orbit.period,target_lat=lat,target_lng=lng)
        wrong,right=sorted(trials[:2],key=lambda r:r['DOWNFIELD'])
        assert wrong['CROSS']>20000 and right['CROSS']<500
        assert trials[2]['NORMAL']==right['NORMAL'] and trials[2]['UT']==right['UT']
        assert result is None and env['poweredAccepted'] and not nodes
        assert env['leadPolicy']['CAPTURE_DIST']<=750 and env['solved']['CROSS']<=2000
        assert all(abs(t['NORMAL'])<=40 for t in trials) and count.value<=24
        if far_height is not None:
            assert abs(right['DOWNFIELD']-54364)<100 and right['CROSS']<30
            assert any(t['DOWNFIELD']<0 for t in trials) and env['widePreview']
            assert not any(10000<=t['DOWNFIELD']<=20000 for t in trials)
            assert env['poweredPass']==2 and count.value==len(trials)+2<=12
            assert env['solved']['NORMAL']*mirror<0 and env['solved']['UT']>right['UT']
            assert env['leadPolicy']['VALID'] and env['leadPolicy']['REASON']=='powered-range'
            assert not env['_targetDeorbitSolutionAccepted'](right,10000,20000)
    print('PASS: C1.12 keeps both normal conventions and validates powered capture across a terrain jump that skips the entire 10-20 km seed band')


def check_arch_alternate_pass():
    # C1.10 boot 024 and C1.12 boot 015. The closest pass failed the
    # sunlight window. Reconstruct the next pass in its own meridian,
    # with a synthetic ridge and the recorded C1.12 preview residual.
    for miss,lat,inc,radius in ((5656.7,2.74236,90.31317,214998.86),
                                 (11168.7,2.734403,90.45479,214994.57)):
        pass_ut=10000
        env,orbit,count,trials=fixture(inclination=inc,parking_radius=radius,
            initial_phase=math.pi-math.radians(lat)-pass_ut*math.sqrt(6.5138398e10/radius**3))
        world=env['SHIP'].BODY
        up=orbit.ground(pass_ut)
        lng=math.degrees(math.atan2(up[1],up[0])+miss/world.RADIUS/math.cos(math.radians(lat)))
        def geo(la,lo):
            point=Geo(la,lo,world)
            point.TERRAINHEIGHT=4350
            return point
        orbit.target=geo(lat,lng).ALTITUDEPOSITION(0).NORMALIZED
        def contact(ut,retro,normal):
            height=2540 if ut>pass_ut-450 or retro<14.1 else 4640
            return orbit(ut,retro,normal,elevation=height)
        contact.postburn=orbit.postburn
        nodes=c1_stack(env,contact,geo,982.1,2869.78)
        env['TIME'].SECONDS=50
        first=env['_targetGroundAngleAt'](pass_ut)
        measure=env['_evalGeometricDeorbitNode']
        def terrain(ut,retro,la,lo,lead,aim,normal=0):
            row=measure(ut,retro,la,lo,lead,aim,normal)
            if row['VALID']:
                row.update(contact(ut,retro,normal))
                row['ERR']=row['DOWNFIELD']-aim
            return row
        forecast=env['landingDeorbitLeadPolicy']
        predictions=[]
        def predict(nd,*args):
            predictions.append(nd)
            if len(predictions)==1 and miss>10000:
                return solver.Lex(VALID=False,REASON='range-preview',AIM=269197,MIN=268447,MAX=269947)
            return forecast(nd,*args)
        env.update(_targetDeorbitFixedPasses=lambda *a:PassList([first]),
                   landingSurfaceOffsetAt=lambda la,lo,t:geo(la,lo+t*360/world.ROTATIONPERIOD).ALTITUDEPOSITION(0),
                   landingDeorbitLeadPolicy=predict,_evalGeometricDeorbitNode=terrain)
        result=solver.planner_prefix(env,orbit.period,target_lat=lat,target_lng=lng)
        assert result is None and env['poweredAccepted'] and not nodes
        assert env['leadPolicy']['CAPTURE_DIST']<=750 and env['solved']['CROSS']<=2000
        assert count.value==len(trials)+len(predictions)<=16
        start,end=predictions
        assert abs(start.TIME-pass_ut+orbit.period/4)<1 and end.TIME>start.TIME
        speed=math.sqrt(world.MU/radius)
        assert abs(math.hypot(speed-start.retro,start.normal)-math.hypot(speed-end.retro,end.normal))<.001
        if miss>10000:
            assert 70<end.normal<=80 and 415<end.TIME-start.TIME<425
        else:
            assert 15<end.normal<40
    print('PASS: C1.10 and C1.12 alternate passes preserve orbital energy across the turn and validate powered capture')


def check_refined_powered_seeds():
    # Boot 017 recorded the first two footprints. Only the first burn UT
    # was logged. Other epochs and all powered responses are synthetic.
    cfg=solver.read_settings((ROOT/'missions/4A1/minmus_lander.ks').read_text(),{})
    for body,down,cross,used,preview in (
            ('Minmus',22613,45,29,False),('Minmus',22682,77,60,False),
            ('Minmus',40000,300,29,False),('Mun',25000,300,29,False),
            ('Minmus',40001,45,29,True),('Mun',25001,45,29,True)):
        env,orbit,count,_=fixture(body=='Mun',parking_radius=72555.52 if body=='Minmus' else 212000)
        env.update(cfg)
        env['TIME'].SECONDS=9740212
        pass_ut=9805453.179
        epoch=pass_ut-orbit.period/4+80.1
        footprint=solver.impact(epoch,10.65,-15.14,down-15000,cross)
        calls=[];nodes=[]
        def refined(ut,pass_time,lat,lng,lead,aim,lo,hi,*args):
            assert (aim,lo,hi)==(15000,10000,40000 if body=='Minmus' else 25000)
            assert abs(ut-epoch)>80 and not calls
            count.value=used
            return footprint.copy()
        def plan(ut,*args):
            nodes.append(ut)
            return ut
        def forecast(ut,lat,lng,aim,measured):
            assert ut==epoch and measured==down
            calls.append(ut)
            return solver.Lex(VALID=False,REASON='approach-reserve')
        env.update(_targetDeorbitFixedPasses=lambda *a:PassList([dict(UT=pass_ut,ANGLE=6)]),
                   _targetDeorbitWideSeed=refined,landingBrakeStack=lambda:dict(VALID=True),
                   landingTerrainGrade=lambda *a:0,TAN=lambda a:math.tan(math.radians(a)),
                   _planRetroNode=plan,fixture_remove_probe=nodes.remove,
                   _readGeometricDeorbitNode=lambda *a:footprint.copy(),landingDeorbitLeadPolicy=forecast)
        result=solver.planner_prefix(env,orbit.period,target_lat=6.48344,target_lng=-66.71179)
        assert calls==[epoch] and count.value==used+1 and env['widePreview']==preview
        assert result is False and not nodes and not env['poweredAccepted']
        assert abs(env['previewLead']-((pass_ut-epoch) if preview else 0))<.01
    print('PASS: 3.9 refined footprints and both powered band edges reach fresh forecasts, failed reserves hold without a node')


def check_refined_turn_leverage():
    env,orbit,count,_=fixture(False,parking_radius=72555.52)
    env['SHIP'].ORBIT=NS(PERIOD=orbit.period)
    env.update(TARGET_DEORBIT_NORMAL_DV_CAP=110,_targetDeorbitLightAccepted=lambda *a:True)
    shift=100
    lead=650.45
    distance=shift*2*math.pi*60000/orbit.period
    base=solver.impact(9804802.727,10.65,-15.14,40001-15000,45)
    base['ERR']=-distance
    aim=base['DOWNFIELD']+distance
    def centered(ut,r,la,lo,t,a,n):
        hit=solver.impact(ut,r,n,a-15000,0)
        hit['ERR']=0
        return hit
    env['_evalGeometricDeorbitNode']=centered
    move=lambda lead:env['_targetDeorbitTimeShift'](base,6.48,-66.71,120,aim,lead)
    adjusted=move(lead)
    assert abs(adjusted['UT']-base['UT']-shift)<.01
    rate=2*math.pi/orbit.period
    assert abs(adjusted['NORMAL']*math.sin(rate*(lead-shift))-base['NORMAL']*math.sin(rate*lead))<1e-6
    assert move(shift-1)==base and move(orbit.period/2)==base
    print('PASS: timing correction uses the refined arc and cannot shift beyond the selected pass')


def check_wide_preview_guards():
    env,_,count,trials=fixture()
    env.update(fleet.profile('mun_lander_return'))
    env['SHIP'].ORBIT=NS(ECCENTRICITY=.0003)
    env['_targetDeorbitCrossAuthority']=lambda _:2000
    preview=env['_targetWidePreview']
    seed=solver.impact(7371608.9,13.68,-29.51,54364-15000,20)
    assert preview(seed,10000,20000)
    for changes in (dict(CROSS=251),dict(DOWNFIELD=-3091),dict(DOWNFIELD=320000),
                    dict(DOWNFIELD=float('nan')),dict(NORMAL=env['TARGET_DEORBIT_NORMAL_DV_CAP']+1),dict(DV=2000),
                    dict(HAS_IMPACT=False),dict(VALID=False)):
        assert not preview({**seed,**changes},10000,20000),changes
    for key,value in (('LANDING_POWERED_LEAD',0),('LANDING_FLEXIBLE_SITE',1),
                      ('TARGET_DEORBIT_RESERVE_DV',0),('DEORBIT_MIN_FPA',25)):
        old=env[key]
        env[key]=value
        assert not preview(seed,10000,20000),key
        env[key]=old
    assert not trials and count.value==0
    print('PASS: only a well-aligned, bounded powered overshoot can request a wide preview, with no burn or legacy change')


def check_arch_late_seed():
    # C1.10 boot 014 through the first preview. Subsequent node responses
    # use the saved orbit circularized at its SMA and synthetic level terrain.
    epoch=7190102.10753
    lat=2.23322288568
    for used in (50,59,60):
        env,orbit,count,trials=fixture(inclination=90.313168,parking_radius=214998.863,
                                      initial_phase=math.radians(134.82897245)+.675798117)
        up=orbit.ground(0)
        lng=81.43077821-72.72740112+math.degrees(math.atan2(up[1],up[0]))
        def geo(la,lo):
            point=Geo(la,lo,env['SHIP'].BODY)
            point.TERRAINHEIGHT=4300
            return point
        orbit.target=geo(lat,lng).ALTITUDEPOSITION(0).NORMALIZED
        nodes=c1_stack(env,orbit,geo,976.4,2856.86)
        seed=solver.impact(7324816.62092741-epoch,43.854813284,-40/3,18532-15000,-1687)
        def solve(*args):
            count.value=used
            return seed
        read=env['_readGeometricDeorbitNode']
        forecast=env['landingDeorbitLeadPolicy']
        policies=[]
        def predict(nd,*args):
            if not policies:
                policy=solver.Lex(VALID=False,REASON='range-preview',AIM=103046,MIN=102296,MAX=103796)
            else:
                policy=forecast(nd,*args)
            policies.append(policy)
            return policy
        env.update(_solveGeometricDeorbitDv=solve,landingDeorbitLeadPolicy=predict,
                   _readGeometricDeorbitNode=lambda nd,*a:read(nd,*a) if policies else seed.copy())
        result=solver.planner_prefix(env,orbit.period,target_pass=7325113.68456-epoch,target_lat=lat,target_lng=lng)
        assert count.value==used+len(trials)+len(policies)<=64 and not nodes
        if used==60:
            assert result is False and not env['poweredAccepted'] and not trials and len(policies)==1
            continue
        solved=env['solved']
        assert result is None and env['poweredAccepted'] and count.value==used+5
        assert 164<solved['UT']-seed['UT']<166 and solved['RETRO']==seed['RETRO']
        assert -40<=solved['NORMAL']<-30 and solved['CROSS']<=2000
        assert len(policies)==2 and policies[1]['VALID'] and policies[1]['CAPTURE_DIST']<=750
    print('PASS: C1.10 Mun Arch preview shifts 165 s and validates the changed node at 55/64 or 64/64, holds without forecast space')


def check_timing_refusals():
    from check_deorbit_direct import Flag
    for fault in ('no-impact','no-response','normal-cap','cross','fuel','angle','light','worse','abort','late'):
        def measured(ut,retro,normal):
            cross=3000+normal*200
            if fault=='no-response':cross=3000
            if fault=='cross' and normal<0:cross=2200
            if fault=='abort':env['ABORT'].value=True
            if fault=='late':env['TIME'].SECONDS=ut-100
            return solver.impact(ut,retro,normal,-5000 if fault=='worse' else 79200,cross,fault!='no-impact')
        env,count,trials=solver.environment(measured,cap=10 if fault=='normal-cap' else 40)
        env['SHIP'].BODY=NS(RADIUS=200000)
        env['SHIP'].ORBIT=NS(PERIOD=2454)
        env.update(ABORT=Flag(),CONSTANT=NS(PI=math.pi),DEORBIT_MIN_FPA=25 if fault=='angle' else 0,
                   _targetDeorbitLightAccepted=lambda *a:fault!='light')
        if fault=='fuel':env['SHIP'].DELTAV.VACUUM=32
        base=solver.impact(1000,30,0,12379-15000,679)
        base['ERR']=-81731
        before=base.copy()
        result=env['_targetDeorbitTimeShift'](base,33.48,30.29,120,94110,0)
        assert result==base==before and 1<=count.value<=3,fault
    print('PASS: invalid timing proposals preserve the original seed under geometry, budget, light, lead and abort guards')


def check_daylight_turn():
    # Lander2 UT5827431, circularized at the saved SMA. Rotate longitude into
    # the fixture's LAN frame. Reconstruct circular ephemerides from the
    # first measured rising Sun / Kerbin elevations, with no latitude drift.
    from check_landing_light import hierarchy_environment
    lat,lng=12.16655,-45.22197-120.10433
    def phase(elev,period):
        hour_angle=-math.degrees(math.acos(math.sin(math.radians(elev))/math.cos(math.radians(lat))))
        return hour_angle-360*(5845618-5827431)*(1/40400-1/period)
    sun=phase(-60.36,9203545)
    kerbin=phase(25.18,1077310)
    light,_=hierarchy_environment(moon_name='Minmus',moon_phase=sun-kerbin-180)
    for mirror in (-1,1):
        env,oracle,count,trials=fixture(False,parking_radius=75142.23,initial_phase=math.radians(46.596),
                                         inclination=90.25489,mirror=mirror)
        world=env['SHIP'].BODY
        def geo(la,lo):
            point=Geo(la,lo,world)
            point.TERRAINHEIGHT=0
            return point
        oracle.target=geo(lat,lng).ALTITUDEPOSITION(0).NORMALIZED
        env['TIME'].SECONDS=0
        cfg=fleet.profile('minmus_lander' if mirror==1 else 'minmus_contract_lander_return')
        for key in ('TARGET_DEORBIT_PASS_LOOKAHEAD_ROTATIONS','TARGET_DEORBIT_RESERVE_DV',
                    'TARGET_DEORBIT_NORMAL_DV_CAP'):
            env[key]=cfg[key]
        for key in ('LANDING_LIGHT_MODE','LANDING_SUN_MIN_ELEV','LANDING_REQUIRE_KERBIN','LANDING_KERBIN_MIN_ELEV'):
            light[key]=cfg[key]
        checks=[]
        def visibility(la,lo,t,window=False):
            assert (la,lo)==(lat,lng)
            if window:checks.append(t)
            return light['landingPlanningLight'](la,lo-lng+sun,t+light['TIME'].SECONDS,window)
        for ut,reason in [(5845618,'sun-below-margin'),(5885660,'sun-below-margin'),(5865431,'kerbin-below-margin')]:
            assert visibility(lat,lng,ut-5827431)['REASON']==reason
        env.update(landingLightActive=light['landingLightActive'],landingPlanningLight=visibility,
                   landingSurfaceOffsetAt=lambda la,lo,t:light['landingSurfaceOffsetAt'](la,lo,t+light['TIME'].SECONDS))
        env['fixture_geo']=geo
        nodes,lead=staged_forecast(env,oracle,geo)
        result=solver.planner_prefix(env,oracle.period,target_lat=lat,target_lng=lng)
        solved=env['solved']
        assert env['acceptedSolution'] and count.value<=64,(result,solved,count.value,env['rankedPasses'])
        assert env['poweredAccepted'] and not nodes and env['leadPolicy']['CAPTURE_DIST']<=750
        assert abs(env['rankedPasses'][0]['UT']-74957)<4
        assert abs(env['rankedPasses'][0]['UT']-solved['UT']-oracle.period/4)<1
        assert 75<abs(solved['NORMAL'])<90 and 85<solved['DV']<100,solved
        assert 10000<=solved['DOWNFIELD']<=20000 and solved['CROSS']<=env['_targetDeorbitCrossAuthority'](solved),solved
        assert checks and abs(checks[-1]-solved['UT']-solved['TTI'])<.01
        assert visibility(lat,lng,checks[-1],True)['OK']
        # Even with ample total fuel, unused transfer propellant cannot
        # substitute for reserves on the stage that will finish landing.
        lead['landingPredictBrake']=lambda *args:dict(VALID=True,STAGES_USED=2,MASS=1.5,FUEL_LEFT=.01,IMPULSE=200)
        pe,ap=oracle.postburn(solved['UT'],solved['RETRO'],solved['NORMAL']).apses
        node=NS(TIME=solved['UT'],DELTAV=NS(MAG=solved['DV']),ORBIT=NS(PERIAPSIS=pe,APOAPSIS=ap))
        assert lead['landingDeorbitLeadPolicy'](node,lat,lng)['REASON']=='approach-reserve'
        assert all(abs(t['NORMAL'])<=110 for t in trials)
        assert env['leadPolicy']['CAPTURE_DIST']<50,env['leadPolicy']
        lead['landingPredictBrake']=lambda *args:dict(VALID=True,STAGES_USED=1)
        assert lead['landingDeorbitLeadPolicy'](node,lat,lng)['REASON']=='unconfirmed-retained-stage'
        check=env['_targetDeorbitRejection']
        env['TARGET_DEORBIT_NORMAL_DV_CAP']=20
        assert check(solved,10000,20000)=='normal-cap'
        env['TARGET_DEORBIT_NORMAL_DV_CAP']=110
        env['STAGE'].DELTAV.VACUUM=90
        assert check(solved,10000,20000)=='fuel'
        env['STAGE'].DELTAV.VACUUM=1040
        env['SHIP'].DELTAV.VACUUM=780
        assert check(solved,10000,20000)=='fuel'
    print('PASS: Lander2 circularized polar reconstruction selects a daylight pass outside the eight closest, solves both normal signs in %d trials, and rejects old cap or insufficient stage/reserve'%count.value)


def check_no_release_tag():
    env,oracle,count,_=fixture(False)
    env.update(TARGET_DEORBIT_RESERVE_DV=700,LANDING_POWERED_LEAD=1,
               landingBrakeStack=lambda:dict(VALID=False,REASON='release-tag-unavailable'))
    assert solver.planner_prefix(env,oracle.period) is False
    assert count.value==0 and 'rankedPasses' not in env
    print('PASS: an unsupported release stack holds before the pass survey or trial nodes')


def check_forecast_bounds_and_cancel():
    env,oracle,count,_=fixture()
    earliest=env['TIME'].SECONDS+1000
    calls=[]
    original=env['_targetGroundAngleAt']
    env['_targetGroundAngleAt']=lambda ut,*args:calls.append(ut) or original(ut,*args)
    passes=env['_targetDeorbitFixedPasses'](44.593,-24.926,earliest,oracle.period,8)
    assert len(passes)==8 and count.value==0
    assert all(passes[i]['ANGLE']<=passes[i+1]['ANGLE'] for i in range(len(passes)-1))
    assert all(earliest<=item['UT']<=earliest+138984 for item in passes)
    assert len(calls)<7000
    assert all(original(item['UT']-1)['ANGLE']>=item['ANGLE']-1e-6 and
               original(item['UT']+1)['ANGLE']>=item['ANGLE']-1e-6 for item in passes)
    env,oracle,count,_=fixture()
    env['ABORT']=True
    assert not env['_targetDeorbitFixedPasses'](44.593,-24.926,1000,oracle.period,8)
    assert count.value==0
    print('PASS: bounded geometry-only ranking keeps eight local minima, orders by miss, refines their times, creates no trial nodes and honors cancellation')


def check_ranked_pass_windows():
    env,count,calls=solver.search_fixture(reachable_window=20)
    env['LIST']=lambda *xs:PassList(xs)
    env['SHIP'].STATUS='ORBITING'
    env['SHIP'].PERIAPSIS=15000
    env['TARGET_DEORBIT_PASS_LOOKAHEAD_ROTATIONS']=1
    env['_targetDeorbitFixedPasses']=lambda *args:PassList((dict(UT=21200,ANGLE=.1),dict(UT=31200,ANGLE=.2)))
    solver.planner_prefix(env)
    assert env['acceptedSolution'] and calls==[20] and count.value==6
    assert env['window_']['START']==20700 and env['window_']['END']==21200
    assert env['windowsTried']==1
    # Automatic sites keep their own pass context; never replace the picker.
    env,count,_=solver.search_fixture(reachable_window=2)
    env['TARGET_DEORBIT_PASS_LOOKAHEAD_ROTATIONS']=1
    def forbidden(*args):raise AssertionError('automatic pass was resurveyed')
    env['_targetDeorbitFixedPasses']=forbidden
    solver.planner_prefix(env,target_pass=2800)
    assert env['acceptedSolution']
    print('PASS: the ranked epoch, not its rank number, anchors each approach window; picker-provided pass context bypasses the fixed-site survey')


def check_range_seed_limits():
    for scenario in ('short-budget','invalid-probe','invalid-step','worse-step','fuel-cap','in-band','abort'):
        def response(ut,retro,normal):
            if scenario=='invalid-probe' and retro==16:return solver.impact(ut,retro,normal,0,0,False)
            if scenario=='invalid-step' and retro>16:return solver.impact(ut,retro,normal,0,0,False)
            # A locally favorable derivative followed by a worse large step.
            error=50000-1000*(retro-15)
            if scenario=='worse-step' and retro>16:error=100000
            return solver.impact(ut,retro,normal,error,2000)
        env,count,trials=solver.environment(response,budget=1 if scenario=='short-budget' else 64)
        base=solver.impact(1000,15,2,0 if scenario=='in-band' else 50000,2000)
        env['ABORT']=scenario=='abort'
        result=env['_targetDeorbitRangeSeed'](base,19,129,120,15000,10000,20000,2,
                                             20 if scenario=='fuel-cap' else 120)
        assert count.value<=12 and result['NORMAL']==2 and result['UT']==1000
        assert abs(result['ERR'])<=abs(base['ERR'])
        assert not env['_targetDeorbitSolutionAccepted'](result,10000,20000)
        if scenario in ('short-budget','in-band','abort'):assert not trials
        if scenario=='fuel-cap':assert result['RETRO']<=20
    print('PASS: range preconditioning retains valid predictions on invalid/worse probes, observes fuel/trial/abort bounds and cannot approve an excessive cross-track miss')


def check_long_coast_admission():
    # Exercise real executor coast code; stop before attitude/burn control,
    # which has its own physical cutoff and attached-node fixture.
    source=function_body((ROOT/'lib/deorbit_burn.ks').read_text(),'executeDeorbitNode')
    source=source.split('    SET SAS TO FALSE.',1)[0]
    source=re.sub(r'PRINT "[^"]*"\.', '', source)
    source=re.sub(r'WAIT UNTIL (.*?)\.(?=\s*\n)',r'UNTIL \1 { WAIT 0.02. }',source,flags=re.S)
    for scenario in ('ike-charged','ike-low','accepted','rewarp','late-warp','warp-abort','refined','refine-too-late','final-geometry','final-light','geometry-rejected','light-changed','cache-lost','abort','body-changed','removed','unhealthy','expired','no-owned-alarm','reloaded','edited'):
        events=[]
        node=NS(TIME=100000,DELTAV=NS(MAG=10),RADIALOUT=0,NORMAL=0,PROGRADE=-10)
        ship=NS(BODY=NS(NAME='Mun'),MASS=1,AVAILABLETHRUST=10,CONTROL=NS(PILOTMAINTHROTTLE=.2))
        env=dict(nd=node,targetLat=44.593,targetLng=-24.926,TIME=NS(SECONDS=0),SHIP=ship,
                 KUNIVERSE=NS(TIMEWARP=NS(ISSETTLED=True)),ABORT=False,HASNODE=True,ROUND=round,
                 vesselNeedsStage=lambda:False,
                 maneuverEnsureBurnAlarm=lambda *args:events.append(('alarm',args)) or ('' if scenario=='no-owned-alarm' else 'burn-alarm'),
                 vesselLandingCleanup=lambda:events.append(('cutoff',)) or True,
                 vesselLandingPrepareRoles=lambda:True,
                 DELETEALARM=lambda alarm:events.append(('delete',alarm)),
                 solarCoastCanWarp=lambda *args:True,
                 coastHealthCheck=lambda *args:scenario!='unhealthy',
                 fixture_lock=lambda statement:events.append(('lock',statement)))
        def light(nd,lat,lng):
            events.append(('light',lat,lng))
            return (scenario!='light-changed' or env['TIME'].SECONDS==0) and (scenario!='final-light' or len([e for e in events if e[0]=='light'])<3)
        def solar(label,orient,health,deadline):
            events.append(('solar',deadline))
            assert orient and health and deadline==99699.5
            # Advance most of this synthetic long coast without thousands of
            # identical clock ticks. The actual final poll loop still executes.
            env['TIME'].SECONDS=deadline-20
            if scenario=='abort':env['ABORT']=True
            if scenario=='body-changed':ship.BODY='Kerbin'
            if scenario=='removed':env['HASNODE']=False
            if scenario in ('reloaded','edited'):
                env['NEXTNODE']=NS(**vars(node))
                if scenario=='edited':env['NEXTNODE'].RADIALOUT=1
            return 1
        def warp(deadline,*args):
            events.append(('warp',deadline))
            return False  # KAC is not the script's continuation mechanism.
        def tick(ref,deadline):
            events.append(('tick',deadline))
            return ref
        clock=env['KUNIVERSE'].TIMEWARP
        clock.CANCELWARP=lambda:events.append(('cancel',))
        def wait(dt):
            env['TIME'].SECONDS+=dt
            if scenario=='expired':node.TIME=env['TIME'].SECONDS
            # 4A1 UT 8003740.5. A second Warp To is running when the
            # final poll wakes 87 s from ignition, after the KAC stop.
            if scenario in ('rewarp','late-warp','warp-abort'):
                if not clock.ISSETTLED and ('cancel',) in events:
                    assert env['WARP']==0
                    if scenario=='late-warp':env['TIME'].SECONDS=node.TIME-4
                    if scenario=='warp-abort':env['ABORT']=True
                    clock.ISSETTLED=True
                elif env['TIME'].SECONDS>=99909 and ('cancel',) not in events:
                    env['TIME'].SECONDS=99912.5
                    env['WARP']=3
                    clock.ISSETTLED=False
        def admission(nd,lat,lng):
            assert env['WARP']==0 and clock.ISSETTLED
            assert nd is env['NEXTNODE']
            events.append(('geometry',lat,lng))
            if scenario=='refined':
                node.DELTAV.MAG=22
                node.PROGRADE=-22
            if scenario=='refine-too-late':env['TIME'].SECONDS=node.TIME-4
            return scenario!='geometry-rejected' and (scenario!='final-geometry' or len([e for e in events if e[0]=='geometry'])<2)
        env.update(landingLightNodeAllowed=light,enterSolarCoast=solar,coastAutoWarp=warp,
                   trySolarHoldTick=tick,fixture_wait=wait,beforeBurn=NS(CALL=admission))
        if scenario.startswith('ike-'):
            ship.BODY.NAME='Ike'
            env.update(stateGet=dict(mission_id='ike_lander_ops').get,SOLAR_HOLD_EC=.75,
                       shipPowerFraction=lambda:.75 if scenario=='ike-charged' else .74)
        deorbit_node_helpers(env,node)
        result=run(source,env)
        accepted=scenario in ('ike-charged','accepted','rewarp','refined','cache-lost','unhealthy','no-owned-alarm','reloaded')
        assert result is (None if accepted else False),(scenario,result)
        names=[event[0] for event in events]
        assert names.index('alarm')<names.index('solar')
        assert ('warp' in names)==(scenario not in ('abort','body-changed','removed','unhealthy','no-owned-alarm'))
        if accepted:
            assert names.count('tick')>=2 and names.count('light')==3 and names.count('geometry')==2
            expected={'refined':99908.9,'rewarp':99912.52}.get(scenario,99909.5)
            assert abs(env['TIME'].SECONDS-expected)<1e-5 and 'cutoff' not in names
            if scenario=='rewarp':assert names.count('cancel')==1 and names[-1]=='geometry'
        else:
            assert 'cutoff' in names and ('delete','burn-alarm') in events
        assert all(evaluate(event[1].split(' TO ',1)[1],env)==0
                   for event in events if event[0]=='lock')
        assert node.DELTAV.MAG==(22 if scenario=='refined' else 10) and ship.CONTROL.PILOTMAINTHROTTLE==0
        if scenario=='refined':
            assert env['burnDV']==22 and env['burnTime']==2.2 and env['startTime']==99998.9
    print('PASS: distant deorbit coasts install KAC before solar, keep polling, revalidate geometry/light, skip unhealthy warp, refresh burn timing after refinement and refuse ignition after abort, body change, node removal, expiry or exhausted alignment time')


if __name__=='__main__':
    check_ike_sun_ranking()
    check_ike_powered_pass()
    check_missed_polar_pass()
    check_minmus_waypoint_horizon()
    check_no_release_tag()
    check_c1_timing()
    check_short_quarter_turn()
    check_arch_pass()
    check_c112_wide_pass()
    check_arch_alternate_pass()
    check_refined_powered_seeds()
    check_refined_turn_leverage()
    check_wide_preview_guards()
    check_arch_late_seed()
    check_timing_refusals()
    check_daylight_turn()
    check_forecast_bounds_and_cancel()
    check_ranked_pass_windows()
    check_range_seed_limits()
    check_long_coast_admission()
