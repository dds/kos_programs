"""Source-driven route/reboot/ignition contracts; no KSP hop flight runner."""
import json
import math
import re
from types import SimpleNamespace as NS

import check_landing_guidance as ks
from check_codebase import ROOT, function_body, mask, command_entrypoint_errors, dependency_tables, closure
from check_runtime_contracts import KList

HOP='\n'.join((ROOT/f'lib/{name}.ks').read_text() for name in ('hop_plan','hop','hop_control','surface_launch'))


def without_prints(nodes):
    return [(statement,without_prints(yes),without_prints(no)) for statement,yes,no in nodes
            if not statement.startswith('PRINT ')]


def execute(name,env,*args):
    source=function_body(HOP,name)
    params=re.findall(r'PARAMETER (\w+)',source)
    local=dict(env);local.update(zip(params,args))
    source=source.replace('UNTIL ABORT','UNTIL route_cancelled()')
    source=source.replace('WAIT UNTIL KUNIVERSE:TIMEWARP:ISSETTLED.','fixture_settle().')
    source=source.replace('UNLOCK STEERING.','unlock_steering().').replace('REBOOT.','reboot().')
    try:ks.run(without_prints(ks.parse(source)),local)
    except ks.Returned as result:return result.value


class Items(KList):
    def CONTAINS(self,item):return item in self


class Lex(dict):
    LENGTH=property(len)


class Reboot(Exception):pass


def waypoint(lat,lng):
    # WaypointValue exposes coordinates through GeoCoordinates, unlike SHIP.
    return NS(NAME="Val's Ridge",GEOPOSITION=NS(LAT=lat,LNG=lng),
              ISSELECTED=True,BODY=NS(NAME='Minmus'))


def fixture():
    state=dict(phase='HOP_REVIEW',hop_route_active=True,hop_route_body='Minmus',hop_route_index=0,
               hop_route_sites=KList([KList([0,1]),KList([0,2])]),hop_inflight=True,
               hop_route_restore=Lex(SEQUENCE=Items(['LAND_ASSIST','SURFACE_RETURN_SETUP']),
                                      RETURN_PE=53000,LANDING_FLEXIBLE_SITE=1))
    updates={};events=[];keys=[]
    def reload(reason,phase,band):state.update(phase=phase,lib_band=band,reload_reason=reason)
    def reboot():raise Reboot()
    def wait(seconds):env['TIME'].SECONDS+=seconds
    env=dict(stateGet=lambda key,default='':state.get(key,default),
             stateGetNum=lambda key,default=0:state.get(key,default),
             stateSet=lambda key,value:state.update({key:value}),stateRemove=lambda key:state.pop(key,None),stateSaveReloadState=reload,
             missionOverrideUpdate=lambda values:updates.update(values),
             LIST=lambda *args:KList(args),LEXICON=lambda *args:Lex(zip(args[::2],args[1::2])),
             SHIP=NS(STATUS='LANDED',LATITUDE=0,LONGITUDE=1,ALTITUDE=0,
                     BODY=NS(NAME='Minmus',ATM=NS(EXISTS=False),RADIUS=60000,MU=.491*60000**2),DELTAV=NS(VACUUM=2000),
                     VELOCITY=NS(SURFACE=NS(MAG=0))),
             STAGE=NS(DELTAV=NS(VACUUM=1300)),MIN=min,MAX=max,SQRT=math.sqrt,FLOOR=math.floor,
             SIN=lambda value:math.sin(math.radians(value)),HOP_PITCH=45,HOP_MAX_BURN_SECONDS=90,HOP_MAX_AP_KM=5,HOP_TOLERANCE=100,
             HOP_MIN_EC=0,HOP_RETURN_RESERVE_DV=700,HOP_LANDING_RESERVE_DV=180,SURFACE_RETURN_MIN_DV=0,
             ABORT=False,HASNODE=False,TIME=NS(SECONDS=0),ABS=abs,CHAR=chr,TAN=lambda value:math.tan(math.radians(value)),
             LANDING_TERRAIN_MAX_SLOPE=5,landingTerrainGrade=lambda *args:0,
             vesselLandingPrepareRoles=lambda:True,selectedWaypoint=lambda:0,ROUND=round,bootLibBandForPhase=lambda name:'RETURN_SETUP',fixture_settle=lambda:None,
             _hopRestoreSavedLimits=lambda:None,_hopWritePromptCommand=lambda:None,thrustCutoffOk=lambda:events.append('cutoff') or True,unlock_steering=lambda:events.append('unlock'),
             yieldToPrompt=lambda:events.append('yield'),reboot=reboot,fixture_wait=wait,route_cancelled=lambda:env['ABORT'],
             geoDistance=lambda *args:1000,mLogError=lambda *args:None)
    class Input:
        @property
        def HASCHAR(self):return bool(keys)
        def GETCHAR(self):return keys.pop(0)
    env['TERMINAL']=NS(INPUT=Input())
    for name in ('hopCeilingM','hopLongDefaults','hopRangeLimitM','hopRouteRangeOk','hopRouteBudget','hopRouteFuelOk',
                 'hopConditionsOk','hopNewSiteOk','hopSiteSlopeOk','_hopSurfaceReady','hopDestinationAllowed','hopArmRoute',
                 '_hopScheduleSite','hopContinue','hopWaypoint','hopReturn',
                 'hopReviewPhase','hopRouteRestoreSettings','hopSelectSite','hopFinishRoute'):
        env[name]=lambda *args,name=name:execute(name,env,*args)
    env['_hopFinishRoute']=lambda economy=False,rebootNow=True:execute('_hopFinishRoute',env,economy,rebootNow)
    return env,state,updates,events,keys


def check_review_and_reboot():
    env,state,updates,events,keys=fixture()
    execute('phaseHopReview',env)
    assert events[0]=='cutoff' and events[-1]=='yield' and state['hop_route_index']==0
    assert not state['hop_inflight'] and not updates and 2<=env['TIME'].SECONDS<=2.3
    try:execute('hopContinue',env)
    except Reboot:pass
    else:raise AssertionError('no next-leg reboot')
    saved=json.loads(json.dumps(state))
    assert saved['hop_route_index']==0 and saved['hop_route_pending']==1 and saved['phase']=='HOP'
    assert updates==dict(HOP_TARGET_LAT=0,HOP_TARGET_LNG=2)
    execute('_hopApplyPending',env)
    state['hop_route_pending']=1
    execute('_hopApplyPending',env)
    assert state['hop_route_index']==1 and 'hop_route_pending' not in state
    state['phase']='HOP_REVIEW'
    try:execute('hopContinue',env)
    except Reboot:pass
    else:raise AssertionError('no original mission reboot')
    assert state['phase']=='SURFACE_RETURN_SETUP'
    assert updates['RETURN_PE']==53000 and updates['LANDING_FLEXIBLE_SITE']==1
    assert updates['SEQUENCE']==['LAND_ASSIST','SURFACE_RETURN_SETUP']
    print('PASS: settled touchdown yields without input; explicit hopContinue advances one persisted site and after the last restores original return policy without changing mission identity')


