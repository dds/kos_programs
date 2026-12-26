"""Exercise XING with the saved 4A1 trajectory. Mock input, executor and SOI clock."""
from types import SimpleNamespace as NS

from check_mun_trace import replay, ROOT, bind
from check_codebase import closure, dependency_tables


def setup(choice, fault='rotate'):
    env, rows, nodes = replay(fault)
    for name in ('capture_config','maneuver_transfer','mun_xing'):
        bind(env,(ROOT/f'lib/{name}.ks').read_text())
    ship = env['SHIP']
    ship.ENGINES = [NS(THROTTLELOCK=False,AVAILABLETHRUST=42,THRUSTLIMIT=100,IGNITION=True,FLAMEOUT=False)]
    ship.DELTAV = NS(VACUUM=3900)
    state = env['stateGet']
    body = env['BODY']
    env['BODY']=lambda name:env['KERBIN'] if name=='Kerbin' else body(name)
    events = []
    env.update(BOOT_LIB_RAN=env['LIST']('maneuver_targeting'),fixtureReady=True, MUN_ASSIST_REVIEW=1, BPLANE_ARRIVAL_MODE='ORBIT',
        CAPTURE_PE=15000,CAPTURE_DIR='POLAR',CAPTURE_INC=90,TARGET_AP=15000,CAPTURE_LAN=-1,
        CAPTURE_AOP=-1,CAPTURE_RESERVE_DV=900,CAPTURE_MIN_PE=13000,CAPTURE_MAX_PE=20000,
        ASSIST_MIN_GAIN=25,ASSIST_RESERVE_DV=100,ASSIST_DV_CAP=50,BURN_STAGE_LIMIT=1,
        BURN_MIN_FULL_THRUST_SECONDS=2, xferSeq=env['LIST']('XING','BPLANE','CAPTURE'),
        fixture_delegate=lambda f:f,getTarget=lambda _:state('target'),mLogError=rows.append,
        mLogSummary=rows.append, mLogWarn=rows.append, ADDONS=NS(KAC=NS(AVAILABLE=True)),
        maneuverDepartureFlown=lambda:state('burn_departure_time',-1)>=0,
        nextPhase=lambda seq:events.append('BPLANE'),DELETEALARM=lambda a:events.append('delete '+a))
    class Keys:
        value = '2'  # stale input must be flushed
        HASCHAR = property(lambda self:bool(self.value))
        def GETCHAR(self):
            key,self.value=self.value[0],self.value[1:]
            return key
    keys=Keys()
    tick=env['fixture_wait']
    def key_after_flush(delay):
        if delay==.2 and not keys.value:
            assert not keys.value and not env['HASNODE']
            keys.value=choice
        else:tick(delay)
    env.update(TERMINAL=NS(INPUT=keys),fixture_wait=key_after_flush)
    def alarm(body,*args):
        events.append('alarm '+body.NAME)
        return body.NAME
    def cross(body,*args):
        assert events[-2:]==['alarm '+body.NAME,'solar']
        ship.ORBIT=ship.ORBIT.NEXTPATCH
        assert ship.BODY==body
        ship.PERIAPSIS=ship.ORBIT.PERIAPSIS
        events.append('cross '+body.NAME)
    def burn(_,check):
        nd=env['NEXTNODE']
        assert state('burn_departure_mun')['stamp']==env['rendezvousStamp'](nd)
        assert check(nd), rows[-4:]
        events.append('burn')
        env['stateSet']('burn_departure_time',nd.TIME-10)
        env['stateSet']('burn_departure_target','MINMUS')
        ship.ORBIT=nd.ORBIT
        env['fixture_remove'](nd)
        return True
    env.update(executeManeuver=burn,ensureSoiAlarm=alarm,
               enterSolarCoast=lambda *args:events.append('solar'),waitUntilOrSOI=cross)
    rows.clear()
    return env,rows,nodes,events


def check_flight():
    env,rows,nodes,events=setup('2')
    env['phaseXing']()
    assert events==['burn','alarm Mun','solar','cross Mun','delete Mun',
                   'alarm Kerbin','solar','cross Kerbin','delete Kerbin','BPLANE'],(rows[-8:],events)
    assert 'direct' not in rows and not env['HASNODE'] and all(not n.alive for n in nodes)
    assert env['stateGet']('xing_arrival_target')=='Minmus'
    assert 14500<=env['SHIP'].ORBIT.NEXTPATCH.PERIAPSIS<=15000
    assert sum('result=polar-encounter' in line for line in rows)==2
    print('PASS: fresh XING compares routes, verifies again after approval, rebuilds the node in a rotating frame and hands both SOI crossings to BPLANE')


