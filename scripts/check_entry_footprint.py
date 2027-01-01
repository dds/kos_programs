"""Run KerboScript geometry against independent archived flight calculations."""
import math
from types import SimpleNamespace as NS

import check_aerobrake_assist as aero
from check_codebase import ROOT, function_body, mask
from check_espoir_fleet import Text
from check_relay_constellation import invoke
from entry_footprint import measurements, offsets, wrap

CMD = (ROOT / 'cmd/entrycheck.ks').read_text()
ENTRY = (ROOT / 'lib/sample_entry.ks').read_text()
DESCENT = (ROOT / 'lib/descent.ks').read_text()


def fixture():
    env, _, _, _ = aero.fixture(before_entry=900, pe=644000.)
    ship = env['SHIP']
    b = ship.BODY
    b.ATM = NS(HEIGHT=70000.)
    ship.ORBIT.HASNEXTPATCH = False
    b.GEOPOSITIONOF = lambda pos: pos
    b.ALTITUDEOF = lambda pos: pos.alt
    # The synthetic one-second interval straddles +180 degrees.
    def position(_, ut):
        dt = ut-env['TIME'].SECONDS-900
        return NS(LAT=30+.03*dt, LNG=wrap(180+.25*dt), alt=70000-405*dt)
    env.update(POSITIONAT=position, CAREER=lambda: NS(CANMAKENODES=True), fixture_text=Text, entryTrial=0,
               LATLNG=lambda lat,lon: NS(LAT=lat,LNG=wrap(lon),TERRAINHEIGHT=-100))
    for name in ('_entryWrap','_entryPoint','_entryProject','_entryPreviewLive','_entryWater','_entryOceanNearKsc'):
        env[name] = lambda *args,name=name: invoke(CMD,name,env,*args)
    return env


def check_reference():
    env = fixture()
    r = env['capsuleEntryReference'](env['aerobrakeApEntryEta'](70000))
    assert r['ok'] and abs(r['lat']-30)<1e-5 and abs(r['lng']-165)<1e-5, r
    north = math.radians(.03)*670000
    east = math.radians(.25-360/21600)*670000*math.cos(math.pi/6)
    assert abs(r['hs']-math.hypot(east,north)) < .01 and abs(r['vs']+405)<.01
    assert abs(r['course']-math.degrees(math.atan2(east,north))) < .001
    for dt in (-1,100):
        assert not env['capsuleEntryReference'](dt)['ok']
    env['CAREER'] = lambda:NS(CANMAKENODES=False)
    assert not env['capsuleEntryReference'](900)['ok']
    assert 'IF HASNODE' in function_body(ENTRY,'_sampleReferenceLog')
    assert 'flight=' in ENTRY and 'flight=' in DESCENT
    assert 'mLogSummary("STATS sample-entry touchdown ' in DESCENT
    assert 'mLogSummary("STATS sample-entry interface ' in aero.AERO
    release = function_body(ENTRY,'_sampleReleaseOnDescent')
    assert function_body((ROOT/'lib/capsule_release.ks').read_text(),'capsuleFire').count('DOEVENT("Decouple")') == 2
    assert release.index('capsuleFire(dc)') < release.index('_sampleEndTurn().',release.index('capsuleFire(dc)')) < release.index('WAIT 1') < release.index('capsuleTrackLog()')
    assert not any(token in mask(CMD).upper() for token in
                   ('ADD ', 'REMOVE ', 'NODE(', 'LOCK ', 'STATESET(', 'REBOOT.', 'STAGE.'))
    print('PASS: pre-assist reference corrects body spin and dateline, declines invalid paths and leaves controls alone')


def check_trial():
    env = fixture()
    b = env['SHIP'].BODY
    rp, ra = 646000., 12000000.
    ecc, a = (ra-rp)/(ra+rp), (ra+rp)/2
    anomaly = math.acos((1-670000/a)/ecc)
    before = (anomaly-ecc*math.sin(anomaly))*math.sqrt(a**3/b.MU)
    patch = NS(BODY=b,HASNEXTPATCH=False,ECCENTRICITY=ecc,PERIAPSIS=46000.,
               APOAPSIS=ra-b.RADIUS,ETA=NS(PERIAPSIS=1400+before))
    node = NS(ORBIT=patch,ETA=315,TIME=315,RADIALOUT=3,NORMAL=0,PROGRADE=0)
    trial = lambda: invoke(CMD,'_entryTrialEta',env,node,900)
    assert abs(trial()-1400)<1e-5
    for pe in (45499,46501):
        patch.PERIAPSIS=pe
        assert trial()==-1
    patch.PERIAPSIS=46000
    patch.HASNEXTPATCH=True
    assert trial()==-1
    patch.HASNEXTPATCH=False
    env.update(HASNODE=True, ALLNODES=NS(LENGTH=1), NEXTNODE=node, entryTrial=node,
               trialUt=315, trialVector=env['V'](3,0,0))
    assert env['_entryPreviewLive']()
    node.NORMAL=.1
    assert not env['_entryPreviewLive']()
    node.ETA=910
    assert trial()==-1
    print('PASS: preview uses the proposed conic epoch, rejects unsafe Pe, changing nodes and late maneuvers')