def check_budget_and_recovery():
    env,state,updates,events,keys=fixture()
    for available,stage,allowed in ((2000,1300,True),(800,1300,False),(2000,100,False)):
        env['SHIP'].DELTAV.VACUUM=available;env['STAGE'].DELTAV.VACUUM=stage
        assert env['hopRouteFuelOk'](1000)==allowed
    env['SHIP'].DELTAV.VACUUM=800
    execute('hopContinue',env)
    assert not updates and state['hop_route_index']==0
    phase=function_body(HOP,'phaseHop')
    assert phase.index('IF SHIP:STATUS <> "LANDED"')<phase.index('stateSet("hop_inflight",TRUE)')
    assert re.search(r'_hopPrepLandingAssist\(\)\.\s*REBOOT\.',phase)
    assert 'HOP_SURFACE_RECOVERY' in phase and 'hopReviewPhase()' in phase
    assert '_hopTuneThrustLimit' not in HOP and 'stateSet("hop_thrust_limits"' not in phase
    assert not re.search(r'\bSTAGE\s*\.',mask(HOP))
    assert not re.search(r'SET ABORT TO FALSE',mask(HOP))
    assert phase.index('ignition alignment not achieved')<phase.index('LOCK THROTTLE TO surfaceLaunchThrottle(hopThrottle,watch)')
    assert 'SET hopThrottle TO 0.' in phase and 'VDOT(SHIP:FACING:FOREVECTOR,SHIP:UP:VECTOR) > 0' in phase
    assert 'thrustCutoffOk().' in phase
    print('PASS: whole-vessel and permitted-stage budgets protect return and landing allowances; interrupted launch goes to descent/review, no hop stages or clears Abort, and initial/live actual-attitude guards own throttle')


def check_review_wait_policy():
    review=function_body(HOP,'phaseHopReview')
    assert review.index('SET WARP TO 0.')<review.index('_hopRestoreSavedLimits()')
    assert 'WAIT UNTIL KUNIVERSE:TIMEWARP:ISSETTLED.' in review and 'SET BRAKES TO TRUE.' in review
    assert 'TERMINAL:INPUT' not in HOP
    assert not re.search(r'\b(?:ADDALARM|kacEnsureAlarm|orientForSolar|enterSolarCoast)\s*\(',review)
    for fault in ('airborne','body','abort','node','moving','wrong-phase','inactive','roles','terrain','unknown-terrain'):
        env,state,updates,events,keys=fixture()
        if fault=='airborne':env['SHIP'].STATUS='FLYING'
        if fault=='body':env['SHIP'].BODY.NAME='Mun'
        if fault=='abort':env['ABORT']=True
        if fault=='node':env['HASNODE']=True
        if fault=='moving':env['SHIP'].VELOCITY.SURFACE.MAG=1
        if fault=='wrong-phase':state['phase']='HOP'
        if fault=='inactive':state['hop_route_active']=False
        if fault=='roles':env['vesselLandingPrepareRoles']=lambda:False
        if fault in ('terrain','unknown-terrain'):env['landingTerrainGrade']=lambda *args:1 if fault=='terrain' else -1
        execute('hopContinue',env)
        assert not updates and 'hop_route_pending' not in state,fault
    env,state,updates,events,keys=fixture()
    env['SHIP'].VELOCITY.SURFACE.MAG=1
    execute('phaseHopReview',env)
    assert env['TIME'].SECONDS>=10 and events[-1]=='yield' and not updates
    print('PASS: review settles at1x with brakes then yields, never listens for keys or invents alarms/solar; prompt actions reject unsafe surface/body/Abort/nodes/phase/staging/terrain and moving saves time out safely')


def check_waypoint_and_economy_return():
    env,state,updates,events,keys=fixture()
    execute('hopWaypoint',env)
    assert not updates and len(state['hop_route_sites'])==2
    env['selectedWaypoint']=lambda:waypoint(1,3)
    try:execute('hopWaypoint',env)
    except Reboot:pass
    assert state['hop_route_sites']==[[0,1],[1,3]] and state['hop_route_pending']==1
    assert updates==dict(HOP_TARGET_LAT=1,HOP_TARGET_LNG=3)
    env,state,updates,events,keys=fixture()
    state['hop_route_index']=1
    env['selectedWaypoint']=lambda:waypoint(2,4)
    try:execute('hopWaypoint',env)
    except Reboot:pass
    assert state['hop_route_sites']==[[0,1],[0,2],[2,4]] and state['hop_route_pending']==2
    env,state,updates,events,keys=fixture()
    try:execute('hopReturn',env)
    except Reboot:pass
    assert not state['hop_route_active'] and state['phase']=='SURFACE_RETURN_SETUP'
    assert updates['SEQUENCE']==['SURFACE_RETURN_SETUP'] and updates['RETURN_PE']==52000
    assert updates['RETURN_PE_MIN']==52000
    assert updates['RETURN_KSC_TARGET']==0 and updates['RETURN_PE_TOLERANCE']==1000
    assert updates['RETURN_SEQUENCE']==['ESCAPE','COAST','MCC','AEROBRAKE','DESCENT','DONE']
    assert updates['SURFACE_RETURN_PARKING_ALT']==10000
    assert 'mission_id' not in state and 'hop_route_pending' not in state
    for profile in ('mun_lander_return','minmus_contract_lander_return','minmus_lander'):
        env,state,updates,events,keys=fixture()
        state.update(vehicle='Espoir',mission_id=profile)
        try:execute('hopReturn',env)
        except Reboot:pass
        assert state['phase']=='SURFACE_RETURN_SETUP' and not state['hop_route_active']
        if profile=='minmus_lander':
            assert updates['RETURN_KSC_TARGET']==1
            assert updates['RETURN_PE']==58000 and updates['RETURN_PE_MIN']==57000
            assert updates['AEROBRAKE_AP_BURN']==1 and updates['AEROBRAKE_AP_RESERVE_DV']==10
        else:
            assert updates==state['hop_route_restore'] and 'RETURN_SEQUENCE' not in updates
    print('PASS: waypoint command replaces/appends only the next leg; explicit hopReturn abandons the route for economy Kerbin return through normal ascent/entry phases with profile-specific KSC targeting')


