"""Run the pair's KerboScript against the passive-relay adapter, without KSP."""
import copy
import math
import re
from types import SimpleNamespace as NS

import check_relay_constellation as relay
from check_deorbit_geometry import Vec, dot
from check_codebase import ROOT, closure, dependency_tables
from check_espoir_fleet import Text, profile

PAIR=(ROOT/'lib/scan_pair.ks').read_text()
DISPOSE=(ROOT/'lib/scan_dispose.ks').read_text()
STATION=(ROOT/'lib/scan_station.ks').read_text()


B_RELEASE=['Extend Antenna','Retract Antenna']
B_CLEAR=[*B_RELEASE,'Extend Antenna']


class Name(Text):
    TOLOWER=property(lambda s:Text(s.lower()))


class Keys(list):
    HASCHAR=property(bool)
    def GETCHAR(self):return self.pop(0)


def place(vessel, distance):
    vessel.UNPACKED=vessel.LOADED=True
    vessel.ISDEAD=False
    vessel.POSITION=Vec((distance,0,0))
    vessel.BOUNDS=NS(FURTHESTCORNER=lambda axis:vessel.POSITION+axis*2)


def fixture(body='Minmus'):
    env,ship,saved,events,_,released,nodes=relay.fixture('Minmus' if body=='Minmus' else 'Mun')
    cfg=profile(body.lower()+'_scan_pair')
    env.update(cfg)
    if body=='Kerbin':
        ship.BODY=NS(RADIUS=600000,MU=3.5316e12,ATM=NS(EXISTS=True,HEIGHT=70000))
    ship.BODY.NAME=Name(body)
    ship.ORBIT=relay.Orbit(ship.BODY,ship.BODY.RADIUS+cfg['RELAY_ALT'])
    ship.ORBIT.INCLINATION=90
    ship.ORBIT.LAN=352
    ship.ORBIT.ARGUMENTOFPERIAPSIS=0
    ship.AVAILABLETHRUST=15
    place(ship,0)
    core=env['CORE']
    core.TAG=core.PART.TAG=Text('main_core')
    core.PART.modules['ModuleCommand']=relay.Module()
    core.PART.modules['ModuleDeployableSolarPanel']=relay.Module()
    core.PART.RESOURCES=[NS(NAME='ElectricCharge',AMOUNT=210,CAPACITY=210)]
    core.PART.SHIP=ship
    ship.PARTS[:]=[p for p in ship.PARTS if p==core.PART or any(
        p==dec or p in dec.CHILDREN for dec in [ship.PARTSTAGGED('relay_'+str(i))[0] for i in (1,2)])]
    for idx in (1,2):
        dc=ship.PARTSTAGGED('relay_'+str(idx))[0]
        dc.TAG=Text('scansat_decoupler'+str(idx))
        dc.EJECTIONFORCE=0
        dc.CHILDREN[2].modules['ModuleDeployableSolarPanel'].events={'Extend Solar Panel'}
        probe=dc.CHILDREN[0]
        probe.TAG=Text('scansat_core'+str(idx))
        probe.modules.update(kOSProcessor=relay.Module(),SCANsat=relay.Module())
        def detach(event,dec=dc):
            assert event=='Decouple' and not dec.ISDECOUPLED
            dec.ISDECOUPLED=True
            child=relay.Carrier(ship.BODY,0)
            child.ORBIT=copy.copy(ship.ORBIT)
            place(child,20*len(released)+20)
            for p in dec.CHILDREN:
                ship.PARTS.remove(p)
                p.SHIP=child
                child.PARTS.append(p)
            released.append(child)
        dc.GETMODULE('ModuleAnchoredDecoupler').DOEVENT=detach
    saved.update(vehicle='Espoir',mission_id=cfg['MISSION_ID'],phase='SCAN_PAIR')
    def reload_(reason,phase,band):
        saved.update(phase=phase,reload_next_band=band)
    class DisposalNode:
        NORMAL=0
        RADIALOUT=0
        def __init__(self,pe):
            self.TIME=env['TIME'].SECONDS+2
            self.radius=ship.BODY.RADIUS+ship.APOAPSIS
            self.v=math.sqrt(ship.BODY.MU/self.radius)
            self.PROGRADE=math.sqrt(ship.BODY.MU*(2/self.radius-2/(self.radius+ship.BODY.RADIUS+pe)))-self.v
        @property
        def BURNVECTOR(self):return Vec((self.PROGRADE,self.NORMAL,0))
        DELTAV=property(lambda s:s.BURNVECTOR)
        @property
        def ORBIT(self):
            speed2=(self.v+self.PROGRADE)**2+self.NORMAL**2
            a=1/(2/self.radius-speed2/ship.BODY.MU)
            return NS(BODY=ship.BODY,PERIAPSIS=2*a-self.radius-ship.BODY.RADIUS)
    def lower(pe):
        nd=DisposalNode(pe)
        env['fixture_add'](nd)
        return nd
    def execute(trim,guard):
        node=nodes[0]
        assert trim==0 and node.TIME-env['TIME'].SECONDS>=180
        assert abs(math.degrees(math.atan2(abs(node.NORMAL),-node.PROGRADE))-20)<1e-7
        ship.FACING.FOREVECTOR=node.BURNVECTOR.NORMALIZED
        env.get('before_ignition',lambda:None)()
        if not guard.CALL(node):
            env['fixture_remove'](node)
            events.append('veto')
            return False
        events.append(('dispose',round(node.ORBIT.PERIAPSIS,5)))
        env['fixture_remove'](node)
        ship.ORBIT=relay.Orbit(ship.BODY,ship.BODY.RADIUS+node.ORBIT.PERIAPSIS)
        return True
    ship.UP=NS(VECTOR=Vec((0,0,1)))
    ship.PROGRADE.FOREVECTOR=Vec((1,0,0))
    ship.VELOCITY=NS(ORBIT=Vec((100,0,0)))
    env.update(POSITIONAT=lambda v,t:v.POSITION,TAN=lambda d:math.tan(math.radians(d)))
    class NodeList:
        LENGTH=property(lambda s:len(nodes))
    env['ALLNODES']=NodeList()
    env.update(getTarget=lambda:Name(cfg['TARGET_']),VDOT=dot,fixture_targets=lambda:[ship,*released],MOD=lambda x,y:x%y,SIN=lambda x:math.sin(math.radians(x)),
               EXISTS=lambda p:p=='1:/cmd/scanpair.ksm',launchSeq=cfg['SEQUENCE'],EXTEND_ALT=76000,FAIRING_COAST_ALT=74000,
               TERMINAL=NS(INPUT=Keys()),UNCHAR=ord,MIN=min,
               CHAR=lambda x:Text(chr(int(x))),missionOverrideUpdate=env.update,
               stateSaveReloadState=reload_,planLowerPe=lower,executeManeuver=execute,
               mLogSummary=lambda *_:None,phaseShouldYield=False,xferSeq=cfg['SEQUENCE'])
    for src in (PAIR,DISPOSE,STATION,(ROOT/'lib/launch_payload.ks').read_text(),(ROOT/'lib/recovery.ks').read_text()):
        src=src.replace('LIST TARGETS IN nearby.', 'SET nearby TO fixture_targets().')
        for name in re.findall(r'(?:LOCAL|GLOBAL) FUNCTION (\w+)',src):
            env[name]=lambda *args,n=name,s=src:relay.invoke(s,n,env,*args)
    return env,ship,saved,events,released,nodes


