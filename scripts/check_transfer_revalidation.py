"""Saved unflown departure drift: real corrector and phase, synthetic Pe response."""
import math
import re
from types import SimpleNamespace as NS

import check_departure_pe as departure
import check_relay_constellation as harness
from check_codebase import ROOT,function_body
from check_espoir_fleet import Text,Items,native

SOURCE=departure.SOURCE.replace('LIST BODIES IN bodies.', 'SET bodies TO fixtureBodies().')
CONTROL=(ROOT/'lib/xfer_plan.ks').read_text()
harness.SHARED.add('TRANSFER_PE_REFINE_DV_CAP')


def fixture(response=None):
    if response is None:response=lambda nd:12448+200000*(nd.PROGRADE-917.4214)
    env,nd,target=departure.fixture(response,first='Minmus')
    target.NAME=Text('Minmus');target.RADIUS=60000
    primary=target.BODY
    nd.TIME=269;nd.PROGRADE=917.4214
    ship=env['SHIP'];ship.BODY=primary;ship.STATUS=Text('ORBITING');ship.THRUST=0
    ship.CONTROL=NS(MAINTHROTTLE=0,PILOTMAINTHROTTLE=0);ship.ORBIT=NS(ECCENTRICITY=0,HASNEXTPATCH=False)
    saved=dict(phase=Text('XING'),mission_id=Text('minmus_lander'),launch_time=0,
        burn_pending=Text('true'),burn_started=Text('false'),burn_phase=Text('XING'),
        burn_body=Text('Kerbin'),burn_node_time=nd.TIME,burn_dv=nd.DELTAV.MAG)
    events=[]
    env.update(SHIP=ship,KUNIVERSE=NS(ACTIVEVESSEL=ship),HASNODE=True,NEXTNODE=nd,ALLNODES=Items([nd]),
        ABORT=False,WARP=0,phaseShouldYield=False,BURN_RESUME_REQUESTED=False,CAPTURE_PE=15000,
        LIST=lambda *xs:Items(xs),stateGet=lambda k,d='':saved.get(str(k),d),stateGetNum=lambda k,d=0:saved.get(str(k),d),
        MIN=min,MAX=max,ABS=abs,SQRT=math.sqrt,ROUND=round,
        _nodeAxisGet=lambda obj,axis:getattr(obj,str(axis)),
        _nodeAxisSet=lambda obj,axis,value:setattr(obj,str(axis),value),
        fixture_text=Text,_firstPatchBodyName=lambda _:target.NAME,
        missionTargetBody=lambda:target,orbitSummary=lambda:None,
        maneuverBurnInterrupted=lambda:saved['burn_started']=='true',maneuverDepartureFlown=lambda:False,
        _advanceTransfer=lambda _:events.append('advance'),
        _recordXingArrivalUt=lambda _:events.append('record'),
        fixtureBodies=lambda:Items([]),fixture_delegate=lambda cb:cb,
        _localXingIgnition=lambda node:harness.invoke(CONTROL,'_localXingIgnition',env,node),
        yieldToPrompt=lambda *_:events.append('hold'))
    env['fixture_wait']=lambda dt:setattr(env['TIME'],'SECONDS',env['TIME'].SECONDS+dt)
    for name in ('_localCoastEnd','_moonCoastEnd','transferCorrectionFollows','transferImpactTargetEnabled','transferDepartureAim',
                 'transferDepartureReady','_departurePeCanProbe','_refineLocalDeparturePe','_flybyDeparturePath',
                 '_repairFlybyDeparture','transferRevalidateUnflown'):
        env[name]=lambda *args,name=name:harness.invoke(SOURCE,name,env,*args)
    return env,nd,target,saved,events


def vector(nd):return nd.TIME,nd.PROGRADE,nd.RADIALOUT,nd.NORMAL


def check_reported_boundary_drift():
    env,nd,target,saved,_=fixture();original=vector(nd);before=saved.copy()
    assert not env['transferDepartureReady'](nd,target,15000,False)
    assert env['transferRevalidateUnflown'](nd,target,15000)
    assert env['transferDepartureReady'](nd,target,15000,False)
    assert abs(nd.PROGRADE-original[1]-.01276)<1e-7 and vector(nd)[0]==original[0]
    assert saved==before and env['TRANSFER_PE_REFINE_DV_CAP']==100
    assert env['TIME'].SECONDS<20
    print('PASS: reported Minmus12.448km versus15+/-2km saved node is restored into its original corridor by0.01276m/s vector polish, same epoch/ownership, under20s; original100m/s planner cap restored')


