"""Source-executed comparison against Lander2's parking elements, flat terrain."""
import math
import re
from types import SimpleNamespace as NS

import numpy as np

import check_landing_guidance as ks
from check_codebase import ROOT, mask, command_entrypoint_errors
from check_deorbit_geometry import Vec, Geo, cross
from check_deorbit_solver import Lex
from check_deorbit_disk import Text
from check_landing_range import lead_environment
from check_runtime_contracts import KList
from check_departure_timing import basis

SOURCE = (ROOT/'cmd/deorbitcompare.ks').read_text()
# Adapt the delegate, strings and Lexicon suffix for the fixture interpreter.
ks.SOURCES += '\n'+SOURCE.replace('_dcCoastSample@','samplerRef').replace('PRINT "Forecasting "+trial["LABEL"]+" braking and terrain...".','').replace('"alt"+count','Text("alt")+count').replace(
    '"STATS deorbitcompare "+trial','Text("STATS deorbitcompare ")+trial').replace(
    '"Search ends at UT "+ROUND','Text("Search ends at UT ")+ROUND').replace(
    '"#"+rank','Text("#")+rank').replace('trial:REMOVE("DONE")','trial:pop("DONE")').replace(
    '+" brakeDv="+ROUND','+Text(" brakeDv=")+ROUND').replace('+" sunMin="+trial','+Text(" sunMin=")+trial')


def fixture():
    env, _, _ = lead_environment()
    for name in re.findall(r'LOCAL FUNCTION (\w+)', SOURCE)+['deorbitTurnEstimate','lmReleaseBrakeEnvelope','lmReleaseDriftLead']:
        env[name] = lambda *args, name=name: ks.call(name, env, *args)
    env['samplerRef'] = NS(CALL=env['_dcCoastSample'])
    ship = env['SHIP']
    world = ship.BODY
    world.MU, world.RADIUS, world.ROTATIONPERIOD = 1765800026.31247, 60000., 40400.
    def geo(lat, lng):
        point = Geo(lat, lng, world)
        point.TERRAINHEIGHT = 2513.
        return point
    world.GEOPOSITIONOF = lambda p: geo(math.degrees(math.asin(p[2]/p.MAG)),math.degrees(math.atan2(p[1],p[0])))
    env.update(LATLNG=geo, VCRS=cross, MOD=lambda x,y:x%y, LANDING_RELEASE_AFTER_BRAKE=1,
               TARGET_DEORBIT_RESERVE_DV=700, TARGET_DEORBIT_NORMAL_DV_CAP=110, DEORBIT_MIN_FPA=0,
               TARGET_DEORBIT_PASS_LOOKAHEAD_ROTATIONS=2, TARGET_DEORBIT_SCAN_ORBITS=8,
               TARGET_DEORBIT_MIN_LEAD=120, LANDING_FLEXIBLE_SITE=0,
               VANG=lambda a,b:math.degrees(math.acos(np.clip(a.NORMALIZED@b.NORMALIZED,-1,1))))
    now, epoch = 5905150.10856577, 5881668.120623772
    a, e = 75142.65200011448, .00062217821507
    rate = math.sqrt(world.MU/a**3)
    axes = basis(90.2556676412, 77.7107709964-290.147577426, 22.35787450133)
    mean = 4.254977549514675+rate*(now-epoch)
    anomaly = mean
    for _ in range(6):
        anomaly = mean+e*math.sin(anomaly)
    x,y,b = math.cos(anomaly),math.sin(anomaly),math.sqrt(1-e*e)
    pos = Vec(a*np.array([x-e,b*y])@axes)
    vel = Vec(a*rate/(1-e*x)*np.array([-y,b*x])@axes)
    stack = Lex(VALID=True,MASS=2.960392,RESERVE_ACC=3.37,STAGE=1,STAGES=KList([
        dict(THRUST=55,EXHAUST=2892.9618,FUEL=.935677,DROP=.83825),
        dict(THRUST=4,EXHAUST=2843.9285,FUEL=.36,DROP=0)]))
    lat,lng = .2213653757,-47.220080725
    node = NS(TIME=5944847.18391743,PROGRADE=-15.57533,NORMAL=-34.82492,RADIALOUT=0,DELTAV=NS(MAG=38.14924))
    ctx = Lex(PARK=env['_dcOrbit'](now,pos,vel),NOW=now,PERIOD=2*math.pi/rate,
              SITE=geo(lat,lng).ALTITUDEPOSITION(2513),LAT=lat,LNG=lng,ELEV=2513,
              OMEGA=env['landingRotationVector'](),HULL=5.11,MASS=stack['MASS'],STACK=stack,
              RESERVE_ACC=3.37,STAGE_DV=1099,BUDGET=1098,AVAILABLE=2150,TOL=750,
              SHIP=ship,BODY=world,NODE=node,UT=node.TIME,PRO=node.PROGRADE,NORMAL=node.NORMAL,
              RAD=0,STAGE=1,STOP=now+180,WALL=240,ARRIVE=5945656)
    env['TIME'].SECONDS=now
    ship.STATUS='ORBITING'
    ship.THRUST=0
    ship.CONTROL=NS(MAINTHROTTLE=0,PILOTMAINTHROTTLE=0)
    env.update(STAGE=NS(NUMBER=1),WARP=0,KUNIVERSE=NS(TIMEWARP=NS(ISSETTLED=True),ACTIVEVESSEL=ship,REALTIME=0),
               HASNODE=True,ALLNODES=KList([node]),NEXTNODE=node,HOMECONNECTION=NS(ISCONNECTED=True))
    return env,ctx