def check_pad():
    # Both separators on C1 reported STAGED even with stagingEnabled=False
    # and istg=-1. Stage zero is a real stage, including on a disabled engine.
    for idx,stage,flag in ((1,-1,True),(2,-1,False),(1,0,True),(2,1,False),(1,-2,False)):
        env,ship,saved,events,released,nodes=fixture('Mun')
        ship.STATUS='PRELAUNCH'
        ship.BODY.NAME=Name('Kerbin')
        saved['phase']='SCAN_CHECK'
        for i in (1,2):
            dc=ship.PARTSTAGGED('scansat_decoupler'+str(i))[0]
            dc.STAGED=True
            if idx==i: dc.STAGE,dc.STAGED=stage,flag
        env['xferSeq']=env['SEQUENCE']
        env['nextPhase']=lambda seq:events.append(seq[seq.index(saved['phase'])+1])
        env['phaseScanCheck']()
        assert events==(['PRELAUNCH'] if stage==-1 else ['hold']), (idx,stage,flag,events)
        assert not released and not nodes
    print('PASS: pad inventory accepts inactive stage -1 and blocks assigned or invalid stages on either payload')


def check_ants():
    env,ship,_,events,_,_=fixture('Mun')
    ship.ALTITUDE=85000
    # Two antennas on each OKTO, with one nested under the command part.
    branches=[]
    for idx in (1,2):
        parts=ship.PARTSTAGGED('scansat_decoupler'+str(idx))[0].CHILDREN
        extra=relay.Part('ant-extra'+str(idx),modules={'ModuleDeployableAntenna':relay.Module(['Extend Antenna'])})
        parts[0].CHILDREN.append(extra)
        ship.PARTS.append(extra)
        branches.append([parts[1].GETMODULE('ModuleDeployableAntenna'),
                         extra.GETMODULE('ModuleDeployableAntenna'),
                         parts[2].GETMODULE('ModuleDeployableSolarPanel')])
    env['phaseExtendAnts']()
    assert events==['next'] and all(m.calls for m in branches[0])
    assert [m.calls for m in branches[1]]==[['Extend Antenna'],['Extend Antenna'],[]]
    for m in branches[1][:2]:
        m.events={'Extend Antenna'}
        m.calls.clear()
    ship.STATUS='LANDED'
    assert env['safeDeployAntennas']()
    assert all(not m.calls for m in branches[1])
    print('PASS: ANTS extends both sets of radios, keeps B panels folded and recovery leaves B alone')


