"""Espoir Minmus surface rendezvous and tagged-port RCS. No native KSP physics."""
import math
import re
from types import SimpleNamespace as NS

from check_rendezvous import ROOT, Record, KItems, V, Text, profile, fixture, Orbit, source_call
from check_codebase import command_entrypoint_errors, closure, dependency_tables, function_body

PRE = (ROOT/'lib/prelaunch.ks').read_text()+(ROOT/'lib/prelaunch_plan.ks').read_text()
WINDOW = (ROOT/'lib/launch_window.ks').read_text().replace('LIST TARGETS IN vs.', 'LOCAL vs IS fixture_targets().')
GUIDANCE = (ROOT/'lib/dock_rcs.ks').read_text()
COMMAND = (ROOT/'cmd/dock.ks').read_text()
SELECT = (ROOT/'cmd/minmusrdv.ks').read_text()
# The source harness drops PRINT. Capture the mission handoff explicitly.
RETASK = re.sub(r'PRINT ("Replaced surface mission.*)\.$',r'capture(\1).',SELECT,flags=re.M)


def bind(env, source):
    for name in re.findall(r'(?:GLOBAL|LOCAL) FUNCTION (\w+)',source):
        env[name]=lambda *args,name=name:source_call(source,name,env,*args)


def check_pair():
    target=profile('minmus_rdv_target')
    cfg=profile('minmus_rdv_chaser')
    assert target['SHAPE_AP']==target['SHAPE_PE']==35000 and target['SHAPE_INC']==90
    assert target['SEQUENCE'][-2:]==['SHAPE','DONE']
    assert cfg['SEQUENCE']==['PRELAUNCH','LAUNCH','PARK','RDV','MATCH','DONE']
    assert cfg['MISSION_TYPE']=='surface_rdv' and cfg['PARKING_ALT']==15000
    assert cfg['BURN_STAGE_MAX_EVENTS']==0 and not cfg['ASCENT_STAGED']
    deps,phases,_=dependency_tables((ROOT/'lib/dependencies.ks').read_text())
    for mission in (target,cfg):
        assert mission['MISSION_CACHE_NEXT_BAND']==1 and mission['DONE_SOLAR_ALIGN']==0
        for phase in mission['SEQUENCE']:assert closure(phases[phase.lower()],deps)
    for phase in ('launch','prelaunch'):assert 'launch_window' in closure(phases[phase],deps)
    assert 'SET LAUNCH_STAGE_LIMIT TO STAGE:NUMBER.' in function_body((ROOT/'lib/launch_core.ks').read_text(),'phaseLaunch')
    assert 'surfaceRdvReady(TRUE)' in function_body(WINDOW,'launchWaitForLiftoff')
    assert not command_entrypoint_errors(SELECT)
    env,state=fixture()
    b=env['SHIP'].BODY
    b.MU=1.7658e9;b.RADIUS=60000;b.ATM.EXISTS=False;b.NAME=Text('Minmus')
    b.ROTATIONPERIOD=40400;b.ROTATIONANGLE=0
    def circular(alt,angle,epoch):
        r=b.RADIUS+alt;speed=math.sqrt(b.MU/r)
        c,s=math.cos(angle),math.sin(angle)
        return Orbit(b,(r*c,0,r*s),(-speed*s,0,speed*c),epoch)
    other=env['other']
    other.ORBIT=circular(target['SHAPE_AP'],0.6,1000)
    other.NAME=cfg['RENDEZVOUS_TARGET'];other.STATUS='ORBITING'
    craft=NS(BODY=b,STATUS='LANDED',LATITUDE=3,LONGITUDE=-45,ALTITUDE=1000,
        NAME='Chaser',RCS=KItems([1]),VELOCITY=NS(SURFACE=NS(MAG=0)),
        THRUST=0,AVAILABLETHRUST=2,MASS=1,CONTROL=NS(MAINTHROTTLE=0,PILOTMAINTHROTTLE=0),
        PARTSTAGGED=lambda tag:KItems([NS(ISTYPE=lambda t:t=='DockingPort',STATE='Ready')]))
    ship=env['SHIP']
    env['KUNIVERSE'].ACTIVEVESSEL=craft
    events=[]
    env.update(cfg,SHIP=craft,RCS=False,surfaceLaunchLimits=lambda:True,launchSeq=KItems(cfg['SEQUENCE']),
        CEILING=math.ceil,MOD=lambda a,b:a%b,
        LAUNCH_PLANE_LEAD=0,LAUNCH_RDV_EQUATORIAL_TOL=0,
        nextPhase=lambda seq:events.append('advance'),yieldToPrompt=lambda:events.append('hold'))
    bind(env,WINDOW)
    bind(env,PRE)
    env.update(confirmLaunch=lambda:True,_prelaunchWriteOverrides=lambda:None,_prelaunchPrintConfig=lambda:None,
               _prelaunchWindowGate=lambda ut,label:True,_siteDirAt=lambda ut:V((1,0,0)))
    assert env['surfaceRdvReady']()
    other.NAME=Text('Another-Minmus-Target')
    state.update(vehicle='Espoir',phase='SURFACE_REVIEW')
    class Name(Text):
        TRIM=property(lambda s:s)
    overrides={};messages=[]
    env.update(targetName=Name(other.NAME),RUNPATH=lambda path:None,bootPreamble=lambda:None,
        bootLibLoad=lambda _:None,bootArchivePath=lambda x:x,EXISTS=lambda x:True,CHAR=chr,
        HOMECONNECTION=NS(ISCONNECTED=True),capture=messages.append,missionOverrideClear=lambda:events.append('clear'),
        missionOverrideUpdate=overrides.update,bootLibSync=lambda *a:False,
        stateSaveReloadState=lambda why,phase,band:state.update(phase=phase))
    source_call(SELECT,'_cmdMinmusRdv',env)
    assert not events and state['phase']=='SURFACE_REVIEW'
    env['bootLibSync']=lambda *a:True
    for obj,key,bad in [(craft,'STATUS','ORBITING'),(craft,'RCS',KItems()),(craft,'AVAILABLETHRUST',.1),
            (craft,'PARTSTAGGED',lambda _:KItems()),(other,'NAME','unknown'),(other,'STATUS','LANDED'),
            (other,'ORBIT',circular(16000,0,1000)),(other.ORBIT,'INCLINATION',1),
            (b,'NAME',Text('Mun')),(b.ATM,'EXISTS',True)]:
        old=getattr(obj,key);setattr(obj,key,bad)
        source_call(SELECT,'_cmdMinmusRdv',env)
        assert not events and 'mission_id' not in state,key
        setattr(obj,key,old)
    source_call(RETASK,'_cmdMinmusRdv',env)
    assert state['mission_id']==cfg['MISSION_ID'] and events==['clear'] and state['phase']=='PRELAUNCH'
    assert overrides=={'RENDEZVOUS_TARGET':other.NAME}
    assert other.NAME in messages[-1]
    env.update(cfg)
    env.update(overrides)
    env['phasePrelaunch']()
    assert events[-1]=='advance' and state['prelaunch_plane_ut']>1060
    assert abs(((state['prelaunch_plane_ut']-1000)*360/b.ROTATIONPERIOD-45)%180)<.01
    b.ROTATIONANGLE=(state['prelaunch_plane_ut']-1000)*360/b.ROTATIONPERIOD
    env['LAUNCH_INCLINATION']=90 if b.ROTATIONANGLE%360<180 else -90
    assert env['surfaceRdvReady'](True)
    b.ROTATIONANGLE+=5
    assert not env['surfaceRdvReady'](True)
    env['SHIP']=ship;env['KUNIVERSE'].ACTIVEVESSEL=ship
    env['STAGE'].DELTAV.VACUUM=140
    assert not env['rendezvousAffordable'](30,25,300,100)
    env['STAGE'].DELTAV.VACUUM=300
    for angle in (0,.7,2.4):
        ship.ORBIT=circular(cfg['PARKING_ALT'],angle,1000)
        result=env['rendezvousSearch'](other,cfg['RDV_DV_CAP'],cfg['RDV_RESERVE_DV'])
        assert result['OK'],result
        assert result['NODE'].ORBIT.PERIAPSIS>=10000 and 100<=result['CA']<=5000
        assert env['rendezvousRelease'](ship,result['NODE'],result['STAMP'])
    print('PASS: Minmus surface guards, target plane timing and 15 to 35 km polar intercept at three phases')


