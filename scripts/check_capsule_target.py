"""Execute the 4A1 planner on synthetic node responses and measured entry tracks."""
import math
import re
from types import SimpleNamespace as NS

from check_codebase import ROOT, function_body
from check_espoir_fleet import Items, Text
from check_landing_guidance import environment
from check_relay_constellation import invoke, SHARED, Record
from entry_footprint import offsets

SHARED.add('_ctArmed')


def fixture(phase='MCC', fault=''):
    env = environment()
    world = NS(NAME='Kerbin', RADIUS=600000, ATM=NS(HEIGHT=70000), MU=3.5316e12,
               ROTATIONANGLE=0, ROTATIONPERIOD=21600, GEOPOSITIONLATLNG=lambda *_: NS(TERRAINHEIGHT=-100))
    saved = dict(vehicle='4A1', mission_id='kerbin_return', launch_time=100, phase=phase,
                 sample_plan=Record(dict(releaseAlt=50500, firstPass=True, mission='kerbin_return',
                                         launch=100, core=1, capsule=2).items()))
    nodes = Items()
    burns = []
    def patch(pe, drift, eta=1500):
        return NS(BODY=world, INCLINATION=0, LAN=-20+drift, ARGUMENTOFPERIAPSIS=0,
                  PERIAPSIS=pe, ECCENTRICITY=.94, ETA=NS(PERIAPSIS=eta-env['TIME'].SECONDS),
                  HASNEXTPATCH=False)
    class Node:
        def __init__(self, ut, r, n, p):
            self.TIME, self.RADIALOUT, self.NORMAL, self.PROGRADE = ut, r, n, p
            self.BURNVECTOR = 1
        @property
        def DELTAV(self):
            return NS(MAG=math.hypot(self.RADIALOUT,self.NORMAL,self.PROGRADE))
        @property
        def ETA(self):
            return self.TIME-env['TIME'].SECONDS
        @property
        def ORBIT(self):
            if phase == 'ESCAPE':
                dt = self.TIME-500
                pe = 46000+(self.PROGRADE-200)*50000+dt*4
                out = patch(pe,0,10000+dt)
                if fault == 'moon' and dt: out.HASNEXTPATCH=True
                return NS(HASNEXTPATCH=True,NEXTPATCHETA=2000+dt,NEXTPATCH=out)
            delta = self.RADIALOUT+self.NORMAL*.1
            return patch(46000+delta*1600+self.PROGRADE*6000,delta*.9)
    ship = NS(BODY=world, ROOTPART=NS(UID=2), AVAILABLETHRUST=12, ALTITUDE=1e6,
              PERIAPSIS=46000, ORBIT=patch(46000,0), FACING=NS(FOREVECTOR=1), DELTAV=NS(VACUUM=1800))
    def add(nd):
        nodes.append(nd)
        env.update(HASNODE=True, NEXTNODE=nd)
    def remove(nd):
        nodes.remove(nd)
        env.update(HASNODE=False, NEXTNODE=0)
    def tick(dt):
        env['TIME'].SECONDS+=dt
        if nodes and fault=='edit': nodes[0].NORMAL+=1
    def execute(_,check):
        if fault=='moved':nodes[0].PROGRADE+=.5
        if fault=='lost-tr':
            env['ADDONS'].TR.HASIMPACT=False
            assert not check(nodes[0])
            remove(nodes[0])
            return False
        if not check(nodes[0]):return False
        burns.append(nodes[0].DELTAV.MAG)
        remove(nodes[0])
        return True
    class Tr:
        AVAILABLE = ISVERTWOTWO = HASIMPACT = True
        TIMETILLIMPACT=1800
        @property
        def IMPACTPOS(self):
            return NS(LAT=0,LNG=-30 if not nodes or fault=='stale' else -38)
    env.update(SHIP=ship, BODY=NS(NAME='Mun',ORBIT=NS(PERIOD=140000)), CORE=NS(PART=NS(UID=1)),
               KUNIVERSE=NS(ACTIVEVESSEL=ship), phaseShouldYield=False, stateGet=saved.get,
               stateGetNum=saved.get, stateSet=saved.__setitem__, NODE=Node, HASNODE=False,
               ALLNODES=nodes,fixture_add=add,fixture_remove=remove,fixture_wait=tick,fixture_text=Text,
               fixture_delegate=lambda f:f, ROUND=round, _ctArmed=0, ADDONS=NS(TR=Tr()), VANG=lambda *_:0,
               STAGE=NS(NUMBER=2,DELTAV=NS(VACUUM=1800)), BURN_STAGE_LIMIT=2,
               AEROBRAKE_AP_BURN=1, AEROBRAKE_AP_STAGE_TAGS=Items(), AEROBRAKE_AP_RESERVE_DV=10,
               BURN_TRIM_ABS_COMPLETE_DV=.05,BURN_TRIM_COMPLETE_MAX_DV=.05,
               MCC_RETURN_RESERVE_DV=50, MCC_RETURN_DV_CAP=150, CAPSULE_KSC_DV=20,
               MCC_AEROBRAKE_SAFE_PE_MIN=45500, MCC_AEROBRAKE_SAFE_PE_MAX=46500,
               sampleIdle=lambda:not nodes, sampleControlsIdle=lambda:True, sampleCapsuleOk=lambda:True,
               CAREER=lambda:NS(CANMAKENODES=True), executeManeuver=execute, LIST=lambda *xs:Items(xs),
               LEXICON=lambda *xs:Record(zip(xs[::2],xs[1::2])))
    for module in ('capsule_target','return_mcc_config','conic_time','rendezvous_geometry'):
        source=(ROOT/f'lib/{module}.ks').read_text()
        for name in re.findall(r'FUNCTION (\w+)',source):
            env[name]=lambda *args,s=source,n=name:invoke(s,n,env,*args)
    return env,nodes,burns


