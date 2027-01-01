"""Actual parking/site command and compatibility source; no native kOS VM."""
import math
import re
from types import SimpleNamespace as NS
import check_entry_landing as entry
from check_codebase import ROOT,function_body,dependency_tables,closure
from check_espoir_fleet import native,Map,Items,profile

REVIEW=(ROOT/'lib/landing_review.ks').read_text()
COMMAND=(ROOT/'cmd/landsite.ks').read_text()
NEARBY=(ROOT/'lib/landing_nearby.ks').read_text()
COMMAND=COMMAND.replace('LOCAL lat IS 999.','LOCAL lat IS fixtureScalar().').replace('LOCAL lng IS 999.','LOCAL lng IS fixtureScalar().')
BOOT=(ROOT/'lib/boot_lib.ks').read_text()


def fixture(air=True):
    env,ship,state,events=entry.fixture()
    ship.STATUS='ORBITING';ship.PERIAPSIS=ship.APOAPSIS=70000
    ship.ORBIT=NS(HASNEXTPATCH=False,ECCENTRICITY=0,INCLINATION=90)
    ship.BODY.ATM.EXISTS=air
    if not air:ship.BODY.NAME='Ike';state['mission_id']='ike_lander_ops'
    state.update(vehicle='Espoir',phase='LANDING_REVIEW')
    overrides={};world=dict(waypoint=0,loaded=True)
    env.update(MISSION_CACHE_NEXT_BAND=0,opts=Map(),HASNODE=False,HOMECONNECTION=NS(ISCONNECTED=True),
        SEQUENCE=Items(['LANDING_REVIEW','ATMO_DEORBIT' if air else 'LAND_DEORBIT','SCIENCE_ENTRY','DONE']),
        CHAR=chr,fixtureScalar=lambda:native(999),orbitSummary=lambda:events.append('orbit'),
        orientForSolar=lambda *args:events.append('solar'),
        bootPreamble=lambda:None,RUNPATH=lambda *_:None,
        bootLibLoad=lambda *_:None,bootApplyMissionConfig=lambda *_:world['loaded'],
        getTarget=lambda:ship.BODY.NAME,
        selectedWaypoint=lambda:world['waypoint'],
        missionOverrideUpdate=lambda values:overrides.update(values),
        stateSet=lambda key,value:state.update({key:value}),
        yieldToPrompt=lambda:events.append('hold'),
        landingOrbitContext=lambda:ship.BODY.NAME+':'+state['mission_id']+':1000',
        fixture_settle=lambda:None)
    for name in ('landingReviewOrbitSafe','phaseLandingReview'):
        env[name]=lambda name=name:entry.call(REVIEW,name,env)
    return env,ship,state,events,overrides,world


def check_hold_and_site_command():
    for air in (False,True):
        for kind in ('coords','waypoint','missing','partial','nan','string','wrong-type','abort','node',
                     'thrust','pilot','warp','falling','body-switch','pe','ecc','patch','burn',
                     'wrong-phase','unreachable','no-fuel','bad-profile'):
            env,ship,state,events,overrides,world=fixture(air)
            env['opts']=native(dict(lat=12,lng=45))
            if kind=='waypoint':
                env['opts']=Map();world['waypoint']=NS(GEOPOSITION=NS(LAT=native(12),LNG=native(45)))
            if kind=='missing':env['opts']=Map()
            if kind=='partial':env['opts']=native(dict(lat=12))
            if kind=='nan':env['opts']=native(dict(lat=float('nan'),lng=45))
            if kind=='string':env['opts']=native(dict(lat='12',lng=45))
            if kind=='wrong-type':env['opts']=native('wrong')
            if kind=='abort':env['ABORT']=True
            if kind=='node':env['HASNODE']=True
            if kind=='thrust':ship.THRUST=1
            if kind=='pilot':ship.CONTROL.PILOTMAINTHROTTLE=.1
            if kind=='warp':env['WARP']=1
            if kind=='falling':ship.STATUS='SUB_ORBITAL'
            if kind=='body-switch':env['KUNIVERSE'].ACTIVEVESSEL=NS()
            if kind=='pe':ship.PERIAPSIS=-1
            if kind=='ecc':ship.ORBIT.ECCENTRICITY=float('nan')
            if kind=='patch':ship.ORBIT.HASNEXTPATCH=True
            if kind=='burn':state.update(burn_started='true',burn_pending='true')
            if kind=='wrong-phase':state['phase']='SCIENCE_ENTRY'
            if kind=='unreachable':ship.ORBIT.INCLINATION=0
            if kind=='no-fuel':env['STAGE'].DELTAV.VACUUM=0
            if kind=='bad-profile':world['loaded']=False
            before=state.copy()
            entry.call(COMMAND,'_cmdLandsite',env)
            accepted=kind in ('coords','waypoint') or (kind=='no-fuel' and not air)
            assert bool(overrides)==accepted,(air,kind,state,events)
            if accepted:
                assert overrides['TARGET_LAT']==12 and overrides['TARGET_LNG']==45
                assert overrides['TARGET_LOCK']==1 and overrides['LANDING_AUTO_TARGET']==0
                assert state['phase']==('ATMO_DEORBIT' if air else 'LAND_DEORBIT')
                assert state['mission_id']==before['mission_id'] and state['launch_time']==1000
                assert state['landing_site_context']==env['landingOrbitContext']()
                assert not env['HASNODE'] and not events
            else:assert state==before and not events
    env,ship,state,events,_,_=fixture()
    checked=[]
    preflight=env['entryLandingPreflight']
    env['entryLandingPreflight']=lambda:checked.append(preflight()) or checked[-1]
    env['phaseLandingReview']()
    assert checked and checked[0]['OK'] and checked[0]['CHUTES']==4
    assert state['phase']=='LANDING_REVIEW' and events==['cutoff','orbit','solar','hold']
    print('PASS: parking review never advances or creates a node; explicit waypoint/numeric site preserves identity, and unsafe orbit/control/context/hardware/coordinates cannot write landing intent')