def check_dock():
    assert not command_entrypoint_errors(COMMAND)
    for case in ('offset','weak','abort','stage','lost','warp','pilot','wrong','bow','disabled',
                 'fast','no-rcs','unconfirmed','only-one','magnetic','timeout','receive','check'):
        env,state=fixture()
        state['phase']='DONE'
        zero=V((0,0,0));axis=V((1,0,0))
        class PortState(Text):
            STARTSWITH=str.startswith
        class Port:
            STATE=PortState('Ready');NODETYPE='size1';HASPARTNER=False
            def ISTYPE(self,kind):return kind=='DockingPort'
        def vessel(name,point,direction):
            port=Port();port.NODEPOSITION=point.copy()
            port.PORTFACING=NS(FOREVECTOR=direction)
            return NS(NAME=name,BODY=env['SHIP'].BODY,ORBIT=env['SHIP'].ORBIT,
                PARTSTAGGED=lambda tag:KItems([port]),port=port,LOADED=True,UNPACKED=True,ISDEAD=False,
                ANGULARVEL=zero,THRUST=0,VELOCITY=NS(ORBIT=zero.copy()),FACING=NS(FOREVECTOR=direction,
                TOPVECTOR=V((0,1,0)),STARVECTOR=V((0,0,1))),
                CONTROL=NS(MAINTHROTTLE=0,PILOTMAINTHROTTLE=0,TRANSLATION=zero,PILOTTRANSLATION=zero))
        ship=vessel('Chaser',V((-145.,4.,-2.)),axis)
        peer=vessel('Target',zero,-axis)
        ship.RCS=KItems([NS(ENABLED=True,AVAILABLETHRUST=1,FOREENABLED=True,
                           TOPENABLED=case!='no-rcs',STARBOARDENABLED=True)])
        if case=='wrong':peer.port.NODETYPE='size0'
        if case=='disabled':peer.port.STATE='Disabled'
        if case=='bow':
            peer.PARTSTAGGED=lambda _:KItems()
            peer.POSITION=zero;peer.BOUNDS=NS(FURTHESTCORNER=lambda _:zero)
        if case=='fast':peer.VELOCITY.ORBIT=axis
        log=[];alarms=[];cleared=[];commands=[]
        def wait(dt):
            control=ship.CONTROL.TRANSLATION
            if control.MAG:commands.append(control)
            env['TIME'].SECONDS+=dt
            if case=='receive':
                env['KUNIVERSE'].ACTIVEVESSEL=peer
                if env['TIME'].SECONDS>1003:env['ABORT']=True
            if commands:
                if case=='abort':env['ABORT']=True
                if case=='warp':env['WARP']=1
                if case=='lost':peer.LOADED=False
                if case=='stage':env['STAGE'].NUMBER=0
                if case=='pilot':ship.CONTROL.PILOTTRANSLATION=axis
            if case=='timeout':return
            acc=.15 if case=='weak' else .65
            ship.VELOCITY.ORBIT+=V((control.Z,control.Y,control.X))*acc*dt
            ship.port.NODEPOSITION+=ship.VELOCITY.ORBIT*dt
            if ship.port.NODEPOSITION.MAG<.3 or (commands and case in ('unconfirmed','only-one','magnetic')):
                if case in ('offset','weak'):
                    assert ship.VELOCITY.ORBIT.MAG<.10 and V(ship.port.NODEPOSITION[1:]).MAG<.05
                ship.port.STATE=peer.port.STATE=PortState('PreAttached')
                if case!='unconfirmed':
                    ship.port.HASPARTNER=True;ship.port.PARTNER=peer.port
                    if case!='only-one':
                        peer.port.HASPARTNER=True;peer.port.PARTNER=ship.port
                    if case!='magnetic':
                        ship.port.STATE=PortState('Docked (docker)')
                        peer.port.STATE=PortState('Docked (dockee)')
                        peer.ISDEAD=True
        env.update(SHIP=ship,other=peer,action=Text(case if case in ('receive','check') else 'approach'),
            targetName=Text('Target'),portTag=Text('docking_port'),RCS=False,SAS=True,
            HOMECONNECTION=NS(ISCONNECTED=True),bootPreamble=lambda:None,RUNPATH=lambda _:None,
            RUNONCEPATH=lambda _:None,bootLibLoad=lambda _:None,rendezvousTarget=lambda _:peer,
            diagnosticArchiveOpen=lambda _:Record(READY=True),diagnosticArchiveClose=lambda *a:None,
            diagnosticArchiveLine=lambda report,line:log.append(str(line)),
            kacEnsureAlarm=lambda *a:alarms.append(a) or Text('alarm'),DELETEALARM=cleared.append,
            ROTATEFROMTO=lambda *a:1,fixture_wait=wait,fixture_unlock=lambda:None,
            thrustCutoffOk=lambda *a:True)
        ship.FACING=type('Facing',(),dict(vars(ship.FACING),__rmul__=lambda self,x:self))()
        env['KUNIVERSE'].ACTIVEVESSEL=ship
        bind(env,GUIDANCE.replace('SAS OFF.','SET SAS TO FALSE.').replace('SAS ON.','SET SAS TO TRUE.')
             .replace('RCS OFF.','SET RCS TO FALSE.').replace('RCS ON.','SET RCS TO TRUE.'))
        assert not env['dockRcsDemand'](axis*50,axis,axis*.1,90,20)['DEMAND'].MAG
        assert env['dockRcsDemand'](axis*2,axis,zero,0,1)['STATUS']=='unsafe-final'
        source_call(COMMAND,'_cmdDock',env)
        assert not ship.CONTROL.TRANSLATION.MAG and not ship.THRUST
        if case in ('wrong','bow','disabled','fast','no-rcs','check'):
            assert not alarms and not commands,case
        else:
            assert len(alarms)==1 and cleared==['alarm']
            assert bool(commands)==(case!='receive'),case
            assert ('result=docked' in log[-1])==(case in ('offset','weak')),(case,log[-2:])
    print('PASS: two RCS authorities, sideways correction, reciprocal ports, cancellation, faults and zero translation cleanup')



