"""Landing band/track loading and radio policy; not native KSP validation."""
from types import SimpleNamespace as NS

from check_boot_install import fixture as disk_fixture, Items
from check_codebase import ROOT, function_body, dependency_tables, closure
from check_runtime_contracts import KList, run


def check_ike_cache():
    source=function_body((ROOT/'lib/landing_deorbit.ks').read_text(),'_ikeLandingReady')
    cache=function_body((ROOT/'lib/landing_config.ks').read_text(),'ikeDescentCached')
    deps,phases,_=dependency_tables((ROOT/'lib/dependencies.ks').read_text())
    roots=['core',*phases['land_assist'],*phases['land']]
    conditional=function_body((ROOT/'lib/mission_type.ks').read_text(),'missionTypeConditionalRoots')
    def extra(band):
        return run(conditional,dict(bandKey=band,LANDING_FLEXIBLE_SITE=0,SCIENCE_MANUAL=1,
                   SEQUENCE=KList(['LAND_ASSIST','SURFACE_SCIENCE','SURFACE_REVIEW','DONE']),LIST=lambda *xs:KList(xs)))
    for fault in ('ok','assist','landing_brake','landing_coast','payload_landing','power','surface_review','hop_plan','zero','stale',
                  'craft/Espoir','missions/Espoir/ike_lander_ops','policy','separator'):
        state={}
        env=dict(LANDING_RELEASE_AFTER_BRAKE=int(fault!='policy'),LANDING_RELEASE_DECOUPLER_TAG='lander_decoupler',
                 mid='ike_lander' if fault=='assist' else 'ike_lander_ops',STAGE=NS(NUMBER=1),
                 vesselLandingReleaseInfo=lambda:dict(OK=fault!='separator',REASON='release-tag-unavailable'),
                 LIST=lambda *xs:KList(xs),dependencyLibs=lambda:deps,
                 bootLibBandRoots=lambda b:KList(roots) if b=='LANDING' else None,
                 missionTypeConditionalRoots=extra,missionExtraLibs=lambda:[],
                 missionAppendUnique=lambda dst,src:dst.extend(src),
                 bootLibAppendResolved=lambda dst,key,deps:dst.extend(closure([key],deps)),
                 bootLocalScriptPath=lambda key:'' if key==fault else key,
                 bootLibArchiveOnly=lambda key:False,CORE=NS(VOLUME=NS(FREESPACE=40000)),
                 BOOT_SYNC_SKIPPED=KList(['landing_main'] if fault=='stale' else []),
                 OPEN=lambda key:NS(SIZE=0 if key=='landing_main' and fault=='zero' else 100),
                 landingOrbitContext=lambda:'Ike:ike_lander_ops:1000',stateSet=state.__setitem__)
        env['ikeDescentCached']=lambda mid:run(cache,dict(env,mid=mid))
        assert run(source,env)==(fault in ('ok','assist')),fault
        assert ('ike_landing_ready' in state)==(fault=='ok')
    print('PASS: only a complete local Ike descent and enabled release can arm the saved handoff')


def check_no_blackout_admission_gate():
    source=(ROOT/'lib/deorbit_burn.ks').read_text()
    deps,phases,_=dependency_tables((ROOT/'lib/dependencies.ks').read_text())
    assert 'landingHandoffReady' not in source
    assert 'bootLibEnsureCached' not in source
    assert 'landing_handoff' not in closure(phases['land_deorbit'],deps)
    assert not (ROOT/'lib/landing_handoff.ks').exists()
    # Loading remains a band transition after burn completion. All existing
    # trajectory, lighting, staging, attitude and cutoff checks remain.
    for guard in ('landingLightNodeAllowed(', 'vesselLandingPrepareRoles()',
                  'VANG(SHIP:FACING:FOREVECTOR', 'vesselLandingCleanup()',
                  'beforeBurn:CALL('):
        assert guard in source,guard
    advance=function_body((ROOT/'lib/landing_deorbit.ks').read_text(),'_advanceAfterLandDeorbit')
    assert 'bootLibBandForPhase' in advance and 'REBOOT.' in advance
    conditional=function_body((ROOT/'lib/mission_type.ks').read_text(),'missionTypeConditionalRoots')
    env=dict(bandKey='LANDING',LANDING_FLEXIBLE_SITE=0,SEQUENCE=Items(['LAND_ASSIST','SURFACE_RETURN_SETUP']),
             LIST=lambda *xs:Items(xs))
    roots=run(conditional,env)
    assert {'landing_coast','landing_brake','return_setup'}<=set(roots)
    assert 'landing_main' not in closure(phases['land_deorbit'],deps)
    print('PASS: no blanket cache admission, physical guards/post-burn reboot remain, and LANDING loads both tracks and its conditional return provider')


