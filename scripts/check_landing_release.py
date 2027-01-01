"""Tagged post-brake handoff against real source. Not native staging/terrain proof."""
import math
import re
from types import SimpleNamespace as NS
import check_landing_guidance as ks
from check_codebase import ROOT, function_body, closure, dependency_tables
from check_landing_prediction import environment, Vec, independent_inertial_capture
from check_landing_stage_brake import Mixture
from check_runtime_contracts import KList


def fixture(mass=2.90062952041626,retained=1.5,transfer_fuel=.875914480065912,lander_fuel=.4):
    env=environment();events=[]
    # Logged starting mass/thrust/exhaust. Retained1.5t and next-stage0.4t
    # propellant are explicit fixture assumptions, NOT recovered native data.
    fuels=[NS(NAME=n,RATIO=k,DENSITY=.005) for n,k in [('LiquidFuel',.45),('Oxidizer',.55)]]
    def resources(amount):return KList(NS(NAME=f.NAME,AMOUNT=amount*f.RATIO/.005,ENABLED=True) for f in fuels)
    def part(uid,stage,group,mass,modules):
        p=NS(UID=uid,NAME=uid,STAGE=stage,DECOUPLEDIN=group,MASS=mass,MODULES=KList(modules),RESOURCES=KList())
        p.HASMODULE=lambda name:name in p.MODULES
        return p
    def engine(uid,stage,group,thrust,isp,ignition,mass):
        p=part(uid,stage,group,mass,['ModuleEnginesFX'])
        p.IGNITION=ignition;p.FLAMEOUT=False;p.MULTIMODE=False;p.THROTTLELOCK=False
        p.VISP=isp;p.POSSIBLETHRUST=thrust;p.AVAILABLETHRUST=thrust if ignition else 0
        p.POSSIBLETHRUSTAT=lambda pressure:thrust
        p.CONSUMEDRESOURCES=Mixture((f.NAME,f) for f in fuels)
        def activate():p.IGNITION=True;p.AVAILABLETHRUST=thrust
        p.ACTIVATE=activate
        return p
    active=engine('Torch',1,0,55,295,True,.25)
    pair=[engine('lander-'+str(n),0,-1,2,315,False,.02) for n in range(2)]
    core=part('core',-1,-1,.1,['kOSProcessor'])
    legs=[part('leg-'+str(n),-1,-1,.01,['ModuleWheelBase']) for n in range(4)]
    separator=part('lander_decoupler',0,-1,.01,['ModuleDecouple']);separator.STAGED=True;separator.ISDECOUPLED=False
    tank=part('lander-tank',-1,-1,retained-.19,[]);tank.RESOURCES=resources(lander_fuel)
    departing=part('transfer-tank',-1,0,mass-retained-.25,[]);departing.RESOURCES=resources(transfer_fuel)
    parts=KList([active,*pair,core,*legs,separator,tank,departing])
    bdy=NS(NAME='Minmus',RADIUS=60000,MU=1765800026.31247,ATM=NS(EXISTS=False),ROTATIONPERIOD=40400,POSITION=Vec((0,0,0)))
    ship=NS(NAME='fixture',MASS=mass,BODY=bdy,ALTITUDE=1500,THRUST=55,
        BOUNDS=NS(BOTTOMALTRADAR=1500),PARTS=parts,ENGINES=KList([active,*pair]),
        CONTROL=NS(MAINTHROTTLE=1,PILOTMAINTHROTTLE=0),DELTAV=NS(VACUUM=2078.86),
        ORBIT=NS(ECCENTRICITY=.24),PERIAPSIS=-13900)
    ship.PARTSTAGGED=lambda tag:KList([separator]) if tag=='lander_decoupler' and separator in ship.PARTS else KList()
    env.update(SHIP=ship,CORE=NS(PART=core),STAGE=NS(NUMBER=1,READY=True,DELTAV=NS(VACUUM=1040.0167)),
        HASNODE=False,LANDING_STAGE_LIMIT=0,LANDING_RETURN_DECOUPLER_TAG='',LANDING_RELEASE_DECOUPLER_TAG='lander_decoupler',
        LANDING_RELEASE_AFTER_BRAKE=1,LANDING_STAGE_DISCARD_HSPEED=0,
        LANDING_ECONOMY_BRAKE=1,LANDING_FLEXIBLE_SITE=0,LANDING_POWERED_LEAD=1,
        ORBITAT=lambda *_:NS(BODY=bdy),ETA=NS(PERIAPSIS=100),
        lmGroundGeoAt=lambda _:NS(TERRAINHEIGHT=0))
    for name in re.findall(r'(?:GLOBAL|LOCAL) FUNCTION (\w+)',ks.SOURCES):
        env[name]=lambda *args,name=name:ks.call(name,env,*args)
    env['lmGroundGeoAt']=lambda _:NS(TERRAINHEIGHT=0)
    assert env['vesselLandingPrepareRoles']()
    ctx=dict(STATE='BRAKING_BURN',H_SPEED=17.5,V_SPEED=-30,DOWN_SPEED=30,MAX_ACC=55/mass,
        PLAN_ACC=4/retained,RESERVE_ACC=4/retained,BRAKE_GRAV=bdy.MU/bdy.RADIUS**2,
        HAS_TARGET=True,TARGET_ELEVATION=0,TARGET_LAT=0,TARGET_LNG=0,
        TAGGED_RELEASED=False,DISCARD_TRIED=False,DISCARD_PENDING=False,DISCARD_SINCE=0,STAGE_UNTIL=0,
        STAGE_ENGINE=-1,STAGE_ACTIVATED=False,STAGE_EVENTS=0,STAGE_WARNED=False,TARGET_THROTTLE=1)
    def stage():
        assert ship.THRUST<=.001 and ship.CONTROL.MAINTHROTTLE==ship.CONTROL.PILOTMAINTHROTTLE==0
        assert ctx['TARGET_THROTTLE']==0
        env['STAGE'].NUMBER=0;separator.ISDECOUPLED=True
        ship.PARTS=KList(p for p in ship.PARTS if p.DECOUPLEDIN<0)
        ship.ENGINES=KList(pair);ship.MASS=retained;ship.DELTAV.VACUUM=1038
        env['STAGE'].DELTAV.VACUUM=1038
        events.append('release')
    env['stage_event']=stage
    return env,ctx,active,pair,separator,events