def check_local_prompt_script():
    lines=[];deleted=[]
    writer=function_body(HOP,'_hopWritePromptCommand')
    writer=re.sub(r'^\s*LOG (.*) TO wrapperPath\.$',r'fixture_log(\1,wrapperPath).',writer,flags=re.M)
    env=dict(CHAR=chr,EXISTS=lambda path:True,DELETEPATH=deleted.append,
             fixture_log=lambda line,path:lines.append(line))
    ks.run(ks.parse(writer),env)
    source='\n'.join(lines)
    assert deleted==['1:/run/hop.ks'] and not command_entrypoint_errors(source)
    assert source.startswith('PARAMETER action IS "continue".')
    body=function_body(source,'_hopPrompt').replace('WAIT UNTIL KUNIVERSE:TIMEWARP:ISSETTLED.','fixture_settle().')
    # Each call starts a fresh program context: no prior library functions
    # survive the Godspeed prompt. Bootstrap/craft/mission must be reloaded.
    for action in ('continue','waypoint','return','unknown'):
        for configured in (False,True):
            calls=[]
            env=dict(action=action,ABORT=False,SHIP=NS(STATUS='LANDED',THRUST=0,
                     CONTROL=NS(MAINTHROTTLE=0,PILOTMAINTHROTTLE=0)),
                     RUNPATH=lambda path:calls.append(('run',path)),
                     fixture_settle=lambda:None,bootPreamble=lambda:calls.append(('preamble',)),
                     bootLibLoad=lambda name:calls.append(('load',name)),
                     stateGet=lambda key,default='':{'vehicle':'RO9','mission_id':'minmus_economy_return'}.get(key,default),
                     HOMECONNECTION=NS(ISCONNECTED=False),
                     bootApplyMissionConfig=lambda *args:calls.append(('profile',args)) or configured,
                     hopContinue=lambda:calls.append(('action','continue')),
                     hopWaypoint=lambda:calls.append(('action','waypoint')),
                     hopReturn=lambda:calls.append(('action','return')))
            try:ks.run(without_prints(ks.parse(body)),env)
            except ks.Returned:pass
            assert calls[:4]==[('run','1:/lib/boot_lib'),('preamble',),('load','hop'),('load','craft/RO9')]
            assert calls[4]==('profile',('RO9','minmus_economy_return',False))
            assert calls[5:]==([('action',action)] if configured and action!='unknown' else [])
    review=function_body(HOP,'phaseHopReview')
    assert review.index('_hopWritePromptCommand()')<review.rindex('yieldToPrompt()')
    assert '"1:/run/hop"' in review and 'CHAR(34)' in review
    print('PASS: review writes a wrapped local script before yielding; printed RUNPATH actions start fresh offline contexts, reload cached hop/craft/profile, refuse missing settings and never call old interpreter function pointers')


def check_command_and_offline_band():
    cmd=(ROOT/'cmd/hoproute.ks').read_text()
    assert not command_entrypoint_errors(cmd)
    source=function_body(cmd,'_cmdHoproute')
    for unsafe in ('STAGE.','LOCK THROTTLE','REBOOT.','missionOverrideClear','missionProfileBegin'):
        assert unsafe not in mask(cmd),unsafe
    assert 'SHIP:STATUS <> "LANDED"' in source and 'HASNODE' in source
    assert 'hopSiteSlopeOk(site)' in source
    assert 'grade >= 0 AND grade <= TAN(LANDING_TERRAIN_MAX_SLOPE)' in function_body(HOP,'hopSiteSlopeOk')
    arm=function_body(HOP,'hopArmRoute')
    assert 'hopArmRoute(' in source and 'hop_route_restore' in arm and 'hop_route_sites' in arm
    assert 'bootApplyMissionConfig' in source
    assert 'mission_id", "hop"' not in source
    deps,phases,bands=dependency_tables((ROOT/'lib/dependencies.ks').read_text())
    assert 'hop' in closure(phases['hop_review'],deps)
    assert 'hop_review' in bands['hop']
    cache=function_body((ROOT/'lib/mission_type.ks').read_text(),'missionTypeCacheRoots')
    assert 'SEQUENCE:CONTAINS("HOP_REVIEW")' in cache
    assert 'LIST("landing_main","landing_coast","landing_brake")' in cache
    assert 'RETURN LIST("hop")' in cache
    assert 'hop_control' in closure(phases['hop'],deps)
    assert 'hop_control' not in closure(phases['hop_auto_review'],deps)
    print('PASS: route setup never ignites/reboots and preserves mission guards; ballistic control and surface review are separate, with only next-band cache retention')



def check_route_command_execution():
    cmd=(ROOT/'cmd/hoproute.ks').read_text()
    assert 'PARAMETER toleranceM IS -1.' in cmd
    source=function_body(cmd,'_cmdHoproute')
    source=source.replace('RUNPATH("1:/lib/boot_lib").','')
    for failure in ('valid','abort','node','not-landed','atmosphere','raw','pilot','physical','stage-budget',
                    'terrain','unknown-terrain','long-leg','second-leg','lower-ceiling','bad-tolerance'):
        env,state,updates,events,keys=fixture()
        state['hop_route_active']=False
        env['SHIP'].BODY.ATM=NS(EXISTS=False)
        env['SHIP'].THRUST=0;env['SHIP'].CONTROL=NS(MAINTHROTTLE=0,PILOTMAINTHROTTLE=0)
        env.update(HASNODE=False,sites=KList([KList([0,1]),KList([0,2])]),returnReserveDv=700,
                   toleranceM=750,pitchDeg=45,maxBurnSeconds=90,maxApKm=5,hopTwr=2.5,
                   bootPreamble=lambda:None,bootLibLoad=lambda *args:None,
                   bootApplyMissionConfig=lambda *args:True,HOMECONNECTION=NS(ISCONNECTED=True),
                   vesselLandingPrepareRoles=lambda:True,SEQUENCE=Items(['LAND_ASSIST','SURFACE_RETURN_SETUP']),
                   TARGET_LAT=0,TARGET_LNG=0,TARGET_LOCK=0,TARGET_WAYPOINT='',LANDING_USE_WAYPOINTS=0,
                   LANDING_FLEXIBLE_SITE=1,LANDING_ECONOMY_BRAKE=1,LANDING_STAGE_BRAKE_CREDIT=1,
                   LANDING_POWERED_LEAD=0,LANDING_STAGE_DISCARD_HSPEED=0,RELOAD_AFTER_LAND_ASSIST=0,LANDING_TERRAIN_MAX_SLOPE=5,
                   ABS=abs,TAN=lambda value:math.tan(math.radians(value)),landingTerrainGrade=lambda *args:0)
        if failure=='valid':env['HOP_RETURN_RESERVE_DV']=1100
        if failure=='abort':env['ABORT']=True
        if failure=='node':env['HASNODE']=True
        if failure=='not-landed':env['SHIP'].STATUS='FLYING'
        if failure=='atmosphere':env['SHIP'].BODY.ATM.EXISTS=True
        if failure=='raw':env['SHIP'].CONTROL.MAINTHROTTLE=.1
        if failure=='pilot':env['SHIP'].CONTROL.PILOTMAINTHROTTLE=.1
        if failure=='physical':env['SHIP'].THRUST=1
        if failure=='stage-budget':env['STAGE'].DELTAV.VACUUM=100
        if failure=='terrain':env['landingTerrainGrade']=lambda *args:1
        if failure=='unknown-terrain':env['landingTerrainGrade']=lambda *args:-1
        if failure=='long-leg':env['geoDistance']=lambda *args:20000
        if failure=='second-leg':env['geoDistance']=lambda *args:20000 if args[3]==2 else 1000
        if failure=='lower-ceiling':env.update(geoDistance=lambda *args:18224,maxApKm=4)
        if failure=='bad-tolerance':env['toleranceM']=49
        try:ks.run(without_prints(ks.parse(source)),env)
        except ks.Returned:pass
        assert bool(updates)==(failure=='valid'),failure
        assert state['hop_route_active']==(failure=='valid'),failure
        if failure=='valid':
            assert updates['HOP_TOLERANCE']==750 and state['hop_route_restore']['HOP_TOLERANCE']==100
            assert state['hop_route_restore']['HOP_RETURN_RESERVE_DV']==1100
            assert state['phase']=='HOP' and state['hop_route_restore']['SEQUENCE']==['LAND_ASSIST','SURFACE_RETURN_SETUP']
            assert 'mission_id' not in state and updates['HOP_RETURN_RESERVE_DV']==700
    print('PASS: actual command configures without launching, retains restore intent, and rejects Abort/nodes/non-surface/atmosphere/throttle/terrain/range/insufficient permitted-stage fuel before saving a route')


