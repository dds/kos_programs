"""Scheduled capture reuse after reboot; real phase/guards and independent impulse conics."""
import math
from types import SimpleNamespace as NS

import check_entry_landing as entry
import check_survey_orbit as physics
import check_relay_constellation as harness
from check_codebase import ROOT
from check_espoir_fleet import Items, Map, Text, native, profile

SOURCE=(ROOT/'lib/capture.ks').read_text().replace('REMOVE nd.','fixture_remove(nd).')
CONFIG=(ROOT/'lib/capture_config.ks').read_text()


COMMAND=(ROOT/'cmd/ikeparking.ks').read_text().replace('RUNPATH("1:/lib/boot_lib").','').replace('RUNPATH(path_).','')


def fixture(ike=False):
    body=NS(NAME=Text('Minmus'),RADIUS=60000,MU=1.7658e9,SOIRADIUS=2247428,ATM=NS(EXISTS=False))
    pe=468300;ap=1041045;required=187.8846;mission='minmus_orbital_surveyor'
    if ike:
        body=NS(NAME=Text('Duna'),RADIUS=320000,MU=3.0136321e11,SOIRADIUS=47921949,ATM=NS(EXISTS=True,HEIGHT=50000))
        pe=83057.97057;ap=2880000;required=612.6786588363;mission='ike_orbital_surveyor'
    if ike==2:pe=82680.299327;required=603.9489696898
    rp=body.RADIUS+pe;ra=body.RADIUS+ap
    inclination=(21.51,.4396107,7.1084895)[ike]
    inc=math.radians(inclination);lan=math.radians(40)
    pos=(rp*math.cos(lan),rp*math.sin(lan),0)
    tangent=(-math.sin(lan)*math.cos(inc),math.cos(lan)*math.cos(inc),math.sin(inc))
    normal=physics.unit(physics.cross(pos,tangent));radial=physics.unit(pos)
    incoming=math.sqrt(body.MU*(2/rp-2/(rp+ra)))+required
    sma=1/(2/rp-incoming**2/body.MU)
    ship=physics.Ship();ship.BODY=body;ship.THRUST=0;ship.DELTAV=NS(VACUUM=3312.75)
    ship.CONTROL=NS(MAINTHROTTLE=0,PILOTMAINTHROTTLE=0)
    body.HASBODY=True
    ship.ORBIT=NS(BODY=body,ECCENTRICITY=1-rp/sma,SEMIMAJORAXIS=sma,PERIAPSIS=pe,APOAPSIS=-648700,
        HASNEXTPATCH=True,NEXTPATCHETA=20000,INCLINATION=inclination,LAN=40)
    clock=NS(SECONDS=5291303.5);epoch=5292633.3
    if ike:clock.SECONDS=9490298.5;epoch=9508776.710388564
    if ike==2:epoch=9527262.329254195
    class Node:
        encounter=ike==1;forced=False
        TIME=epoch;PROGRADE=-required;NORMAL=0;RADIALOUT=0;alive=True
        ETA=property(lambda self:self.TIME-clock.SECONDS)
        DELTAV=property(lambda self:NS(MAG=math.sqrt(self.PROGRADE**2+self.NORMAL**2+self.RADIALOUT**2)))
        @property
        def ORBIT(self):
            assert self.alive,'detached capture node inspected'
            vel=physics.add(physics.mul(tangent,incoming+self.PROGRADE),
                physics.add(physics.mul(normal,self.NORMAL),physics.mul(radial,self.RADIALOUT)))
            patch=physics.Orbit(body,pos,vel,self.TIME)
            patch.HASNEXTPATCH=self.forced or (self.encounter and patch.APOAPSIS>1700000)
            patch.NEXTPATCH=NS(BODY=NS(NAME='Ike'))
            return patch
    node=Node();state=native(dict(phase='CAPTURE',mission_id=mission,launch_time=5143320,
        burn_pending='true',burn_started='false',burn_phase='CAPTURE',burn_body=body.NAME,
        burn_mission_id=mission,burn_launch_time=5143320,burn_node_time=epoch,
        burn_start_time=epoch-5.3,burn_dv=required))
    events=[];world=dict(executed=False,late=None)
    env=dict(profile(mission),SHIP=ship,TIME=clock,ETA=NS(PERIAPSIS=epoch-clock.SECONDS),
        KUNIVERSE=NS(ACTIVEVESSEL=ship),WARP=0,ABORT=False,HASNODE=True,NEXTNODE=node,ALLNODES=Items([node]),
        phaseShouldYield=False,MAX_RETRIES=5,MAX=max,ABS=abs,CAPTURE_ACCEPT_BOUND=0,
        COS=lambda angle:math.cos(math.radians(angle)),SIN=lambda angle:math.sin(math.radians(angle)),
        stateGet=state.get,stateGetNum=state.get,missionTargetBody=lambda:body,midcourseClearReviewAlarm=lambda:None,
        maneuverBurnInterrupted=lambda:state.get('burn_pending')=='true' and state.get('burn_started')=='true',
        _captureRecoverResidual=lambda _:False,_captureContinueFlyby=lambda _:False,
        orbitSummary=lambda:None,fixture_wait=lambda dt:events.append(('wait',dt)),
        yieldToPrompt=lambda:events.append('hold'),fixture_log=lambda:None,fixture_text=Text,
        mLog=lambda _:None,mLogWarn=lambda _:None,mLogError=lambda _:None)
    if ike:
        state['vehicle']='Espoir'
        ship.VERTICALSPEED=-1200;ship.DELTAV.VACUUM=2801.11
        env['KUNIVERSE'].TIMEWARP=NS(ISSETTLED=True)
        env.update(LEXICON=Map,CHAR=chr,bootPreamble=lambda:None,bootArchivePath=str,EXISTS=lambda _:True,
                   applyMissionOverrides=lambda:None,HOMECONNECTION=NS(ISCONNECTED=True),SQRT=math.sqrt,
                   stateSet=lambda key,val:state.update({key:val}),fixture_delegate=lambda f:f,
                   capturePeriapsisOk=lambda p:env['CAPTURE_MIN_PE']<=p<=env['CAPTURE_MAX_PE'])
        env['_ikeParkingOwned']=lambda *args:entry.call(COMMAND,'_ikeParkingOwned',env,*args)
        env['_ikeParkingClear']=lambda nd:entry.call(SOURCE,'_ikeParkingClear',env,nd)
    def forbidden(*_):raise AssertionError('scheduled capture was replanned')
    def remove(nd):assert nd is node;node.alive=False;env['HASNODE']=False;events.append('remove')
    def execute(*args):
        if ike:
            _,guard,retain=args
            assert retain and guard(node)
            if world['late']:
                node.forced=True
                assert not guard(node)
                return False
        assert node.alive and env['NEXTNODE'] is node and state['burn_started']=='false'
        assert node.TIME==epoch and abs(node.DELTAV.MAG-state['burn_dv'])<1e-10
        world['executed']=True;ship.ORBIT=node.ORBIT;env['HASNODE']=False;node.alive=False
        events.append('execute');return True
    def advance(_):state['phase']=Text('IKE_SETUP' if ike else 'SHAPE');events.append('advance')
    env.update(planCapture=forbidden,fixture_remove=remove,executeManeuver=execute,nextPhase=advance,
        xferSeq=env['SEQUENCE'])
    env['_captureUnflownNode']=lambda target:entry.call(SOURCE,'_captureUnflownNode',env,target)
    env['captureTemporaryEllipse']=lambda *args:entry.call(CONFIG,'captureTemporaryEllipse',env,*args)
    env['_captureTemporaryInbound']=lambda target:entry.call(SOURCE,'_captureTemporaryInbound',env,target)
    return env,ship,state,node,events,world


