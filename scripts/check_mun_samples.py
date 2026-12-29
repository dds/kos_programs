"""Exercise the Espoir C route, stored surface science and final pass in source fixtures."""
import math
import re
from types import SimpleNamespace as NS

import check_espoir_fleet as fleet
from check_relay_constellation import invoke
import check_surface_return as home
from check_codebase import ROOT, closure, dependency_tables, function_body
from check_sample_return import ENTRY, Record, V, solar_fixture
from check_survey_orbit import source_call


def check_route():
    cfg = fleet.profile('mun_lander_return')
    minmus = fleet.profile('minmus_contract_lander_return')
    assert fleet.profile('mun_contract_survey_return')['RETURN_KSC_TARGET'] == 1
    for key in ('RETURN_KSC_TARGET','RETURN_PE','RETURN_PE_MIN','RETURN_PE_TOLERANCE','RETURN_REENTRY_DIR',
                'RETURN_DESCENT_RELEASE_ALT','AEROBRAKE_AP_BURN','AEROBRAKE_AP_RESERVE_DV'):
        assert cfg[key] == minmus[key], key
    assert cfg['TARGET_'] == 'MUN' and cfg['PARKING_ALT'] == 85000
    assert cfg['CAPTURE_INC'] == cfg['SHAPE_INC'] == 90
    assert cfg['CAPTURE_PE'] == cfg['SHAPE_PE'] == cfg['SHAPE_AP'] == 15000
    assert cfg['SEQUENCE'][-6:] == ['LANDING_REVIEW','LAND_DEORBIT','LAND_ASSIST',
                                    'SURFACE_SCIENCE','SURFACE_REVIEW','SURFACE_RETURN_SETUP']
    assert cfg['LANDING_RELEASE_AFTER_BRAKE'] == cfg['LANDING_STAGE_LIMIT'] == 1
    assert cfg['LANDING_RELEASE_DECOUPLER_TAG'] == 'lander_decoupler'
    assert cfg['TARGET_DEORBIT_RESERVE_DV'] > cfg['SURFACE_RETURN_MIN_DV'] == 1100
    assert cfg['SCIENCE_SURFACE_DWELL'] == 600 and cfg['SCIENCE_SURFACE_STORE'] == 1
    assert not cfg['LANDING_FLEXIBLE_SITE'] and not cfg['LANDING_AUTO_TARGET']
    assert cfg['LANDING_REQUIRE_KERBIN'] and cfg['TERRAIN_VALIDATE']
    values = home.defaults()
    for lib in ('aerobrake_config','phases'):
        home.read_settings((ROOT/f'lib/{lib}.ks').read_text().split('GLOBAL FUNCTION')[0],values,'GLOBAL')
    values.update(cfg, BODY_NAME='MUN')
    rows = re.findall(r'LOG (.*?) TO profilePath\.', function_body(home.SETUP,'_writeCoastAutomation'))
    def leg(name, env):
        text = home.emit_profile(name,env)+'\n'+'\n'.join(home.expression(row,env) for row in rows)
        return home.read_settings(text,home.defaults())
    ascent = leg('phaseSurfaceReturnSetup',values)
    assert ascent['SEQUENCE'] == ['PRELAUNCH','LAUNCH','PARK','RETURN_SETUP']
    assert ascent['LAUNCH_STAGE_LIMIT'] == ascent['BURN_STAGE_LIMIT'] == 1
    assert ascent['PARKING_ALT'] == 10000 and ascent['MISSION_CACHE_HANDOFF_PHASES'] == ['ESCAPE']
    assert ascent['RETURN_SITE_EXPLICIT'] and ascent['RETURN_KSC_TARGET'] == 1
    # Existing surface_return profiles were generated before the new default.
    class Context(str):
        STARTSWITH = str.startswith
    for explicit,phase,origin,expected in (
            (False,'RETURN_SETUP','Mun:mun_lander_return:6131312.7',1),
            (True,'RETURN_SETUP','Mun:mun_lander_return:6131312.7',0),
            (False,'LAUNCH','Mun:mun_lander_return:6131312.7',0),
            (False,'RETURN_SETUP','Minmus:minmus_lander:6131312.7',0)):
        saved = dict(phase=phase,landing_orbit_ready=Context(origin))
        env = dict(cn='Espoir',mid='surface_return',stateGet=saved.get,
                   RETURN_SEQUENCE=fleet.Items(ascent['RETURN_SEQUENCE']),
                   RETURN_KSC_TARGET=0,RETURN_SITE_EXPLICIT=explicit)
        fleet.execute(function_body(fleet.BOOT,'bootMissionProfileIntent'),env)
        assert env['RETURN_KSC_TARGET'] == expected
    returned = leg('phaseReturnSetup',dict(ascent,targetPe=ascent['RETURN_PE']))
    assert returned['SEQUENCE'] == ['ESCAPE','COAST','MCC','SAMPLE_ENTRY','SAMPLE_DESCENT','DONE']
    assert returned['BURN_STAGE_LIMIT'] == returned['AEROBRAKE_ARM_CHUTES'] == 1
    assert returned['ESCAPE_PE'] == returned['REENTRY_PE'] == returned['AEROBRAKE_PE'] == 46000
    assert returned['AEROBRAKE_CORRECTION_PE_MIN'] == returned['MCC_AEROBRAKE_SAFE_PE_MIN'] == 45500
    assert returned['AEROBRAKE_CORRECTION_PE_MAX'] == returned['MCC_AEROBRAKE_SAFE_PE_MAX'] == 46500
    assert returned['AEROBRAKE_PE_TARGETING'] == 1
    assert ascent['AEROBRAKE_AP_BURN'] == returned['AEROBRAKE_AP_BURN'] == 1
    assert returned['TARGET_LOCK'] == returned['ESCAPE_KSC_TARGET'] == returned['AEROBRAKE_TARGETING'] == 1
    assert (returned['TARGET_LAT'],returned['TARGET_LNG']) == (-.0972,-74.5577)
    assert returned['AEROBRAKE_AP_RESERVE_DV'] == 10 and not returned['COAST_AUTO_WARP']
    assert ascent['RETURN_DESCENT_RELEASE_ALT'] == returned['DESCENT_RELEASE_ALT'] == 50500
    assert returned['DESCENT_DECOUPLER_TAG'] == 'none'
    deps, phases, bands = dependency_tables((ROOT/'lib/dependencies.ks').read_text())
    for phase in cfg['SEQUENCE']+ascent['SEQUENCE']+returned['SEQUENCE']:
        assert closure(phases[phase.lower()],deps)
    assert 'sample_descent' in bands['sample_entry']
    print('PASS: Espoir Mun waypoint, protected ascent and stored-sample entry through both profile rewrites')