def check_selection_prefetch():
    env,ship,state,events,_,_=fixture(False)
    env.update(MISSION_CACHE_NEXT_BAND=1,opts=native(dict(lat=12,lng=45)),
               bootLibBandRoots=lambda name:Items([name]),
               missionTypeConditionalRoots=lambda _:Items(['optional']),
               missionTypeCacheRoots=lambda band,phase:Items(['landing','return_setup']),
               missionAppendUnique=lambda dest,src:dest.extend(src),bootLibResolve=lambda roots:events.append(list(roots)) or roots,
               BOOT_CACHE_PENDING=False,BOOT_CACHE_LIBS=Items(),
               bootCacheNextBand=lambda:events.append(state['phase']))
    entry.call(COMMAND,'_cmdLandsite',env)
    assert events[-1]=='LAND_DEORBIT',events
    assert events[0]==['LAND_DEORBIT','optional','landing','return_setup']


def check_repeat_selection():
    for air in (False,True):
        for case in ('waypoint','coords','missing','stale','unlocked','flexible','node','pending',
                     'started','deorbit','unreachable','wrong-body-phase','abort','thrust','changed','hardware'):
            env,ship,state,events,overrides,world=fixture(air)
            if not air:
                ship.BODY.NAME='Mun'
                state['mission_id']='mun_lander_return'
            overrides.update(RETURN_PE=44000,LANDING_LIGHT_MODE='SUNLIT',
                             LANDING_RADIO_MODE='OFFLINE',LANDING_REQUIRE_KERBIN=0)
            env.update(opts=native(dict(lat=16.439944,lng=-50.152854)),
                       stateRemove=lambda key:state.pop(key,None))
            entry.call(COMMAND,'_cmdLandsite',env)
            assert overrides['TARGET_LAT']==16.439944
            if air:state['atmo_deorbit_plan']={'lat':16.439944}
            env.update(overrides)
            env['opts']=Map()
            world['waypoint']=NS(GEOPOSITION=NS(LAT=native(0),LNG=native(24)))
            if case=='coords':env['opts']=native(dict(lat=-7,lng=0))
            if case=='missing':world['waypoint']=0
            if case=='stale':state['landing_site_context']='other flight'
            if case=='unlocked':env['TARGET_LOCK']=0
            if case=='flexible':env['LANDING_FLEXIBLE_SITE']=1
            if case=='node':env['HASNODE']=True
            if case=='pending':state['burn_pending']='true'
            if case=='started':state['burn_started']='true'
            if case=='deorbit':state['deorbit_burn_started']='true'
            if case=='unreachable':
                ship.ORBIT.INCLINATION=0
                world['waypoint'].GEOPOSITION.LAT=native(30)
            if case=='wrong-body-phase':state['phase']='LAND_DEORBIT' if air else 'ATMO_DEORBIT'
            if case=='abort':env['ABORT']=True
            if case=='thrust':ship.THRUST=1
            if case=='changed':
                def changed():
                    state['landing_site_context']='changed'
                    return world['waypoint']
                env['selectedWaypoint']=changed
            if case=='hardware':env['STAGE'].DELTAV.VACUUM=0
            before=state.copy()
            expected=overrides.copy()
            entry.call(COMMAND,'_cmdLandsite',env)
            if case=='changed':before['landing_site_context']='changed'
            if case in ('waypoint','coords') or (case=='hardware' and not air):
                lat,lng=(-7,0) if case=='coords' else (0,24)
                expected.update(TARGET_LAT=lat,TARGET_LNG=lng)
                before.pop('atmo_deorbit_plan',None)
            assert overrides==expected and state==before and not events,(air,case,state,overrides)
    print('PASS: repeat landsite changes only the selected coordinates, preserves radio and return policy, and refuses stale or unsafe replacements')