def run(env):harness.invoke(SOURCE,'phaseCapture',env)


def check_ike_ellipse():
    from check_minmus_kolniya import execute as apply
    from check_codebase import function_body
    intent=function_body((ROOT/'lib/boot_lib.ks').read_text(),'bootMissionProfileIntent')
    for case in ('scheduled','first','new','outbound','stable','truncated','changed','exit-remains',
                 'override','wrong-mission','other-ap'):
        env,ship,state,_,events,world=fixture()
        body=ship.BODY
        body.NAME=Text('Ike');body.MU=1.8568369e10;body.RADIUS=130000;body.SOIRADIUS=1049598
        body.BODY=NS(NAME='Duna')
        env.update(profile('ike_orbital_surveyor')['IKE_MISSION_SETTINGS'])
        env.update(cn='Espoir',mid=env['MISSION_ID'],SHAPE_DV_CAP=300,SQRT=math.sqrt,xferSeq=Items(['CAPTURE','SHAPE']))
        ship.VERTICALSPEED=-80
        ship.ORBIT=NS(BODY=body,PERIAPSIS=69724.209066397,APOAPSIS=3130909.367,
            ECCENTRICITY=.88457361656372,SEMIMAJORAXIS=1730316.78824671,INCLINATION=156.67103538,
            LAN=21.58228493,HASNEXTPATCH=True,NEXTPATCHETA=7000,NEXTPATCH=NS(BODY=body.BODY))
        inc=math.radians(ship.ORBIT.INCLINATION);lan=math.radians(ship.ORBIT.LAN)
        rp=body.RADIUS+ship.PERIAPSIS
        approach=math.sqrt(body.MU*(1+ship.ORBIT.ECCENTRICITY)/rp)
        epoch=state['burn_node_time']
        def prediction(dv):
            v=approach+dv
            return physics.Orbit(body,(rp*math.cos(lan),rp*math.sin(lan),0),
                (-v*math.sin(lan)*math.cos(inc),v*math.cos(lan)*math.cos(inc),v*math.sin(inc)),epoch)
        def make_node(ut,rad,normal,pro):
            return NS(TIME=ut,ETA=ut-env['TIME'].SECONDS,PROGRADE=pro,RADIALOUT=rad,NORMAL=normal,
                      DELTAV=NS(MAG=abs(pro)),ORBIT=prediction(pro))
        # Boot 032 crossed the SOI with a 70 km target. Boot 033 reloaded
        # the generated 90 km profile with the original node still attached.
        ship.STATUS='ESCAPING'
        apply(intent,env)
        assert env['TARGET_AP']==env['SHAPE_AP']==90000 and env['SHAPE_DV_CAP']==450
        new_dv=math.sqrt(2*body.MU*220000/(rp*(rp+220000)))-approach
        node=make_node(epoch,0,0,new_dv if case=='new' else -113.563952569572)
        env.update(NEXTNODE=node,ALLNODES=Items([node]))
        state.update(burn_body='Ike',mission_id=env['MISSION_ID'],burn_mission_id=env['MISSION_ID'],
                     burn_dv=node.DELTAV.MAG)
        if case=='outbound':ship.VERTICALSPEED=1
        if case=='stable':ship.ORBIT.HASNEXTPATCH=False
        if case=='truncated':ship.ORBIT.NEXTPATCHETA=100
        if case=='changed':node.NORMAL=4
        if case=='override':env['TARGET_AP']=100000
        if case=='wrong-mission':state.update(mission_id='ike_lander_ops',burn_mission_id='ike_lander_ops')
        if case=='other-ap':
            node=make_node(epoch,0,0,-110)
            env.update(NEXTNODE=node,ALLNODES=Items([node]))
            state['burn_dv']=110
        def execute():
            events.append('burn')
            assert abs(env['NEXTNODE'].PROGRADE-(new_dv if case in ('first','new') else -113.56455))<.001
            ship.ORBIT=env['NEXTNODE'].ORBIT;env['HASNODE']=False
            ship.ORBIT.HASNEXTPATCH=case=='exit-remains'
            return True
        env['executeManeuver']=execute
        if case=='first':
            plan=(ROOT/'lib/maneuver_plan.ks').read_text()
            state.pop('burn_pending')
            env.update(HASNODE=False,ALLNODES=Items(),NODE=make_node,
                fixture_add=lambda n:env.update(HASNODE=True,NEXTNODE=n),
                maneuverUiArchiveLog=lambda *_:None,
                _sar=lambda r:entry.call(plan,'_sar',env,r),
                planCapture=lambda *args:entry.call(plan,'planCapture',env,*args))
        run(env)
        if case in ('first','new','scheduled'):
            assert events[-2:]==['burn','advance'] and state['phase']=='SHAPE'
            assert abs(ship.APOAPSIS-(70000 if case=='scheduled' else 90000))<2
        else:
            assert state['phase']=='CAPTURE' and events==(['burn','hold'] if case=='exit-remains' else ['hold']),(case,events,state['phase'])
    print('PASS: Surveyor1 resumes its legacy 70 km capture or plans/resumes 90 km, rejects other aims and verifies no exit remains')


