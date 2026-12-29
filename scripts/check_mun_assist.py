"""Compare the flight preview against independent Kerbin two-body propagation."""
import math
from types import SimpleNamespace as NS
from check_codebase import ROOT
from check_sample_return import solar_fixture, bind, V, Record, Orbit

COMMAND=(ROOT/'cmd/munassist.ks').read_text()
XFER=(ROOT/'lib/xfer_plan.ks').read_text()


def fixture(phase=0, inc=6):
    env, saved, center=solar_fixture()
    saved.update(vehicle='Espoir', mission_id='minmus_contract_lander_return',target='MINMUS',phase='XING')
    center.NAME='Kerbin'
    center.SOIRADIUS=84159286
    center.POSITION=V((0,0,0))
    def orbit(radius, inclination, angle):
        x=math.radians(angle)
        i=math.radians(inclination)
        speed=math.sqrt(center.MU/radius)
        return Orbit(center,(radius*math.cos(x),radius*math.sin(x)*math.sin(i),radius*math.sin(x)*math.cos(i)),
                     (-speed*math.sin(x),speed*math.cos(x)*math.sin(i),speed*math.cos(x)*math.cos(i)),1000)
    via=NS(NAME='Mun',MU=6.5138398e10,RADIUS=200000,SOIRADIUS=2429559,BODY=center,ORBIT=orbit(12e6,0,40))
    dest=NS(NAME='Minmus',MU=1.7658e9,RADIUS=60000,BODY=center,ORBIT=orbit(47e6,6,phase))
    ship=env['SHIP']
    ship.ORBIT=orbit(685000,inc,20)
    ship.STATUS='ORBITING'
    ship.PERIAPSIS=ship.APOAPSIS=85000
    ship.ORBIT.INCLINATION=inc
    rows=[]
    env.update(ARCSIN=lambda x:math.degrees(math.asin(x)),COS=lambda x:math.cos(math.radians(x)),
               SIN=lambda x:math.sin(math.radians(x)),ARCTAN2=lambda y,x:math.degrees(math.atan2(y,x)),
               HOMECONNECTION=NS(ISCONNECTED=True),BODY=lambda name:via if name=='Mun' else dest,
               CONFIG=NS(IPU=2000),CHAR=chr,stateGetNum=saved.get,action='preview',bootLibLoad=lambda _:None,fixture_load=lambda _:None,
               diagnosticArchiveOpen=lambda _:Record(READY=True),diagnosticArchiveLine=lambda _,line:rows.append(str(line)),
               diagnosticArchiveClose=lambda *_:None,yieldToPrompt=rows.append)
    bind(env,(ROOT/'lib/solar_assist.ks').read_text())
    bind(env,(ROOT/'lib/aerobrake_ap_math.ks').read_text())
    env.update(MUN_ASSIST_REVIEW=0,fixtureReady=False)
    bind(env,(ROOT/'lib/mun_survey.ks').read_text())
    bind(env,XFER.replace('IF DEFINED MUN_XING_READY','IF fixtureReady'))
    env['phaseTransfer']=lambda:rows.append('direct')
    bind(env,COMMAND.replace('RUNPATH(','fixture_load(').replace('RUNONCEPATH(','fixture_load('))
    return env,saved,rows


def check_pause():
    for vehicle, mission in (('Espoir','minmus_contract_lander_return'),('4A1','minmus_lander'),
                             ('4A1','minmus_orbit')):
        env,saved,rows=fixture()
        saved.update(vehicle=vehicle,mission_id=mission)
        ship=env['SHIP']
        saved['phase']=ship.STATUS='PRELAUNCH'
        env['action']='pause'
        env['_cmdMunassist']()
        assert saved['munassist_pause']==saved['mission_id']
        saved['phase']='XING'
        ship.STATUS='ORBITING'
        env['phaseXing']()
        assert len(rows)==1 and 'munassist.ks' in rows[0] and 'munassist_pause' not in saved
        env['phaseXing']()
        assert rows[1:] == ['direct'] and saved['phase']=='XING'
    env,saved,rows=fixture()
    saved.update(munassist_pause=saved['mission_id'],target='MUN')
    env['phaseXing']()
    assert rows==['direct'] and 'munassist_pause' not in saved
    print('PASS: requested XING stop precedes planning exactly once')


