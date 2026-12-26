"""Execute Eve comparison and native proof with two-body and synthetic patches."""
import math
import re
from types import SimpleNamespace as NS

from check_codebase import ROOT, mask
from check_sample_return import solar_fixture, bind, V, Record
from check_rendezvous import Node
from check_flyby_aim import fixture, target

COMMAND = (ROOT/'cmd/evecheck.ks').read_text()
MATH = (ROOT/'lib/solar_assist.ks').read_text()


def check_match():
    env, *_ = fixture()
    eve = env['BODY']('Eve')
    v = V((2000,0,0))
    turn = 2*math.asin(1/(1+(eve.RADIUS+120000)*v.MAG**2/eve.MU))

    def match(angle, scale=1):
        return env['_viaMatch'](v, V((math.cos(angle),math.sin(angle),0))*v.MAG*scale,eve,100000)
    good = match(turn)
    assert good['fits'] and abs(good['pe']-120000)<.001 and good['miss']<.001
    assert not match(turn,1.002)['fits'] and not match(turn*1.5)['fits']
    assert not match(0)['fits'] and not match(math.pi)['fits']
    assert not env['_viaMatch'](v,v*0,eve,100000)
    bad=match(turn,1.002)
    bad.update(depart=1,viaUt=2,homeUt=3,capture=40)
    assert 'estimatedGainDv' not in env['solarAssistRow'](bad,5000,Record(cost=500))
    print('PASS: Eve speed continuity and atmospheric/SOI turn bounds reject impossible unpowered assists')


def check_unpriced():
    env,saved,logs,_,holds = fixture()
    env['solarDirectPreview'] = lambda *_:0
    assert not env['flybyReturnAim'](target,25000,50,.3)
    rows=[line for line in logs if 'advisory=Eve' in line]
    assert len(rows)==8 and any('direct=unpriced' in line for line in rows),logs
    assert not env['HASNODE'] and not holds and not saved
    print('PASS: all eight orientations still price Eve when direct estimates fail, without authorizing a steering burn')