def check_clearance():
    for outcome in ('ok','still-covered','failed','abort'):
        env,ship,saved,events,_,_=fixture('Kerbin')
        ship.ALTITUDE=77000
        ship.Q=0
        fairing=relay.Module(['Deploy'] if outcome=='still-covered' else [])
        ship.PARTS.append(relay.Part('base',tag='main_fairing',modules={'ModuleProceduralFairing':fairing}))
        if outcome!='failed': saved['fairing_deployed']='true'
        a=ship.PARTSTAGGED('scansat_decoupler1')[0].CHILDREN
        hardware=[a[1].GETMODULE('ModuleDeployableAntenna'),a[2].GETMODULE('ModuleDeployableSolarPanel')]
        hardware.append(ship.PARTSTAGGED('scansat_decoupler2')[0].CHILDREN[1].GETMODULE('ModuleDeployableAntenna'))
        start=env['TIME'].SECONDS
        def wait(dt):
            assert all(not m.calls for m in hardware)
            env['TIME'].SECONDS+=dt
            elapsed=env['TIME'].SECONDS-start
            if outcome=='abort':env['ABORT']=True
            ship.Q=0.001 if 2<elapsed<3 else 0
        env['fixture_wait']=wait
        env['phaseExtendAnts']()
        assert events==([] if outcome=='abort' else ['next'])
        assert all(bool(m.calls)==(outcome=='ok') for m in hardware)
        if outcome=='ok': assert env['TIME'].SECONDS-start>=7.9
    print('PASS: ANTS waits five seconds in vacuum and stays folded on unconfirmed release or abort')


def check_release_alignment():
    for fault in ('none','spin','off-axis','abort','event','late-drift'):
        env,ship,saved,events,released,_=fixture('Kerbin')
        dc=ship.PARTSTAGGED('scansat_decoupler1')[0]
        if fault=='event':dc.GETMODULE('ModuleAnchoredDecoupler').events.clear()
        rate=2*math.pi/ship.ORBIT.PERIOD
        assert rate>0.0033
        clock=env['TIME']
        start=clock.SECONDS
        ship.PROGRADE=NS(FOREVECTOR=0.)
        held=[]
        # Capture the value of the lock from the source's snapshot-vs-live
        # comparison. Facing uses its own marker while the vessel slews.
        ship.FACING.FOREVECTOR=NS(degrees=25.)
        def angle(a,b):
            if a is ship.FACING.FOREVECTOR:return abs(a.degrees-b)
            held.append(a)
            return abs(a-b)
        env['VANG']=angle
        def lock(command):
            assert command=='LOCK STEERING TO aim'
            env['steering_lock'][0]=True
        def wait(dt):
            clock.SECONDS+=dt
            elapsed=clock.SECONDS-start
            ship.PROGRADE=NS(FOREVECTOR=math.degrees(rate*elapsed))
            if fault=='abort':env['ABORT']=True
            # Take longer to turn than the first snapshot stays valid.
            if elapsed>=10 and fault!='off-axis':
                ship.FACING.FOREVECTOR.degrees=held[-1]
            ship.ANGULARVEL.MAG=rate if elapsed<12 or fault=='spin' else 0
        env.update(fixture_wait=wait,fixture_lock=lock)
        if fault=='late-drift':
            def event_available(name):
                ship.ANGULARVEL.MAG=rate
                return name=='Decouple'
            dc.GETMODULE('ModuleAnchoredDecoupler').HASEVENT=event_available
        ok=env['scanPairReview'](1)
        assert ok==(fault=='none') and not env['steering_lock'][0],fault
        if ok:
            assert len(released)==1 and 16<=saved['relay_1_intent']['TIME']-start<19
        else:
            assert not released and 'relay_1_intent' not in saved and not dc.ISDECOUPLED
            if fault in ('spin','off-axis'):assert clock.SECONDS-start>=45
    print('PASS: moving Kerbin prograde, long slew and fresh settling, spin, drift, Abort and unavailable separator')