def check_failed_probe_restores_and_guards():
    for fault in ('flat','cap','late','abort','warp','active','foreign','started','phase','body','mission','pilot','wrong-first','missing'):
        response=(lambda nd:12448) if fault=='flat' else (lambda nd:12448+10*(nd.PROGRADE-917.4214)) if fault=='cap' else None
        env,nd,target,saved,_=fixture(response);original=vector(nd)
        if fault=='late':env['TIME'].SECONDS=100
        if fault=='abort':env['ABORT']=True
        if fault=='warp':env['WARP']=2
        if fault=='active':env['KUNIVERSE'].ACTIVEVESSEL=NS()
        if fault=='foreign':saved['burn_node_time']=1
        if fault=='started':saved['burn_started']=Text('true')
        if fault=='phase':saved['burn_phase']=Text('PARK')
        if fault=='body':saved['burn_body']=Text('Mun')
        if fault=='mission':saved['burn_mission_id']=Text('other')
        if fault=='pilot':env['SHIP'].CONTROL.PILOTMAINTHROTTLE=.1
        if fault=='wrong-first':env['_firstPatchBodyName']=lambda _:Text('Mun')
        if fault=='missing':env['_getTargetPatch']=lambda *_:0
        before=saved.copy()
        assert not env['transferRevalidateUnflown'](nd,target,15000),fault
        assert vector(nd)==original and saved==before and env['HASNODE'],fault
        assert env['TRANSFER_PE_REFINE_DV_CAP']==100
    for fault in ('abort','pilot','raw','thrust','started','phase','foreign'):
        env,nd,target,saved,_=fixture();original=vector(nd)
        def change_during_probe(dt):
            env['TIME'].SECONDS+=dt
            if fault=='abort':env['ABORT']=True
            if fault=='pilot':env['SHIP'].CONTROL.PILOTMAINTHROTTLE=.1
            if fault=='raw':env['SHIP'].CONTROL.MAINTHROTTLE=.1
            if fault=='thrust':env['SHIP'].THRUST=.1
            if fault=='started':saved['burn_started']=Text('true')
            if fault=='phase':saved['phase']=Text('BPLANE')
            if fault=='foreign':env['NEXTNODE']=NS(PROGRADE=123,TIME=42)
        env['fixture_wait']=change_during_probe
        assert not env['transferRevalidateUnflown'](nd,target,15000),fault
        if fault=='foreign':
            assert env['NEXTNODE'].PROGRADE==123 and env['NEXTNODE'].TIME==42
        else:assert vector(nd)==original,fault
    print('PASS: flat/over-cap/late/unsafe/unowned/interrupted/wrong-body/missing-patch cases preserve the exact original node and mission; Abort/control/phase changes during probing restore its vector, and a foreign node is untouched')