def check_choices():
    env,rows,nodes,events=setup('1')
    # The full comparison above covers survey pricing. Exercise the menu
    # with no match, lost eligibility, and an unaffordable flight.
    env['munSurvey']=lambda ctx:True
    env['phaseXing']()
    assert rows[-1]=='direct' and not events and not env['HASNODE']
    env,rows,nodes,events=setup('23')
    env['STAGE'].DELTAV.VACUUM=1000
    env['phaseXing']()
    assert 'XING parked' in rows[-1] and env['_mxBudget'](870,97,1080)=='stage-or-reserve' and not events and not env['HASNODE']
    assert 'direct' not in rows and not env['stateGet']('burn_departure_mun')
    env['STAGE'].DELTAV.VACUUM=1800
    assert env['_mxBudget'](870,97,980)=='insufficient-estimated-gain'
    env['SHIP'].DELTAV.VACUUM=1950
    assert env['_mxBudget'](870,97,1080)=='stage-or-reserve'
    env['SHIP'].DELTAV.VACUUM=3900
    env['SHIP'].ENGINES[0].AVAILABLETHRUST=1
    assert env['_mxBudget'](870,97,1080)=='departure-duration'
    # Existing direct and pending departures retain their normal handler.
    rows.clear()
    env['munSurvey']=lambda _:1/0
    env['stateSet']('burn_pending','true')
    env['phaseXing']()
    env['stateRemove']('burn_pending')
    env['HASNODE']=True
    env['phaseXing']()
    env['HASNODE']=False
    env['CAPTURE_LAN']=27
    env['phaseXing']()
    assert rows==['direct']*3
    print('PASS: only available choices accepted, no automatic fallback, direct and contract departures preserved')


def check_resume():
    env,rows,nodes,events=setup('2')
    execute=env['executeManeuver']
    env['executeManeuver']=lambda *_:False
    env['phaseXing']()
    nd=env['NEXTNODE']
    plan=env['stateGet']('burn_departure_mun')
    assert env['HASNODE'] and plan and not events
    env['munSurvey']=lambda _:1/0
    env['executeManeuver']=execute
    nd.NORMAL+=.001
    env['phaseXing']()
    assert not events and nd.alive and 'missing-changed' in rows[-1]
    nd.NORMAL-=.001
    env['stateSet']('burn_started','true')
    env['phaseXing']()
    assert not events and nd.alive
    env['stateRemove']('burn_started')
    env['stateSet']('burn_pending','true')
    env['phaseXing']()
    assert not events and nd.alive and 'unrelated-burn' in rows[-1]
    env['stateRemove']('burn_pending')
    env['stateSet']('launch_time',42)
    env['phaseXing']()
    assert not events and nd.alive and 'mission-changed' in rows[-1]
    env['stateRemove']('launch_time')
    # Replay a small delivery error which loses Minmus, and a larger
    # shortfall that exceeds the exit allowance despite a safe Mun Pe.
    pro=nd.PROGRADE
    nd.PROGRADE=pro-.5
    missed=nd.ORBIT
    assert not missed.NEXTPATCH.NEXTPATCH.HASNEXTPATCH
    assert env['munExitCheck'](plan,missed,nd.TIME)
    assert not env['_mxIgnition'](nd)
    nd.PROGRADE=pro-5
    assert not env['munExitCheck'](plan,nd.ORBIT,nd.TIME)
    nd.PROGRADE=pro
    env['BOOT_LIB_RAN'].clear()
    env['HOMECONNECTION'].ISCONNECTED=False
    env['phaseXing']()
    assert events.count('burn')==1 and events[-1]=='BPLANE' and 'direct' not in rows
    # A reboot at exit can hand off but never repeat the departure.
    env['phaseXing']()
    assert events.count('burn')==1 and events[-2:]==['BPLANE','BPLANE']
    print('PASS: approved node survives reboot, edits and unrelated attempts block, missed Minmus requires a bounded correction, departure cannot replay')


def check_loading():
    deps,phases,_=dependency_tables((ROOT/'lib/dependencies.ks').read_text())
    assert 'mun_trace' not in closure(phases['xing'],deps)
    assert {'mun_trace','mun_survey','assist_route','coast_wait','maneuver','lambert'}<=closure(['mun_xing'],deps)
    env,_,_,_=setup('3')
    bind(env,(ROOT/'lib/mission_type.ks').read_text())
    env.update(MISSION_TYPE='kerbin_moon',TARGET_='MINMUS',SEQUENCE=env['xferSeq'],
               RENDEZVOUS_TARGET='',ASTEROID_TARGET='')
    assert 'mun_xing' in env['missionTypeConditionalRoots']('XFER_PLAN')
    env['MUN_ASSIST_REVIEW']=0
    assert 'mun_xing' not in env['missionTypeConditionalRoots']('XFER_PLAN')
    print('PASS: opt-in only at XFER_PLAN, ordinary XING closure remains small')


if __name__=='__main__':
    check_flight()
    check_choices()
    check_resume()
    check_loading()
