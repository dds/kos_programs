"""Execute conditional orbital landing loads and their disabled-search path.

Pass --compiled-dir to check a complete compiled lib directory against C1.5.
"""
import argparse
from pathlib import Path
import re
from types import SimpleNamespace as NS

from check_codebase import ROOT, closure, dependency_tables, function_body
from check_runtime_contracts import KList, run
from check_surface_return import read_settings


TYPE = (ROOT/'lib/mission_type.ks').read_text()
LAND = (ROOT/'lib/landing_deorbit.ks').read_text()
FLAGS = ('SCIENCE_MANUAL', 'LANDING_FLEXIBLE_SITE', 'LANDING_AUTO_TARGET', 'LANDING_REQUIRE_SITE', 'LANDING_SITE_SCAN_ENABLE')


def flags(profile):
    # Use the real declarations/profile assignments, without evaluating
    # unrelated vehicle defaults or the rest of the generated mission.
    env = {}
    for declaration, source in (('GLOBAL', TYPE), ('SET', profile)):
        lines = '\n'.join(line for line in source.splitlines()
                          if re.match(rf'{declaration} (?:{"|".join(FLAGS)})\b', line))
        read_settings(lines, env, declaration)
    return env


def check_optional_dependency_closure():
    deps, phases, _ = dependency_tables((ROOT/'lib/dependencies.ks').read_text())
    retained = {'deorbit_targeting', 'deorbit_burn', 'landing_deorbit_lead',
                'landing_prediction', 'landing_stage_brake', 'vessel_hardware',
                'landing_roles', 'thrust_cutoff', 'landing_light',
                'landing_light_math', 'landing_radio'}
    optional = {'landing_site', 'landing_light_wait', 'landing_light_search'}
    for mission, expected in (('mun_target_science_return', set()),
                              ('minmus_economy_return', optional)):
        env = flags((ROOT/f'missions/RO9/{mission}.ks').read_text())
        env.update(bandKey='LAND_DEORBIT', SEQUENCE=KList(), LIST=lambda *xs:KList(xs))
        roots = run(function_body(TYPE, 'missionTypeConditionalRoots'), env)
        loaded = set(closure(phases['land_deorbit'] + roots, deps))
        assert retained <= loaded, retained-loaded
        assert loaded & optional == expected, (mission, loaded & optional)
        exports = '\n'.join((ROOT/f'lib/{name}.ks').read_text() for name in loaded)
        for symbol in ('executeDeorbitNode', 'landingDeorbitNodeReady',
                       'landingDeorbitNodeAccepted', 'landingLightNodeAllowed',
                       'landingPredictBrake', 'vesselLandingPrepareRoles', 'thrustCutoffOk'):
            assert re.search(rf'GLOBAL FUNCTION {symbol}\b', exports), (mission, symbol)
        if not expected:
            assert not re.search(r'GLOBAL FUNCTION (?:landingLitGroundTrack|selectScanSatLandingSite)\b', exports)
    env = flags('SET LANDING_REQUIRE_SITE TO 1.')
    env.update(bandKey='LAND_DEORBIT', SEQUENCE=KList(), LIST=lambda *xs:KList(xs))
    roots = run(function_body(TYPE, 'missionTypeConditionalRoots'), env)
    assert 'landing_site' in closure(roots, deps)
    # Flags must already exist when the core plans its conditional closure.
    assert 'mission_type' in closure(['core'], deps)
    libraries = '\n'.join(path.read_text() for path in (ROOT/'lib').glob('*.ks'))
    for name in FLAGS + ('LANDING_SITE_SCAN_RADIUS', 'LANDING_SITE_SCAN_STEP', 'LANDING_SITE_MAX_SLOPE'):
        assert len(re.findall(rf'GLOBAL {name} IS\b', libraries)) == 1, name
    print('PASS: actual fixed-site profile omits optional ground-track/search/wait/picker code; economy and required-site policies retain it; powered forecast, native admission, radio, staging and cutoff providers remain offline')


def check_disabled_picker_and_required_site():
    source = function_body(LAND, '_landingTargetedDeorbit')
    for enabled, required, expected in ((0,0,True), (0,1,False), (1,0,True)):
        calls = []
        env = dict(LANDING_SITE_SCAN_ENABLE=enabled, LANDING_REQUIRE_SITE=required,
                   LEXICON=lambda *xs:dict(zip(xs[::2],xs[1::2])),
                   CONFIG=NS(IPU=2000), LANDING_MIN_IPU=2000, _landingTargetPassUT=12345, _landingSpentNodes=[],
                   landingResolveTarget=lambda:dict(FOUND=True,LAT=-10.590,LNG=99.490,SOURCE='locked config'),
                   targetedDeorbitAt=lambda *xs:calls.append(('plan',xs)) or True)
        if enabled or required:
            env['selectScanSatLandingSite'] = lambda *xs:calls.append(('scan',xs)) or dict(FOUND=False)
        result = run(source,env)
        assert result is expected, (enabled,required,result)
        assert ('scan' in [row[0] for row in calls]) == bool(enabled or required)
        if expected:
            assert calls[-1] == ('plan',(-10.590,99.490,0,0,False,12345,env['_landingSpentNodes']))
        else:
            assert all(row[0]!='plan' for row in calls)
    print('PASS: fixed-target planning executes without a picker symbol and keeps its coordinates/pass; required-site failure still prevents planning, and enabled scanning still runs')