def check_preview():
    env,saved,rows=fixture(135)
    saved.update(vehicle='4A1',mission_id='minmus_lander')
    original=saved.copy()
    captured=[]
    search=env['_maSearch']
    env['_maSearch']=lambda ctx: captured.append(ctx) or search(ctx)
    env['_cmdMunassist']()
    ctx,=captured
    assert saved==original and not env['HASNODE'] and 'estimatedGainDv=' in rows[2]
    assert 'vehicle=4A1 mission=minmus_lander' in rows[0]
    plan=ctx['fit']
    direct=ctx['direct']
    assert 1070 < direct['cost'] < 1090 and 950 < plan['cost'] < 990
    assert ctx['first'] <= plan['depart'] < ctx['last'] and plan['gap'] < 1
    assert 25000 <= plan['pe'] < ctx['via'].SOIRADIUS-ctx['via'].RADIUS
    # Reconstruct the chosen legs, propagate separately, and price the
    # turn from the propagated incoming velocity at the Mun.
    def leg(start,end,t0,t1):
        p,v=map(V,start.ORBIT.state(t0))
        q,w=map(V,end.ORBIT.state(t1))
        sol=env['lambertSolve'](p,q,t1-t0,ctx['center'].MU,env['VCRS'](p,v).Y<0)
        hit,arrival=Orbit(ctx['center'],p,sol['v1'],t0).state(t1)
        assert (V(hit)-q).MAG < 100
        return sol['v1']-v,V(arrival)-w
    dv,incoming=leg(ctx['ship'],ctx['via'],plan['depart'],plan['viaUt'])
    outgoing,arrival=leg(ctx['via'],ctx['dest'],plan['viaUt'],plan['arrival'])
    assert abs(incoming.MAG-outgoing.MAG) < 1
    bend=2*math.asin(1/(1+(ctx['via'].RADIUS+plan['pe'])*incoming.MAG**2/ctx['via'].MU))
    assert abs(math.degrees(bend)-env['VANG'](incoming,outgoing)) < .01
    assert ctx["captureAlt"] == 12000
    vc=math.sqrt(ctx["dest"].MU/72000)
    assert abs(dv.MAG+math.sqrt(arrival.MAG**2+2*vc**2)-vc-plan['cost']) < .01
    print('PASS: inclined LKO survey reaches both moon centres under independent Kepler propagation, with a feasible ideal turn and capture cost')


def check_direct_wins():
    env,saved,rows=fixture(0)
    env['_cmdMunassist']()
    assert 'fits=True' in rows[2] and 'estimatedGainDv=-' in rows[2]
    # A speed mismatch cannot produce a saving even with a cheap departure.
    rows.clear()
    near=Record(fits=False,viaUt=3000,pe=50000,bend=30,gap=2,miss=2)
    env['_maReport'](Record(direct=0,fit=0,near=near),None)
    assert 'No unpowered match' in rows[1] and 'estimatedGainDv' not in rows[2]
    print('PASS: a costly assist reports negative savings and unmatched routes stay unpriced')


def check_holds():
    for change in (dict(target='MUN'),dict(target=''),dict(mission_id=''),dict(burn_departure_time=123)):
        env,saved,rows=fixture()
        saved.update(change)
        env['_cmdMunassist']()
        assert not rows
        env['action']='pause'
        saved['phase']=env['SHIP'].STATUS='PRELAUNCH'
        env['_cmdMunassist']()
        assert 'munassist_pause' not in saved
    for fault in ('node','abort','burn','deadline','link','warp','active'):
        env,saved,rows=fixture()
        def trial(*args):
            if fault=='deadline': env['TIME'].SECONDS+=300
            if fault=='link': env['HOMECONNECTION'].ISCONNECTED=False
            if fault=='warp': env['WARP']=1
            if fault=='active': env['KUNIVERSE'].ACTIVEVESSEL=env['other']
            return 0
        env['_maLeg']=trial
        if fault=='node': env['HASNODE']=True
        if fault=='abort': env['ABORT']=True
        if fault=='burn': saved['burn_pending']='true'
        before=saved.copy()
        env['_cmdMunassist']()
        assert saved==before and env['HASNODE']==(fault=='node')
        if fault in ('node','abort','burn'):
            assert 'blocked action=preview' in rows[0] and not any('Gain' in row for row in rows)
            assert not any('transferretry' in row for row in rows)
        else: assert 'interrupted' in rows[1] and not any('Gain' in row for row in rows)
    print('PASS: busy or interrupted previews cannot publish a comparison or alter mission state')


if __name__=='__main__':
    check_pause()
    check_preview()
    check_direct_wins()
    check_holds()