def replay():
    env,_,_=fixture()
    world=env['SHIP'].BODY
    for la,lo,course,dv,release in (
        (-19.294993,97.692589,17.6409,1068,(29.344332,111.640266)),
        (.356253,24.570038,80.2537,875,(5.738124,57.736435)),
        (-7.704967,-144.565721,35.2529,1077,(32.549397,-113.827652))):
        row=env['_ctFootprint'](world,la,lo,course,dv)
        measured=offsets((la,lo),release,course,600000)[0]
        assert abs(row['km']-250-measured)<8 and row['water']
        if dv==1068:
            assert offsets((row['lat'],row['lng']),(51.062954,125.104759),0,600000)[2]<4
        if dv==1077:
            # Independent touchdown found under another archive folder.
            assert offsets((row['lat'],row['lng']),(46.774853,-88.715591),0,600000)[2]<12
    world.GEOPOSITIONLATLNG=lambda *_:NS(TERRAINHEIGHT=0)
    assert not env['_ctFootprint'](world,0,179,90,875)['water']
    patch=env['SHIP'].ORBIT
    assert env['_ctTrack'](patch,0,648)['km']==600
    for pe in (45499,46501):
        patch.PERIAPSIS=pe
        assert not env['_ctTrack'](patch,0,900)
    base=dict(short=400,miss=400,long=450,water=False)
    assert env['_ctGain'](base,dict(base,miss=300,long=460))<0
    assert env['_ctGain'](base,dict(base,water=True))>0
    print('PASS: replay of three Onion releases and two touchdowns, corridor, uncertainty and ocean preference')


def search():
    for fault in ('','moon','edit'):
        env,nodes,_=fixture('ESCAPE',fault)
        env['SHIP'].ORBIT=NS(PERIOD=2400,INCLINATION=0)
        nd=env['NODE'](500,0,0,200)
        env['fixture_add'](nd)
        assert env['capsuleDeparture'](nd)==(fault!='edit')
        if fault=='edit': assert nd.NORMAL==1
        elif fault=='moon': assert nd.TIME==500 and nd.PROGRADE==200
        else: assert nd.TIME>500 and abs(nd.ORBIT.NEXTPATCH.PERIAPSIS-46000)<=100
    for late,fault in ((False,''),(True,''),(True,'stale'),(True,'lost-tr'),(False,'moved'),
                       (True,'edit'),(False,'reserve'),(False,'2.6'),(True,'2.6')):
        env,nodes,burns=fixture('SAMPLE_ENTRY' if late else 'MCC',fault)
        if fault=='reserve':env['SHIP'].DELTAV.VACUUM=50
        if fault=='2.6':env['STAGE'].DELTAV.VACUUM=658
        ok=env['capsuleSiteTrim'](late)
        assert ok==(fault not in ('moved','edit')), (late,fault,ok)
        assert bool(nodes)==(not ok)
        assert env['BURN_TRIM_ABS_COMPLETE_DV']==env['BURN_TRIM_COMPLETE_MAX_DV']==.05
        if not fault:
            assert len(burns)==1 and .5<=burns[0]<=(8 if late else 20)
            assert env['capsuleSiteTrim'](late) and len(burns)==1
        else:assert not burns
    print('PASS: later departure, intervening moon fallback, bounded paired-axis trim, edit, ignition, TR veto, reserve, one burn per phase')