def command_fixture(fault):
    env,saved,home=solar_fixture()
    bind(env,MATH)
    for lib in ('flyby_fit','flyby_trace','flyby_coast','solar_eve'):
        bind(env,(ROOT/f'lib/{lib}.ks').read_text().replace('ADD nd.', 'fixture_add(nd).'))
    bind(env,COMMAND.replace('RUNPATH(','fixture_load(').replace('RUNONCEPATH(','fixture_load('))
    sun=env['SUN']
    sun.NAME='Sun'
    sun.POSITION=V((0,0,0))
    sun.ATM=NS(EXISTS=False)
    sun.HASBODY=False
    home.NAME='Kerbin'
    home.HASBODY=True
    home.SOIRADIUS=84159286
    eve=NS(NAME='Eve',HASBODY=True,BODY=sun,ATM=NS(EXISTS=True,HEIGHT=90000),
           MU=8.17173e12,RADIUS=700000,SOIRADIUS=85109365)
    bind(env,(ROOT/'lib/assist_route.ks').read_text())
    bind(env,(ROOT/'lib/arrival_policy.ks').read_text())
    def patch(body,pe,pe_eta,next_patch=None,exit_eta=0):
        return NS(BODY=body,PERIAPSIS=pe,ECCENTRICITY=1.1,INCLINATION=0,ETA=NS(PERIAPSIS=pe_eta),
                  HASNEXTPATCH=next_patch is not None,NEXTPATCH=next_patch,NEXTPATCHETA=exit_eta)
    arrival=patch(home,100000,800000)
    coast=patch(sun,1e9,600000,arrival,700000)
    flyby=patch(eve,120000,450000,coast,500000)
    post=patch(sun,1e9,300000,flyby,400000)
    class Native(Node):
        ORBIT=property(lambda self:post)
    saved.update(phase='SOLAR_RETURN',sample_return=True,sample_release_tag='science_decoupler')
    saved.update(mission_id="moho_flyby",launch_time=500,target="KERBIN")
    rows=[];aims=[];attempts=[]
    def leg(start,via,duration,mu=0):
        aims.append(via['p'])
        return Record(departure=V((1800,500,0) if duration==350000 else (100,0,0)),arrival=V((2000,0,0)))
    def wait(dt):
        if not env["HASNODE"] or dt!=.02 or env["NEXTNODE"].DELTAV.MAG<2:return
        attempts.append(True)
        if fault=='edit':env['NEXTNODE'].NORMAL+=2
        if fault=='abort':env['ABORT']=True
        if fault=='link':env['HOMECONNECTION'].ISCONNECTED=False
    trial=Record(cost=600,depart=50000,viaUt=450000,homeUt=800000,capture=500,
                 pe=120000,bend=25,limit=40,gap=.1,miss=.1,fits=True,out=V((1800,500,0)))
    env.update(quote=Record(),CORE=NS(PART=NS(UID='cpu')),stateGetNum=saved.get,phaseShouldYield=True,
               POSITIONAT=lambda *_:V((1e9,0,0)),sampleStored=lambda:True,
               flybyExit=lambda *_:Record(p=V((2e9,0,0)),v=V((0,0,0))),
               _mtModel=lambda *_:0,_viaMatch=lambda *_:trial,
               HOMECONNECTION=NS(ISCONNECTED=True),fixture_load=lambda *_:None,
               bootLibLoad=lambda *_:None,BODYEXISTS=lambda *_:True,
               BODY=lambda name:eve if name=='Eve' else home,
               NODE=lambda *xs:Native(env,*xs),fixture_wait=wait,
               VXCL=lambda a,b:b-a*(b@a)/(a@a),
               solarTransferLeg=leg,orbitalStateVectors=lambda *_:Record(p=V((1e9,0,0)),v=V((0,0,0))),
               diagnosticArchiveOpen=lambda _:Record(READY=True,COMPLETE=True),
               diagnosticArchiveLine=lambda _,row:rows.append(row),diagnosticArchiveClose=lambda *_:True,
               samplePropulsion=lambda *_:Record(fuel=1000,release="rack",capsule="cap"),solarDirectPreview=lambda *_:0,
               solarAssistPreview=lambda *_:trial)
    if fault=='unsafe':flyby.PERIAPSIS=99999
    if fault=='truncated':coast.HASNEXTPATCH=False
    if fault=='miss':arrival.PERIAPSIS=108000
    if fault=='order':flyby.ETA.PERIAPSIS=500001
    if fault=='unmatched':trial['fits']=False
    if fault=='fuel':trial['cost']=950
    if fault=='approved':saved['sample_plan']=Record(depart=100000)
    if fault=='burn':saved['burn_pending']='true'
    if fault=='released':saved['sample_release_attempt']=True
    if fault=='offline':env['HOMECONNECTION'].ISCONNECTED=False
    if fault=='occupied':env['fixture_add'](env['NODE'](5000,0,1,0))
    return env,saved,rows,aims,attempts


def check_native():
    for fault in ('ok','edit','abort','link','unsafe','truncated','miss','order',
                  'unmatched','fuel','approved','burn','released','offline','occupied'):
        env,saved,rows,aims,attempts=command_fixture(fault)
        before=dict(saved)
        env['_cmdEvecheck']()
        assert env['phaseShouldYield'] and before==saved and env['HASNODE']==(fault in ('edit','occupied')),fault
        assert env['quote']['ready']==(fault=='ok'),(fault,rows)
        assert any('native=True'  in row for row in rows)==(fault=='ok'),(fault,rows)
        assert any('interrupted=True' in row for row in rows)==(fault in ('edit','abort','link')),fault
        assert len(attempts)<=37
        if fault=='ok':
            assert len(attempts)==1 and aims[2][1]<0 and any('direct=unpriced' in row for row in rows)
        if fault in ('unmatched','fuel','approved','burn','released','offline','occupied'):
            assert not attempts and not aims
    assert not re.search(r'\b(?:STAGE|LOCK|UNLOCK|REBOOT|executeManeuver|stateSet|stateRemove|missionOverrideUpdate)\b',mask(COMMAND),re.I)
    print('PASS: optional Eve check requires the full Sun/Eve/Sun/Kerbin chain, restores owned probes and preserves edited nodes and mission state')