def check_selected_waypoint_command():
    from check_espoir_fleet import native
    nearby_source=(ROOT/'lib/landing_nearby.ks').read_text()
    from check_entry_landing import call
    cmd=(ROOT/'cmd/hop.ks').read_text()
    assert 'PARAMETER toleranceM IS -1.' in cmd
    assert not command_entrypoint_errors(cmd)
    assert 'PARAMETER targetLat IS "waypoint".' in cmd and 'PARAMETER targetLng IS "".' in cmd
    assert 'PARAMETER maxApKm IS 6.5.' in cmd and 'PARAMETER maxApKm IS 6.5.' in (ROOT/'cmd/hoproute.ks').read_text()
    command_nodes=without_prints(ks.parse(function_body(cmd,'_cmdHop')))
    route_nodes=without_prints(ks.parse(function_body((ROOT/'cmd/hoproute.ks').read_text(),'_cmdHoproute')))
    waypoint_nodes=without_prints(ks.parse(function_body((ROOT/'lib/utils.ks').read_text(),'selectedWaypoint')))
    def invoke(nodes,env):
        # Simulated KSP state changes during a ring scan must be visible
        # to the command on return. Keep child scripts in their own scopes.
        try:ks.run(nodes,env if nodes is command_nodes or nodes is route_nodes else dict(env))
        except ks.Returned as result:return result.value
    for fault in ('valid','numeric','numeric-active','numeric-bad','numeric-limits','numeric-close',
                  'pin-close','first-close','ike','ike-dark','active','missing','unselected','foreign','abort','node',
                  'airborne','moving','atmosphere','raw','pilot','physical','profile',
                  'identity','fuel','terrain','active-wrong-phase','radius','radius-active','radius-flat',
                  'radius-steep','radius-low-fuel','radius-moved','radius-warp','radius-node',
                  'radius-switch','radius-abort','radius-invalid','radius-zero','radius-huge'):
        env,state,updates,events,keys=fixture()
        active=fault in ('active','active-wrong-phase','radius-active','pin-close','numeric-active','numeric-bad','numeric-limits','numeric-close')
        state.update(vehicle='Espoir',mission_id='minmus_contract_lander_return',
                     phase='HOP_REVIEW' if active else 'SURFACE_REVIEW',hop_route_active=active)
        wp=waypoint(1.214,-45.200)
        waypoints=KList([wp]);runs=[]
        env['SHIP'].THRUST=0;env['SHIP'].CONTROL=NS(MAINTHROTTLE=0,PILOTMAINTHROTTLE=0)
        env.update(targetLat='waypoint',targetLng='',toleranceM=-1,pitchDeg=45,
                   maxBurnSeconds=90,maxApKm=6.5,hopTwr=2.5,bootPreamble=lambda:None,
                   bootLibLoad=lambda *_:None,bootApplyMissionConfig=lambda *_:fault!='profile',
                   HOMECONNECTION=NS(ISCONNECTED=True),ALLWAYPOINTS=lambda:waypoints,
                   SEQUENCE=Items(['LAND_ASSIST','SURFACE_SCIENCE','SURFACE_REVIEW','SURFACE_RETURN_SETUP']),
                   TARGET_LAT=1.460,TARGET_LNG=-42.638,TARGET_LOCK=1,TARGET_WAYPOINT='',
                   LANDING_USE_WAYPOINTS=0,LANDING_FLEXIBLE_SITE=0,LANDING_ECONOMY_BRAKE=1,
                   LANDING_STAGE_BRAKE_CREDIT=1,LANDING_POWERED_LEAD=1,LANDING_STAGE_DISCARD_HSPEED=0,
                   RELOAD_AFTER_LAND_ASSIST=0)
        if fault.startswith('ike'):
            state['mission_id']='ike_lander_ops'
            env['SHIP'].BODY.NAME=wp.BODY.NAME='Ike'
            env['SHIP'].DELTAV.VACUUM=550
            env.update(SEQUENCE=Items(['LAND_ASSIST','SURFACE_SCIENCE','SURFACE_REVIEW','DONE']),
                       HOP_RETURN_RESERVE_DV=100,HOP_MIN_EC=.75,LANDING_LIGHT_TIME_MARGIN=300,
                       shipPowerFraction=lambda unknown:.8,landingLightAt=lambda *_:dict(OK=True),
                       landingLightWindow=lambda *_:dict(OK=fault=='ike',REASON='eclipse',SUN=45,KERBIN=17))
        env['selectedWaypoint']=lambda:invoke(waypoint_nodes,env)
        def runpath(path,*args):
            runs.append(path)
            if path=='0:/cmd/hoproute.ks':
                child=dict(env);child.update(zip(('sites','returnReserveDv','toleranceM',
                    'pitchDeg','maxBurnSeconds','maxApKm','hopTwr'),args))
                # RUNPATH shares kOS globals with the route writer, but
                # keeps its arguments in the child script's local scope.
                child['hopArmRoute']=lambda *params:execute('hopArmRoute',child,*params)
                invoke(route_nodes,child)
        env['RUNPATH']=runpath
        if fault.startswith('radius'):
            env.update(targetLat=native({'radius-invalid':'bad','radius-zero':0,'radius-huge':2001}.get(fault,1000)),
                       HOP_MAX_AP_KM=5 if active else 6.5,WARP=0,KUNIVERSE=NS(ACTIVEVESSEL=env['SHIP']),
                       RUNONCEPATH=runs.append,CONSTANT=NS(PI=math.pi),CEILING=math.ceil,
                       COS=lambda a:math.cos(math.radians(a)),
                       landingNearby=lambda *args:call(nearby_source,'landingNearby',env,*args))
            # The steeper center is reachable. On the first ring the flattest
            # northern sample is outside this leg's range, so select south.
            limit=19000 if active else 50000
            env['geoDistance']=lambda x,y,a,b:limit+5 if a>1.215 else limit-100
            def terrain(a,b,step):
                if fault=='radius-moved':wp.GEOPOSITION.LNG=30
                if fault=='radius-warp':env['WARP']=1
                if fault=='radius-node':env['HASNODE']=True
                if fault=='radius-switch':env['KUNIVERSE'].ACTIVEVESSEL=NS()
                if fault=='radius-abort':env['ABORT']=True
                if fault=='radius-flat':return .01
                if fault=='radius-steep':return .5
                if a>1.215:return 0
                return .01 if a<1.192 else .20
            env['landingTerrainGrade']=terrain
            if fault=='radius-low-fuel':env['STAGE'].DELTAV.VACUUM=1
        if fault.startswith('numeric'):
            env.update(targetLat=native(91 if fault=='numeric-bad' else 1.214),targetLng=native(-45.200))
            waypoints.clear()
            if fault=='numeric-limits':env['pitchDeg']=50
        if fault in ('first-close','pin-close','numeric-close'):
            env['geoDistance']=lambda *_:4
        if fault=='missing':waypoints.clear()
        if fault=='unselected':wp.ISSELECTED=False
        if fault=='foreign':wp.BODY.NAME='Mun'
        if fault=='abort':env['ABORT']=True
        if fault=='node':env['HASNODE']=True
        if fault=='airborne':env['SHIP'].STATUS='FLYING'
        if fault=='moving':env['SHIP'].VELOCITY.SURFACE.MAG=1
        if fault=='atmosphere':env['SHIP'].BODY.ATM.EXISTS=True
        if fault=='raw':env['SHIP'].CONTROL.MAINTHROTTLE=.1
        if fault=='pilot':env['SHIP'].CONTROL.PILOTMAINTHROTTLE=.1
        if fault=='physical':env['SHIP'].THRUST=1
        if fault=='identity':state['mission_id']=''
        if fault=='fuel':env['STAGE'].DELTAV.VACUUM=1
        if fault=='terrain':env['landingTerrainGrade']=lambda *_:1
        if fault=='active-wrong-phase':state['phase']='HOP'
        restore=state['hop_route_restore'].copy()
        rebooted=False
        try:invoke(command_nodes,env)
        except Reboot:rebooted=True
        accepted=fault in ('valid','numeric','numeric-active','ike','active','radius','radius-active','radius-flat')
        assert bool(updates)==accepted,fault
        assert rebooted==(fault=='active'),fault
        assert state['mission_id']==('ike_lander_ops' if fault.startswith('ike') else '' if fault=='identity' else 'minmus_contract_lander_return')
        if accepted:
            assert state['phase']=='HOP'
            dest=[updates['HOP_TARGET_LAT'],updates['HOP_TARGET_LNG']]
            if fault in ('radius','radius-active'):
                assert abs(dest[0]-(1.214-math.degrees(25/60000)))<1e-7 and abs(dest[1]+45.2)<1e-7
            else:assert dest==[1.214,-45.2]
            if active:
                assert state['hop_route_restore']==restore and state['hop_route_pending']==1
                assert state['hop_route_sites'][1]==dest and '0:/cmd/hoproute.ks' not in runs
            else:
                assert state['hop_route_restore']['SEQUENCE']==env['SEQUENCE']
                assert updates['HOP_RETURN_RESERVE_DV']==(100 if fault=='ike' else 700) and state['hop_route_sites']==[dest]
                assert state['hop_science_visit']==int(fault=='ike')
                assert updates['HOP_MAX_AP_KM']==6.5
                assert updates['HOP_TOLERANCE']==100
        if fault in ('pin-close','numeric-close','numeric-bad','numeric-limits','first-close'):
            assert state['phase']==('HOP_REVIEW' if active else 'SURFACE_REVIEW')
            assert state['hop_route_sites']==[[0,1],[0,2]] and 'hop_route_pending' not in state
        if fault in ('radius-zero','radius-huge','radius-invalid'):
            assert not runs
    print('PASS: nearby hop checks actual range, slope, waypoint and vessel, protects fuel and arms without launch even during an active review')
    print('PASS: selected same-body waypoint arms the real first-hop route without ignition, numeric calls still work, active reviews reuse the original return plan, and missing/foreign waypoints or unsafe contexts leave the route unchanged')