def check_session():
    for ok in (True,False):
        env, saved, events = fleet.surface_fixture()
        env.update(SCIENCE_SURFACE_STORE=1,
                   scienceFlightPulse=lambda ctx,tx,*args:events.append(('pulse',tx)),
                   sampleSurfaceStored=lambda collect:ok)
        fleet.surface_run(env)
        assert ('pulse',False) in events and ('pulse',True) not in events
        assert ('advance' in events) == ok and ('held' in events) != ok
    print('PASS: store-only dwell has no radio submissions and blocks handoff on unverified collection')


def check_release(preentry, first=False, gate=45000):
    adaptive=gate in (50500,49500)
    early=gate==58000 or adaptive
    decision=53000 if adaptive else (58000 if gate==58000 else 56000)
    pe=46000 if adaptive else 44000
    faults = ('valid','abort','identity','storage','engine','node','alignment','pressure','late',
              'wrong-part','cutoff','after-save','unconfirmed')
    if first:
        faults += ('fast','slow','restart','delayed','lost-inventory','out-of-band')
    elif preentry:
        faults += ('too-early','low-pe','high-pe','skip','active','post-save-pe','entered','trim')
    if early:faults+=('powered-crossing','changed-while-stowing')
    if adaptive:faults+=('side-slow','side-fast','partial-turn','off-axis','overshoot','abort-turn','thrust-turn','pressure-turn')
    for fault in faults:
        env, saved, _ = solar_fixture()
        # source_call keeps scalar assignments local. Apply this helper's
        # global settings to the same environment as the flight controller.
        env['_samplePassiveEntry']=lambda:fleet.execute(function_body(ENTRY,'_samplePassiveEntry'),env)
        ship = env['SHIP']
        env['KUNIVERSE'].DEBUGLOG=lambda *_:None
        ship.NAME='Espoir'
        ship.UP=NS(VECTOR=V((0,1,0)))
        env.update(_sampleTurning=False,SIN=lambda a:math.sin(math.radians(a)),COS=lambda a:math.cos(math.radians(a)))
        env['_sampleEndTurn']=lambda:invoke(ENTRY,'_sampleEndTurn',env)
        ship.BODY.NAME = 'Kerbin'
        ship.ORBIT.ECCENTRICITY = .3
        ship.ALTITUDE,ship.VERTICALSPEED,ship.Q,ship.AIRSPEED = 52500,-100,.02,3000
        ship.FACING = NS(FOREVECTOR=V((1,0,0)))
        ship.SRFRETROGRADE = NS(FOREVECTOR=V((1,0,0)))
        saved.update(mission_id='kerbin_return',launch_time=500,phase='SAMPLE_ENTRY',
                     sample_plan=Record(core='cpu',mission='kerbin_return',capsule='cap',launch=500,
                                        releaseAlt=0 if preentry else 42000))
        events = []
        def release(event):
            assert event=='Decouple' and saved['sample_capsule_attempt']
            events.append('release')
        dc = NS(UID='cap',STAGE=0,GETMODULE=lambda _:NS(DOEVENT=release))
        ship.PARTSTAGGED=lambda _:fleet.Items([] if 'release' in events and fault!='unconfirmed' else [dc])
        def persist(key,value):
            saved[key]=value
            if key=='sample_capsule_attempt' and fault=='after-save':env['HASNODE']=True
            if key=='sample_capsule_attempt' and fault=='post-save-pe':ship.PERIAPSIS=53001
        env.update(CORE=NS(PART=NS(UID='cpu')),stateGetNum=saved.get,stateSet=persist,
                   REENTRY_PE=52500,AEROBRAKE_AP_MAX_Q=.1,sampleSeparator=lambda _:dc,
                   thrustCutoffOk=lambda:fault!='cutoff',sampleCapsuleOk=lambda:fault!='storage',
                   sampleSurfaceStored=lambda _:fault!='storage',sampleCapsuleEquipped=lambda:True,
                   sampleStored=lambda:True,aerobrakeEntryOnly=lambda:False,
                   phaseAerobrake=lambda *args:events.append(args),fixture_delegate=lambda f:f,
                   mLogError=lambda *_:None,yieldToPrompt=lambda:events.append('hold'))
        env.update(fleet.profile('mun_lander_return'))
        env.update(RETURN_DESCENT_RELEASE_ALT=0 if preentry else 42000,AEROBRAKE_AP_BURN=int(not preentry),
                   RETURN_PE_MIN=52000,RETURN_PE=52500)
        ready=lambda:source_call(home.SETUP,'_returnCapsuleReady',env)
        if first:
            env.update(RETURN_DESCENT_RELEASE_ALT=gate,RETURN_PE=pe,RETURN_PE_MIN=pe-500,
                       REENTRY_PE=pe,AEROBRAKE_AP_BURN=int(early),AEROBRAKE_REENTRY_DIR='RETROGRADE',
                       AEROBRAKE_CORRECTION_PE_MIN=pe-500,AEROBRAKE_CORRECTION_PE_MAX=pe+500,
                       _sampleGate=0, _sampleReleaseOnDescent=lambda:invoke(ENTRY,'_sampleReleaseOnDescent',env))
            saved['sample_plan'].update(firstPass=True,releaseAlt=gate)
        assert ready() == (fault!='storage')
        dc.STAGE=1
        assert not ready()
        dc.STAGE=0
        if first:
            for alt in (pe-500,pe,pe+500,56001):
                env['RETURN_DESCENT_RELEASE_ALT']=alt
                assert not ready()
            env.update(RETURN_DESCENT_RELEASE_ALT=pe+1000,AEROBRAKE_AP_BURN=1)
            assert not ready()
            def stow():
                events.append('stow')
                if fault=='changed-while-stowing':env['HASNODE']=True
            def assist(*args):
                assert args==(70000,pe-500,pe+500,pe,max(55000,decision))
                if fault=='powered-crossing':ship.ALTITUDE=61000
                events.append('assist')
                return Record(OK=fault!='slow',REASON='forecast')
            env.update(RETURN_DESCENT_RELEASE_ALT=gate,AEROBRAKE_AP_BURN=int(early),
                       LOG_ARCHIVE_DEFERRED=0,aerobrakeStow=stow,
                       aerobrakeApAssist=assist,aerobrakeApRecover=lambda:True,
                       AEROBRAKE_AP_STAGE_TAGS=fleet.Items(),_aerobrakeSolarWait=lambda _:events.append('wait'),
                       _aerobrakeOrient=lambda:events.append('aim'),aerobrakeApEntryEta=lambda _:300)
            ship.BODY.ATM=NS(HEIGHT=70000)
            ship.ALTITUDE,ship.PERIAPSIS=404167,pe+501 if fault=='out-of-band' else pe
            if fault=='restart':
                ship.ALTITUDE,ship.PERIAPSIS=53000,38000
                if adaptive:ship.AIRSPEED=2272
            if fault=='cutoff':env['thrustCutoffOk']=lambda:True
            if fault=='powered-crossing':
                def coast(dt):
                    if 'release' not in events:
                        assert dt==.1 and ship.ALTITUDE>decision
                        ship.ALTITUDE-=50
                env['fixture_wait']=coast
            env['phaseSampleEntry']()
            if fault=='powered-crossing':
                assert events==['wait','stow','aim','assist','release',()] and ship.ALTITUDE==decision
                assert saved['sample_capsule_attempt'] and not env['AEROBRAKE_AP_BURN']
                continue
            if fault=='changed-while-stowing':
                assert events==['wait','stow','hold']
                continue
            if fault in ('storage','out-of-band'):
                assert events==['hold']
                continue
            callback,=events.pop()
            expected=['wait','stow','aim','assist'] if early else ['wait','aim']
            assert events==([] if fault=='restart' else expected), (fault,events)
            assert not env['AEROBRAKE_AP_BURN']
            assert 'sample_capsule_attempt' not in saved
            if fault in ('side-slow','side-fast','partial-turn','off-axis','overshoot','abort-turn','thrust-turn','pressure-turn'):
                locks=[]
                env['fixture_lock']=locks.append
                slow=fault=='side-slow'
                ship.AIRSPEED=2700 if slow else 2701
                target=50500 if slow else 53000
                ship.ALTITUDE=54101
                assert not callback() and not locks
                if slow:
                    ship.ALTITUDE=53000
                    assert not callback() and not locks
                    ship.AIRSPEED=2701 # the slower gate is already latched
                ship.ALTITUDE=target+1100
                assert not callback() and env['_sampleTurning']
                assert locks==['LOCK STEERING TO _sampleSideAim()']
                aim=env['_sampleSideAim']()
                assert abs(env['VANG'](ship.SRFRETROGRADE.FOREVECTOR,aim)-30)<1e-6
                assert abs(env['VDOT'](aim,ship.UP.VECTOR))<1e-6
                ship.FACING.FOREVECTOR=aim
                if fault=='partial-turn':ship.FACING.FOREVECTOR=V((.94,0,-.34))
                if fault=='off-axis':ship.FACING.FOREVECTOR=V((.97,.23,0))
                if fault=='overshoot':ship.FACING.FOREVECTOR=V((.829,0,-.559))
                if fault=='abort-turn':env['ABORT']=True
                if fault=='thrust-turn':ship.THRUST=1
                if fault=='pressure-turn':ship.Q=.3
                ship.ALTITUDE=target
                success=fault in ('side-slow','side-fast','partial-turn')
                assert bool(callback())==success and events.count('release')==int(success)
                assert not env['_sampleTurning'] and locks[-1]=='LOCK STEERING TO SHIP:SRFRETROGRADE'
                continue
            if fault!='restart':
                if fault=='slow':ship.AIRSPEED=2400
                ship.ALTITUDE=decision+1
                assert not callback()
                ship.ALTITUDE-=1
            if adaptive and fault in ('slow','valid','restart'):
                ship.AIRSPEED=2700 if fault=='valid' else 2272
                assert not callback()
                ship.ALTITUDE,ship.AIRSPEED=50501,2701
                assert not callback()
                ship.ALTITUDE=50500
            if not early and fault in ('slow','valid'):
                ship.AIRSPEED=2700 if fault=='valid' else 2400
                assert not callback()
                ship.ALTITUDE,ship.AIRSPEED=45001,2701
                assert not callback()
                ship.ALTITUDE=45000
            if fault=='delayed':
                ship.FACING.FOREVECTOR=V((0,1,0))
                assert not callback()
                ship.FACING.FOREVECTOR=ship.SRFRETROGRADE.FOREVECTOR
                ship.AIRSPEED=2699
            if fault=='lost-inventory':env['sampleCapsuleOk']=lambda:False
            if fault=='cutoff':env['thrustCutoffOk']=lambda:False
            if fault=='pressure':ship.Q=.25
            if fault=='alignment':ship.FACING.FOREVECTOR=V((0,1,0))
            if fault=='late':ship.ALTITUDE=30000
            if fault=='abort':env['ABORT']=True
            if fault=='identity':saved['launch_time']=1000
            if fault=='wrong-part':dc.UID='other'
            if fault=='node':env['HASNODE']=True
            if fault=='engine':ship.THRUST=1
            released=fault in ('valid','slow','fast','restart','delayed')
            assert bool(callback())==released,(fault,events)
            assert not callback() and events.count('release')==int(released or fault=='unconfirmed')
            if released:
                env['phaseSampleEntry']()
                assert events[-1]==() and events.count('release')==1
            continue
        if preentry:
            env['AEROBRAKE_AP_BURN']=1
            assert not ready()
            ship.BODY.ATM=NS(HEIGHT=70000)
            ship.ALTITUDE,ship.PERIAPSIS=400000,100000 if fault=='trim' else 52301
            def trim(pe,lo,hi,retained):
                assert retained == 0
                assert (pe,lo,hi)==(52500,52000,53000)
                ship.PERIAPSIS=pe
                return Record(OK=True)
            def coast(wake):
                assert wake==env['TIME'].SECONDS+900
                events.append('wait')
                if fault=='abort':env['ABORT']=True
                if fault=='identity':saved['launch_time']=1000
                if fault=='wrong-part':dc.UID='other'
                if fault=='node':env['HASNODE']=True
                if fault=='engine':ship.THRUST=1
                if fault=='pressure':ship.Q=.25
                if fault=='alignment':ship.FACING.FOREVECTOR=V((0,1,0))
                if fault=='entered':ship.ALTITUDE=69999
                if fault=='skip':ship.VERTICALSPEED=100
                if fault=='active':saved['aerobrake_ap_active']=True
                if fault=='low-pe':ship.PERIAPSIS=51999
                if fault=='high-pe':ship.PERIAPSIS=53001
            def eta(_):
                if 'wait' not in events:return 1200
                return {'late':0,'too-early':336}.get(fault,300)
            env.update(AEROBRAKE_AP_BURN=0,AEROBRAKE_REENTRY_DIR='RETROGRADE',
                       AEROBRAKE_CORRECTION_PE_MIN=52000,AEROBRAKE_CORRECTION_PE_MAX=53000,
                       AEROBRAKE_PE_TARGETING=1,AEROBRAKE_TARGETING=1,restoreEntryPe=trim,
                       _aerobrakeSolarWait=coast,aerobrakeApEntryEta=eta,
                       _aerobrakeOrient=lambda:events.append('aim'))
            env['phaseSampleEntry']()
            if fault in ('valid','trim'):
                assert events==['wait','aim','release',()],events
                for reboot in (False,True):
                    if reboot:
                        env.update(AEROBRAKE_PE_TARGETING=1,AEROBRAKE_TARGETING=1)
                        env['phaseSampleEntry']()
                    assert env['AEROBRAKE_PE_TARGETING']==env['AEROBRAKE_TARGETING']==env['AEROBRAKE_AP_BURN']==0
                assert events==['wait','aim','release',(),()]
            else:
                assert events[-1]=='hold' and events.count('release')==int(fault=='unconfirmed'),(fault,events)
            continue
        env['phaseSampleEntry']()
        if fault=='storage':
            assert events==['hold']
            continue
        callback, = events.pop()
        assert not callback() and 'sample_capsule_attempt' not in saved
        ship.ALTITUDE,ship.VERTICALSPEED = 41900,100
        assert not callback() and 'sample_capsule_attempt' not in saved
        ship.VERTICALSPEED = -100
        if fault=='pressure':ship.Q=.25
        if fault=='alignment':ship.FACING.FOREVECTOR=V((0,1,0))
        if fault=='late':ship.ALTITUDE=30000
        if fault=='abort':env['ABORT']=True
        if fault=='identity':saved['launch_time']=1000
        if fault=='wrong-part':dc.UID='other'
        if fault=='node':env['HASNODE']=True
        if fault=='engine':ship.THRUST=1
        assert bool(callback()) == (fault=='valid'),fault
        assert not callback()
        assert events.count('release')==int(fault in ('valid','unconfirmed')),fault
        if fault=='valid':
            env['phaseSampleEntry']()
            assert events==['release',()]
    print('PASS: release once, validate interlocks before and after saving, resume passively, preentry=',preentry,'first pass=',first)