def check_approval():
    cmd=(ROOT/'cmd/evereturn.ks').read_text().replace('RUNPATH(', 'fixture_quote(')
    for fault in ('decline','abort','time','price','bad-sample','unverified','ok'):
        env,saved,_,_,_=command_fixture('ok')
        bind(env,cmd)
        keys=NS(HASCHAR=False,GETCHAR=lambda:'R' if fault=='decline' else 'E')
        def review(_,quote):
            env['quote']=quote
            env['_cmdEvecheck']()
            if fault=='price':quote['plan']['direct']=quote['plan']['cost']+1
            if fault=='unverified':quote['ready']=False
        def wait(dt):
            if dt==.2:
                keys.HASCHAR=True
                if fault=='abort':env['ABORT']=True
                if fault=='time':env['TIME'].SECONDS+=125
        env.update(fixture_quote=review,TERMINAL=NS(INPUT=keys),fixture_wait=wait,
                   sampleInventory=lambda *_:fault!='bad-sample',sampleCapsuleOk=lambda:True)
        env['_cmdEvereturn']()
        assert ('sample_plan' in saved)==(fault=='ok') and not env['HASNODE'],fault
    print('PASS: Eve approval requires a fresh quote, E, savings when priced and intact science')


def check_flight():
    for fault in ('stale','too-low','edited','fuel','lost','interrupted','reboot','ok'):
        env,saved,rows,_,_=command_fixture('ok')
        env['_cmdEvecheck']()
        plan=env['quote']['plan']
        saved['sample_plan']=plan
        events=[]
        ship=env['SHIP']
        home=env['BODY']('Kerbin')
        post=env['NODE'](*plan['stamp']).ORBIT
        fly=post.NEXTPATCH
        out=fly.NEXTPATCH
        post.PERIOD=out.PERIOD=9000000
        post.ECCENTRICITY=out.ECCENTRICITY=.2
        if fault=='stale':saved['launch_time']+=1
        if fault=='too-low':fly.PERIAPSIS=99999
        motor=NS(IGNITION=True,FLAMEOUT=False,AVAILABLETHRUST=4)
        hardware=Record(release='rack',capsule='cap',engines=[motor],fuel=1000)
        def release(_):
            events.append('release')
            if fault=='fuel':hardware['fuel']=1
        dc=NS(UID='rack',GETMODULE=lambda _:NS(DOEVENT=release))
        def execute(_,check):
            nd=env['NEXTNODE']
            if fault=='edited':nd.NORMAL+=1
            if not check(nd):return False
            events.append('burn')
            env['fixture_remove'](nd)
            ship.ORBIT=post
            return True
        def cross(body,*args):
            ship.ORBIT=ship.ORBIT.NEXTPATCH
            assert ship.BODY==body
            events.append(body.NAME)
            if fault=='lost':out.HASNEXTPATCH=False
            if fault=='interrupted':env['ABORT']=True
        env.update(phaseShouldYield=False,sampleSeparator=lambda _:dc,_solarHardware=lambda _:hardware,
                   sampleCapsuleOk=lambda:True,sampleInventory=lambda *_:True,thrustCutoffOk=lambda:True,
                   executeManeuver=execute,missionTargetBody=lambda:home,mLogSummary=rows.append,
                   mLogError=rows.append,yieldToPrompt=lambda:events.append('hold'),
                   nextPhase=lambda _:events.append('BPLANE'),xferSeq=['SOLAR_RETURN','BPLANE'],
                   ensureSoiAlarm=lambda b,*_:events.append('alarm '+b.NAME) or b.NAME,
                   enterSolarCoast=lambda *_:1,waitUntilOrSOI=cross,ADDONS=NS(KAC=NS(AVAILABLE=True)),
                   DELETEALARM=lambda *_:None)
        reason=env['_solarLaunch'](home,Record(plan))
        if fault in ('stale','too-low','fuel','edited'):
            assert reason and events==(['release'] if fault in ('fuel','edited') else []),(fault,reason,events)
            continue
        assert not reason and events==['release','burn'],(fault,reason,events)
        if fault=='reboot':
            ship.ORBIT=fly
            saved['sample_plan']['coast']='flyby'
        env['phaseSolarReturn']()
        assert events.count('burn')==1
        if fault in ('lost','interrupted'):
            assert events[-1]=='hold' and 'xing_arrival_ut' not in saved,(fault,events)
        else:
            assert events[-3:]==['alarm Sun','Sun','BPLANE'] and saved['xing_arrival_target']=='Kerbin',(events,rows)
            if fault=='ok':assert events[2:4]==['alarm Eve','Eve']
    print('PASS: Eve fresh proof before release, after separation and at ignition, SOI alarms, reboot and safe BPLANE handoff')