def check_radio_interlocks():
    for idx in (1,2):
        for fault in ('delay','jam','ambiguous','abort','reversed','lost'):
            env,ship,saved,_,released,_=fixture('Kerbin')
            b=ship.PARTSTAGGED('scansat_decoupler2')[0]
            first=b.CHILDREN[1].GETMODULE('ModuleDeployableAntenna')
            other=relay.Module(['Extend Antenna'])
            extra=relay.Part('extra',modules={'ModuleDeployableAntenna':other})
            extra.SHIP=ship
            b.CHILDREN.append(extra)
            ship.PARTS.append(extra)
            if idx==2:
                assert env['scanPairReview'](1)
                ship.ORBIT.LAN=env['SHAPE_LAN']
                ship.ORBIT.a=ship.BODY.RADIUS+env['SHAPE_AP']
                saved['phase']='SCAN_PAIR'
            dc=ship.PARTSTAGGED('scansat_decoupler'+str(idx))[0]
            sep=dc.GETMODULE('ModuleAnchoredDecoupler')
            move,opposite=B_RELEASE if idx==1 else reversed(B_RELEASE)
            assert not env['scanPairReview']() and not env['scanPairReview']('verify')
            assert first.calls==other.calls==B_RELEASE[:idx-1]
            clock=env['TIME']
            moved=[]
            def animate(name):
                assert name==move
                other.calls.append(name)
                other.events.clear()
                moved.append(clock.SECONDS)
            def wait(dt):
                clock.SECONDS+=dt
                if moved and clock.SECONDS-moved[0]>=2:
                    if fault=='abort':env['ABORT']=True
                    if fault!='jam':other.events={opposite}
            def check_event(name):
                if fault=='reversed':other.events={move}
                if fault=='lost':b.CHILDREN.remove(extra)
                return name=='Decouple'
            sep.HASEVENT=check_event
            if fault=='ambiguous':other.events.add(opposite)
            other.DOEVENT=animate
            env['fixture_wait']=wait
            ok=env['scanPairReview'](idx)
            assert ok==(fault=='delay') and not env['steering_lock'][0],(idx,fault)
            assert dc.ISDECOUPLED==ok and len(released)==idx-1+int(ok)
            key=f'relay_{idx}_intent'
            if ok:
                assert first.calls==other.calls==B_RELEASE[:idx]
                assert saved[key]['TIME']-moved[0]>=5
            else:
                assert key not in saved
    print('PASS: each release waits for both B antennas, blocks jams, ambiguous states, Abort and late changes')


