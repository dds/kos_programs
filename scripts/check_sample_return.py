"""Source-driven sample storage, heliocentric targeting and entry guards."""
import math
import re
from types import SimpleNamespace as NS

from check_codebase import ROOT, closure, dependency_tables
from check_espoir_eeloo import flyby_fixture, invoke
from check_espoir_fleet import Items, Text, Map
from check_rendezvous import fixture, V, Orbit, Node, Record
from check_survey_orbit import source_call

STORAGE = (ROOT/'lib/sample_storage.ks').read_text()
SOLAR = (ROOT/'lib/solar_return.ks').read_text()
RELEASE = (ROOT/'lib/capsule_release.ks').read_text()
ENTRY = (ROOT/'lib/sample_entry.ks').read_text()


def bind(env, source, runner=source_call):
    for name in re.findall(r'(?:GLOBAL|LOCAL) FUNCTION (\w+)', source):
        env[name] = lambda *args, name=name: runner(source, name, env, *args)


def check_collection():
    env, ship, saved, events, alarms, observed, exp = flyby_fixture(mission='moho_flyby')
    bind(env, STORAGE, invoke)
    env['LEXICON'] = lambda *xs: Record(zip(xs[::2],xs[1::2]))
    env['_sampleRetryAfter'] = 0
    env['CORE'] = NS(PART=NS(DECOUPLEDIN=-1))
    box = NS(DATA=Items())
    container = NS(DECOUPLEDIN=-1, HASMODULE=lambda name: True, GETMODULE=lambda name: box)
    ship.PARTSNAMED = lambda name: Items([container]) if name == 'ScienceBox' else Items()
    assert env['_flybyManual']() # A box alone is not a sample-return mission.
    separator = NS(TAG='science_decoupler',MODULES=Items())
    ship.PARTS.append(separator)
    assert env['_flybyManual']()
    ship.PARTS[0].TAG = 'flyby_low'
    assert not env['_flybyManual']()
    ship.PARTS.append(separator)
    assert env['_flybyManual']()
    ship.PARTS.pop()
    container.DECOUPLEDIN = 1
    assert env['_flybyManual']()
    container.DECOUPLEDIN = -1
    def collect():
        box.DATA.extend(exp.DATA)
        exp.DATA.clear()
        exp.HASDATA = False
    box.COLLECTALL = collect
    env['_flybySample'](ship.BODY)
    assert not exp.events and saved['sample_return']
    ship.ALTITUDE = 30000
    env['_flybySample'](ship.BODY)
    assert exp.events == ['deploy'] and not env['sampleStored']()
    exp.reading()
    exp.DATA[0].TITLE = Text('reading')
    env['_flybySample'](ship.BODY)
    assert exp.events == ['deploy'] and not exp.HASDATA and env['sampleStored']()
    assert observed == ['moho_flyby:Moho:SPACE_LOW']
    assert env['sampleInventory'](False, 'flyby_low')
    saved['science_flight_pending'] = Map(other='pending')
    assert not env['sampleInventory'](False, 'flyby_low')
    saved['science_flight_pending'].clear()
    exp.reading()
    exp.DATA[0].TITLE = Text('reading')
    box.COLLECTALL = lambda: None
    assert not env['sampleInventory'](True, 'flyby_low')
    assert not env['sampleStored']() and saved['sample_manifest']['reading'] == 2
    collect()
    assert env['sampleInventory'](False,'flyby_low')
    # A surface ScienceBox can accept only one of the landed duplicates.
    # An unavailable instrument has no reading to lose. A new title does.
    saved.pop('sample_manifest')
    saved['science_flight_pending'] = Map(barometer='landed')
    env['TIME'].SECONDS += 4
    box.DATA.pop()
    exp.reading()
    exp.DATA[0].TITLE = Text('reading')
    assert env['sampleSurfaceStored'](True)
    assert saved['sample_manifest']['reading'] == 1
    exp.DATA[0].TITLE = Text('new')
    assert not env['sampleSurfaceStored'](False)
    env['TIME'].SECONDS += 4
    assert not env['sampleSurfaceStored'](True)
    assert not env['sampleStored']()
    collect()
    assert env['sampleSurfaceStored'](False)
    # C1: four surface titles, then an orbital reading deposited manually.
    # The original manifest must be intact before the library can grow it.
    titles = ('materials', 'goo', 'temperature', 'pressure')
    saved['sample_manifest'] = Record({title: 1 for title in titles})
    box.DATA[:] = [NS(TITLE=Text(title)) for title in (*titles, 'orbital goo')]
    box.COLLECTALL = lambda: (_ for _ in ()).throw(AssertionError('unexpected collection'))
    original = box.DATA.pop(0)
    assert not env['sampleSurfaceStored'](False)
    assert set(saved['sample_manifest']) == set(titles)
    box.DATA.append(original)
    assert env['sampleSurfaceStored'](False)
    extended = saved['sample_manifest']
    assert extended['orbital goo'] == 1 and len(extended) == 5
    assert env['sampleSurfaceStored'](False) and saved['sample_manifest'] is extended
    box.DATA.append(NS(TITLE=Text('orbital goo')))
    assert env['sampleSurfaceStored'](False) and saved['sample_manifest']['orbital goo'] == 2
    box.DATA.pop()
    assert not env['sampleStored']() and not env['sampleSurfaceStored'](False)
    box.DATA.append(NS(TITLE=Text('orbital goo')))
    assert env['sampleStored']()
    container.DECOUPLEDIN = 3
    assert not env['sampleStored']()
    assert not env['sampleSurfaceStored'](False)
    container.DECOUPLEDIN = -1
    saved.pop('sample_manifest')
    assert not env['sampleSurfaceStored'](False) and 'sample_manifest' not in saved
    # C1.1 left the science dwell early with four titles already boxed.
    # Read-only verification must still refuse to create a manifest.
    import check_surface_return as home
    dc = NS(STAGE=0)
    env.update(RETURN_SEQUENCE=Items(['SAMPLE_ENTRY','SAMPLE_DESCENT']),
               RETURN_DESCENT_RELEASE_ALT=0,AEROBRAKE_AP_BURN=0,
               RETURN_REENTRY_DIR='RETROGRADE',RETURN_PE_MIN=52000,RETURN_PE_TOLERANCE=500,
               RETURN_BURN_STAGE_LIMIT=1,STAGE=NS(NUMBER=1),sampleIdle=lambda:True,
               sampleSeparator=lambda _:dc,sampleCapsuleEquipped=lambda:True,
               mLogError=lambda *_:None,fixture_wait=lambda _:None,fixture_text=Text)
    saved['phase']='RETURN_SETUP'
    ship.STATUS='ORBITING'
    ready=lambda:invoke(home.SETUP,'_returnCapsuleReady',dict(env))
    assert not ready() and 'sample_manifest' not in saved
    ship.STATUS='LANDED'
    saved['phase']='SURFACE_RETURN_SETUP'
    env['TIME'].SECONDS+=4
    box.DATA[:]=[NS(TITLE=Text(t)) for t in titles]
    assert ready() and saved['sample_manifest']==dict.fromkeys(titles,1)
    box.DATA.pop()
    assert not ready() and saved['sample_manifest']==dict.fromkeys(titles,1)
    box.DATA.clear()
    saved.pop('sample_manifest')
    assert not ready()
    print('PASS: early landed return recovers four boxed titles, refuses empty, missing and orbital bootstrap')
    print('PASS: C1 accepts additional boxed records only with the original manifest complete and protects the new counts')
    print('PASS: low-space deploy, no transmission, duplicate records, stalled collection and detached storage')