def check_boot_planning_and_cleanup():
    boot = (ROOT/'lib/boot_lib.ks').read_text()
    deps, phases, _ = dependency_tables((ROOT/'lib/dependencies.ks').read_text())
    for automatic in (False,True):
        env = flags('SET LANDING_AUTO_TARGET TO '+str(int(automatic))+'.')
        env.update(SEQUENCE=KList(['LAND_DEORBIT']), LIBS=KList(), LIST=lambda *xs:KList(xs),
                   db='LAUNCH', SHIP=NS(STATUS='ORBITING'), stateGet=lambda *_:'LAND_DEORBIT',
                   stateSet=lambda *_:None, phaseSequenceEnsurePrelaunch=lambda seq:seq,
                   bootEnsureInitialPhase=lambda _:None, bootLibBandForPhase=lambda *_:'LAND_DEORBIT',
                   bootLibBandRoots=lambda _:KList(phases['land_deorbit']),
                   bootLibResolve=lambda roots:KList(closure(roots,deps)),
                   missionTypeCacheRoots=lambda *_:KList(), missionExtraLibs=lambda:KList(),
                   missionAppendUnique=lambda dest,src:dest.extend(x for x in src if x not in dest))
        env['missionTypeConditionalRoots']=lambda band:run(
            function_body(TYPE,'missionTypeConditionalRoots'),dict(env,bandKey=band))
        wl = run(function_body(boot,'bootPlannedMissionLibs'),env)
        keep = {}
        def prune(path,names):
            keep[path]=list(names)
            return 0
        env.update(vn='RO9',wl=wl,missionVehicle='RO9',BOOT_CACHE_LIBS=KList(),
                   CORE=NS(TAG='',VOLUME=NS(FREESPACE=8510)),
                   bootLibArchiveOnly=lambda _:False, bootPruneDir=prune,
                   bootPruneMissionPlans=lambda *_:0,bootPruneLogs=lambda:0,EXISTS=lambda _:False)
        run(function_body(boot,'bootCleanup'),env)
        assert 'landing_light' in keep['1:/lib'] and 'landing_prediction' in keep['1:/lib']
        assert ('landing_light_wait' in keep['1:/lib']) is automatic
        assert ('landing_light_search' in keep['1:/lib']) is automatic
        assert 'landing_site' not in keep['1:/lib']
    print('PASS: actual boot planner passes conditional closure into actual cleanup; fixed-site boots release unused wait/search libraries while automatic boots retain them, with validation and forecast retained in both')