def check_shield():
    env, _, _ = solar_fixture()
    env['CORE'] = NS(PART=NS(DECOUPLEDIN=-1))
    dc = NS(ISTYPE=lambda t:t=='Separator',ISDECOUPLED=False,STAGE=0,
            HASMODULE=lambda m:m=='ModuleDecouple',GETMODULE=lambda _:NS(HASEVENT=lambda _:True))
    for case in ('untagged','valid','existing','both','other','detached','missing','empty','ambiguous','mistag','wrong-stage'):
        shield = NS(DECOUPLEDIN=0 if case=='detached' else -1,
                    HASMODULE=lambda m:m=='ModuleAblator' and case!='mistag',
                    RESOURCES=[NS(NAME='Ablator',AMOUNT=0 if case=='empty' else 25)],
                    CHILDREN=fleet.Items([] if case=='other' else [dc]))
        tags = {'reentry_heatshield':fleet.Items([shield] if case in ('existing','both') else []),
                'lander_heatshield':fleet.Items([] if case in ('untagged','existing') else [shield]*(2 if case=='ambiguous' else 1)),
                'return_decoupler':fleet.Items([] if case=='missing' else [dc])}
        dc.STAGE=-1 if case=='wrong-stage' else 0
        env['SHIP'].PARTSTAGGED=tags.get
        assert (env['sampleSeparator']('return_decoupler') is dc)==(case in ('valid','untagged','existing')),case
    print('PASS: optional retained shield tag validates charged shield and exact child separator')