def solar_fixture():
    env, saved = fixture()
    sun = NS(MU=1.1723328e18, RADIUS=261600000, POSITION=V((0,0,0)))
    home = NS(MU=3.5316e12, RADIUS=600000, BODY=sun, ATM=NS(HEIGHT=70000))
    radius = 13599840256
    home.ORBIT = Orbit(sun,(radius,0,0),(0,0,math.sqrt(sun.MU/radius)),1000)
    ship = env['SHIP']
    ship.ORBIT = Orbit(sun, (radius*.86,0,0),(0,0,math.sqrt(sun.MU/(radius*.86))),1000)
    ship.PERIAPSIS = ship.ORBIT.PERIAPSIS
    env.update(SUN=sun, KERBIN=home, TARGET_AP=9500000, CAPTURE_PE=100000, phaseShouldYield=False,
               SAMPLE_RETURN_RESERVE=60, MOD=lambda a,b:a%b, mLog=lambda *_:None,
               POSITIONAT=lambda body,ut:V(body.ORBIT.state(ut)[0]),
               VELOCITYAT=lambda body,ut:NS(ORBIT=V(body.ORBIT.state(ut)[1])))
    bind(env, (ROOT/'lib/lambert.ks').read_text().replace('center IS BODY.', 'center.'))
    bind(env, STORAGE)
    bind(env, (ROOT/'lib/sample_return_math.ks').read_text())
    bind(env, SOLAR.replace("eveIgnition@", "eveIgnition"))
    bind(env, RELEASE)
    bind(env, ENTRY)
    return env, saved, home