def check_native_scheduled_capture():
    env,ship,state,node,events,world=fixture()
    assert env['_captureUnflownNode'](ship.BODY)
    run(env)
    assert world['executed'] and events==['execute','advance']
    assert state['phase']=='SHAPE' and ship.ORBIT.ECCENTRICITY<1
    assert abs(ship.PERIAPSIS-468300)<1e-6 and abs(ship.APOAPSIS-1041045)<1e-6
    assert node.TIME==5292633.3 # Executor receives the original epoch, not "burn now".
    print('PASS: reported20-minute unflown187.8846m/s Minmus capture reuses its original node/epoch without another planner, produces the independent468.3x1041.045km bound orbit and advances SHAPE')


def check_saved_capture_guards():
    changes={
        'missing-intent':lambda e,s,st,n:st.pop('burn_pending'),
        'started':lambda e,s,st,n:st.update(burn_started=Text('true')),
        'phase':lambda e,s,st,n:st.update(burn_phase=Text('BPLANE')),
        'current-phase':lambda e,s,st,n:st.update(phase=Text('SHAPE')),
        'mission':lambda e,s,st,n:st.update(burn_mission_id=Text('other')),
        'launch':lambda e,s,st,n:st.update(burn_launch_time=1),
        'body':lambda e,s,st,n:st.update(burn_body=Text('Mun')),
        'foreign-node':lambda e,s,st,n:setattr(n,'TIME',n.TIME+1),
        'extra-node':lambda e,s,st,n:e['ALLNODES'].append(NS()),
        'no-node':lambda e,s,st,n:e.update(HASNODE=False),
        'changed-dv':lambda e,s,st,n:setattr(n,'PROGRADE',-180),
        'wrong-direction':lambda e,s,st,n:setattr(n,'PROGRADE',187.8846),
        'normal':lambda e,s,st,n:setattr(n,'NORMAL',1),
        'radial':lambda e,s,st,n:setattr(n,'RADIALOUT',1),
        'nan-dv':lambda e,s,st,n:st.update(burn_dv=math.nan),
        'expired':lambda e,s,st,n:setattr(e['TIME'],'SECONDS',n.TIME+1),
        'late':lambda e,s,st,n:setattr(e['TIME'],'SECONDS',n.TIME-59),
        'off-pe':lambda e,s,st,n:setattr(e['ETA'],'PERIAPSIS',1000),
        'bound':lambda e,s,st,n:setattr(s.ORBIT,'ECCENTRICITY',.9),
        'peri-min':lambda e,s,st,n:e.update(CAPTURE_MIN_PE=469000),
        'peri-max':lambda e,s,st,n:e.update(CAPTURE_MAX_PE=467000),
        'target-changed':lambda e,s,st,n:e.update(TARGET_AP=1200000),
        'fuel':lambda e,s,st,n:setattr(s.DELTAV,'VACUUM',187),
        'reserve':lambda e,s,st,n:setattr(s.DELTAV,'VACUUM',480),
        'invalid-fuel':lambda e,s,st,n:setattr(s.DELTAV,'VACUUM',math.nan),
        'abort':lambda e,s,st,n:e.update(ABORT=True),
        'warp':lambda e,s,st,n:e.update(WARP=1),
        'inactive':lambda e,s,st,n:setattr(e['KUNIVERSE'],'ACTIVEVESSEL',NS()),
        'thrust':lambda e,s,st,n:setattr(s,'THRUST',1),
        'raw':lambda e,s,st,n:setattr(s.CONTROL,'MAINTHROTTLE',.1),
        'pilot':lambda e,s,st,n:setattr(s.CONTROL,'PILOTMAINTHROTTLE',.1),
    }
    for fault,change in changes.items():
        env,ship,state,node,events,world=fixture();change(env,ship,state,node);before=state.copy()
        assert not env['_captureUnflownNode'](ship.BODY),fault
        if fault!='no-node':
            run(env)
            assert state==before and node.alive and not world['executed'] and events==['hold'],fault
    print(f'PASS: {len(changes)} unowned/flown/edited/late/unsafe/unaffordable/control contexts cannot authorize capture reuse or delete a retained node')