def conics():
    """Use an independent Cartesian burn and Kepler propagation at archived Ap scales."""
    from check_survey_orbit import Orbit, Node, propagate
    for ap in (12173900,15808300,47870800,56467800):
        env,nodes,burns=fixture()
        ship=env['SHIP']
        world=ship.BODY
        rp,ra=646100,world.RADIUS+ap
        a=(rp+ra)/2
        e=1-rp/a
        period=2*math.pi*math.sqrt(a**3/world.MU)
        eta=min(period*.46,60000 if ap>20e6 else 15800)
        def timed(orbit):
            t=orbit.epoch+(-orbit.mean%(2*math.pi))*orbit.PERIOD/(2*math.pi)
            orbit.ETA=NS(PERIAPSIS=t-env['TIME'].SECONDS)
            return orbit
        state=propagate(world.MU,a,e,-2*math.pi*eta/period,0,(1,0,0),(0,1,0),0)
        ship.ORBIT=timed(Orbit(world,*state,0))
        ship.PERIAPSIS=ship.ORBIT.PERIAPSIS
        class Trial(Node):
            BURNVECTOR=1
            @property
            def ORBIT(self):
                return timed(super().ORBIT)
        env['NODE']=lambda *args:Trial(env,*args)
        rows=[]
        env['_ctReport']=lambda name,row,dv:rows.append((row['miss'],nodes[0].ORBIT.PERIAPSIS if nodes else None))
        assert env['capsuleSiteTrim'](False) and len(burns)==1
        assert rows[0][0]-rows[1][0]>25 and abs(rows[1][1]-46000)<150
    print('PASS: independent Kepler responses for four Mun and Minmus return Ap scales')


def handoffs():
    from check_runtime_contracts import run
    entry=function_body((ROOT/'lib/sample_entry.ks').read_text(),'phaseSampleEntry')
    entry=entry[entry.index('IF onion AND assistedGate AND CAPSULE_KSC_DV'):entry.index('IF assistedGate AND NOT ABORT AND NOT phaseShouldYield AND wakeUt+300')]
    for case,expected in [('ok',[3800,'trim',4800]), ('bad-pe',[3800,'trim','hold']),
                          ('no-tr',[4700]), ('low-fuel',[4700]), ('already-used',[4700])]:
        env,_,_=fixture('SAMPLE_ENTRY')
        now,ship,events=NS(SECONDS=0),env['SHIP'],[]
        def wait(until):
            events.append(until)
            now.SECONDS=until
        def trim(late):
            assert late
            events.append('trim')
            if case=='bad-pe':
                ship.PERIAPSIS=45000
            return True
        env.update(TIME=now,onion=True,assistedGate=True,AEROBRAKE_TARGETING=1,REENTRY_PE=46000,
                   firstPass=True,peLow=45500,peHigh=46500,plan=dict(launch=100),
                   ADDONS=NS(TR=NS(AVAILABLE=case!='no-tr',ISVERTWOTWO=True)),
                   stateGetNum=lambda *_:100 if case=='already-used' else -1,
                   aerobrakeEntryOnly=lambda:False,capsuleTrimAvailable=lambda _:case!='low-fuel',
                   aerobrakeApEntryEta=lambda _:(5100 if 'trim' in events else 5000)-now.SECONDS,
                   _aerobrakeSolarWait=wait,_sampleEntryReady=lambda _,lo,hi:lo<=ship.PERIAPSIS<=hi,
                   capsuleSiteTrim=trim,yieldToPrompt=lambda *_:events.append('hold'),mLog=lambda *_:None)
        run(entry,env)
        assert events==expected,(case,events)
    mcc=function_body((ROOT/'lib/maneuver_mcc.ks').read_text(),'_mccReturn')
    mcc=mcc[mcc.index('IF CAPSULE_KSC_DV > 0 AND HASNODE'):mcc.index('IF attempt = 3 { BREAK.')]
    for case,expected in [('ok',['trim','advance']),('bad-pe',['trim']),('foreign',['hold']),
                          ('outside',[]),('interrupted',['trim','hold'])]:
        env,_,_=fixture()
        events=[]
        def correct(late):
            assert not late
            events.append('trim')
            return case!='interrupted'
        env.update(attempt=1,targetPe=46000,HASNODE=case=='foreign',target=env['SHIP'].BODY,
                   _mccAerobrakePatchSafe=lambda *_:case!='outside' and not (case=='bad-pe' and events),
                   capsuleSiteTrim=correct,_mccReturnHold=lambda *_:events.append('hold'),
                   xferSeq=[],nextPhase=lambda *_:events.append('advance'),mLog=lambda *_:None)
        run(mcc,env)
        assert events==expected,(case,events)
    print('PASS: MCC rechecks Pe and preserves foreign nodes, late trims reschedule the normal wake or hold')


def bands():
    from check_runtime_contracts import KList,run
    from check_surface_return import defaults
    source=(ROOT/'lib/mission_type.ks').read_text()
    for cap in (0,20):
        for band in ('LAND_DEORBIT','COAST','MCC','ESCAPE','SAMPLE_ENTRY'):
            env=dict(defaults(),bandKey=band,LIST=lambda *xs:KList(xs),CAPSULE_KSC_DV=cap,
                     SEQUENCE=KList(),stateGet=lambda key,default:default,LEXICON=lambda:Items(),
                     LANDING_REQUIRE_SITE=0,LANDING_SITE_SCAN_ENABLE=0)
            loaded=run(function_body(source,'missionTypeConditionalRoots'),env)
            assert ('capsule_target' in loaded)==(cap>0 and band in ('MCC','ESCAPE','SAMPLE_ENTRY'))
    print('PASS: only opted-in escape, MCC and capsule entry boots select the extra solver')


if __name__=='__main__':
    replay()
    search()
    conics()
    handoffs()
    bands()