def check_retrofit():
    cmd = (ROOT/'cmd/capsulereturn.ks').read_text()
    class Context(str):
        STARTSWITH = str.startswith
    for case in ('direct','brake','no-data','wrong','low','node','attempt','aerobrake','other'):
        env, saved, _ = solar_fixture()
        ship=env['SHIP']
        ship.ORBIT=NS(BODY=NS(NAME='Minmus'),HASNEXTPATCH=True,
                      NEXTPATCH=NS(BODY=NS(NAME='Kerbin'),HASNEXTPATCH=False,ECCENTRICITY=.97,APOAPSIS=46000000))
        saved.update(vehicle='Espoir',mission_id='kerbin_return',launch_time=6393953,
                     landing_orbit_ready=Context('Minmus:minmus_contract_lander_return:1000'),
                     phase='COAST',sample_capsule_attempt=case=='attempt')
        if case=='wrong':saved['landing_orbit_ready']=Context('Mun:mun_lander_return:1000')
        if case=='aerobrake':
            saved['phase']='AEROBRAKE'
            ship.ORBIT=ship.ORBIT.NEXTPATCH
            ship.BODY.ATM=NS(HEIGHT=70000)
            ship.ALTITUDE,ship.VERTICALSPEED=1000000,-1100
        changes={}
        dc=NS(UID=5678,STAGE=0)
        env.update(RUNPATH=lambda _:None,bootPreamble=lambda:None,RUNONCEPATH=lambda _:None,
                   stateGetNum=saved.get,CORE=NS(PART=NS(UID=123)),HOMECONNECTION=NS(ISCONNECTED=True),
                   mode=case if case in ('direct','other') else 'brake',HASNODE=case=='node',
                   sampleSeparator=lambda _:dc,sampleCapsuleEquipped=lambda:True,sampleCapsuleOk=lambda:True,
                   sampleSurfaceStored=lambda _:case!='no-data',missionOverrideUpdate=changes.update,
                   ETA=NS(PERIAPSIS=3600),bootLibBandForPhase=lambda name,_:name,
                   stateSaveReloadState=lambda _,phase,band:saved.update(phase=phase))
        if case=='low':env['STAGE'].DELTAV.VACUUM=840
        source_call(cmd,'_cmdCapsulereturn',env)
        if case in ('direct','brake','aerobrake'):
            assert changes['CAPTURE_PE']==(46000 if case=='direct' else 100000)
            assert changes['REENTRY_PE']==46000
            assert saved['sample_plan']['firstPass']==(case=='direct')
            assert saved['sample_plan']['releaseAlt']==(50500 if case=='direct' else 0)
            assert changes['SEQUENCE'][3:]==['SAMPLE_ENTRY','SAMPLE_DESCENT','DONE']
            assert changes['BURN_STAGE_LIMIT']==1 and changes['AEROBRAKE_AP_BURN']==int(case=='direct')
            assert saved['sample_plan']['vacuumBrake']==(case!='direct')
            assert saved['phase']==('MCC' if case=='aerobrake' else 'COAST')
        else:assert not changes and 'sample_plan' not in saved,case
    print('PASS: in-flight C1 capsule retrofit, identity, storage, fuel and idle guards')


