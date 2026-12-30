"""Replay Espoir Minmus Lander7 and B1 transfers with two-body patches and the kOS solver."""
from math import atan2, cos, pi, radians, sin, sqrt
from types import SimpleNamespace as NS

import numpy as np

from check_departure_pe import KList, fixture

KERBIN_MU = 3.5316e12
MINMUS_MU = 1.765800026e9
SOI = 2247428.


def basis(inc, lan, arg):
    i, n, w = map(radians, (inc, lan, arg))
    plane = np.array([[cos(n), sin(n), 0], [-cos(i)*sin(n), cos(i)*cos(n), sin(i)]])
    return np.array([[cos(w), sin(w)], [-sin(w), cos(w)]]) @ plane


def state(axes, a, e, mean):
    anomaly = mean
    for _ in range(10):
        delta = (anomaly-e*sin(anomaly)-mean)/(1-e*cos(anomaly))
        anomaly -= delta
        if abs(delta) < 1e-12:
            break
    x, y, b = cos(anomaly), sin(anomaly), sqrt(1-e*e)
    return (a*np.array([x-e, b*y]) @ axes,
            sqrt(KERBIN_MU/a)/(1-e*x)*np.array([-y, b*x]) @ axes)


def unit(x):
    return x/sqrt(x @ x)


# Saved parking orbit axes, semimajor axis, eccentricity, mean anomaly and epoch.
PARKING = (basis(6.00021088, 79.723949, 337.81494743), 684952.441916,
           7.31180628e-5, 1.61536387352737, 5877465.64809552)
B1 = (basis(6.0000817057, 79.773157766, 159.236269664), 684953.11055365,
      4.74759027793e-5, 5.89305319565708, 5973789.80332285)
MINMUS = basis(6, 78, 38)


def parking_state(ut, elements):
    axes, sma, ecc, mean, epoch = elements
    return state(axes, sma, ecc, mean+sqrt(KERBIN_MU/sma**3)*(ut-epoch))


def encounter(node, elements=PARKING):
    # Apply the instantaneous node, then propagate both conics to incoming Minmus SOI crossing.
    p, v = parking_state(node.TIME, elements)
    normal, forward = unit(np.cross(p, v)), unit(v)
    v += node.PROGRADE*forward+node.NORMAL*normal+node.RADIALOUT*np.cross(forward, normal)
    r, h = sqrt(p @ p), np.cross(p, v)
    a = 1/(2/r-v @ v/KERBIN_MU)
    ecc = np.cross(v, h)/KERBIN_MU-p/r
    e = sqrt(ecc @ ecc)
    axes = np.array([ecc/e, np.cross(unit(h), ecc/e)])
    anomaly = atan2(p @ v/sqrt(KERBIN_MU*a), 1-r/a)
    mean = anomaly-e*sin(anomaly)
    rate = sqrt(KERBIN_MU/a**3)
    dt = (pi-mean)/rate-45000
    for _ in range(16):
        p, v = state(axes, a, e, mean+rate*dt)
        moon_p, moon_v = state(MINMUS, 47e6, 0, .9+sqrt(KERBIN_MU/47e6**3)*(node.TIME+dt))
        p -= moon_p
        v -= moon_v
        r = sqrt(p @ p)
        if p @ v >= 0 or not 0 < dt < 400000:
            return None
        if abs(r-SOI) < .001:
            h = np.cross(p, v)
            energy = v @ v-2*MINMUS_MU/r
            return (h @ h)/(MINMUS_MU*(1+sqrt(1+energy*(h @ h)/MINMUS_MU**2)))-60000
        dt += (SOI-r)*r/(p @ v)
    return None


def live_window(response, elements=PARKING):
    env, node, target = fixture(response, first='Minmus')
    target.NAME, target.RADIUS = 'Minmus', 60000
    ship = env['SHIP']
    ship.THRUST = 0
    ship.CONTROL = NS(MAINTHROTTLE=0, PILOTMAINTHROTTLE=0)
    env.update(ABORT=False, WARP=0, HASNODE=True, NEXTNODE=node, ALLNODES=KList([node]),
               KUNIVERSE=NS(ACTIVEVESSEL=ship),
               stateGet=lambda key, default: 'XING' if key == 'phase' else default)
    clock = env['TIME']
    def velocity_at(ship, ut):
        assert ut < node.TIME
        _, v = parking_state(ut, elements)
        return NS(ORBIT=NS(MAG=sqrt(v @ v)))
    env['VELOCITYAT'] = velocity_at
    env['fixture_wait'] = lambda dt: setattr(clock, 'SECONDS', clock.SECONDS+dt)
    return env, node, target