def check_surface_liftoff():
    deps,phases,_=dependency_tables((ROOT/'lib/dependencies.ks').read_text())
    for root in ('ascent','hop_control'):
        assert 'surface_launch' in closure([root],deps)
    assert 'surface_launch' not in closure(phases['hop_review'],deps)
    phase=function_body(HOP,'phaseHop')
    assert phase.index('reserved return engine') < phase.index('surfaceLaunchLimits()') < phase.index('_hopTerrainPlan(')
    assert phase.rindex('surfaceLaunchLimits()') < phase.index('LOCK THROTTLE TO surfaceLaunchThrottle')
    assert 'THRUSTLIMIT' not in phase
    ascent=function_body((ROOT/'lib/ascent.ks').read_text(),'ascentAirlessToOrbit')
    assert ascent.index('launchWaitForLiftoff()') < ascent.index('surfaceLaunchLimits()') < ascent.index('LOCK THROTTLE TO surfaceLaunchThrottle')
    assert ascent.index('disarmAscentStaging()') < ascent.index('STATS ascent held')
    env,state,_,events,_=fixture()
    ship=env['SHIP']
    ship.THRUST=0
    ship.CONTROL=NS(MAINTHROTTLE=0,PILOTMAINTHROTTLE=0)
    ship.DELTAV.FORCECALC=lambda:events.append('recalc')
    ship.UP=NS(VECTOR=0)
    ship.FACING=NS(FOREVECTOR=3)
    env.update(WARP=0,KUNIVERSE=NS(ACTIVEVESSEL=ship),VANG=lambda a,b:abs(a-b),
               _surfaceLaunchIdle=lambda:execute('_surfaceLaunchIdle',env))
    def engine(limit,active=True,locked=False,multi=False,out=False):
        return NS(THRUSTLIMIT=limit,IGNITION=active,THROTTLELOCK=locked,MULTIMODE=multi,FLAMEOUT=out)
    ship.ENGINES=KList([engine(70.26958),engine(0),engine(12,False),engine(3,locked=True),
                        engine(4,multi=True),engine(5,out=True)])
    for obj,field,bad in [(ship,'THRUST',1),(ship,'STATUS','ORBITING'),(ship.CONTROL,'PILOTMAINTHROTTLE',1),
                          (ship.CONTROL,'MAINTHROTTLE',1),(env['KUNIVERSE'],'ACTIVEVESSEL',NS())]:
        old=getattr(obj,field)
        setattr(obj,field,bad)
        assert not execute('surfaceLaunchLimits',env)
        setattr(obj,field,old)
    assert not events and ship.ENGINES[0].THRUSTLIMIT==70.26958
    assert execute('surfaceLaunchLimits',env) and execute('surfaceLaunchLimits',env)
    assert [e.THRUSTLIMIT for e in ship.ENGINES]==[100,100,12,3,4,5] and events==['recalc']
    ship.ENGINES[0].THRUSTLIMIT=50
    env['fixture_wait']=lambda _:setattr(ship.ENGINES[0],'THRUSTLIMIT',50)
    assert not execute('surfaceLaunchLimits',env)
    env.update(HOP_TWR=2.5,shipTwr=lambda:2.5/.7026958,_hopLivePitch=lambda:90)
    assert execute('_hopPower',env)==1
    env['shipTwr']=lambda:20
    assert execute('_hopPower',env)==.2
    ship.STATUS='SUB_ORBITAL'
    env['shipTwr']=lambda:2.5/.7026958
    assert abs(execute('_hopPower',env)-.7026958)<1e-6
    env['_hopLivePitch']=lambda:45.3
    assert .98 < execute('_hopPower',env) <= 1
    env['shipTwr']=lambda:0
    assert execute('_hopPower',env)==0
    env['surfaceLaunchFailed']=lambda w:execute('surfaceLaunchFailed',env,w)
    for fault in ('no-liftoff','ground-tilt','operator abort',''):
        ship.STATUS='LANDED'
        ship.FACING.FOREVECTOR=3
        env['ABORT']=False
        watch=execute('surfaceLaunchWatch',env)
        def command():return execute('surfaceLaunchThrottle',env,.703,watch)
        assert command()==.703
        if fault=='no-liftoff': env['TIME'].SECONDS+=2.01
        if fault=='ground-tilt':ship.FACING.FOREVECTOR=12
        if fault=='operator abort':env['ABORT']=True
        if not fault:
            ship.STATUS='SUB_ORBITAL'
            env['TIME'].SECONDS+=45
            ship.FACING.FOREVECTOR=52
        assert command()==(0 if fault else .703) and watch['FAULT']==fault
        env['ABORT']=False
        ship.STATUS='SUB_ORBITAL'
        assert command()==(0 if fault else .703)
    # Run the actual ignition loop with a stuck lander. A failed launch
    # must return to the prompt without consuming a waypoint or rebooting.
    env,state,_,events,_=fixture()
    state['phase']='HOP'
    ship=env['SHIP']
    ship.UP=NS(VECTOR=0)
    ship.FACING=NS(FOREVECTOR=3)
    ship.THRUST=0
    ship.AVAILABLETHRUST=4
    ship.APOAPSIS=2756
    ship.VERTICALSPEED=0
    env.update(surfaceLaunchWatch=lambda:execute('surfaceLaunchWatch',env),
               surfaceLaunchFailed=lambda w:execute('surfaceLaunchFailed',env,w),
               fixture_lock=lambda *_:None,VANG=lambda a,b:abs(a-b),VDOT=lambda *_:1,
               _hopSteer=lambda _:3,_hopPower=lambda:1,biasDeg=0,shipTwr=lambda:3.56,
               vesselLandingThrust=lambda:4,maxAp=8000,minAp=500)
    loop=phase[phase.index('LOCAL burnStart IS TIME:SECONDS.'):phase.index('mLog("STATS hop cutoff')]
    try:ks.run(without_prints(ks.parse(loop.replace('UNLOCK STEERING.','unlock_steering().'))),env)
    except ks.Returned:pass
    assert 2 <= env['TIME'].SECONDS < 2.2 and events==['cutoff','unlock','yield']
    assert not state['hop_inflight'] and state['phase']=='HOP' and state['hop_route_index']==0
    print('PASS: surface limits reset once at idle, verified before ignition, stage isolation, Ike throttle, latched no-lift, tilt and Abort')