def check_undock():
    source=(ROOT/'cmd/undock.ks').read_text()
    assert not command_entrypoint_errors(source)
    class PortState(Text):
        STARTSWITH=str.startswith
    class Port:
        HASPARTNER=True
        def ISTYPE(self,kind):return kind=='DockingPort'
        def UNDOCK(self):
            calls.append(self.UID)
            if case!='stuck':
                self.HASPARTNER=False
                ports.pop()
    for case in ('check','release','reverse','stuck','wrong','duplicate','third','magnetic','abort',
                 'peer','throttle','drift','spin','pending','rcs','node','phase','warp','link','lost','replaced'):
        env,state=fixture()
        state.update(phase='MCC' if case=='phase' else 'DONE',burn_pending='true' if case=='pending' else 'false')
        a,b=Port(),Port()
        a.UID,b.UID=100,200
        a.PARTNER,b.PARTNER=b,a
        a.STATE,b.STATE=PortState('Docked (docker)'),PortState('Docked (dockee)')
        ports=KItems([a,b])
        if case=='third':ports.append(Port())
        if case=='magnetic':a.STATE=PortState('PreAttached')
        if case=='peer':b.PARTNER=b
        ship=env['SHIP']
        ship.PARTSTAGGED=lambda tag:ports
        ship.CONTROL=NS(MAINTHROTTLE=0,PILOTMAINTHROTTLE=int(case=='throttle'),
                        PILOTTRANSLATION=V((0,0,0)),TRANSLATION=V((int(case=='drift'),0,0)))
        ship.ANGULARVEL=V((0,int(case=='spin'),0))
        calls=[]
        def wait(dt):
            if case=='abort':env['ABORT']=True
            if case=='lost':env['HOMECONNECTION'].ISCONNECTED=False
            if case=='replaced':a.UID=400
        env.update(action=Text('check' if case=='check' else 'release'),portTag=Text('docking_port'),
                   firstUid=200 if case=='reverse' else 100,
                   secondUid={'reverse':100,'duplicate':100,'wrong':300}.get(case,200),
                   RCS=case=='rcs',HASNODE=case=='node',WARP=int(case=='warp'),
                   HOMECONNECTION=NS(ISCONNECTED=case!='link'),bootPreamble=lambda:None,
                   RUNPATH=lambda _:None,fixture_wait=wait)
        bind(env,source)
        env['_cmdUndock']()
        assert calls==([100] if case in ('release','reverse','stuck') else []),(case,calls)
    print('PASS: preview, UID-bound single undock, ambiguous and changed pair, control guards and failed split')

if __name__=='__main__':
    check_undock()
    check_pair()
    check_dock()