def ike_hardware():
    # Deck landers 1 and 2. Ideal vacuum performance and level terrain.
    from check_espoir_fleet import profile
    cfg=profile('ike_lander')['IKE_MISSION_SETTINGS']
    for retained,fuel,inc in [(1.151465,.667124,89.54),(1.231465,.512351,89.93)]:
        mass=retained+.84825+fuel
        env,ctx,_,pair,_,events=fixture(mass,retained,fuel,.36)
        env.update(cfg)
        ship=env['SHIP']
        body=ship.BODY
        body.NAME='Ike';body.RADIUS=130000.;body.MU=1.85684e10;body.ROTATIONPERIOD=65517.86
        for engine in pair:engine.VISP=290
        ctx['BRAKE_GRAV']=body.MU/body.RADIUS**2
        active=295*9.80665*math.log(mass/(mass-fuel))
        env['STAGE'].DELTAV.VACUUM=active
        ship.DELTAV.VACUUM=active+290*9.80665*math.log(retained/(retained-.36))
        yield cfg,inc,env,ctx,events


def check_ike_release():
    for _,_,env,ctx,events in ike_hardware():
        env['landingStageDisposalTick'](ctx)
        assert ctx['DISCARD_PENDING'] and not events
        env['TIME'].SECONDS=.1;env['SHIP'].THRUST=0
        env['landingStageDisposalTick'](ctx)
        assert events==['release']
    print('PASS: both Ike landers support guarded stage 1 to 0 release after cutoff')