def check_return_cache():
    from check_espoir_fleet import Map, profile
    boot = (ROOT/'lib/boot_lib.ks').read_text()
    deps, phases, bands = dependency_tables((ROOT/'lib/dependencies.ks').read_text())
    band_table = Map({k.upper():KList(p.upper() for p in ps) for k,ps in bands.items()})
    env = flags('')
    env.update(profile('mun_lander_return'))
    env.update(SHIP=NS(BODY=NS(NAME='Mun',ATM=NS(EXISTS=False))), MISSION_ASSIST_ROUTE=KList(),
               LIST=lambda *xs:KList(xs), dependencyBands=lambda:band_table,
               bootLibPhaseRoots=lambda pn:KList(phases[pn.lower()]),
               bootLibBandForPhase=lambda pn,default:next((b for b,ps in band_table.items() if pn in ps),default),
               bootLibAddUnique=lambda xs,x:None if x in xs else xs.append(x),
               missionAppendUnique=lambda dest,src:dest.extend(x for x in src if x not in dest),
               missionHasPayload=lambda _:False)
    def bind(source,name,key):
        body = function_body(source,name)
        env[name] = lambda arg:run(body,dict(env,**{key:arg}))
    bind(boot,'bootLibBandRoots','band')
    bind(TYPE,'surfaceReturnRoots','bandKey')
    bind(TYPE,'missionTypeConditionalRoots','bandKey')

    def loaded(band):
        return closure(env['bootLibBandRoots'](band)+env['missionTypeConditionalRoots'](band),deps)

    def retained(band):
        cache = run(function_body(TYPE,'missionTypeCacheRoots'),
                    dict(env,bandKey=band,currentPhase=band))
        return loaded(band) | closure(cache,deps)

    footprints = {}
    for current, successor in [('LAND_PREP','LANDING_REVIEW'),('LANDING_REVIEW','LAND_DEORBIT')]:
        footprints[current] = retained(current)
        assert footprints[current] == loaded(current) | loaded(successor)
    installed = retained('LAND_DEORBIT')
    active = loaded('LAND_DEORBIT')
    landing = loaded('LANDING')
    assert landing <= installed and 'landing_divert' not in installed
    assert {'landing_light_math','landing_radio','landing_diagnostics','landing_stage_brake'} <= landing
    env['LANDING_FLEXIBLE_SITE']=1
    assert retained('LAND_DEORBIT') == installed | {'landing_divert'}
    assert loaded('LANDING') == landing | {'landing_divert'}
    env['LANDING_FLEXIBLE_SITE']=0
    assert {'landing_brake','landing_coast','science_surface','science_flight','sample_storage','return_setup','solar','recovery'} <= installed
    assert loaded('SURFACE_REVIEW') <= installed
    assert not installed & {'launch','launch_payload','flightplan','ui','prelaunch_plan','hop_control','hop'}
    env.update(SEQUENCE=KList(['HOP','LAND_ASSIST','HOP_REVIEW']),stateGetNum=lambda *_:1)
    after=loaded('SURFACE_SCIENCE') | loaded('SURFACE_REVIEW') | loaded('RETURN_SETUP') | loaded('HOP')
    assert after <= retained('LANDING')
    assert after | loaded('LANDING') <= retained('HOP')
    env['SHIP'].BODY.NAME='Ike'
    env['SCIENCE_MANUAL']=1
    for band in ('HOP','LANDING'):
        cached=retained(band)
        assert {'hop_control','surface_review','science_surface','power','landing_light_math'} <= cached
        assert 'return_setup' not in cached
    env['SHIP'].BODY.NAME='Mun'
    env['SCIENCE_MANUAL']=0
    env['stateGetNum']=lambda *_:0
    assert 'science_surface' not in retained('HOP') | retained('LANDING')
    env.update(MISSION_TYPE='surface_return', LAUNCH_PLANE_MODE='', CAPTURE_LAN=-1,
               SEQUENCE=KList(['PRELAUNCH','LAUNCH','PARK','RETURN_SETUP']))
    for band in ('PRELAUNCH','LAUNCH'):
        assert loaded(band) <= installed, loaded(band)-installed
    assert {'launch_core','ascent','thrust_cutoff','launch_window'} <= loaded('LAUNCH')
    env['SEQUENCE'].append('FAIR')
    assert 'launch_payload' in loaded('LAUNCH')
    env['CAPTURE_LAN']=20
    assert 'prelaunch_plan' in loaded('PRELAUNCH')
    env.update(MISSION_TYPE='surface_rdv',CAPTURE_LAN=-1)
    assert 'prelaunch_plan' in loaded('PRELAUNCH')
    env['SHIP'].BODY.ATM.EXISTS=True
    assert {'launch','launch_payload','launch_core','recovery'} <= loaded('LAUNCH')
    assert 'ascent' not in loaded('LAUNCH')
    print('PASS: Mun return caches vacuum ascent and PARK through landing, preserves plane planning and isolates MJ')
    footprints['LAND_DEORBIT'] = installed
    return ({phase: libs | {'boot_lib', 'rocket_craft', 'resume'} for phase, libs in footprints.items()},
            installed - active)


def check_compiled_budget(footprints, cache_only, directory):
    # C1.5 before the split, 327328 bytes of installed libraries and a
    # low-water reading of 40187 free. Hold the other disk use constant.
    for phase, installed in footprints.items():
        used = sum((directory / (lib+'.ksm')).stat().st_size for lib in installed)
        if phase == 'LAND_DEORBIT':
            cache = sum((directory / (lib+'.ksm')).stat().st_size for lib in cache_only)
            print(f'LAND_DEORBIT: {used-cache} current and shared bytes, {cache} offline handoff bytes')
        free = 40187 + 327328 - used
        goal = 60000 if phase == 'LAND_DEORBIT' else 150000
        if free < goal:
            raise AssertionError(f'{phase} estimated free {free} below {goal} ({used} library bytes)')
        print(f'PASS: {phase} {used} library bytes, estimated {free} free at C1.5 baseline')


def check_storage_warning():
    stats = function_body((ROOT/'lib/phases.ks').read_text(), '_logPhaseStats')
    for phase, free, warn in [('LAND_DEORBIT',59999,True),('LAND_DEORBIT',60000,False),
                              ('LAND_ASSIST',20000,False)]:
        warnings = []
        # The source interpreter normally ignores log calls.
        run(re.sub(r'mLogWarn\(.*?\)\.', 'warnFixture(TRUE).', stats),
            dict(phase=phase,CORE=NS(VOLUME=NS(FREESPACE=free)),
                 warnFixture=warnings.append))
        assert bool(warnings) == warn
    print('PASS: deorbit storage warning below 60000 bytes, no change to mission control')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--compiled-dir',type=Path)
    args = parser.parse_args()
    installed, cache_only = check_return_cache()
    if args.compiled_dir:
        check_compiled_budget(installed,cache_only,args.compiled_dir)
    check_storage_warning()
    check_optional_dependency_closure()
    check_disabled_picker_and_required_site()
    check_boot_planning_and_cleanup()