def check_replay():
    # Rounded departure times and Pe in metres from boot 004. Record the
    # fixed-time result so the replay also checks the logged failure mode.
    for ut, logged in [(5877816.7, 21867), (5896801.3, 31111), (5896808.7, 33664), (5898704.2, 33422)]:
        env, node, target = live_window(encounter)
        env['TIME'].SECONDS = 5877249
        node.TIME, node.PROGRADE = ut, 917.395
        fixed = env['_refineLocalDeparturePe']
        def record(*args):
            ok = fixed(*args)
            assert abs(encounter(node)-logged) < 200, (ut, encounter(node))
            return ok
        env['_refineLocalDeparturePe'] = record
        assert env['_refineLocalDepartureCandidates'](node, target, 15000, [], node.PROGRADE)
        assert 0 < ut-node.TIME <= 60 and abs(node.PROGRADE-917.395) < 1
        assert env['transferDepartureReady'](node, target, 15000)
        print(f'PASS: UT {ut} shift {node.TIME-ut:+g}s predicts {encounter(node)/1000:.3f} km Minmus Pe')


def check_b1():
    # B1 boot 003. Include the rejected primary and later windows after a reboot.
    sma = B1[1]
    dv = sqrt(KERBIN_MU*(2/sma-2/(sma+47e6)))-sqrt(KERBIN_MU/sma)
    syn = 2*pi/(sqrt(KERBIN_MU/sma**3)-sqrt(KERBIN_MU/47e6**3))
    for ut in (5973943.5, 5973959.6, 5973959.6+syn, 5973959.6+11*syn):
        env, node, target = live_window(lambda n: encounter(n, B1), B1)
        env['TIME'].SECONDS = ut-540
        node.TIME, node.PROGRADE = ut, dv
        turn = env['_fitDepartureNormal']
        before = []
        def record(*args):
            before.append(args[-1][2])
            return turn(*args)
        env['_fitDepartureNormal'] = record
        assert env['_refineLocalDepartureCandidates'](node, target, 15000, [], dv)
        assert len(before) == 1 and before[0] > 17000
        assert 0 < abs(ut-node.TIME) <= 60 and abs(node.NORMAL) > 1
        assert (node.PROGRADE-dv)**2+node.NORMAL**2+node.RADIALOUT**2 <= 100**2
        pe = encounter(node, B1)
        assert 13000 <= pe <= 17000 and node.DELTAV.MAG < dv+5
        assert env['transferDepartureReady'](node, target, 15000)
        print(f'PASS: B1 UT {ut:.1f} turn from Pe {before[0]/1000:.3f} to {pe/1000:.3f} km at {node.DELTAV.MAG:.3f} m/s')


def check_turn_limits():
    for case in ('reverse', 'cap', 'wrong', 'lost', 'abort', 'deadline'):
        def response(n):
            if case == 'lost' and n.NORMAL != 1:
                return None
            return 30000-50*abs(n.TIME-1000)+500*(n.NORMAL-1)
        env, node, target = live_window(response)
        node.NORMAL, node.RADIALOUT = 1, -2
        env['_refineLocalDeparturePe'] = lambda *_: False
        cap = env['TRANSFER_PE_REFINE_DV_CAP'] = 5 if case == 'cap' else 100
        if case == 'wrong':
            env['_firstPatchBodyName'] = lambda n: 'Mun' if n.NORMAL != 1 else 'Minmus'
        turns = []
        def wait(dt):
            if node.NORMAL != 1:
                turns.append(node.NORMAL)
                assert (node.NORMAL-1)**2+(node.PROGRADE-860)**2 <= cap**2
                if case == 'abort':
                    env['ABORT'] = True
                if case == 'deadline':
                    env['TIME'].SECONDS = 20
        env['fixture_wait'] = wait
        assert env['_fitLocalDepartureWindow'](node, target, 15000) == (case == 'reverse'), case
        assert 1 <= len(turns) <= 5
        if case == 'reverse':
            assert node.NORMAL < 0 and response(node) == 15000
        else:
            assert (node.TIME, node.PROGRADE, node.NORMAL, node.RADIALOUT) == (1000, 860, 1, -2)
    print('PASS: negative normal turn and rollback on cap, wrong body, lost patch, abort and timeout')


def check_limits():
    for case in ('later', 'coast-limit', 'flat', 'budget', 'lost', 'wrong', 'abort', 'deadline', 'imminent'):
        def response(n):
            if case == 'lost' and n.TIME != 1000:
                return None
            return 21000 if case == 'flat' else 21000-500*(n.TIME-1000)
        env, node, target = live_window(response)
        node.NORMAL, node.RADIALOUT = 1, -2
        env['_refineLocalDeparturePe'] = lambda *_: False
        if case == 'budget':
            env['TRANSFER_PE_REFINE_DV_CAP'] = .01
        if case == 'wrong':
            env['_firstPatchBodyName'] = lambda n: 'Mun' if n.TIME != 1000 else 'Minmus'
        if case == 'abort':
            env['fixture_wait'] = lambda dt: env.update(ABORT=True)
        if case in ('deadline', 'imminent'):
            env['TIME'].SECONDS = 819.95 if case == 'deadline' else 830
        assert env['_fitLocalDepartureWindow'](node, target, 15000,1005 if case=='coast-limit' else 1e30) == (case == 'later'), case
        assert node.TIME == (1012 if case == 'later' else 1000)
        assert (node.PROGRADE, node.NORMAL, node.RADIALOUT) == (860, 1, -2)
    print('PASS: later departure, failed timing rollback, budget, direct patch, abort and lead guards')


if __name__ == '__main__':
    check_replay()
    check_b1()
    check_turn_limits()
    check_limits()