def check_deployment():
    for body in ('Minmus','Mun','Kerbin'):
        env,ship,saved,events,released,nodes=fixture(body)
        assert env['SEQUENCE'][0]=='SCAN_CHECK' and env['SEQUENCE'][-4:]==['SHAPE','SCAN_PAIR','SCAN_DISPOSE','DONE']
        assert env['scanPairInventory']() and not env['scanStationFree']()
        stowed=env['stowedRelayParts']()
        assert 'sol2-0' in stowed and 'sol1-0' not in stowed
        assert not env['scanPairReview']() and not env['scanPairReview'](2) and not released
        assert env['scanPairReview'](1) and len(released)==1 and saved['phase']=='SHAPE'
        assert not env['scanPairReview'](2)
        assert env['SHAPE_LAN']==(352+env['SCAN_PLANE_GAP'])%360
        assert not env['scanDisposalReady']()
        ship.ORBIT.LAN=env['SHAPE_LAN']
        ship.ORBIT.a=ship.BODY.RADIUS+env['SHAPE_AP']
        saved['phase']='SCAN_PAIR'
        assert not env['scanPairReview'](1) and len(released)==1
        assert env['scanPairReview'](2) and len(released)==2
        assert env['scanDisposalReady']() and saved['phase']=='SCAN_DISPOSE'
        for i,satellite in enumerate(released):
            place(satellite,200*(i+1))
            satellite.VELOCITY=ship.VELOCITY
        env['phaseScanDispose']()
        assert ('dispose',25000 if body=='Kerbin' else -5000) in events and 'next' in events and not nodes,(body,events,nodes)
        for idx,sat in enumerate(released,1):
            place(sat,idx*20)
            env.update(SHIP=sat,CORE=NS(PART=sat.PARTS[0],TAG='scansat_core'+str(idx)))
            assert env['scanStationFree']() and env['scanStationClear']()
            panel=sat.PARTS[2].GETMODULE('ModuleDeployableSolarPanel')
            antenna=sat.PARTS[1].GETMODULE('ModuleDeployableAntenna')
            assert antenna.calls==(['Extend Antenna'] if idx==1 else B_RELEASE)
            assert panel.calls==(['Extend Solar Panel'] if idx==1 else [])
            start=env['TIME'].SECONDS
            env['_stationDeploy']()
            assert env['TIME'].SECONDS-start==(1 if idx==1 else 60)
            assert panel.calls[-1]=='Extend Solar Panel' and antenna.calls==(['Extend Antenna'] if idx==1 else B_CLEAR)
            assert sat.PERIAPSIS>=70000
    print('PASS: two explicit releases, actual LAN wrap, carrier-only disposal at all three bodies')


def check_disposal_clearance():
    for fault in ('close-turn','close-node','unsafe-both','mirror','live-close','closing','exhaust','spin','damage'):
        env,ship,saved,events,released,nodes=fixture('Kerbin')
        assert env['scanPairReview'](1)
        ship.ORBIT.LAN=env['SHAPE_LAN']
        ship.ORBIT.a=ship.BODY.RADIUS+env['SHAPE_AP']
        saved['phase']='SCAN_PAIR'
        assert env['scanPairReview'](2)
        a,b=released
        a.VELOCITY=b.VELOCITY=ship.VELOCITY
        place(a,5000)
        place(b,200)
        line=Vec((-200,200*math.tan(math.radians(20)),0))
        if fault=='close-turn':place(b,15)
        if fault=='close-node':env['POSITIONAT']=lambda v,t:Vec((60,0,0)) if v==b else v.POSITION
        if fault=='spin':ship.ANGULARVEL.MAG=.01
        if fault in ('mirror','unsafe-both'):b.POSITION=line
        if fault=='unsafe-both':a.POSITION=Vec((line[0],-line[1],0))
        def ignition():
            if fault=='mirror':assert nodes[0].NORMAL<0
            if fault=='live-close':place(b,7.6)
            if fault=='closing':b.VELOCITY=NS(ORBIT=Vec((100,4,0)))
            if fault=='exhaust':b.POSITION=-line
            if fault=='damage':b.PARTS.pop()
        env['before_ignition']=ignition
        env['phaseScanDispose']()
        assert not nodes and not env['steering_lock'][0],fault
        assert ('next' in events)==(fault=='mirror'),(fault,events)
        assert ('veto' in events)==(fault in ('live-close','closing','exhaust')),(fault,events)
        assert (events[-1]=='hold')==(fault!='mirror'),fault
    print('PASS: near-field slew, mirrored escape, both paths obstructed and live ignition clearance after coast')