def check_lambert():
    env, _, home = solar_fixture()
    plan = env['_solarSearch'](home)
    assert plan['depart'] >= 4600 and 0 < plan['cost'] < 1200, plan
    ship = env['SHIP']
    pos, vel = ship.ORBIT.state(plan['depart'])
    transfer = Orbit(env['SUN'],pos,V(vel)+plan['vector'],plan['depart'])
    end = plan['depart']+plan['duration']
    hit, arrival = transfer.state(end)
    dest, target_vel = home.ORBIT.state(end)
    assert (V(hit)-V(dest)).MAG < 500
    vinf = (V(arrival)-V(target_vel)).MAG
    capture = math.sqrt(vinf**2+2*home.MU/700000)-math.sqrt(home.MU*(2/700000-2/10800000))
    assert abs(plan['cost']-plan['dv']-capture) < .01
    env['ABORT'] = True
    assert not env['_solarSearch'](home)
    print('PASS: live solar search reaches an independent Kepler destination and budgets bound capture')


def check_native():
    env, saved, home = solar_fixture()
    ship = env['SHIP']
    plan = Record(depart=10000,duration=2500000)
    hit = NS(BODY=home, PERIAPSIS=100000, ECCENTRICITY=1.4, ETA=NS(PERIAPSIS=2400000),
             HASNEXTPATCH=False, NEXTPATCHETA=2200000)
    post = NS(PERIAPSIS=1e9, HASNEXTPATCH=True, NEXTPATCH=hit, NEXTPATCHETA=2000000)
    class Native(Node):
        ORBIT = property(lambda self:post)
    env.update(NODE=lambda *xs:Native(env,*xs), _solarLeg=lambda *_:dict(cost=550,vector=V((100,0,0))))
    check = env['_solarNative']
    assert check(home,plan,2000,False) and not env['HASNODE']
    for obj, attr, new in ((post,'HASNEXTPATCH',False),(hit,'BODY',ship.BODY),
                           (hit,'HASNEXTPATCH',True),(hit,'PERIAPSIS',52000),
                           (hit,'ECCENTRICITY',8),(ship.ORBIT,'HASNEXTPATCH',True)):
        old = getattr(obj,attr)
        ship.ORBIT.NEXTPATCHETA = 10
        setattr(obj,attr,new)
        assert not check(home,plan,2000,True) and not env['HASNODE'],attr
        setattr(obj,attr,old)
    assert not check(home,plan,560,True) and not env['HASNODE']
    assert check(home,plan,2000,True) and env['HASNODE']
    nd = env['NEXTNODE']
    assert not check(home,plan,2000,False) and env['NEXTNODE'] is nd
    print('PASS: native preview cleanup, wrong or truncated patches, Pe, budget, intervening SOI and foreign nodes')