def check_vacuum():
    for case in ('valid','failed','miss','budget','prediction','restart','repeat','abort','weak'):
        env,saved,_=solar_fixture()
        ship=env['SHIP']
        ship.ORBIT=NS(BODY=NS(NAME='Kerbin',ATM=NS(HEIGHT=70000)),INCLINATION=5,HASNEXTPATCH=False,ECCENTRICITY=.97)
        ship.PERIAPSIS,ship.APOAPSIS,ship.ALTITUDE,ship.VERTICALSPEED=100000,46000000,500000,-1800
        ship.MASS,ship.AVAILABLETHRUST=1.77,8 if case!='weak' else 2
        dc=NS(UID=5678,STAGE=0)
        plan=Record(mission='kerbin_return',core=123,capsule=5678,launch=100,releaseAlt=0,vacuumBrake=True)
        saved.update(mission_id='kerbin_return',launch_time=100)
        burns=[]
        def plan_node(pe,ap,dv):
            projected=NS(BODY=ship.BODY,INCLINATION=5,HASNEXTPATCH=False,ECCENTRICITY=.5,PERIAPSIS=pe,APOAPSIS=ap)
            nd=NS(NORMAL=0,RADIALOUT=0,PROGRADE=-dv,DELTAV=NS(MAG=dv),ORBIT=projected)
            env['fixture_add'](nd)
            return nd
        def fly():
            nd=env['NEXTNODE']
            burns.append(nd.DELTAV.MAG)
            if case=='failed':return False
            ship.PERIAPSIS=nd.ORBIT.PERIAPSIS
            ship.APOAPSIS=900000 if case=='miss' else nd.ORBIT.APOAPSIS
            env['fixture_remove'](nd)
            return True
        def wait(ut):
            if case=='abort':env['ABORT']=True
        env.update(CORE=NS(PART=NS(UID=123)),stateGetNum=saved.get,
                   BURN_STAGE_LIMIT=1,BURN_PROTECT_TAG='return_decoupler',REENTRY_PE=52500 if case=='restart' else 46000,
                   ETA=NS(PERIAPSIS=600,APOAPSIS=1000),sampleSeparator=lambda _:dc,
                   sampleSurfaceStored=lambda _:True,sampleCapsuleOk=lambda:True,
                   thrustCutoffOk=lambda:True,executeManeuver=fly,_aerobrakeSolarWait=wait,
                   planCapture=lambda body,ap:plan_node(98000 if case=='prediction' else 100000,ap,650),
                   planLowerPe=lambda pe:plan_node(pe,ship.APOAPSIS,34))
        if case=='budget':env['STAGE'].DELTAV.VACUUM=720
        if case in ('restart','repeat'):
            saved.update(sample_brake_attempt=True,sample_deorbit_attempt=case=='repeat')
            ship.APOAPSIS=550000
        assert bool(env['_sampleVacuumBrake'](plan))==(case in ('valid','restart')),case
        assert burns=={'valid':[650,34],'failed':[650],'miss':[650],'restart':[34]}.get(case,[]),case
        assert env['HASNODE']==(case=='failed')
    print('PASS: pre-entry two-burn guards, live orbit mismatch, interruption, restart and no duplicate ignition')