def check_clearance_dwell():
    env,ship,saved,events,released,_=fixture('Mun')
    assert env['scanPairReview'](1)
    ship.ORBIT.LAN=env['SHAPE_LAN']
    ship.ORBIT.a=ship.BODY.RADIUS+env['SHAPE_AP']
    saved['phase']='SCAN_PAIR'
    branch=ship.PARTSTAGGED('scansat_decoupler2')[0].CHILDREN
    antenna=branch[1].GETMODULE('ModuleDeployableAntenna')
    panel=branch[2].GETMODULE('ModuleDeployableSolarPanel')
    panel.events={'Retract Solar Panel'}
    assert not env['scanPairReview'](2) and len(released)==1 and 'relay_2_intent' not in saved
    assert antenna.calls==['Extend Antenna']
    panel.events={'Extend Solar Panel'}
    assert env['scanPairReview'](2)
    sat=released[-1]
    place(released[0],1000)
    place(sat,1)
    env.update(SHIP=sat,CORE=NS(PART=sat.PARTS[0],TAG='scansat_core2'))
    clock=env['TIME']
    start=clock.SECONDS
    def wait(dt):
        assert antenna.calls==B_RELEASE and not panel.calls
        clock.SECONDS+=dt
        elapsed=clock.SECONDS-start
        if elapsed==20: place(sat,16)
        if elapsed==30: place(sat,8)
        if elapsed==31: place(sat,16)
        env['WARP']=1 if elapsed==40 else 0
        if elapsed==50: clock.SECONDS+=20
    env['fixture_wait']=wait
    env['_stationDeploy']()
    assert clock.SECONDS-start==130 and antenna.calls==B_CLEAR and panel.calls==['Extend Solar Panel']
    print('PASS: B requires 60s of fresh clearance after proximity, warp and a sampling gap')


def check_early_deploy():
    for trigger in ('space','distance'):
        env,ship,saved,events,released,_=fixture()
        assert env['scanPairReview'](1)
        ship.ORBIT.LAN=env['SHAPE_LAN']
        ship.ORBIT.a=ship.BODY.RADIUS+env['SHAPE_AP']
        saved['phase']='SCAN_PAIR'
        assert env['scanPairReview'](2)
        sat=released[-1]
        place(released[0],1000)
        place(sat,2)
        env.update(SHIP=sat,CORE=NS(PART=sat.PARTS[0],TAG='scansat_core2'))
        keys=env['TERMINAL'].INPUT
        keys.append(' ')
        clock=env['TIME']
        start=clock.SECONDS
        def wait(dt):
            clock.SECONDS+=dt
            elapsed=clock.SECONDS-start
            if elapsed==1: keys.append(' ')  # unsafe, never queue
            if elapsed==4: place(sat,99)
            if elapsed==6: keys.append('x')
            if elapsed==8: place(sat,100)
            if elapsed==8.5: place(sat,99)
            if elapsed==12:
                if trigger=='space': keys.append(' ')
                else: place(sat,100)
        env['fixture_wait']=wait
        env['_stationDeploy']()
        assert clock.SECONDS-start==(12 if trigger=='space' else 13)
        assert sat.PARTS[1].GETMODULE('ModuleDeployableAntenna').calls==B_CLEAR
        assert sat.PARTS[2].GETMODULE('ModuleDeployableSolarPanel').calls==['Extend Solar Panel']
    print('PASS: B accepts fresh Space once clear or sustained 100 m separation, ignoring stale and unsafe keys')


def check_carrier_recovery():
    env,ship,saved,events,released,_=fixture('Kerbin')
    assert not env['scanPairReview']('verify') and not released
    dc=ship.PARTSTAGGED('scansat_decoupler1')[0].GETMODULE('ModuleAnchoredDecoupler')
    original=dc.DOEVENT
    def close_release(event):
        original(event)
        place(released[0],1)
    dc.DOEVENT=close_release
    assert not env['scanPairReview'](1) and not saved['relay_1_record']['VALID']
    sat=released[0]
    sat.ORBIT.LAN=63.179
    place(sat,81)
    ship.CONTROL.PILOTMAINTHROTTLE=.01
    assert env['_scanContextReason']()=='pilot-throttle=0.01'
    assert not env['scanPairReview']('verify')
    ship.CONTROL.PILOTMAINTHROTTLE=0
    for field,reason in [('ABORT','abort'),('HASNODE','maneuver-node'),('WARP','warp-unsettled')]:
        env[field]=True
        assert env['_scanContextReason']()==reason and not env['scanPairReview']('verify')
        env[field]=False
    assert saved['phase']=='SCAN_PAIR' and not saved['relay_1_record']['VALID']
    assert env['scanPairReview']('verify') and saved['phase']=='SHAPE'
    assert abs(env['SHAPE_LAN']-71.179)<1e-6 and env['SHAPE_PE']==env['SHAPE_AP']==87000
    assert len(released)==1 and 'relay_2_intent' not in saved
    print('PASS: Kerbin release recovery validates A at 81 m, preserves idle guards, never commands a separator')