def check_moho_saved_departure():
    for case in ('missing','impact','settles','wrong-primary','intervening','disabled','unknown',
                 'launched','excess','late','lost','abort','unsafe','foreign','wrong-target','no-solve'):
        env,nd,target,saved,events=fixture()
        sun=NS(NAME='Sun')
        target.NAME,target.BODY,target.RADIUS,target.SOIRADIUS=Text('Moho'),sun,250000,9646663
        ship=env['SHIP']
        ship.BODY.HASBODY,ship.BODY.BODY=True,sun
        nd.TIME=6077392.90366
        nd.PROGRADE=1592.317833
        transit=NS(BODY=sun,HASNEXTPATCH=False,NEXTPATCH=NS(BODY=target))
        nd.ORBIT=NS(BODY=ship.BODY,HASNEXTPATCH=True,NEXTPATCH=transit)
        saved.update(mission_id='moho_flyby',burn_mission_id='moho_flyby',target=target.NAME,
                     burn_launch_time=6063843,launch_time=6063843,burn_node_time=nd.TIME,burn_dv=nd.DELTAV.MAG)
        env.update(TRANSFER_FLYBY_ACQUIRE=1,CAPTURE_INC=-1,CAPTURE_DIR='',CAPTURE_PE=25000,
                   _firstPatchBodyName=lambda _:transit.BODY.NAME)
        env['TIME'].SECONDS=6071269
        original=vector(nd)
        samples=[]
        def patch(node,body):
            if case=='settles' and samples:return NS(PERIAPSIS=7486700)
            if case=='impact' and node.NORMAL==0:return NS(PERIAPSIS=-40000)
            if case=='no-solve':return 0
            if node.NORMAL>0:return NS(PERIAPSIS=-1)
            if node.RADIALOUT>0:return NS(PERIAPSIS=9646663)
            if node.NORMAL<=-.099 and (case!='lost' or len(samples)<26):
                return NS(PERIAPSIS=25000+abs(node.NORMAL+.35)*1e6)
            return 0
        def wait(dt):
            env['TIME'].SECONDS+=dt
            samples.append(vector(nd))
            if len(samples)==3:
                if case=='abort':env['ABORT']=True
                if case=='unsafe':ship.THRUST=.5
                if case=='foreign':env['NEXTNODE']=NS(TIME=40,PROGRADE=60)
        env.update(_getTargetPatch=patch,fixture_wait=wait)
        if case=='wrong-primary':transit.BODY=NS(NAME='Mun')
        if case=='intervening':transit.HASNEXTPATCH=True;transit.NEXTPATCH.BODY=NS(NAME='Eve')
        if case=='disabled':env['TRANSFER_FLYBY_ACQUIRE']=0
        if case=='unknown':del saved['burn_mission_id']
        if case=='launched':env['maneuverDepartureFlown']=lambda:True
        if case=='wrong-target':saved['target']='Eve'
        if case=='excess':saved['burn_dv']-=1
        if case=='late':env['TIME'].SECONDS=nd.TIME-90
        before=saved.copy()
        if case in ('missing','impact','settles'):
            def burn(limit,check,retain):
                assert not check
                assert env['transferDepartureReady'](nd,target,25000,False)
                events.append('burn');return True
            env['executeManeuver']=burn
            harness.invoke(CONTROL,'phaseTransfer',env)
            assert events==['burn','record','advance'],case
            assert nd.NORMAL==(0 if case=='settles' else -.35)
        else:
            assert not env['transferRevalidateUnflown'](nd,target,25000),case
            if case=='foreign':assert env['NEXTNODE'].PROGRADE==60
            else:assert vector(nd)==original,case
        assert saved==before
        assert all(row[0]==original[0] and math.dist(row[1:],original[1:])<=1.000001 for row in samples)
    print('PASS: B1 unflown departure reacquires direct Moho at fixed epoch, checks settled conics, restores failures, leaves unsafe/foreign/flown paths alone')


def check_real_saved_node_phase():
    env,nd,target,saved,events=fixture()
    def burn(limit,check,retain):
        assert retain and check(nd)
        assert env['transferDepartureReady'](nd,target,15000,False)
        events.append('burn');return True
    env['executeManeuver']=burn
    harness.invoke(CONTROL,'phaseTransfer',env)
    assert events==['burn','record','advance'] and saved['burn_started']=='false'
    print('PASS: real XING saved-node phase polishes before exactly one executor call and preserves normal phase handoff; no full departure replanning or tolerance widening')


def check_ike_coast():
    from check_deorbit_geometry import Vec
    env,nd,ike,saved,events=fixture(lambda _:15000)
    ship=env['SHIP']
    primary=ship.BODY
    primary.NAME=saved['burn_body']=Text('Duna')
    primary.MU,primary.RADIUS=3.0136e11,320000
    ship.PERIAPSIS,ship.APOAPSIS=82700,2882600
    ship.ORBIT.ECCENTRICITY=.777
    ike.HASBODY,ike.NAME,ike.SOIRADIUS=True,Text('Ike'),1049598
    ike.ORBIT=NS(SEMIMAJORAXIS=3200000,ECCENTRICITY=.03)
    nd.TIME=saved['burn_node_time']=38121
    samples=[]
    def position(obj,epoch):
        if obj is ship:return Vec((0,0,0))
        samples.append(epoch)
        # A brief crossing well before the node with clear endpoints.
        return Vec((ike.SOIRADIUS+abs(9000-epoch)*750-75000,0,0))
    env.update(fixtureBodies=lambda:Items([ike]),POSITIONAT=position)
    limit=env['_localCoastEnd'](nd.TIME)
    assert 8750<limit<=8780 and 0<len(samples)<512,limit
    before=vector(nd),saved.copy()
    assert not env['transferRevalidateUnflown'](nd,ike,15000)
    assert before==(vector(nd),saved) and env['HASNODE']
    # A low circular orbit is radially clear. Its own maneuver is not an SOI change.
    samples.clear()
    ship.APOAPSIS=ship.PERIAPSIS
    ship.ORBIT.HASNEXTPATCH=True
    ship.ORBIT.NEXTPATCH=NS(BODY=primary)
    assert env['_localCoastEnd'](nd.TIME)==nd.TIME and not samples
    assert env['_localXingIgnition'](nd)
    ship.ORBIT.NEXTPATCH.BODY=ike
    ship.ORBIT.NEXTPATCHETA=9000
    assert env['_localCoastEnd'](nd.TIME)==8880
    assert not env['_localXingIgnition'](nd)
    ship.ORBIT.HASNEXTPATCH=False
    ship.BODY=ike
    assert not env['transferRevalidateUnflown'](nd,ike,15000)
    ship.BODY=primary
    env['_getTargetPatch']=lambda *_:0
    assert not env['_localXingIgnition'](nd)
    assert events==['hold','hold'] and before==(vector(nd),saved)
    print('PASS: Duna coast capped before a hidden Ike crossing, low orbit pruned, changed patch or lost encounter vetoed at ignition')