def check_revalidation_after_budget_io():
    for fault in ('node','fuel','abort','replacement'):
        env,ship,state,node,events,world=fixture();original=env['_captureUnflownNode'];calls=[]
        def validate(target):
            calls.append(True)
            if len(calls)==3:
                if fault=='node':node.TIME+=1
                if fault=='fuel':ship.DELTAV.VACUUM=400
                if fault=='abort':env['ABORT']=True
                if fault=='replacement':
                    replacement=type(node)();node.alive=False
                    env.update(NEXTNODE=replacement,ALLNODES=Items([replacement]))
            return original(target)
        env['_captureUnflownNode']=validate;before=state.copy();run(env)
        assert len(calls)==3 and events==['hold'] and state==before and not world['executed']
        assert env['NEXTNODE'].alive
        if fault=='replacement':assert not node.alive and env['NEXTNODE'] is not node
        else:assert node.alive
    print('PASS: scheduled capture is revalidated again after budget/log I/O; changed/replaced node, reserve or Abort retains the plan and never reaches the executor')


def check_ike_parking():
    for fault in ('','second','late','started','foreign','edited','fuel','trial','warp','abort','replacement','bad-patch'):
        env,ship,state,node,events,world=fixture(2 if fault=='second' else 1)
        run(env)
        assert events==['hold'] and node.alive and not world['executed']
        events.clear()
        if fault=='started':state['burn_started']='true'
        if fault=='foreign':state['burn_launch_time']=1
        if fault=='edited':node.NORMAL=1
        if fault=='fuel':ship.DELTAV.VACUUM=1290
        if fault=='trial':state['duna_trial']=Map(step='approved')
        if fault=='warp':env['WARP']=1
        if fault=='abort':env['ABORT']=True
        if fault=='replacement':
            def replace(_):
                node.alive=False
                env['NEXTNODE']=type(node)()
            env['fixture_wait']=replace
        if fault=='bad-patch':
            def lost(_):node.forced=True
            env['fixture_wait']=lost
        before=state.copy()
        entry.call(COMMAND,'_cmdIkeParking',dict(env,action='plan'))
        if fault not in ('','second','late'):
            assert state==before and env['NEXTNODE'].PROGRADE==-before['burn_dv'],fault
            continue
        expected=644.647 if fault=='second' else 653.388
        assert abs(node.PROGRADE+expected)<.01 and node.TIME==before['burn_node_time']
        assert state==dict(before,burn_dv=node.DELTAV.MAG)
        assert not node.ORBIT.HASNEXTPATCH and abs(node.ORBIT.APOAPSIS-1600000)<1
        events.clear();world['late']=fault=='late'
        run(env)
        if fault=='late':
            assert not world['executed'] and events==['hold'] and node.alive
        else:
            assert events==['execute','advance'] and state['phase']=='IKE_SETUP'
    print('PASS: Ike Surveyor1 high capture held, 653.39 m/s same-UT clear parking resumes to IKE_SETUP, unsafe edits and late encounter vetoed')