def check_nearby_site():
    # Boot 015 center grade. Surrounding terrain is synthetic.
    for case in ('steep','safe','review','replace','no-flat','moved','cleared','selected',
                 'none','invalid','abort','switch','node','warp','pending',
                 'context','unlocked','air','scan','radius','oversized','missing','dateline','pole'):
        env,ship,state,events,overrides,world=fixture(False)
        ship.BODY.NAME='Mun';ship.BODY.RADIUS=200000
        state.update(mission_id='mun_lander_return',phase='LAND_DEORBIT')
        state['landing_site_context']=env['landingOrbitContext']()
        lat,lng=53.9938835917737,53.3915904501249
        if case=='dateline':lng=179.999
        if case=='pole':lat=89.999
        if case=='review':state['phase']='LANDING_REVIEW'
        if case in ('review','replace','no-flat','moved','cleared'):
            world['waypoint']=NS(GEOPOSITION=NS(LAT=native(lat),LNG=native(lng)))
        if case=='air':ship.BODY.ATM.EXISTS=True
        if case=='context':state['landing_site_context']='other'
        if case=='pending':state['burn_pending']='true'
        radius={'radius':0,'oversized':2001,'none':2000,'invalid':12}.get(case,100)
        env.update(opts=native(radius),HASNODE=native(False),BOOT_LIB_RAN=Items([] if case=='missing' else ['landing_math']),
                   CONSTANT=NS(PI=math.pi),CEILING=math.ceil,fixture_wait=lambda _:None,
                   LANDING_TERRAIN_MAX_SLOPE=5,LANDING_REQUIRE_SITE=0,LANDING_SITE_SCAN_ENABLE=int(case=='scan'),
                   LANDING_FLEXIBLE_SITE=0,TARGET_LOCK=int(case!='unlocked'),
                   TARGET_LAT=native(16.439944 if world['waypoint'] else lat),
                   TARGET_LNG=native(-50.152854 if world['waypoint'] else lng))
        samples=[]
        def distance(a,b):
            hav=math.sin(math.radians(a-lat)/2)**2+math.cos(math.radians(lat))*math.cos(
                math.radians(a))*math.sin(math.radians(b-lng)/2)**2
            return 2*ship.BODY.RADIUS*math.asin(math.sqrt(hav))
        def grade(a,b,step):
            d=distance(a,b)
            assert -90<=a<=90 and -180<=b<=180 and d<=radius+1e-6 and step==20
            samples.append(d)
            if case=='abort':env['ABORT']=True
            if case=='switch':env['KUNIVERSE'].ACTIVEVESSEL=NS()
            if case=='node':env['HASNODE'].value=True
            if case=='warp':env['WARP']=1
            if case=='moved':world['waypoint'].GEOPOSITION.LNG=native(0)
            if case=='cleared':world['waypoint']=0
            if case=='selected':world['waypoint']=NS(GEOPOSITION=NS(LAT=native(1),LNG=native(2)))
            if case=='invalid':return -1 if len(samples)%2 else math.nan
            if case=='safe':return .02
            if case in ('none','no-flat') or d<49:return .402358949290864
            return .01 if a>lat else .06
        env.update(landingTerrainGrade=grade,RUNONCEPATH=lambda path:None,
                   landingNearby=lambda *args:entry.call(NEARBY,'landingNearby',env,*args))
        overrides.update(RETURN_PE=52500,TARGET_DEORBIT_RESERVE_DV=1250,
                         TARGET_LAT=env['TARGET_LAT'],TARGET_LNG=env['TARGET_LNG'],LANDING_RADIO_MODE='OFFLINE')
        before=state.copy();old=overrides.copy()
        entry.call(COMMAND,'_cmdLandsite',env)
        assert overrides['RETURN_PE']==52500 and overrides['TARGET_DEORBIT_RESERVE_DV']==1250
        assert len(samples)<1000 and not events and overrides['LANDING_RADIO_MODE']=='OFFLINE'
        if case in ('steep','safe','review','replace','dateline','pole'):
            assert state['phase']=='LAND_DEORBIT' and overrides['TARGET_LOCK']==1
            assert overrides['LANDING_FLEXIBLE_SITE']==0 and overrides['LANDING_ECONOMY_TERMINAL_RETARGET']==0
            a,b=overrides['TARGET_LAT'],overrides['TARGET_LNG']
            if case=='safe':assert (a,b)==(lat,lng) and samples==[0]
            else:
                assert abs(distance(a,b)-50)<1e-6 and max(samples)<51
                if case!='pole':assert a>lat
        else:
            assert state==before and overrides==old,case
            if case in ('none','no-flat','invalid'):assert abs(max(samples)-radius)<1e-6
            if case in ('moved','cleared','selected'):assert len(samples)>1
            if case in ('context','pending','unlocked','air','scan','radius','oversized','missing'):assert not samples
    print('PASS: radius search prefers the active waypoint, falls back to the saved site, handles poles and date line, and preserves the target on navigation changes or failure')