def check_manual_scanning():
    # No part events in any flight library, including the detached relay.
    # Only the explicit operator command needs access to the scanner module.
    ops=(ROOT/'lib/scansat_ops.ks').read_text()
    for path in (ROOT/'lib').glob('*.ks'):
        assert not re.search(r'GETMODULE\(\s*"SCANsat"\s*\)',path.read_text(),re.I),path
    for case in ('fresh','resume','recovered','deorbit','abort','no-coverage'):
        env,ship,saved,events,_,_=fixture()
        env.update(profile('kerbin_orbital_surveyor'))
        saved['phase']='SCANSAT_OPS'
        if case=='resume':saved['scansat_released_time']=500
        if case=='recovered':saved['scansat_recovered']='true'
        if case in ('deorbit','abort'):env['SCANSAT_AUTO_DEORBIT']=1
        clock=env['TIME']
        start=clock.SECONDS
        def wait(dt):
            clock.SECONDS+=dt
            assert clock.SECONDS-start<2000,case
            if case in ('abort','no-coverage') and clock.SECONDS-start>620:env['ABORT']=True
        class Coverage(relay.Map):
            KEYS=property(lambda s:relay.Items(Name(k) for k in s))
        def coverage():
            age=clock.SECONDS-start
            if case=='no-coverage':return Coverage()
            if case in ('deorbit','abort'):
                return Coverage(BIOME=100 if age>=1200 else 95)
            return Coverage(BIOME=96 if age>=1200 else 80 if age>=600 else 10)
        env.update(SCANSAT_DISPOSE_BEFORE_RELEASE=0,SCANSAT_TARGET_COVERAGE=-1,SCANSAT_REQUIRED_TYPES=relay.Items([Name('BIOME')]),
            SOLAR_REORIENT_PERIOD=900,launchSeq=env['SEQUENCE'],orbitSummary=lambda:None,
            scienceScanCoverage=coverage,scienceScanStatus=lambda cov:events.append('status'),
            shipPowerFraction=lambda:.2 if clock.SECONDS-start<300 else .9,shipSolarFlow=lambda:1,
            orientForSolar=lambda *_:events.append('solar'),fixture_wait=wait,
            HUDTEXT=lambda *_:events.append('low'),YELLOW=1)
        for name in re.findall(r'(?:LOCAL|GLOBAL) FUNCTION (\w+)',ops):
            env[name]=lambda *args,n=name:relay.invoke(ops,n,env,*args)
        env['_scanSatSelfDeorbit']=lambda:events.append('deorbit')
        env['phaseScanSatOps']()
        assert events.count('low')==1 and events.count('status')>=2,(case,events)
        if case in ('abort','no-coverage'):
            assert events[-1]=='hold' and not {'next','deorbit'}.intersection(events)
        else:
            assert events.count('solar')==2 and clock.SECONDS-start>=1200,(case,events)
            assert events[-1]==('deorbit' if case=='deorbit' else 'next')
    print('PASS: manual scanner state survives first arrival, reboot, low EC, solar refresh and coverage completion. Missing data and Abort cannot authorize disposal')