def check_cached_track_retention():
    source=function_body((ROOT/'lib/landing_main.ks').read_text(),'_landingEnsureStateTrack')
    assert 'DELETEPATH' not in source
    env,files,events,state=disk_fixture(linked=False)
    files['1:/lib/landing_brake.ksm']=('ksm','SET fixtureBrakeLoaded TO TRUE.')
    env.update(landingActiveTrack='',landingLoadedTracks=Items(),landingAbortFlag=False,
               stateName='BRAKING_BURN')
    # The script resolver expects native string suffixes, supplied by Text.
    from check_boot_install import Text
    env['_landingTrackForState']=lambda _:Text('landing_brake')
    env['run_body'](source)
    assert env['fixtureBrakeLoaded'] and env['landingActiveTrack']=='landing_brake'
    assert '1:/lib/landing_brake.ksm' in files
    assert not any(e[0]=='compile' for e in events)
    print('PASS: existing cached tracks continue to load offline and remain available for reboots; removing pre-burn admission does not disable caching')


def check_shared_radio_policy():
    from check_landing_light import environment
    env=environment(kerbin_longitude=180)
    from check_surface_return import read_settings
    policy=read_settings((ROOT/'lib/landing_radio.ks').read_text(),{},'GLOBAL')
    env.update({k:KList(v) if isinstance(v,list) else v for k,v in policy.items()})
    env.update(LANDING_REQUIRE_KERBIN=1,LANDING_LIGHT_MODE='SUNLIT')
    for name in ('Mun','Minmus'):
        env['SHIP'].BODY.NAME=name
        assert env['landingRequireKerbin']()==0
        light=env['landingPlanningLight'](0,0,env['TIME'].SECONDS,True)
        assert light['KERBIN']<0 and light['OK']
        assert not env['landingPlanningLight'](0,180,env['TIME'].SECONDS,True)['OK']
    env['SHIP'].BODY.NAME='Ike'
    assert env['landingRequireKerbin']()==1
    # Removing the relay declaration restores the direct-view fallback.
    env.update(LANDING_RELAY_BODIES=KList(), LANDING_REQUIRE_KERBIN=0,LANDING_LIGHT_MODE='ANY')
    env['SHIP'].BODY.ORBIT=NS(ECCENTRICITY=.1)
    for name in ('Mun','Minmus'):
        env['SHIP'].BODY.NAME=name
        assert env['landingRequireKerbin']()==1 and env['landingLightActive']()
        assert not env['landingLightAt'](0,0,env['TIME'].SECONDS)['OK']
    env['LANDING_RELAY_BODIES']=KList(['Minmus'])
    env['LANDING_REQUIRE_KERBIN']=1 # Old economy profiles migrate globally.
    assert env['landingRequireKerbin']()==0
    assert env['landingLightAt'](0,0,env['TIME'].SECONDS)['OK']
    env['LANDING_RADIO_MODE']='DIRECT'
    assert env['landingRequireKerbin']()==1
    env['LANDING_RADIO_MODE']='OFFLINE'
    assert env['landingRequireKerbin']()==0
    env['LANDING_RADIO_MODE']='TYPO'
    assert env['landingLightActive']() and not env['landingLightAt'](0,0,env['TIME'].SECONDS)['OK']
    # Committed-diversion policy can still waive radio explicitly. This
    # does not change any physical landing admission limit.
    env['LANDING_RADIO_MODE']='DIRECT'
    assert env['landingLightAt'](0,0,env['TIME'].SECONDS,0,0)['OK']
    print('PASS: Mun/Minmus relays waive direct view while retaining sunlight, fallback and explicit radio policies')


if __name__=='__main__':
    check_ike_cache()
    check_no_blackout_admission_gate()
    check_cached_track_retention()
    check_shared_radio_policy()