def check_comparison():
    env,ctx=fixture()
    t=5945617.16
    assert abs(env['_dcMiss'](ctx,t)*math.pi/3-14.898)<.01
    trial=env['_dcCandidate'](ctx,t)
    assert abs(trial['DV']-38.15)<.05 and abs(trial['LATERAL']-34.82)<.05,trial
    print('PASS: Lander2 boot 045 reconstructed from saved elements, including the 34.82 m/s lateral turn')
    result=env['_dcForecast'](ctx,trial)
    assert result=="estimated", (result,trial)
    print(f'PASS: two-stage comparison estimates {trial["TOTAL"]:.1f} m/s through handoff against 232.75 logged')
    assert trial['MISS']<150 and abs(trial['TOTAL']-232.75)<4 and trial['RETAIN']>700
    assert trial['CLEAR']>100 and trial['COAST']>100


def check_lander7_ridge():
    # Boot 031 ignition at t=0. Local tangent approximation and a synthetic
    # ridge matching the logged clearances, not a reconstructed terrain mesh.
    env,ctx=fixture()
    ship=env['SHIP']
    stack=ctx['STACK']
    stack.update(MASS=2.974618,RESERVE_ACC=3.37136)
    stack['STAGES'][0]['FUEL']=.949903
    ship.MASS=stack['MASS']
    ship.DELTAV=NS(VACUUM=2151.73)
    ctx.update(UT=-675,ARRIVE=151,LAT=0,LNG=0,ELEV=0,HULL=5,MASS=ship.MASS,
               STAGE_DV=1112.9,RESERVE_ACC=stack['RESERVE_ACC'])
    ctx['NODE'].TIME=ctx['UT']
    env.update(TARGET_DEORBIT_RESERVE_DV=900,landingBrakeStack=lambda:stack,
               vesselLandingReserveAcc=lambda:3.37136,vesselLandingBrakeStageDv=lambda:1112.9)
    env['TIME'].SECONDS=-1000
    env['ADDONS'].TR.TIMETILLIMPACT=1151
    def position(t):
        angle=(153*t-10303)/60000
        return Vec((math.cos(angle),math.sin(angle),0))*(64282-27.2*t)
    def geo(lat,lng):
        point=Geo(lat,lng,ship.BODY)
        t=(math.radians(lng)*60000+10303)/153
        point.TERRAINHEIGHT=max(0,min(3389+79*t,3389,3389-400*(t-5)))
        return point
    def ground(pos):
        return geo(0,math.degrees(math.atan2(pos[1],pos[0])))
    ship.BODY.GEOPOSITIONOF=ground
    env.update(LATLNG=geo,lmGroundGeoAt=lambda t:ground(position(t)),lmGroundPositionAt=position,
               lmGroundVelocityAt=lambda t:(position(t)-position(t-.5))/.5)
    env['ADDONS'].TR.IMPACTPOS=ground(position(151))
    trial=Lex(UT=-675,ARRIVE=151,PATH=0,DV=0)
    def gate(t):
        sample=env['_dcSample'](ctx,trial,t)
        return env['landingLeadGate'](sample,0,0,0,55/ship.MASS,3.37136,1112.9,
                                      ship.BODY.MU/60000**2,3,stack)
    assert not gate(-9) and gate(0) and not gate(15)
    lo,hi=-674,151
    for _ in range(12):
        mid=(lo+hi)/2
        if gate(mid): hi=mid
        else: lo=mid
    assert hi>50
    # This synthetic constant-descent path is not a Kepler ellipse.
    sample=env['_landingLeadStateAt']
    env['_landingLeadStateAt']=lambda ut,elev,hull,apses:sample(ut,elev,hull)
    policy=env['landingDeorbitLeadPolicy'](NS(TIME=-675,DELTAV=NS(MAG=0),ORBIT=NS(PERIAPSIS=-100,APOAPSIS=25000)),0,0)
    assert policy['VALID'] and -1<policy['IGNITION_UT']<0,policy
    assert policy['CAPTURE_DIST']>9000 and env['landingPoweredFootprintReason'](policy)=='powered-footprint-distance'
    assert env['_dcForecast'](ctx,trial)=='approach-miss' and trial['MISS']>9000,trial
    print(f"PASS: Lander7 ridge brackets ignition at {policy['IGNITION_UT']:.2f}s vs {hi:.1f}s, "
          f"both forecasts reject a {trial['MISS']:.0f}m shortfall")