def check_manual_clearance():
    env,ship,saved,events,released,_=fixture()
    assert env['scanPairReview'](1)
    ship.ORBIT.LAN=env['SHAPE_LAN']
    ship.ORBIT.a=ship.BODY.RADIUS+env['SHAPE_AP']
    saved['phase']='SCAN_PAIR'
    dc=ship.PARTSTAGGED('scansat_decoupler2')[0].GETMODULE('ModuleAnchoredDecoupler')
    original=dc.DOEVENT
    def nudge(event):
        original(event)
        place(released[-1],1)
    dc.DOEVENT=nudge
    assert not env['scanPairReview'](2) and not env['steering_lock'][0]
    ship.ORBIT.LAN+=2
    assert not env['scanPairReview']() and saved['phase']=='SCAN_PAIR'
    ship.ORBIT.LAN-=2
    assert not env['scanPairReview'](2) and len(released)==2 and not env['scanDisposalReady']()
    parent=env['CORE']
    sat=released[-1]
    env.update(SHIP=sat,CORE=NS(PART=sat.PARTS[0],TAG='scansat_core2'))
    assert not env['scanStationClear']()
    place(sat,-15)
    assert env['scanStationClear']()
    # Exercise the independent on-station loop over a battery drop and recharge.
    radar=sat.PARTS[0].GETMODULE('SCANsat')
    radar.ALLEVENTNAMES=[Name('Start Scan'),Name('Stop Scan')]
    radar.events=set(map(str,radar.ALLEVENTNAMES))
    samples=iter([.9,.25,.45,.7])
    def charge():
        level=next(samples)
        if level==.7:env['ABORT']=True
        return level
    env.update(shipPowerFraction=charge,shipSolarFlow=lambda:1,_stationAim=lambda:events.append('aim'))
    # A daughter has its own state volume, independent of the carrier's phase.
    daughter={}
    carrier_put=env['stateSet']
    env['stateSet']=daughter.__setitem__
    env['scanStation']()
    assert 'aim' in events and not radar.calls and daughter['phase']=='SCAN_STATION'
    env['stateSet']=carrier_put
    command=(ROOT/'cmd/scan.ks').read_text()
    env.update(RUNPATH=lambda *_:None,bootPreamble=lambda:None,bootLibLoad=lambda *_:None,
               scienceScanStatus=lambda:events.append('status'),action='status')
    relay.invoke(command,'_cmdScan',env)
    assert events[-1]=='status' and not radar.calls
    env.update(action='start',ADDONS=NS(SCANSAT=NS(AVAILABLE=False)))
    relay.invoke(command,'_cmdScan',env)
    assert not radar.calls
    env['ADDONS'].SCANSAT.AVAILABLE=True
    relay.invoke(command,'_cmdScan',env)
    assert radar.calls==['Start Scan']
    env['ABORT']=False
    env.update(SHIP=ship,CORE=parent)
    original=sat.PARTS.pop()
    assert not env['scanPairReview'](2) and not env['scanDisposalReady']()
    sat.PARTS.append(original)
    assert env['scanPairReview']() and len(released)==2 and env['scanDisposalReady']()
    print('PASS: zero impulse, manual scanner control, carrier and daughter clearance, verify without refiring')


def check_holds():
    for fault in ('staging','swapped','empty','invalid','carrier-power','power','engine','radar','antenna','abort','foreign',
                  'node','fuel','intent','interrupted','wrong-id','wrong-body','carrier','tilt','height'):
        env,s,saved,_,released,_=fixture()
        dc=s.PARTSTAGGED('scansat_decoupler1')[0]
        if fault=='staging': dc.STAGE=0
        if fault=='swapped': dc.CHILDREN[0].TAG='scansat_core2'
        if fault=='empty': dc.CHILDREN.clear()
        if fault=='invalid': dc.EJECTIONFORCE=-1
        if fault=='carrier-power': del env['CORE'].PART.modules['ModuleDeployableSolarPanel']
        if fault=='power': dc.CHILDREN[0].RESOURCES[0].AMOUNT=0
        if fault=='engine': dc.CHILDREN[0].modules['ModuleEngines']=relay.Module()
        if fault=='radar': del dc.CHILDREN[0].modules['SCANsat']
        if fault=='antenna': del dc.CHILDREN[1].modules['ModuleDataTransmitter']
        if fault=='abort': env['ABORT']=True
        if fault=='foreign': saved['scan_campaign']='another'
        if fault=='node': env['HASNODE']=True
        if fault=='fuel': env['STAGE'].DELTAV.VACUUM=130
        if fault=='intent': saved['relay_1_intent']=relay.Record([('UIDS',[])])
        if fault=='interrupted': saved['burn_started']='true'
        if fault=='wrong-id': saved['mission_id']='mun_lander_return'
        if fault=='wrong-body': s.BODY.NAME=Name('Mun')
        if fault=='carrier': env['CORE'].TAG='scansat_core1'
        if fault=='tilt': s.ORBIT.INCLINATION=80
        if fault=='height': s.ORBIT.a-=7000
        assert not env['scanPairReview'](1) and not released and not env['scanDisposalReady'](),fault
    print('PASS: wrong craft, stage, hardware, orbit, authority and unproved release all hold')


if __name__=='__main__':
    deps,phases,bands=dependency_tables((ROOT/'lib/dependencies.ks').read_text())
    assert 'maneuver' not in closure(phases['scan_pair']+['scan_station'],deps)
    assert 'maneuver' in closure(phases['scan_dispose'],deps)
    check_pad()
    check_ants()
    check_clearance()
    check_release_alignment()
    check_radio_interlocks()
    check_deployment()
    check_disposal_clearance()
    check_clearance_dwell()
    check_early_deploy()
    check_carrier_recovery()
    check_manual_scanning()
    check_manual_clearance()
    check_holds()