def check_ike_timed_capture():
    for fault in ('','plan','late','library','warp','changed','encounter'):
        env,ship,state,node,events,world=fixture(2)
        lead=59 if fault=='late' else 76
        env['TIME'].SECONDS=node.TIME-lead
        env['ETA'].PERIAPSIS=lead
        libs=Items()
        def load(roots):
            if fault!='library':libs.extend(roots)
            if fault=='changed':node.NORMAL=1
            if fault=='warp':env['WARP']=1
        env.update(BOOT_LIB_RAN=libs,bootLibLoadList=load,LIST=lambda *args:Items(args),
                   getTarget=lambda:Text('DUNA'),phaseCapture=lambda:run(env))
        world['late']=fault=='encounter'
        before=state.copy()
        env['action']='plan' if fault=='plan' else 'fly'
        harness.invoke(COMMAND,'_cmdIkeParking',env)
        if not fault:
            assert events[-2:]==['execute','advance'] and state['phase']=='IKE_SETUP'
            assert abs(state['burn_dv']-644.647)<.01 and state['burn_node_time']==before['burn_node_time']
        else:
            assert not world['executed'] and node.alive and state['phase']=='CAPTURE',fault
            if fault!='encounter':assert state==before and node.PROGRADE==-before['burn_dv'],fault
    print('PASS: Surveyor2 at T-76 retargets and flies via CAPTURE only on explicit fly. Late, changed, missing library, warp and encounter hold')


if __name__=='__main__':
    check_ike_ellipse()
    check_ike_timed_capture()
    check_ike_parking()
    check_native_scheduled_capture()
    check_saved_capture_guards()
    check_revalidation_after_budget_io()