def check_tag_command():
    from check_entry_landing import call
    command=(ROOT/'cmd/taglander.ks').read_text()
    orbit=(ROOT/'lib/landing_review.ks').read_text()
    for fault in ('none','occupied','spent','duplicate','floor','legs','core','slot','abort','started',
                  'throttle','policy','phase','missing-profile','misplaced-tag'):
        env,_,_,pair,separator,events=fixture()
        ship=env['SHIP']
        ship.THRUST=0
        ship.CONTROL.MAINTHROTTLE=1 if fault=='throttle' else 0
        ship.STATUS='ORBITING'
        ship.PERIAPSIS=15100
        ship.ORBIT.HASNEXTPATCH=False
        if fault=='duplicate':ship.PARTS.ADD(NS(**{**vars(separator),'UID':'second'}))
        for p in ship.PARTS:
            p.TAG=''
            p.ISTYPE=lambda kind,p=p:kind=='Separator' and p.HASMODULE('ModuleDecouple')
        ship.PARTSTAGGED=lambda tag:KList(p for p in ship.PARTS if p.TAG==tag)
        state=dict(phase='LAND_DEORBIT',vehicle='Espoir',mission_id='minmus_lander')
        if fault=='occupied':separator.TAG='other'
        if fault=='spent':separator.ISDECOUPLED=True
        if fault=='floor':env['LANDING_STAGE_LIMIT']=1
        if fault=='legs':next(p for p in ship.PARTS if p.UID=='leg-0').DECOUPLEDIN=0
        if fault=='core':env['CORE'].PART.DECOUPLEDIN=0
        if fault=='slot':separator.MODULES.ADD('ModuleParachute')
        if fault=='started':state['deorbit_burn_started']='true'
        if fault=='policy':env['LANDING_RELEASE_AFTER_BRAKE']=0
        if fault=='phase':state['phase']='LAND_ASSIST'
        if fault=='misplaced-tag':pair[0].TAG='lander_decoupler'
        env.update(stateGet=state.get,ABORT=fault=='abort',WARP=0,HASNODE=True,
                   KUNIVERSE=NS(ACTIVEVESSEL=ship),getTarget=lambda:'Minmus',
                   RUNPATH=lambda _:None,bootPreamble=lambda:None,bootLibLoadList=lambda _:None,
                   bootLocalScriptPath=lambda path:'' if fault=='missing-profile' else path+'.ksm',
                   bootMissionProfileId=lambda v,m:m,bootMissionProfileIntent=lambda v,m:None,
                   applyMissionOverrides=lambda:None,landingReviewOrbitSafe=lambda:call(orbit,'landingReviewOrbitSafe',env))
        before=[p.TAG for p in ship.PARTS]
        call(command,'_cmdTaglander',env)
        if fault=='none':
            assert separator.TAG=='lander_decoupler' and env['vesselLandingPrepareRoles']()
            assert env['landingBrakeStack']()['VALID']
            call(command,'_cmdTaglander',env)
            assert ship.PARTSTAGGED('lander_decoupler')==[separator]
        else:assert [p.TAG for p in ship.PARTS]==before,fault
        assert not events and env['HASNODE'] and all(not eng.IGNITION for eng in pair)
    print('PASS: operator tag repair restores the serial stack with a retained node and refuses unsafe, ambiguous or occupied roles')


def check_handoff_and_shared_snapshot():
    env,ctx,active,pair,separator,events=fixture()
    model=env['landingBrakeStack']()
    assert model['VALID'] and len(model['STAGES'])==2,model
    assert model['STAGES'][1]['THRUST']==4 and abs(model['STAGES'][1]['FUEL']-.4)<1e-10
    env['landingStageDisposalTick'](ctx)
    assert ctx['DISCARD_PENDING'] and ctx['TARGET_THROTTLE']==0 and not events
    env['_landingSetThrottle'](ctx,1);assert ctx['TARGET_THROTTLE']==0
    env['TIME'].SECONDS=.1;env['SHIP'].THRUST=0
    env['landingStageDisposalTick'](ctx)
    assert events==['release'] and not ctx['DISCARD_PENDING'] and separator.ISDECOUPLED
    for index in range(2,15):
        env['TIME'].SECONDS=index*.1
        env['vesselStageForLanding'](ctx)
        env['landingStageDisposalTick'](ctx)
    assert ctx['TAGGED_RELEASED'] and ctx['STAGE_EVENTS']==0
    assert all(p.IGNITION for p in pair) and events==['release']
    assert env['CORE'].PART in env['SHIP'].PARTS
    after=env['landingBrakeStack']()
    assert after['VALID'] and len(after['STAGES'])==1 and after['STAGES'][0]['THRUST']==4
    assert abs(after['STAGES'][0]['FUEL']-.4)<1e-10
    print('PASS: actual tagged1->0 release waits for zero, stays pending across publishers, retains core/legs, activates both engines once; shared fuel counted once before/after separation')