def check_hardware():
    env, saved, _ = solar_fixture()
    bind(env, (ROOT/'lib/aerobrake_staging.ks').read_text())
    ship = env['SHIP']
    env['CONSTANT'].G0 = 9.80665
    env['CORE'] = NS(PART=NS(DECOUPLEDIN=-1))
    saved.update(sample_release_tag='science_decoupler', sample_low_tag='flyby_low')
    def dc(uid, slot):
        return NS(STAGE=slot,UID=uid,ISTYPE=lambda name:name=='Separator',ISDECOUPLED=False,
                  HASMODULE=lambda name:name=='ModuleDecouple',
                  GETMODULE=lambda _:NS(HASEVENT=lambda name:name=='Decouple'))
    carrier = dc('rack',3)
    capsule = dc('capsule',1)
    tags = {'science_decoupler':Items([carrier]),'return_decoupler':Items([capsule])}
    ship.PARTSTAGGED = capsule.PARTSTAGGED = lambda key: tags.get(key,Items())
    fuels = Items(NS(NAME=k,RATIO=n,DENSITY=.005,AMOUNT=n*36,ENABLED=True)
                  for k,n in [('LiquidFuel',.9),('Oxidizer',1.1)])
    shield = NS(NAME='Ablator',AMOUNT=50)
    ship.MASS = 2.441465
    ship.PARTS = Items([
        NS(MASS=.366465, DECOUPLEDIN=-1, RESOURCES=[shield],
           HASMODULE=lambda key:key in ('ModuleParachute','ModuleAblator')),
        NS(MASS=.575, DECOUPLEDIN=1, RESOURCES=fuels),
        NS(MASS=1.5, DECOUPLEDIN=3, RESOURCES=fuels)])
    ship.ENGINES = [NS(STAGE=2, DECOUPLEDIN=1, DECOUPLER=capsule, ALLOWRESTART=True, THRUSTLIMIT=100,
                       IGNITION=False, THROTTLELOCK=False,MULTIMODE=False,POSSIBLETHRUST=2,
                       NAME='Spider',VISP=290,CONSUMEDRESOURCES=NS(LENGTH=2,VALUES=fuels))
                    for _ in range(2)] + [NS(DECOUPLEDIN=3)]
    env.update(sampleInventory=lambda *_:True,sampleStored=lambda:True)
    check = env['_solarHardware']
    env['sampleStored']=lambda:False
    assert not check(True) and env['samplePropulsion'](True,'science_decoupler')['fuel']>1300
    env['sampleStored']=lambda:True
    assert abs(check(True)['fuel']-290*9.80665*math.log(.941465/.581465)) < .001
    assert not check(False)
    for obj, attr, new in [(shield,'AMOUNT',0),(fuels[1],'ENABLED',False),
                           (ship.ENGINES[0],'IGNITION',True),(carrier,'STAGE',1),
                           (capsule,'ISDECOUPLED',True),(ship.ENGINES[1],'NAME','Other')]:
        old = getattr(obj,attr)
        setattr(obj,attr,new)
        assert not check(True),attr
        setattr(obj,attr,old)
    tags['science_decoupler'].append(carrier)
    assert not check(True)
    del tags['science_decoupler']
    ship.ENGINES.pop()
    ship.PARTS.pop()
    ship.MASS = .941465
    assert 1369 < check(False)['fuel'] < 1372
    print('PASS: twin Spiders count the retained mixture once, reject bad hardware and verify after release')


def check_entry():
    for mode in ('valid','node','wrong-id','escape','trim-failed','low','abort','storage','pending'):
        env,saved,_ = solar_fixture()
        ship = env['SHIP']
        ship.BODY.NAME = 'Kerbin'
        ship.BODY.ATM = NS(HEIGHT=70000)
        ship.ALTITUDE = 400000
        ship.PERIAPSIS = 100000
        ship.ORBIT.ECCENTRICITY = 1.2 if mode=='escape' else .87
        events=[]
        saved.update(mission_id='moho_flyby',launch_time=500,
                     sample_plan=Record(core='cpu',mission='moho_flyby',capsule='cap',launch=500))
        if mode=='pending':saved['sample_capsule_attempt']=True
        def trim(pe,lo,hi,retained):
            assert retained == 0
            assert (pe,lo,hi)==(52000,51000,53000)
            events.append('trim')
            ship.PERIAPSIS = 48000 if mode=='low' else 52000
            return Record(OK=mode!='trim-failed',REASON='trim')
        def coast(_):
            events.append('coast')
            env['ABORT'] = mode=='abort'
            env['HASNODE'] = mode=='node'
        def release(_):
            assert saved['sample_capsule_attempt']
            events.append('release')
        dc=NS(UID='moved' if mode=='wrong-id' else 'cap',GETMODULE=lambda _:NS(DOEVENT=release))
        ship.PARTSTAGGED=lambda _:Items([] if 'release' in events else [dc])
        env.update(CORE=NS(PART=NS(UID='cpu')),stateGetNum=saved.get,
                   REENTRY_PE=52000,sampleSeparator=lambda _:dc,restoreEntryPe=trim,
                   aerobrakeApEntryEta=lambda _:300,_aerobrakeSolarWait=coast,
                   thrustCutoffOk=lambda:True,sampleCapsuleOk=lambda:mode!='storage',
                   sampleStored=lambda:True,phaseAerobrake=lambda:events.append('entry'),
                   mLogError=lambda *_:None,yieldToPrompt=lambda:events.append('hold'))
        env['phaseSampleEntry']()
        if mode=='valid':
            assert events==['trim','coast','release','entry']
            env['phaseSampleEntry']()
            assert events.count('release')==1 and events.count('entry')==2
        else:
            assert 'hold' in events and 'release' not in events and 'entry' not in events,mode
    print('PASS: bound capture, live entry corridor, post-coast checks and no repeated capsule release')


