"""Exercise long-hop KerboScript against synthetic Minmus terrain, without KSP."""
import math
import re
from types import SimpleNamespace as NS

import check_landing_guidance as ks
from check_deorbit_geometry import fixture as globe, dot, cross
from check_hop_route import ROOT, HOP, fixture, execute, function_body

SOURCE = (ROOT/'lib/hop_ballistic.ks').read_text()
ks.SOURCES += '\n' + SOURCE


def setup(start=(10.84798, -52.75746), target=(-1.808900, -22.558864), base=4.5, terrain=lambda lat, lng: 0):
    env, *_ = fixture()
    world = globe()
    ship = env['SHIP']
    ship.LATITUDE, ship.LONGITUDE = start
    ship.ALTITUDE = base
    body = ship.BODY
    body.MU = 1765800026
    body.POSITION = world['SHIP'].BODY.POSITION
    body.ROTATIONPERIOD = 40400
    ship.DELTAV.VACUUM = env['STAGE'].DELTAV.VACUUM = 1736.5

    def pin(lat, lng):
        geo = world['LATLNG'](lat, lng)
        geo.TERRAINHEIGHT = terrain(lat, lng)
        return geo

    def unit(lat, lng):
        return (pin(lat, lng).ALTITUDEPOSITION(0)-body.POSITION).NORMALIZED

    def sample(pos):
        here = world['SHIP'].BODY.GEOPOSITIONOF(pos)
        return pin(here.LAT, here.LNG)

    body.GEOPOSITIONOF = sample
    ship.UP = NS(VECTOR=unit(*start))
    env.update(HOP_TARGET_LAT=target[0], HOP_TARGET_LNG=target[1], HOP_TWR=2.5,
               HOP_MAX_AP_KM=6.5, SURFACE_RETURN_MIN_DV=700, TERRAIN_MIN_CLEARANCE=100,
               shipTwr=lambda:16, CEILING=math.ceil, CONSTANT=world['CONSTANT'], LATLNG=pin,
               VANG=lambda a,b:math.degrees(math.atan2(cross(a,b).MAG,dot(a,b))),
               COS=lambda x:math.cos(math.radians(x)))
    env['geoDistance'] = lambda a,b,c,d:body.RADIUS*math.radians(env['VANG'](unit(a,b),unit(c,d)))
    for name in ['landingRotationVector','lmSurfaceGravity',*re.findall(r'FUNCTION (\w+)',SOURCE)]:
        env[name] = lambda *args, name=name:ks.call(name,env,*args)
    distance = env['geoDistance'](*start,*target)
    env.update(startDist=distance,configMaxAp=env['hopCeilingM']())
    # Execute the flight limits after admission, as on a cached manual route.
    phase = function_body(HOP,'phaseHop')
    ks.run(ks.parse(phase[phase.index('IF startDist > 24000'):phase.index('LOCAL arc IS _hopTerrainPlan')]),env)
    def plan():
        return execute('_hopTerrainPlan',env,distance,env['configMaxAp'])
    return env, distance, plan


def inertial_miss(env, arc, bias):
    """Independent smaller steps, inertial gravity and a rotating target."""
    ship = env['SHIP']
    world = ship.BODY
    radius = world.RADIUS + ship.ALTITUDE
    target = (env['LATLNG'](env['HOP_TARGET_LAT'],env['HOP_TARGET_LNG']).ALTITUDEPOSITION(0)-world.POSITION).NORMALIZED
    rate = 2*math.pi/world.ROTATIONPERIOD
    pos = ship.UP.VECTOR*radius
    vel = cross((0,0,rate),pos)
    elapsed = 0.
    def aim(t):
        c, s = math.cos(rate*t), math.sin(rate*t)
        x, y, z = target
        return ks.Vec((c*x-s*y,s*x+c*y,z))
    while elapsed < 1300:
        firing = elapsed < arc['SECONDS']
        dt = min(.2,arc['SECONDS']-elapsed) if firing else 1.
        mid = pos+vel*(dt/2)
        up = mid.NORMALIZED
        g = world.MU/mid.MAG**2
        acc = -up*g
        if firing:
            turn = math.radians(90-arc['PITCH'])*min(1,max(0,(mid.MAG-radius-5)/50))
            tangent = cross(cross(up,aim(elapsed+dt/2)),up).NORMALIZED
            steering = tangent*math.cos(bias)+cross(up,tangent)*math.sin(bias)
            acc += (up+steering*math.tan(turn))*env['HOP_TWR']*g
        old = pos
        pos = pos+vel*dt+acc*(dt*dt/2)
        vel = vel+acc*dt
        if not firing and pos.MAG < radius+arc['RISE'] <= old.MAG:
            f = (old.MAG-radius-arc['RISE'])/(old.MAG-pos.MAG)
            hit = (old+(pos-old)*f).NORMALIZED
            return (hit-aim(elapsed+dt*f)).MAG*world.RADIUS
        elapsed += dt
    raise AssertionError('no descending crossing')


def check_long_minmus():
    for initial, target in [((10.84798,-52.75746),(-1.808900,-22.558864)),
                            ((0,0),(0,math.degrees(50000/60000))), ((82,170),(51,-10))]:
        env, distance, plan = setup(initial,target)
        arc = plan()
        assert arc['OK'] and arc['PITCH']==45 and arc['CAP']<=20000 and arc['SECONDS']<125,arc.get('REASON')
        assert env['hopRouteFuelOk'](distance,arc['DV'])
        miss = inertial_miss(env,arc,math.radians(arc['BIAS']))
        assert miss < 100,miss
        if initial[0]:
            assert inertial_miss(env,arc,0)>500
        print(f"PASS: {distance:.0f}m synthetic plain, bias {arc['BIAS']:.2f} deg, burn {arc['SECONDS']:.1f}s, "
              f"launch {arc['DV']:.1f}m/s, inertial free-impact miss {miss:.1f}m")
    env['STAGE'].DELTAV.VACUUM=1300
    assert not env['hopRouteFuelOk'](distance,arc['DV'])
    env['STAGE'].DELTAV.VACUUM=1736
    env['SHIP'].DELTAV.VACUUM=1300
    assert not env['hopRouteFuelOk'](distance,arc['DV'])


def check_long_limits():
    env,distance,plan=setup((0,0),(0,-47.74),terrain=lambda la,lo:min(3500,abs(lo)*150))
    arc=plan()
    assert arc['OK'] and arc['RISE']>3400 and 90<arc['SECONDS']<125
    env['configMaxAp']=6500
    assert not plan()['OK']
    env.update(configMaxAp=20000,HOP_MAX_BURN_SECONDS=90)
    assert not plan()['OK']
    env.update(HOP_MAX_BURN_SECONDS=125,shipTwr=lambda:2)
    assert not plan()['OK']
    for ridge,expected in [(3900,True),(5200,False),(float('nan'),False)]:
        env,_,plan=setup((0,0),(0,24),terrain=lambda la,lo:ridge if 4<lo<7 else 0)
        arc=plan()
        assert arc['OK']==expected
        if expected:assert arc['PITCH']>45
    env['ABORT']=True
    assert not plan()['OK']
    print('PASS: 50 km uphill, burn, peak, thrust, ridge, unknown terrain and Abort checks')


if __name__=='__main__':
    check_long_minmus()
    check_long_limits()