def check_landing_reserve():
    command=(ROOT/'cmd/landingreserve.ks').read_text()
    for case in ('single','restore','invalid','text','mission','phase','body','visit','site',
                 'abort','node','pending','started','deorbit','thrust','warp','suborbital'):
        env,ship,state,events,overrides,_=fixture(False)
        ship.BODY.NAME='Minmus'
        state.update(mission_id='minmus_contract_lander_return',phase='LAND_DEORBIT')
        state['landing_site_context']=env['landingOrbitContext']()
        overrides.update(TARGET_LAT=.221365,TARGET_LNG=-47.22008,TARGET_LOCK=1,
                         SHAPE_RESERVE_DV=900,EXCURSION_RESERVE_DV=500,RETURN_PE=52000)
        env['reserveDv']=native(dict(restore=900,invalid=0,text='700').get(case,700))
        if case=='mission':state['mission_id']='minmus_lander'
        if case=='phase':state['phase']='LAND_ASSIST'
        if case=='body':ship.BODY.NAME='Ike'
        if case=='visit':state['surface_visit']=1
        if case=='site':state['landing_site_context']='old'
        if case=='abort':env['ABORT']=True
        if case=='node':env['HASNODE']=True
        if case=='pending':state['burn_pending']='true'
        if case=='started':state['burn_started']='true'
        if case=='deorbit':state['deorbit_burn_started']='true'
        if case=='thrust':ship.THRUST=1
        if case=='warp':env['WARP']=1
        if case=='suborbital':ship.STATUS='SUB_ORBITAL'
        before=state.copy()
        expected=overrides.copy()
        if case in ('single','restore'):expected['TARGET_DEORBIT_RESERVE_DV']=env['reserveDv']
        entry.call(command,'_cmdLandingReserve',env)
        assert overrides==expected and state==before and not events,case
    print('PASS: first Minmus approach reserve changes only on explicit idle, site-confirmed requests')