def check_ignition_veto():
    for planned in (False,True):
        env,nd,target,saved,events=fixture(lambda _:15000)
        if planned:
            saved.pop('burn_pending')
            env.update(HASNODE=False,CAPTURE_LAN=-1,CAPTURE_AOP=-1,
                       planTransfer=lambda *_:env.update(HASNODE=True) or nd,
                       _postBurnTransferHandoffOk=lambda *_:False)
        def burn(limit,check,retain):
            assert retain and check(nd)
            env['_getTargetPatch']=lambda *_:0
            return check(nd)
        env.update(executeManeuver=burn,
                   yieldToPrompt=lambda msg:events.append(msg) or env.update(phaseShouldYield=True))
        harness.invoke(CONTROL,'phaseTransfer',env)
        assert len(events)==1 and 'unflown' in events[0]
        assert env['HASNODE'] and env['NEXTNODE'] is nd and saved['burn_started']=='false'
    print('PASS: lost local encounter holds both fresh and resumed XING without removing the node or retrying')


def check_preignition_abort():
    source=(ROOT/'lib/maneuver.ks').read_text()
    body=function_body(source,'executeManeuver')
    for checkpoint in ('apt','t10','adl','st'):
        assert f'WAIT UNTIL TIME:SECONDS >= {checkpoint} OR ABORT.' in body
    guard=body.index('IF ABORT { RETURN _burnWaitAbort(aid,"precommit")')
    assert guard < body.index('stateSet("burn_started"') < body.index('stateSet("burn_departure_time"')
    source=re.sub(r'PRINT (.*)\.$',r'notice(\1).',source,flags=re.M)
    for case in ('existing','planned','resuming'):
        env,nd,target,saved,events=fixture(lambda _:15000)
        if case=='planned':
            saved.pop('burn_pending')
            env.update(HASNODE=False,CAPTURE_LAN=-1,CAPTURE_AOP=-1,
                       planTransfer=lambda *_:NS(ISTYPE=lambda _:True),
                       _postBurnTransferHandoffOk=lambda *_:False)
        if case=='resuming':
            saved['burn_started']=Text('true')
            env.update(maneuverDepartureFlown=lambda:True,BURN_RESUME_REQUESTED=True,
                       _postBurnTransferHandoffOk=lambda *_:False)
        before=saved.copy()
        messages=[]
        def abort(limit,check,retain):
            assert bool(check)==(case!="resuming")
            env.update(HASNODE=True,ABORT=True,WARP=2)
            return harness.invoke(source.replace('UNLOCK STEERING.','fixture_unlock().'),
                                  '_burnWaitAbort',env,Text('alarm'),Text('approach'))
        env.update(executeManeuver=abort,CHAR=chr,notice=messages.append,mLogWarn=messages.append,
                   fixture_unlock=lambda:events.append('unlock'),
                   thrustCutoffOk=lambda:events.append('stop') or True,
                   burnThrustRestore=lambda:events.append('restore') or True,
                   DELETEALARM=events.append,yieldToPrompt=lambda:env.update(phaseShouldYield=True))
        harness.invoke(CONTROL,'phaseTransfer',env)
        assert saved==before and env['HASNODE'] and env['ABORT'] and env['phaseShouldYield']
        assert env['WARP']==0 and events==['unlock','stop','restore','alarm'],events
        assert any('transferretry' in line for line in messages)==(case!='resuming'),messages
    print('PASS: Abort before ignition stops XING, preserves the node and prior flight state and cancels its alarm')


if __name__=='__main__':
    check_ike_coast()
    check_ignition_veto()
    check_preignition_abort()
    check_reported_boundary_drift()
    check_failed_probe_restores_and_guards()
    check_moho_saved_departure()
    check_real_saved_node_phase()