def check_first_pass_path():
    env, _, home = solar_fixture()
    ship = env['SHIP']
    home.NAME = 'Kerbin'
    ship.VERTICALSPEED = -416
    ship.PERIAPSIS = 45839
    ship.ORBIT = NS(BODY=home, HASNEXTPATCH=True, ECCENTRICITY=.98614,
                    NEXTPATCH=NS(BODY=home.BODY), NEXTPATCHETA=370000)
    env['ETA'] = NS(PERIAPSIS=42000)
    path = env['_sampleEntryPath']
    plan = Record(firstPass=True)
    assert path(plan) and not path(Record(firstPass=False))
    for obj, key, bad in ((ship,'VERTICALSPEED',416), (ship,'PERIAPSIS',100000),
                          (ship.ORBIT,'NEXTPATCHETA',42100), (ship.ORBIT,'ECCENTRICITY',1.01),
                          (ship.ORBIT.NEXTPATCH,'BODY',NS(NAME='Ike',HASBODY=True,BODY=NS(NAME='Duna')))):
        old = getattr(obj,key)
        setattr(obj,key,bad)
        assert not path(plan),key
        setattr(obj,key,old)
    # 4A1 Mun 3.4, UT 8794931.8. A subsequent lunar encounter on
    # an unbraked orbit must not veto the first atmospheric crossing.
    ship.VERTICALSPEED, ship.PERIAPSIS = -251.094, 46206.32
    ship.ORBIT.ECCENTRICITY = .92951636
    ship.ORBIT.NEXTPATCH.BODY = NS(NAME='Mun', HASBODY=True, BODY=home)
    env['ETA'].PERIAPSIS = 24746.2
    assert path(plan) and not path(Record(firstPass=False))
    for eta in (-1, 10000, 24746.2, 25346.2, 1e30):
        ship.ORBIT.NEXTPATCHETA = eta
        assert not path(plan), eta
    print('PASS: first entry before solar exit or later lunar encounter, reject intervening and invalid transitions')


if __name__=='__main__':
    check_first_pass_path()
    check_shield()
    check_retrofit()
    check_vacuum()
    check_route()
    check_session()
    check_release(True,True)
    check_release(True,True,58000)
    check_release(True,True,49500)
    check_release(True,True,50500)
    check_release(True)
    check_release(False)