def check_approval_and_release():
    for mode in ('decline','accept','no-fuel','lost','failed-release','node-change','abort','edited'):
        env,saved,home = solar_fixture()
        ship=env['SHIP']
        events=[]
        saved.update(mission_id='moho_flyby',launch_time=500,sample_return=True,
                     sample_release_tag='science_decoupler',sample_low_tag='flyby_low')
        motor=NS(IGNITION=True,FLAMEOUT=False,AVAILABLETHRUST=4)
        hardware=Record(release='rack',capsule='cap',engines=[motor],fuel=500 if mode=='no-fuel' else 1300)
        def hardware_check(attached):
            if not attached and mode=='failed-release':return 0
            return hardware
        def wait(dt):
            env['TIME'].SECONDS+=dt
            env['TERMINAL'].INPUT.HASCHAR=True
        def preview(body,best,available,retain):
            events.append('flight' if retain else 'preview')
            if retain:
                if mode=='lost':return False
                nd=env['NODE'](best['depart'],0,0,900)
                env['fixture_add'](nd)
                best['approvedNode']=env['rendezvousStamp'](nd)
            return True
        def persist(key,val):
            saved[str(key)]=val
            if mode=='abort' and key=='sample_release_attempt':env['ABORT']=True
            if mode=='node-change' and key=='sample_departure_attempt':env['NEXTNODE'].PROGRADE+=.5
        def execute():
            assert saved['sample_departure_attempt'] and saved['sample_released']
            events.append('burn')
            env['fixture_remove'](env['NEXTNODE'])
            ship.ORBIT.HASNEXTPATCH=True
            ship.ORBIT.NEXTPATCH=NS(BODY=home)
            ship.ORBIT.NEXTPATCHETA=2500000
            return True
        def release(_):
            assert saved['sample_release_attempt'] and events==['preview','preview']
            events.append('release')
        dc=NS(UID='rack',GETMODULE=lambda _:NS(DOEVENT=release))
        env.update(CORE=NS(PART=NS(UID='core')), stateGetNum=saved.get,stateSet=persist,
                   _solarSearch=lambda _:Record(cost=1200,depart=10000,duration=2500000,dv=900,capture=300),
                   _solarHardware=hardware_check,_solarNative=preview,sampleSeparator=lambda _:dc,
                   TERMINAL=NS(INPUT=NS(HASCHAR=False,GETCHAR=lambda:'H' if mode=='decline' else 'R')),
                   sampleInventory=lambda *_:True,sampleCapsuleOk=lambda:True,sampleStored=lambda:True,
                   fixture_wait=wait,thrustCutoffOk=lambda:True,executeManeuver=execute,mLogSummary=lambda *_:None)
        plan=env['_solarReview'](home,hardware)
        if mode in ('decline','no-fuel'):
            assert plan==0 and 'sample_plan' not in saved and 'release' not in events
            continue
        assert saved['sample_plan']==plan and events==['preview']
        if mode=='edited':hardware['release']='other'
        reason=env['_solarLaunch'](home,plan.COPY)
        if mode=='accept':
            assert reason=='' and events==['preview','preview','release','flight','burn']
        else:
            assert reason and 'burn' not in events
            assert ('release' in events)==(mode in ('lost','failed-release','node-change'))
    print('PASS: approval, fresh release and flight previews, abort, failed separation and node edits')