def check_ranking():
    env,ctx=fixture()
    rows=[]
    # Independent circular ephemerides for the fixed Minmus site.
    def light(lat,lng,t,*args):
        moon=47e6*np.array([math.cos(.9+math.sqrt(3.5316e12/47e6**3)*t),
                           math.sin(.9+math.sqrt(3.5316e12/47e6**3)*t)])@basis(6,78,38)
        angle=3.14+2*math.pi*t/9203545
        home=13599840256*np.array([math.cos(angle),math.sin(angle),0])
        site=60000*basis(0,290.147577426+lng+360*(t-ctx["NOW"])/40400,0)[0]*math.cos(math.radians(lat))
        site[2]+=60000*math.sin(math.radians(lat))
        def elevation(pos):
            return math.degrees(math.asin((pos-site)@site/60000/np.linalg.norm(pos-site)))
        sun,kerbin=elevation(-home-moon),elevation(-moon)
        reason='dark' if sun<5 else 'radio' if kerbin<15 else 'ok'
        return Lex(OK=reason=='ok',REASON=reason,SUN=sun,KERBIN=kerbin)
    def window(lat,lng,t,_):
        samples=[light(lat,lng,t+offset) for offset in [0,-300,300,-150,150]]
        return next((s for s in samples if not s['OK']),samples[0])
    env.update(Text=Text,ROUND=round,diagnosticArchiveLine=lambda report,line:rows.append(line),
               landingLightAt=light,landingPlanningLight=window,LANDING_KERBIN_MIN_ELEV=15,
               SUN=1,landingBodyOffsetAt=lambda *_:Vec((0,0,0)),_landingSunClear=lambda *_:True,
               landingSurfaceOffsetAt=lambda *_:ctx['SITE'])
    ctx['REPORT']=Lex()
    retained=env['_dcCandidate'](ctx,5945617.16)
    def sample(t):return env['_dcSample'](ctx,retained,t)
    env.update(lmGroundPositionAt=lambda t:sample(t)['POS'],lmGroundVelocityAt=lambda t:sample(t)['VEL'])
    assert env['_dcRun'](ctx)
    print("PASS: 2 rotations screened, retained plan ranked first, same-stage fuel and visibility compared")
    assert any('status=radio' in row for row in rows)
    assert any('status=dark' in row for row in rows)
    assert any('attached' in row and 'aboveFloorMin=10' in row and 'directMin=38' in row for row in rows)
    assert any('dv=105.' in row and 'brakeDv=' in row for row in rows)
    assert any(row.startswith('#1 attached') for row in rows)
    env['TARGET_DEORBIT_RESERVE_DV']=1000
    assert env['_dcForecast'](ctx,retained)=='reserve'
    ctx['BODY'].GEOPOSITIONOF=lambda _:NS(TERRAINHEIGHT=20000,LAT=0,LNG=0)
    assert env['_dcForecast'](ctx,retained)=='no-coast'


def check_guard():
    assert not command_entrypoint_errors(SOURCE)
    clean=mask(SOURCE)
    assert not re.search(r'(?<!:)\b(?:ADD\s+|REMOVE\s+|NODE\s*\(|STAGE\s*\.|SET WARP|LOCK |DELETEALARM|'
                         r'ADDALARM|stateSet|stateRemove|bootPreamble|bootLibSync|bootLibLoad|executeDeorbitNode|'
                         r'targetedDeorbitAt)|:SETTARGET|SET (?:nd|NEXTNODE|CONFIG|SHIP):',clean,re.I)
    env,ctx=fixture()
    stable=env['_dcStable']
    assert stable(ctx)
    for key,value in [('ABORT',True),('WARP',1),('HASNODE',False),('ALLNODES',KList()),('NEXTNODE',None)]:
        old=env[key]
        env[key]=value
        assert not stable(ctx)
        env[key]=old
    ctx['NODE'].NORMAL+=.1
    assert not stable(ctx)
    print('PASS: read-only command and context guards')


if __name__=='__main__':
    check_comparison()
    check_lander7_ridge()
    check_guard()
    check_ranking()