def check_limits_and_finish():
    env,state,updates,events,keys=fixture()
    engine1=NS(UID=101,THRUSTLIMIT=100);engine2=NS(UID=102,THRUSTLIMIT=80)
    env['SHIP'].ENGINES=KList([engine1,engine2])
    # Older flights may still have an interrupted hop snapshot.
    limits=[dict(UID=101,LIMIT=100),dict(UID=102,LIMIT=80)]
    engine1.THRUSTLIMIT=15;engine2.THRUSTLIMIT=20
    env['SHIP'].ENGINES=KList([engine2,engine1])
    execute('_hopRestoreThrustLimits',env,limits)
    assert engine1.THRUSTLIMIT==100 and engine2.THRUSTLIMIT==80
    state['hop_route_restore']['SEQUENCE']=Items(['PRELAUNCH','LAUNCH','PARK','RETURN_SETUP'])
    state['hop_route_index']=1
    try:execute('hopContinue',env)
    except Reboot:pass
    assert state['phase']=='PRELAUNCH' and not state['hop_route_active']
    # Review's local SEQUENCE assignment deliberately only controls the saved
    # handoff; the selected original profile is re-applied on reboot.
    phase=function_body(HOP,'phaseHop')
    assert phase.index('thrustCutoffOk()')<phase.index('_hopRestoreSavedLimits()')
    assert phase.index('IF NOT stopped')<phase.index('stateSet("hop_inflight",FALSE)')
    assert phase.count('_hopRestoreSavedLimits()')==1
    assert 'SHIP:ALTITUDE+MIN(configMaxAp' in phase
    print('PASS: saved limiter values identify engines by UID across reordered parts; legacy restoration follows physical cutoff, elevated launch terrain does not trip the Ap cap, and finishing an already-generated ascent leg resumes PRELAUNCH')


def check_downhill_cutoff():
    # Boots 025 and 030 accepted 712/732 m errors. Replay the actual cutoff
    # branches with those samples and synthetic post-cutoff predictions.
    phase=function_body(HOP,'phaseHop')
    setup=phase[phase.index('LOCAL impactTolerance IS'):phase.index('PRINT "  BALLISTIC HOP"')]
    loop=phase[phase.index('SET impactDist TO 999999.'):phase.index('IF done { SET hopThrottle')]
    def replay(tolerance,misses,ap=4600,floor=3611):
        env,*_=fixture()
        tr=NS(HASIMPACT=True)
        env.update(HOP_TOLERANCE=tolerance,arc={'FLOOR':floor-3611},minAp=floor,maxAp=4800,
                   HOP_TARGET_LAT=0,HOP_TARGET_LNG=0,startDist=4784,bestDist=999999,
                   ADDONS=NS(TR=tr),geoDistance=lambda lat,*args:lat,burnStart=0,
                   HOP_MAX_BURN_SECONDS=90,done=False)
        env['SHIP'].APOAPSIS=ap
        env["SHIP"].STATUS="SUB_ORBITAL"
        ks.run(without_prints(ks.parse(setup)),env)
        for index,miss in enumerate(misses):
            tr.IMPACTPOS=NS(LAT=miss,LNG=0)
            env['TIME'].SECONDS=37+index
            ks.run(ks.parse(loop),env)
            if env['done']:return env['reason'],env['impactDist']
    for miss in (712,732):
        assert replay(750,[miss,320,120,85])==('impact within tolerance',85)
    assert replay(50,[85,45])==('impact within tolerance',45)
    assert replay(100,[85],floor=4700) is None
    assert replay(750,[732],ap=4801)==('max apoapsis',732)
    assert replay(750,[732,180,230])==('passed best impact',230)
    assert replay(750,[2000,2260])==('impact diverging after best',2260)
    print('PASS: saved 750m downhill routes reject both premature cutoffs, retain tighter targets, terrain floor, divergence and apoapsis stops')