def check_espoir_release_slot():
    env,ctx,_,pair,separator,events=fixture()
    # Mun C1.5 boot 023. Rocket Sound Enhancement decorates both live and
    # spent separators, inert hardware and the retained engine cluster.
    separator.MODULES.extend(['RSE_Coupler','ShipEffectsCollisions'])
    for engine in pair:
        engine.MODULES.extend(['ModuleGimbal','FXModuleLookAtConstraint','RSE_Engines','ShipEffectsCollisions'])
        engine.MODULES.extend(['ModuleRestockDepthMask'] * 2)  # 4A1 TwitchPodMask1/2
    pair[0].MODULES.ADD('ModuleSurfaceFX')  # 4A1 Pug
    def accessory(name,modules):
        part=NS(UID=name,NAME=name,TAG=name,STAGE=0,DECOUPLEDIN=0,DECOUPLER=separator,
                MASS=0,RESOURCES=KList(),MODULES=KList(modules),live=None)
        part.HASMODULE=lambda module:module in modules
        part.GETMODULE=lambda mod:NS(HASEVENT=lambda event:part.live==(mod,event))
        env['SHIP'].PARTS.ADD(part)
        return part
    adapter=accessory('adapter',['ShipEffectsCollisions'])
    fairing=accessory('main_fairing',['ModuleProceduralFairing','ShipEffectsCollisions'])
    plate=accessory('EnginePlate5',['ModuleDynamicNodes','ModuleDecouple','KRnDModule','AYPart',
                                    'ModulePartVariants','ModuleJettison','KOSNameTag','RSE_Coupler','ShipEffectsCollisions'])
    plate.ISTYPE=lambda kind:kind=='Separator'
    plate.ISDECOUPLED=True
    audit=env['vesselLandingReleaseInfo']
    # Boot 036. The bottom node has already fired, even if kOS still
    # exposes the default module.staged flag on the attached plate.
    for staged in (False,True):
        plate.STAGED=staged
        assert audit()['OK'] and env['landingBrakeStack']()['VALID'],audit()
    for part,module in ((adapter,'ModuleRestockDepthMask'),(separator,'ModuleSurfaceFX'),
                        (pair[0],'ModuleRestockUnknown'),
                        (separator,'RSE_Unknown'),(adapter,'RSE_Coupler'),(separator,'RSE_Engines'),
                        (pair[0],'RSE_Coupler'),(adapter,'ModuleDecouple'),(separator,'ModuleParachute')):
        part.MODULES.ADD(module)
        rejected=audit()
        assert not rejected['OK'] and module in rejected['REASON'] and not env['landingBrakeStack']()['VALID']
        part.MODULES.pop()
    for part,key,bad in [(fairing,'live',('ModuleProceduralFairing','Deploy')),
                         (fairing,'TAG','other'),(fairing,'DECOUPLEDIN',-1),
                         (plate,'ISDECOUPLED',False),(plate,'DECOUPLEDIN',-1),
                         (plate,'DECOUPLER',NS(UID='other')), (plate,'ISTYPE',lambda _:False),
                         (plate,'live',('ModuleDecouple','Decouple')),
                         (plate,'live',('ModuleJettison','Jettison'))]:
        old=getattr(part,key)
        setattr(part,key,bad)
        assert not audit()['OK'] and not env['landingBrakeStack']()['VALID'],(part.UID,key)
        setattr(part,key,old)
    env['landingStageDisposalTick'](ctx)
    assert ctx['DISCARD_PENDING'] and not events
    plate.live=('ModuleJettison','Jettison')
    env['TIME'].SECONDS=.1
    env['SHIP'].THRUST=0
    env['landingStageDisposalTick'](ctx)
    assert not ctx['DISCARD_PENDING'] and not events
    print('PASS: C1.5 audio modules match verified roles only. Unknown modules, additional staging actions and live plate events still block handoff')