def check_legacy_ops_upgrade():
    legacy=dict(LANDING_RELEASE_DECOUPLER_TAG='',LANDING_RELEASE_AFTER_BRAKE=0,
                LANDING_SITE_SCAN_ENABLE=1,LANDING_SUN_MIN_ELEV=5,LANDING_SUN_MAX_ELEV=85,
                LANDING_SUN_PREFERRED_ELEV=30,LANDING_LIGHT_SUN_WEIGHT=.1,
                TARGET_DEORBIT_PASS_LOOKAHEAD_ROTATIONS=0,TARGET_DEORBIT_SCAN_ORBITS=4,
                TARGET_DEORBIT_NORMAL_DV_CAP=10,TARGET_DEORBIT_RESERVE_DV=0,DEORBIT_CROSSTRACK_AUTHORITY_KM=.5)
    for mid in ('ike_lander_ops','ike_orbital_surveyor_ops'):
        for status,begun in (('ORBITING',False),('ORBITING',True),('SUB_ORBITAL',False)):
            cfg=profile(mid.removesuffix('_ops'))['IKE_MISSION_SETTINGS']
            env=dict(cfg,cn='Espoir',mid=mid,SHIP=NS(STATUS=status),
                stateGet=lambda key,default='':('true' if begun else 'false'),
                LIST=lambda *xs:Items(xs))
            if mid=='ike_lander_ops':env.update(legacy)
            env.update(SCIENCE_MANUAL=0,CAPTURE_INC=-1,CAPTURE_PE=150000,LANDING_AUTO_TARGET=1,
                       LANDING_TARGET_REVIEW_REQUIRED=0)
            # Observe global SETs just as profile boot does.
            from check_minmus_kolniya import execute
            execute(function_body(BOOT,'bootMissionProfileIntent'),env)
            assert env['SCIENCE_MANUAL']==int(mid=='ike_lander_ops')
            if status=='ORBITING' and not begun:
                assert env['CAPTURE_INC']==90
                if mid=='ike_orbital_surveyor_ops':assert env['CAPTURE_PE']==env['SHAPE_PE']==70000
                else:
                    assert all(env[key]==cfg[key] for key in legacy)
                    assert env['LANDING_TARGET_REVIEW_REQUIRED']==1 and env['LANDING_AUTO_TARGET']==0
                    assert env['SEQUENCE'].index('LANDING_REVIEW')<env['SEQUENCE'].index('LAND_DEORBIT')
            else:
                assert env['CAPTURE_INC']==-1 and env['LANDING_TARGET_REVIEW_REQUIRED']==0
                if mid=='ike_lander_ops':
                    assert all(env[key]==legacy[key] for key in legacy)
                    env.update(SHIP=NS(STATUS='ORBITING'),stateGet=dict(phase='LAND_ASSIST').get)
                    execute(function_body(BOOT,'bootMissionProfileIntent'),env)
                    assert all(env[key]==legacy[key] for key in legacy)
                    for launch in ('old','1000'):
                        saved=dict(launch_time='1000',ike_landing_ready='Ike:ike_lander_ops:'+launch)
                        env.update(SHIP=NS(STATUS='SUB_ORBITAL'),stateGet=saved.get)
                        execute(function_body(BOOT,'bootMissionProfileIntent'),env)
                        assert env['LANDING_RELEASE_AFTER_BRAKE']==int(launch=='1000')
    profile_=profile('ike_lander')
    env=dict(legacy,cn='Espoir',mid='ike_lander_ops',SHIP=NS(STATUS='LANDED'),
             stateGet={}.get,LIST=lambda *xs:Items(xs))
    execute(function_body(BOOT,'bootMissionProfileIntent'),env)
    assert env['SEQUENCE']==profile_['IKE_FLYBY_SEQUENCE']
    for key in ('HOP_TOLERANCE','HOP_RETURN_RESERVE_DV','HOP_LANDING_RESERVE_DV','HOP_MIN_EC',
                'LANDING_LIGHT_MODE','LANDING_SUN_MIN_ELEV','LANDING_KERBIN_MIN_ELEV','LANDING_RADIO_MODE'):
        assert env[key]==profile_['IKE_MISSION_SETTINGS'][key],key
    deps,phases,_=dependency_tables((ROOT/'lib/dependencies.ks').read_text())
    ordinary=closure(phases['science_entry'],deps)
    assert 'entry_landing' not in ordinary and 'atmo_deorbit' not in ordinary
    assert {'landing_review','entry_landing_math'}<=closure(phases['landing_review'],deps)
    print('PASS: old generated Ike profiles upgrade only while uncommitted in orbit; suborbital/begun descent retains its recipe, and powered atmospheric control stays outside ordinary science entry')


def check_old_deorbit_routes_to_review():
    source=(ROOT/'lib/landing_deorbit.ks').read_text()
    for selected in (False,True):
        env,ship,state,events,_,_=fixture(False)
        state['phase']='LAND_DEORBIT'
        if selected:state['landing_site_context']=env['landingOrbitContext']()
        env.update(LANDING_TARGET_REVIEW_REQUIRED=1,HASNODE=True,
            landingApplyMissionConfig=lambda:None,
            vesselLandingPrepareRoles=lambda:events.append('roles') or False)
        entry.call(source,'phaseLandDeorbit',env)
        assert state['phase']==('LAND_DEORBIT' if selected else 'LANDING_REVIEW')
        assert events==(['roles','hold'] if selected else ['hold']) and env['HASNODE']
    print('PASS: an old unselected orbital LAND_DEORBIT checkpoint redirects before roles/search/node deletion; saved selected intent bypasses only the review gate and still meets ordinary safety guards')


if __name__=='__main__':
    check_hold_and_site_command()
    check_selection_prefetch()
    check_repeat_selection()
    check_nearby_site()
    check_landing_reserve()
    check_legacy_ops_upgrade()
    check_old_deorbit_routes_to_review()