def check_terrain_arc():
    # C1.2 supplied a sea-level map pin. Use independently sampled terrain
    # and the recorded endpoints, with a synthetic hillside between them.
    from check_deorbit_geometry import fixture as globe
    env,*_=fixture()
    ship=env['SHIP']
    world=globe()
    ship.LATITUDE,ship.LONGITUDE,ship.ALTITUDE=1.4602,-42.638,3.
    env.update(HOP_TARGET_LAT=.221365,HOP_TARGET_LNG=-47.220081,HOP_TWR=2.5,
               HOP_MAX_BURN_SECONDS=90,TERRAIN_MIN_CLEARANCE=100,CEILING=math.ceil,shipTwr=lambda:8.4)
    def plan(terrain,cap=5000):
        def pin(lat,lng):
            loc=world['LATLNG'](lat,lng)
            loc.TERRAINHEIGHT=terrain((lng-ship.LONGITUDE)/(env['HOP_TARGET_LNG']-ship.LONGITUDE))
            loc.ALTITUDE=0
            return loc
        env['LATLNG']=pin
        def path(pos):
            loc=world['SHIP'].BODY.GEOPOSITIONOF(pos)
            return pin(loc.LAT,loc.LNG)
        ship.BODY.GEOPOSITIONOF=path
        return execute('_hopTerrainPlan',env,4970,cap)
    hill=lambda f:3+2510*min(1,max(0,(f-.35)/.58))
    arc=plan(hill)
    assert arc['OK'] and arc['RISE']==2510 and 45<arc['PITCH']<80,arc
    assert 2510+100<arc['FLOOR']<arc['CAP']<=5000
    assert not plan(hill,2400)['OK']
    assert not plan(lambda f:float('nan'))['OK']
    assert not plan(lambda f:5100 if .48<f<.52 else 0)['OK']
    assert plan(lambda f:0)['CAP']==4970*.25
    assert plan(lambda f:2200 if .47<f<.53 else 0)['FLOOR']>2200
    env['shipTwr']=lambda:2.55
    assert not plan(hill)['OK']
    env['shipTwr']=lambda:8.4
    env['HOP_MAX_BURN_SECONDS']=39
    assert not plan(hill)['OK']
    env['STAGE'].DELTAV.VACUUM=340
    assert env['hopRouteFuelOk'](4970) and not env['hopRouteFuelOk'](4970,arc['DV'])
    # Integrate the actual ramp commanded by _hopLivePitch, independent
    # of the planner's equivalent delayed horizontal impulse approximation.
    env.update(HOP_PITCH=arc['PITCH'])
    env['stateGetNum']=lambda key,default:3.
    x=z=vx=vz=t=0.
    dt=.1
    while z>0 or t==0:
        ship.ALTITUDE=z+3.
        if t<arc['SECONDS']:
            pitch=execute('_hopLivePitch',env)
            vx+=dt*.491*2.5/math.tan(math.radians(pitch))
            vz+=dt*.491*2.5
        vz-=dt*.491
        x+=dt*vx
        z+=dt*vz
        t+=dt
        if z+3<=hill(x/4970):break
        assert t<250
    assert abs(x-4970)<300,(x,arc)
    print(f'PASS: C1.2 uphill fixture pitch={arc["PITCH"]:.1f} burn={arc["SECONDS"]:.1f}s '
          f'idealized impact x={x:.0f}m vs 4970m; cap, ridge, invalid terrain, time and fuel guards')


def check_extended_hop():
    # C1.7 to Lenbal's Flat. Use measured coordinates and a synthetic plain.
    from check_deorbit_geometry import fixture as globe
    env,state,updates,*_=fixture()
    ship=env['SHIP']
    ship.LATITUDE,ship.LONGITUDE,ship.ALTITUDE=7.77585025,-165.6534121,3.464
    ship.BODY.MU=.4905*ship.BODY.RADIUS**2
    ship.DELTAV.VACUUM=env['STAGE'].DELTAV.VACUUM=1787.1
    target=(-3.15463687,-152.08053108)
    wp=waypoint(*target)
    wp.NAME="Lenbal's Flat"
    world=globe()
    def pin(lat,lng):
        loc=world['LATLNG'](lat,lng)
        loc.TERRAINHEIGHT=0
        return loc
    ship.BODY.GEOPOSITIONOF=lambda pos:NS(TERRAINHEIGHT=0)
    env.update(LATLNG=pin,HOP_TARGET_LAT=target[0],HOP_TARGET_LNG=target[1],
               HOP_TWR=2.5,HOP_MAX_BURN_SECONDS=90,TERRAIN_MIN_CLEARANCE=100,
               CEILING=math.ceil,shipTwr=lambda:8.19,selectedWaypoint=lambda:wp,
               COS=lambda x:math.cos(math.radians(x)),ARCSIN=lambda x:math.degrees(math.asin(x)),
               CONSTANT=NS(PI=math.pi))
    source=function_body((ROOT/'lib/utils.ks').read_text(),'geoDistance')
    def distance(a,b,c,d):
        try:ks.run(ks.parse(source),dict(env,lat1=a,lng1=b,lat2=c,lng2=d))
        except ks.Returned as result:return result.value
    env['geoDistance']=distance
    leg=distance(ship.LATITUDE,ship.LONGITUDE,*target)
    assert 18223<leg<18225,leg
    assert env['hopRouteRangeOk'](19000) and not env['hopRouteRangeOk'](19001)
    env['HOP_MAX_AP_KM']=4
    assert not env['hopRouteRangeOk'](leg) and env['hopRouteRangeOk'](15000)
    env['HOP_MAX_AP_KM']=5000
    assert env['hopCeilingM']()==5000 and env['hopRouteRangeOk'](leg)
    try:execute('hopWaypoint',env)
    except Reboot:pass
    assert state['phase']=='HOP' and updates['HOP_TARGET_LAT']==target[0]
    def plan():return execute('_hopTerrainPlan',env,leg,env['hopCeilingM']())
    arc=plan()
    assert arc['OK'] and 45<=arc['PITCH']<47 and 60<arc['SECONDS']<75,arc
    assert 0<arc['FLOOR']<4450<arc['CAP']<=5000 and 100<arc['DV']<115,arc
    assert env['hopRouteFuelOk'](leg,arc['DV'])
    env['HOP_MAX_AP_KM']=6.5
    assert env['hopRouteRangeOk'](50000) and not env['hopRouteRangeOk'](50001)
    state['hop_route_automatic']=True
    assert not env['hopRouteRangeOk'](24001)
    state['hop_route_automatic']=False
    env['HOP_MAX_BURN_SECONDS']=60
    assert not env['hopRouteRangeOk'](24001)
    env['HOP_MAX_BURN_SECONDS']=90
    far=execute('_hopTerrainPlan',env,24000,env['hopCeilingM']())
    assert far['OK'] and far['SECONDS']<90 and far['FLOOR']<5940<far['CAP']<=6500,far
    assert env['hopRouteFuelOk'](24000,far['DV'])
    # Boot 034: append Mauney's Defeat at manual review with the old
    # default pair. Keep the launch settings and return plan across reboot.
    state.update(phase='HOP_REVIEW',hop_inflight=False)
    ship.LATITUDE,ship.LONGITUDE=10.84798,-52.75746
    site=[-1.808900,-22.558864]
    restore=state['hop_route_restore'].copy()
    assert 34135<distance(ship.LATITUDE,ship.LONGITUDE,*site)<34136
    env['hopWaypoint'](site)
    assert state['phase']=='HOP' and state['hop_route_restore']==restore
    assert state['hop_route_sites'][state['hop_route_pending']]==site
    env['STAGE'].DELTAV.VACUUM=480
    assert env['hopRouteFuelOk'](leg) and not env['hopRouteFuelOk'](leg,arc['DV'])
    env['shipTwr']=lambda:2.6
    assert not plan()['OK']
    env.update(shipTwr=lambda:8.19,HOP_MAX_BURN_SECONDS=55)
    assert not plan()['OK']
    env['HOP_MAX_BURN_SECONDS']=90
    ship.BODY.GEOPOSITIONOF=lambda pos:NS(TERRAINHEIGHT=5100)
    assert not plan()['OK']
    print(f'PASS: C1.7 {leg:.0f}m flat hop pitch={arc["PITCH"]:.2f} burn={arc["SECONDS"]:.1f}s '
          f'launch={arc["DV"]:.1f}m/s. Range, stage, thrust, time and ridge checks enforced.')