def check_refusals():
    for fault in ('floor','duplicate','tag','core','leg','slot','reserve','height','ascent','orbit','unbound','abort','thrust','timeout','different-isp','different-mixture'):
        env,ctx,active,pair,separator,events=fixture()
        if fault=='floor':env['LANDING_STAGE_LIMIT']=1
        if fault=='duplicate':env['SHIP'].PARTSTAGGED=lambda _:KList([separator,separator])
        if fault=='tag':env['LANDING_RELEASE_DECOUPLER_TAG']='missing'
        if fault=='core':env['CORE'].PART.DECOUPLEDIN=0
        if fault=='leg':next(p for p in env['SHIP'].PARTS if p.UID=='leg-0').DECOUPLEDIN=0
        if fault=='slot':separator.MODULES.ADD('ModuleParachute')
        if fault=='reserve':env['SHIP'].DELTAV.VACUUM=1100
        if fault=='height':env['SHIP'].BOUNDS.BOTTOMALTRADAR=100
        if fault=='ascent':ctx['V_SPEED']=10
        if fault=='orbit':env['SHIP'].PERIAPSIS=1000
        if fault=='unbound':env['SHIP'].ORBIT.ECCENTRICITY=1.1
        if fault=='abort':env['ABORT']=True
        if fault=='different-isp':pair[1].VISP=300
        if fault=='different-mixture':pair[1].CONSUMEDRESOURCES=Mixture([('x',NS(NAME='MonoPropellant',RATIO=1,DENSITY=.004))])
        if fault in ('different-isp','different-mixture'):
            assert not env['landingBrakeStack']()['VALID'];continue
        env['landingStageDisposalTick'](ctx)
        if fault in ('thrust','timeout'):
            assert ctx['DISCARD_PENDING']
            env['TIME'].SECONDS=.1 if fault=='thrust' else 1.1
            env['landingStageDisposalTick'](ctx)
        assert not ctx['TAGGED_RELEASED'] and not events and all(not p.IGNITION for p in pair),fault
    print('PASS: floor/return hardware, duplicate/missing tag, CPU/leg loss, unsafe slot, fuel/clearance/orbit/Abort/cutoff/timeout and incompatible engine-group refusals preserve hardware')


def check_gate_reserves_weak_flare():
    env,ctx,*_=fixture()
    envelope=env['lmReleaseBrakeEnvelope'](150,34,ctx['MAX_ACC'],ctx['PLAN_ACC'],ctx['BRAKE_GRAV'],3)
    ordinary=env['lmFullBrakeEnvelope'](150,34,ctx['MAX_ACC'],ctx['BRAKE_GRAV'],3)
    assert envelope['V']>ordinary['V']+500,(envelope,ordinary)
    print('PASS: first burn reserves the slower lander flare before releasing a still-fueled transfer stage; reserve is not based on the discarded55kN engine')


def check_complete_release_forecast():
    env,ctx,*_=fixture()
    stack=env['landingBrakeStack']()
    pos=Vec((65000,0,0));vel=Vec((-34,0,150))
    result=env['landingPredictBrake'](pos,vel,stack,0,1)
    assert result['VALID'],result
    assert result['STAGES_USED']==2 and result['MASS']<1.5
    assert result['HS']<=env['TERMINAL_HSPEED'] and result['HEIGHT']<=env['TERMINAL_ALT']
    assert stack['STAGES'][0]['FUEL']>.8 # Neither stage snapshot mutated.
    # No safe handoff at the surface; do not let the strong discarded motor
    # falsely certify a terminal capture before validating the weak flare.
    bad=env['landingPredictBrake'](Vec((60100,0,0)),Vec((-34,0,10)),stack,0,1)
    assert not bad['VALID'] and bad['REASON']=='tagged-release-clearance',bad
    print('PASS: full source Minmus forecast actually discards unused transfer propellant, switches to the matched pair and captures with retained mass; low-altitude handoff cannot pass via strong-engine capture')