def check_projection():
    project = fixture()['_entryProject']
    scale = 600*math.pi/180
    for start in ((0,179.9), (41,127), (-81,-179), (88,70)):
        for course in (-90,0,87,175):
            ref = dict(lat=start[0],lng=start[1],course=course)
            for along, right in ((875,21),(530,-180),(-8,0),(0,0)):
                hit = project(ref,along/scale,right/scale)
                a,b,_ = offsets(start,(hit.LAT,hit.LNG),course,600000)
                assert abs(a-along)<1e-6 and abs(b-right)<1e-6, (start,course,hit,a,b)
    assert offsets((0,0),(1,0),90,600000)[1]<0
    print('PASS: signed along and right offsets invert the kOS projection across poles and the date line')


def check_water():
    env = fixture()
    calls = []
    def geo(lat,lon):
        calls.append((lat,lon))
        return NS(LAT=lat,LNG=lon,TERRAINHEIGHT=-100 if lon > -71 else 0)
    env['LATLNG'] = geo
    # First center on water (-70) still has land inside a 20 km margin.
    candidate = env['_entryOceanNearKsc'](0,-74,math.degrees(20/600))
    assert candidate.LNG == -68 and len(calls)>=121
    assert not env['_entryWater'](NS(TERRAINHEIGHT=float('nan')),1)
    env['LATLNG'] = lambda *_: NS(TERRAINHEIGHT=-3)
    assert env['_entryOceanNearKsc'](0,-74,1) == 0
    env['ABORT'] = True
    assert env['_entryOceanNearKsc'](0,-74,1) == 0
    print('PASS: near-KSC ocean sweep rejects coast, shallow, unknown and interrupted samples')


def check_logs():
    env = fixture()
    ship = env['SHIP']
    env.update(CORE=NS(PART=NS(UID='abc')),stateGetNum=lambda *_:10,ROUND=round,
               HEADING=lambda az,_: NS(FOREVECTOR=aero.Vec((1,0,0)) if az==0 else aero.Vec((0,1,0))))
    ref = invoke(ENTRY, '_sampleReferenceLog', env)
    ship.LATITUDE,ship.LONGITUDE,ship.ALTITUDE = 29,-178,49000
    env['TIME'].SECONDS += 975
    track = invoke(aero.AERO, 'capsuleTrackLog', env)
    prefix = 'S21.2 STATS sample-entry '
    lines = [prefix+'reference flight=10 core=abc Pe=44000 nominal=49500 assist=1'+ref,
             prefix+'released altitude=49480 airspeed=2525 gate=49500 stored=True'+track,
             prefix+'touchdown flight=10 core=abc body=Kerbin ut=1550 status=SPLASHED lat=32 lng=-137']
    result, = measurements(lines+['[LOG] ENTRY ship '+row for row in reversed(lines)])
    assert 'SPLASHED' in result and 'rightKm=' in result and 'appliedDv=unknown' in result, result
    burn = 'I885.0 STATS aerobrake-assist result reason=cutoff appliedDv=436.25 flight=10 core=abc'
    result, = measurements(lines+[burn])
    assert 'appliedDv=436.2' in result
    for gate in (50500,53000,55000,58000):
        refrow = lines[0].replace('49500','50500') if gate in (50500,53000) else lines[0]
        result, = measurements([refrow,lines[1].replace('gate=49500',f'gate={gate}'),lines[2]])
        assert f'gate={gate}m' in result
    bad = [lines[:-1],lines+[lines[-1].replace('32','39')],lines[:2]+[lines[-1].replace('abc','def')],
           lines[:2]+[lines[-1].replace('lat=32','lat=nan')],lines+[prefix+'interface flight=10 core=abc pass=2']]
    for data in bad:
        assert all('skipped' in row for row in measurements(data))
    assert not list(measurements(['I100.0 STATS sample-entry released altitude=49466 airspeed=2567']))
    print('PASS: actual kOS fields survive mirrored logs, missing or conflicting records yield no calibration')


if __name__ == '__main__':
    check_reference()
    check_trial()
    check_projection()
    check_water()
    check_logs()