def check_ike_conditions():
    from check_espoir_fleet import profile
    from check_landing_light import environment
    cfg=profile('ike_lander')['IKE_MISSION_SETTINGS']
    env,state,_,events,_=fixture()
    env.update(cfg)
    ship=env['SHIP']
    ship.BODY.NAME='Ike'
    ship.BODY.RADIUS=130000
    ship.BODY.MU=1.8568369e10
    ship.LONGITUDE=0
    assert abs(env['hopRouteBudget'](5000)-502.36)<.1
    env.update(shipPowerFraction=lambda unknown:.75)
    for sun,home,reason in [(0,-15,''),(-59,-15,'sun-below-margin'),(0,-73,'kerbin-below-margin'),
                            (-80,-15,'sun-below-margin'),(0,-85,'kerbin-below-margin')]:
        # During the next 600 s the destination rotates through the limit
        # in the second and third cases. Both sites are initially fine.
        light=environment(rotation=65518,sun_longitude=sun,kerbin_longitude=home)
        light.update(cfg)
        light['SHIP'].BODY.NAME='Ike'
        env.update({key:light[key] for key in ('landingLightAt','landingLightWindow','TIME','LANDING_LIGHT_TIME_MARGIN')})
        if sun==-59 or home==-73:
            assert light['landingLightAt'](0,.5,env['TIME'].SECONDS)['OK']
        assert env['hopDestinationAllowed']([0,.5])==bool(not reason)
        if reason:
            sample=light['landingLightWindow'](0,.5,env['TIME'].SECONDS+300)
            assert sample['REASON']==reason
    # Execute the pre-ignition segment again after arming and losing charge.
    phase=function_body(HOP,'phaseHop').split('SET HOP_PITCH TO arc')[0]
    phase=phase.replace('WAIT UNTIL KUNIVERSE:TIMEWARP:ISSETTLED.','fixture_settle().')
    assert 'hopConditionsOk(' in phase and 'LOCK THROTTLE' not in phase
    state.update(phase='HOP',hop_route_body='Ike',hop_inflight=False,vehicle='Espoir',mission_id='ike_lander_ops')
    ship.ENGINES=[]
    env['STAGE'].NUMBER=0
    env.update(shipPowerFraction=lambda unknown:.74,HOP_TARGET_LAT=0,HOP_TARGET_LNG=.5,
               ADDONS=NS(TR=NS(AVAILABLE=True,SETTARGET=lambda *_:None)),LATLNG=lambda *site:site,
               _hopApplyPending=lambda:True,surfaceLaunchLimits=lambda:True,vesselLandingThrust=lambda:3,vesselLandingStageFloor=lambda:0,
               _hopTerrainPlan=lambda *_:dict(OK=True,CAP=1000,FLOOR=100,DV=35))
    for cached in (False,True):
        events.clear()
        env['ikeDescentCached']=lambda mid:events.append(mid) or cached
        env['shipPowerFraction']=lambda unknown:events.append('charge') or .74
        try:ks.run(without_prints(ks.parse(phase)),env)
        except ks.Returned:pass
        assert events==['cutoff','ike_lander_ops']+(['charge'] if cached else [])+['yield']
        assert not state['hop_inflight']
    print('PASS: Ike hop budget, current and future Sun and Kerbin, and pre-ignition battery hold')


def check_uphill_handoff():
    from check_landing_braking import fixture as landing
    env,ctx=landing(.49,8,33,0,687)
    ship=env['SHIP']
    ship.BODY=NS(RADIUS=60000,POSITION=ks.Vec((0,0,0)))
    ship.ALTITUDE,ship.APOAPSIS=751,3350
    ctx.update(HOP=True,HOP_RESERVE=880,HOP_CLIMB_END=0,TARGET_ELEVATION=2513,
               V_SPEED=22,downrange=4270)
    env.update(_landingTargetHeight=lambda c:max(0,ship.ALTITUDE-c['TARGET_ELEVATION']),
               lmGroundGeoAt=lambda t:NS(TERRAINHEIGHT=200),
               POSITIONAT=lambda ship,t:ks.Vec((0,0,60751+22*t-.245*t*t)),
               lmGravity=lambda:.49)
    assert env['_landingBrakeGateInfo'](ctx)['V_NOW']
    env.update(_landingEnsureStateTrack=lambda state:None,landingAbortFlag=False,
               _landingHopRise=lambda c:ks.call('_landingHopRise',env,c),
               _landingHopRecovery=lambda c:ks.call('_landingHopRecovery',env,c),
               _landingCoastTick=lambda c:ks.call('_landingCoastTick',env,c))
    ks.call('_landingGuidanceTick',env,ctx)
    assert ctx['STATE']=='COAST' and ctx['throttle']==0
    ctx['HOP']=False
    ks.call('_landingGuidanceTick',env,ctx)
    assert ctx['STATE']=='BRAKE_ALIGN'
    ctx.update(HOP=True,STATE='COAST')
    for field,value in [('V_SPEED',-2),('downrange',100),('height',25)]:
        saved=ctx[field]
        ctx[field]=value
        assert not ks.call('_landingHopRise',env,ctx)
        ctx[field]=saved
    env['lmGroundGeoAt']=lambda t:NS(TERRAINHEIGHT=900)
    assert not ks.call('_landingHopRise',env,ctx)
    ship.ALTITUDE,ship.APOAPSIS=1270,1300
    ctx.update(STATE='APPROACH',V_SPEED=0,H_SPEED=4,H_VEL=ks.Vec((4,0,0)),downrange=3657,height=903)
    ship.DELTAV=NS(VACUUM=1700)
    ship.VELOCITY=NS(SURFACE=NS(MAG=4))
    ks.call('_landingGuidanceTick',env,ctx)
    assert ctx['throttle']*ctx['MAX_ACC']*ctx['steering'][2]>ctx['GRAV']
    assert ctx['steering'][0]<0
    ship.DELTAV.VACUUM=885
    assert ks.call('_landingHopRecovery',env,ctx) and ctx['throttle']==0 and ctx['STATE']=='COAST'
    assert not ks.call('_landingHopRecovery',env,ctx)
    ctx.update(HOP_CLIMB_END=0,height=12)
    assert not ks.call('_landingHopRecovery',env,ctx)
    print('PASS: rising hop preserves safe coast, respects terrain and stopping distance, climbs out of a short approach once and protects reserve and final settling')


if __name__=='__main__':
    check_ike_conditions()
    check_downhill_cutoff()
    check_terrain_arc()
    check_extended_hop()
    check_uphill_handoff()
    check_review_and_reboot()
    check_budget_and_recovery()
    check_review_wait_policy()
    check_waypoint_and_economy_return()
    check_local_prompt_script()
    check_command_and_offline_band()
    check_route_command_execution()
    check_selected_waypoint_command()
    check_surface_liftoff()
    check_limits_and_finish()