def check_handoff():
    from check_espoir_fleet import Number
    # B1 after Moho exit. Seven boxed records including high-space materials,
    # one low Goo, and a new Sun observation still on the rack.
    env,ship,saved,events,_,_,exp=flyby_fixture(mission='moho_flyby')
    bind(env,STORAGE,invoke)
    ship.PARTS[0].TAG='flyby_low'
    ship.PARTS.append(NS(TAG='science_decoupler',MODULES=Items()))
    lab=NS(ISTYPE=lambda kind:kind=='ScienceExperimentModule',HASDATA=False)
    ship.PARTS.append(NS(TAG='flyby_low',UID=Text('lab'),MODULES=Items(['science']),GETMODULEBYINDEX=lambda _:lab))
    box=NS(DATA=Items(NS(TITLE=Text(t)) for t in ('high Goo','high lab','high T','high P','low Goo','low T','low P')))
    container=NS(DECOUPLEDIN=-1,HASMODULE=lambda name:True,GETMODULE=lambda name:box)
    ship.PARTSNAMED=lambda name:Items([container]) if name=='ScienceBox' else Items()
    ship.BODY=NS(NAME='Sun')
    ship.CONTROL=NS(MAINTHROTTLE=0,PILOTMAINTHROTTLE=0)
    ship.THRUST=0
    env['KUNIVERSE'].TIMEWARP=NS(ISSETTLED=True)
    env['TIME'].SECONDS=8721152
    saved.update(phase='FLYBY',launch_time=Number(6063844),flyby_pass_id='moho_flyby:6063844.0:Moho',
                 flyby_pe_ut=8718856,sample_return=True,science_flight_samples=Map({'p:0':Text('moho_flyby:Moho:SPACE_LOW')}),
                 sample_manifest=Record({str(d.TITLE):1 for d in box.DATA}))
    settings={}
    env.update(SUN=ship.BODY,CORE=NS(PART=NS(DECOUPLEDIN=-1)),_sampleRetryAfter=0,
               LEXICON=lambda *xs:Record(zip(xs[::2],xs[1::2])),mLogWarn=events.append,
               missionOverrideUpdate=settings.update,
               stateSaveReloadState=lambda reason,phase,band:saved.update(phase=phase,band=band),
               fixture_reboot=lambda:saved.update(reboot=True))
    source=(ROOT/'lib/flyby.ks').read_text().replace('REBOOT.', 'fixture_reboot().')
    handoff=lambda:invoke(source,'_flybyReturn',env)
    def collect():
        box.DATA.extend(exp.DATA)
        exp.DATA.clear()
        exp.HASDATA=False
        events.append('collect')
    box.COLLECTALL=collect
    check=lambda:env['sampleInventory'](False,'flyby_low')
    for key,bad in [("launch_time",Number(1)),("flyby_pe_ut",8800000),('phase','BPLANE'),
                    ('science_flight_samples',Map()),('sample_return',False),('mission_id','eeloo_flyby')]:
        original=saved[key];saved[key]=bad
        assert not check(),key
        saved[key]=original
    assert check()
    exp.reading()
    exp.DATA[0].TITLE=Text('sun pressure')
    assert not check()
    saved['science_flight_pending']=Map(other='incomplete')
    handoff()
    saved['science_flight_pending'].clear()
    lost=box.DATA.pop()
    handoff()
    box.DATA.append(lost)
    env['HASNODE']=True
    handoff()
    env['HASNODE']=False
    assert 'collect' not in events and not settings and 'reboot' not in saved
    handoff()
    assert events.count('collect')==1 and len(saved['sample_manifest'])==8
    assert len(saved["science_flight_samples"]) == 1
    assert check() and 'lab:0' not in saved['science_flight_samples']
    box.DATA.pop()
    assert not check() and not env['sampleStored']()
    assert saved['reboot'] and saved['phase']==saved['band']=='SOLAR_RETURN'
    assert settings['TARGET_']==saved['target']=='KERBIN'
    seq=settings['SEQUENCE']
    assert len(set(seq))==len(seq) and seq[-4:]==['CAPTURE','SAMPLE_ENTRY','SAMPLE_DESCENT','DONE']
    assert settings['CAPTURE_MIN_PE']>70000 and settings['REENTRY_PE']==52000
    assert settings['FLYBY_RETURN_SEARCH']==0
    assert settings['BPLANE_ARRIVAL_MODE']=='ORBIT' and settings['BURN_PROTECT_TAG']=='return_decoupler'
    print('PASS: outbound flyby hands off once to Kerbin capture and entry with the return stage protected')


def check_bands():
    deps, phases, bands = dependency_tables((ROOT/'lib/dependencies.ks').read_text())
    assert 'lambert' in closure(phases['solar_return'],deps)
    assert 'lambert' not in closure(phases['flyby'],deps)
    assert {'sample_entry','sample_descent'} <= set(bands['sample_entry'])
    assert 'aerobrake' in closure(phases['sample_entry'],deps)
    assert 'descent' in closure(phases['sample_descent'],deps)
    print('PASS: separate return planner and resident capsule entry/descent')


if __name__ == '__main__':
    check_collection()
    check_lambert()
    check_native()
    check_bands()
    check_hardware()
    check_entry()
    check_handoff()
    check_approval_and_release()