def check_finite_eve():
    # Reconstruct B2's candidate Moho exit. Supply an intentionally larger
    # test budget so we can exercise the trace independently of the carrier.
    from check_flyby_aim import measure
    from check_mun_trace import encounter
    from check_sample_return import Orbit
    from check_deorbit_geometry import exclude
    sim,_,_,_,_=fixture()
    sim['TIME'].SECONDS=8637371.302638603
    nd=sim['NODE'](sim['TIME'].SECONDS+900,0,0,0)
    sim['fixture_add'](nd)
    aim=Record(ship=sim['SHIP'],node=nd,target=target,pe=25000,cap=50,
               stamp=sim['rendezvousStamp'](nd),deadline=nd.TIME-300)
    base=measure(nd,target)
    assert sim['_aimResponse'](aim,base) and sim['_aimSide'](aim,base,90)
    arc=measure(nd,target)['out']
    eve,home,sun=sim['BODY']('Eve'),sim['KERBIN'],sim['SUN']
    env,saved,_=solar_fixture()
    sun.NAME='Sun';sun.HASBODY=False;sun.ATM=NS(EXISTS=False)
    home.SOIRADIUS=84159286
    for body,name in ((eve,'Eve'),(home,'Kerbin')):
        body.NAME=name;body.POSITION=V((0,0,0));body.ANGULARVEL=V((0,.001,0));body.HASBODY=True
    rows=[]
    env.update(SUN=sun,KERBIN=home,VXCL=exclude,stateGetNum=saved.get,
               ARCSIN=sim['ARCSIN'],COS=sim['COS'],SIN=sim['SIN'],HOMECONNECTION=NS(ISCONNECTED=True),
               diagnosticArchiveLine=lambda _,line:rows.append(line))
    env['SHIP'].ORBIT=arc
    env['SHIP'].PERIAPSIS=arc.PERIAPSIS
    now=env['TIME'].SECONDS=arc.epoch+400
    saved.update(phase='SOLAR_RETURN',sample_return=True,mission_id='moho_flyby')
    for lib in ('arrival_policy','assist_route','flyby_fit','solar_assist','flyby_trace'):
        bind(env,(ROOT/f'lib/{lib}.ks').read_text())
    bind(env,COMMAND)
    class Native(Node):
        @property
        def ORBIT(self):
            orb=super().ORBIT
            out=encounter(orb,eve,self.TIME,trial['viaUt'],now)
            if out:
                ut,p,v=out
                fly=orb.NEXTPATCH
                fly.HASNEXTPATCH=True
                fly.NEXTPATCH=Orbit(sun,p,v,ut)
                encounter(fly.NEXTPATCH,home,trial['homeUt']-300000,trial['homeUt'],now)
            return orb
    env.update(NODE=lambda *args:Native(env,*args))
    first=now+3600
    year=home.ORBIT.PERIOD
    last=first+min(year*3,max(year*2,arc.PERIOD*4))
    for shift in (0,year/30):
        ctx=Record(ship=env['SHIP'],node=0,deadline=now+300)
        trial=env['solarAssistPreview'](ctx,eve,home,first+shift,last)
        assert trial['fits']
        result=env['_eveNative'](ctx,eve,home,trial,5000,Record(COMPLETE=True))
        assert not env['HASNODE']
        if not shift:
            assert not result and 'unsafe-or-missing-flyby-exit' in rows[-1],rows
        else:
            assert 640000<result['viaPe']<660000 and abs(result['homePe']-100000)<500,result
            assert 3100<result['cost']<3200 and result['cost']+60>1368
    print('PASS: finite Eve replay rejects an unsafe analytic seed and finds a ~100 km Kerbin Pe on a later, unaffordable route')


if __name__=='__main__':
    check_match()
    check_unpriced()
    check_native()
    check_approval()
    check_flight()
    check_finite_eve()