def check_release_independent_physics():
    env,ctx,*_=fixture()
    stack=env['landingBrakeStack']()
    pos=Vec((65000,0,0));vel=Vec((-34,0,150))
    model=env['landingPredictBrake'](pos,vel,stack,0,.5)
    reference,seconds,mass=independent_inertial_capture(env,stack,pos,vel,dt=.25,elevation=0)
    assert model['VALID'] and (model['POSITION']-reference).MAG<50
    assert abs(model['SECONDS']-seconds)<2 and abs(model['MASS']-mass)<.001
    print('PASS: tagged main-burn/weak-flare forecast agrees within50m/2s/1kg with inertial RK4 physics and independent unused-fuel/dry-mass disposal, under explicit flat-terrain/ideal-attitude assumptions')


def check_lander2_path():
    # Boot 037. Reconstruct bearing from the TR footprint, then back up
    # along the approach to locate the revised H gate using flight code.
    from check_landing_braking import fixture as braking
    env,*_=fixture(mass=2.86705,retained=1.186465,transfer_fuel=.842335,lander_fuel=.36)
    stack=env['landingBrakeStack']()
    stack['STAGES'][1]['EXHAUST']=2843.9285
    world=env['SHIP'].BODY
    initial=env['LATLNG'](13.43322,-44.88111).ALTITUDEPOSITION(2865.3)
    site=env['LATLNG'](12.16655,-45.22197).ALTITUDEPOSITION(0)
    impact=env['LATLNG'](1.3716,-44.1015).ALTITUDEPOSITION(0)
    up=initial.NORMALIZED
    direction=(impact-up*float(impact@up)).NORMALIZED
    velocity=direction*165.7-up*29
    live,c=braking()
    live.update(LANDING_RELEASE_AFTER_BRAKE=1,LANDING_POWERED_LEAD=1,LANDING_STAGE_BRAKE_CREDIT=1,
                LANDING_ECONOMY_BRAKE=1,landingBrakeStackAt=env['landingBrakeStackAt'],
                lmFuelBrakeRange=env['lmFuelBrakeRange'],lmReleaseBrakeEnvelope=env['lmReleaseBrakeEnvelope'],
                LATLNG=lambda *_:NS(ALTITUDEPOSITION=lambda _:site))
    live['SHIP'].BODY=world
    live['SHIP'].MASS=stack['MASS']
    c.update(TAGGED_RELEASED=False,RESERVE_ACC=stack['RESERVE_ACC'],BRAKE_GRAV=world.MU/world.RADIUS**2,
             MAX_ACC=55/stack['MASS'],PLAN_ACC=stack['RESERVE_ACC'],BRAKE_MODEL=stack,BRAKE_STAGE_DV=1006)
    def gate(early):
        p=initial-velocity*early
        u=p.NORMALIZED
        v=velocity-u*float(velocity@u)
        live['SHIP'].ALTITUDE=p.MAG-world.RADIUS
        c.update(UP_VEC=u,POSITION=p,H_VEL=v,H_SPEED=v.MAG,DOWN_SPEED=-velocity@u,
                 height=live['SHIP'].ALTITUDE-5.11,downrange=site@v.NORMALIZED)
        return live['_landingBrakeGateInfo'](c)
    assert not gate(1)['H_NOW'] and gate(0)['H_NOW']
    early=next(i/100 for i in range(100,0,-1) if gate(i/100)['H_NOW'])
    assert .4<early<.9 and not gate(early)['V_NOW']
    p=c['POSITION']
    points=[]
    def flat(point):
        points.append(point)
        return NS(TERRAINHEIGHT=0)
    world.GEOPOSITIONOF=flat
    result=env['landingPredictBrake'](p,velocity,stack,0,1,site,5.11)
    assert result['VALID'] and result['STAGES_USED']==2,result
    assert result['PATH_SAMPLES']==len(points)==result['STEPS']+1
    assert max((b-a).MAG for a,b in zip(points,points[1:]))<51
    assert 980<result['FLARE_HEIGHT']<1020 and result['MIN_CLEAR']>400
    assert result['IMPULSE']<205
    miss=lambda x:world.RADIUS*(x.NORMALIZED-site.NORMALIZED).MAG
    ref,seconds,mass=independent_inertial_capture(env,stack,p,velocity,dt=.05,target=site,elevation=0)
    assert miss(result['POSITION'])<50 and miss(ref)<50,(miss(result['POSITION']),miss(ref))
    assert abs(seconds-result['SECONDS'])<2 and abs(mass-result['MASS'])<.002
    # Artificial ridge partway through the post-release arc. Both
    # endpoints remain clear, and only the hull margin makes this unsafe.
    ridge=points[len(points)//2]
    def terrain(point):
        in_ridge=(point.NORMALIZED-ridge.NORMALIZED).MAG*world.RADIUS<.1
        return NS(TERRAINHEIGHT=ridge.MAG-world.RADIUS-103 if in_ridge else 0)
    world.GEOPOSITIONOF=terrain
    blocked=env['landingPredictBrake'](p,velocity,stack,0,1,site,5.11)
    assert not blocked['VALID'] and blocked['REASON']=='powered-terrain-clearance',blocked
    print('PASS: Lander2 first ignition %.2fs earlier, simulated approach miss %.1fm (RK4 %.1fm), %.1fm/s braking, %d terrain samples, ridge refused' %
          (early,miss(result['POSITION']),miss(ref),result['IMPULSE'],len(points)))


def check_release_flare():
    from check_landing_braking import fixture as braking
    env,c=braking(gravity=.49,twr=3.37/.49,horizontal=17.5,down=48,height=1050)
    env.update(LANDING_RELEASE_AFTER_BRAKE=1,LANDING_POWERED_LEAD=1,LANDING_STAGE_BRAKE_CREDIT=1,
               LANDING_ECONOMY_BRAKE=1)
    env['SHIP'].BODY=NS(RADIUS=60000)
    c.update(STATE='BRAKE_ALIGN',TAGGED_RELEASED=True,RESERVE_ACC=0,STAGE_EVENTS=0,downrange=90)
    gate=env['_landingBrakeGateInfo'](c)
    assert not gate['V_NOW'] and 0<gate['V_ETA']<2 and gate['V_GATE']==1000
    ks.call('_landingBrakeAlignTick',env,c)
    assert c['throttle']==0 and c['STATE']=='BRAKE_ALIGN'
    preview=c['steering']
    c.update(height=999,downrange=72)
    env['SHIP'].FACING.FOREVECTOR=-preview
    ks.call('_landingBrakeAlignTick',env,c)
    assert c['throttle']==0 and c['STATE']=='BRAKE_ALIGN'
    env['SHIP'].FACING.FOREVECTOR=preview
    ks.call('_landingBrakeAlignTick',env,c)
    assert c['STATE']=='BRAKING_BURN' and env['_landingBrakeSteeringInfo'](c)['THROTTLE']>.95
    c.update(height=1100,DOWN_SPEED=90)
    assert env['_landingBrakeGateInfo'](c)['V_GATE']>1100
    c.update(DOWN_SPEED=48,TAGGED_RELEASED=False)
    assert env['_landingBrakeGateInfo'](c)['V_GATE']<1000
    print('PASS: post-release alignment previews the flare with zero throttle, respects actual facing and retains higher vertical safety gates')


def check_wreck_rejection():
    env,ctx,*_=fixture()
    required=env['_landingRequiredHardware']()
    assert len(required)==5 and env['_landingHardwareIntact'](required)
    # Intended transfer release is okay; a missing retained leg is not.
    env['SHIP'].PARTS=KList(p for p in env['SHIP'].PARTS if p.DECOUPLEDIN<0)
    assert env['_landingHardwareIntact'](required)
    env['SHIP'].PARTS=KList(p for p in env['SHIP'].PARTS if p.UID!='leg-0')
    assert not env['_landingHardwareIntact'](required)
    finish=function_body(ks.SOURCES,'_landingFinish')
    assert finish.index('_landingHardwareIntact')<finish.index('stateSet("landing_lat"')
    assert 'IF NOT landExecute() { RETURN FALSE. }' in function_body(ks.SOURCES,'landingAssistStage')
    print('PASS: intentional transfer disposal retains required identities; surviving CPU with a lost leg fails touchdown success and cannot advance to surface science')


if __name__=='__main__':
    check_ike_release()
    check_tag_command()
    check_handoff_and_shared_snapshot()
    check_espoir_release_slot()
    check_refusals()
    check_gate_reserves_weak_flare()
    check_complete_release_forecast()
    check_release_independent_physics()
    check_release_flare()
    check_lander2_path()
    check_wreck_rejection()
