"""Exercise XING with the saved 4A1 trajectory. Mock input, executor and SOI clock."""
from types import SimpleNamespace as NS

from check_mun_trace import replay, ROOT, bind, saved_orbit, encounter, Orbit
from check_espoir_fleet import Text
from check_codebase import closure, dependency_tables


def setup(choice, fault='rotate'):
    env, rows, nodes = replay(fault)
    for name in ('capture_config','maneuver_transfer','flyby_coast','mun_xing'):
        bind(env,(ROOT/f'lib/{name}.ks').read_text())
    burn=(ROOT/'lib/maneuver.ks').read_text().replace('REMOVE NEXTNODE.', 'fixture_remove(NEXTNODE).')
    bind(env,burn[burn.index('GLOBAL FUNCTION maneuverBurnInterrupted'):])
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
        _fs=lambda value,n:Text(str(round(value,n))),thrustCutoffOk=lambda:True,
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


def check_flight(alt):
    env,rows,nodes,events=setup('2')
    env.update(CAPTURE_PE=alt,TARGET_AP=alt,CAPTURE_MIN_PE=alt-2000)
    env['phaseXing']()
    assert events==['burn','alarm Mun','solar','cross Mun','delete Mun',
                   'alarm Kerbin','solar','cross Kerbin','delete Kerbin','BPLANE'],(rows[-8:],events)
    assert 'direct' not in rows and not env['HASNODE'] and all(not n.alive for n in nodes)
    assert env['stateGet']('xing_arrival_target')=='Minmus'
    assert alt-500<=env['SHIP'].ORBIT.NEXTPATCH.PERIAPSIS<=alt
    assert any('captureM='+str(alt) in row for row in rows)
    assert sum('result=encounter' in line for line in rows)==2
    assert sum('retained=True frameError=' in line for line in rows)==1
    assert nodes[-1].writes==2  # The accepted native probe itself, no replacement.
    print('PASS: fresh XING compares routes, verifies again after approval, keeps the verified node in a rotating frame and hands both SOI crossings to BPLANE')


def check_handoff():
    # Boot 012, UT 7782629. The preview moved by 10.67 mm/s between
    # frames. A replacement node was rejected at 11.57 mm/s vs 8.64.
    env,rows,nodes,events=setup('2')
    close=env['diagnosticArchiveClose']
    retained=[]
    def trace_end(*args):
        if env['HASNODE']:
            retained.append(env['NEXTNODE'])
        return close(*args)
    env['diagnosticArchiveClose']=trace_end
    env['executeManeuver']=lambda *_:False
    env['phaseXing']()
    assert retained==[nodes[-1]] and env['NEXTNODE'] is retained[0]
    assert all(not n.alive for n in nodes[:-1]) and env['stateGet']('burn_departure_mun')
    metrics=dict(word.split('=',1) for line in rows if 'nodeFree=False' in line
                 for word in line.split() if '=' in word)
    assert float(metrics['maxTickDrift'])>.009
    assert float(next(row.split('frameError=')[1] for row in rows if 'frameError=' in row))<.001
    print('PASS: large raw readback motion clears only after aligning frames on the identical approved node')

    # Simulate real residual drift independent of coordinate rotation.
    # Reuse the exact surveyed dates to keep the regression fast.
    for fault in ('drift','edit','link','patch'):
        env,rows,nodes,events=setup('2')
        ctx=env['munSurveyContext']()
        ctx['direct']=env['LEXICON']('cost',1080,'arrival',env['arrivalUt'])
        ctx['fit']=env['LEXICON']('depart',env['departUt'],'viaUt',env['munUt'],'arrival',env['arrivalUt'])
        env['munSurveyContext']=lambda:ctx
        env['munSurvey']=lambda _:True
        native=env['nativeVectorNode']
        def probe(*args):
            nd=native(*args)
            if nd and ctx['approved'] and fault=='drift':
                # Perturb only the settled vector at the flight readback.
                nd.late_error=.011567
            return nd
        env['nativeVectorNode']=probe
        def disrupt(*args):
            if ctx.get('approved') and env['HASNODE']:
                if fault=='edit':env['NEXTNODE'].NORMAL+=.001
                if fault=='link':env['HOMECONNECTION'].ISCONNECTED=False
                if fault=='patch':ctx['route'][1]['MAX_PE']=100
        env['diagnosticArchiveClose']=disrupt
        env['phaseXing']()
        assert not events and not env['stateGet']('burn_departure_mun') and 'direct' not in rows
        assert env['HASNODE']==(fault=='edit'),(fault,rows[-4:])
        expected={'drift':'flight-vector-error','edit':'changed-flight-node','link':'changed-context',
                  'patch':'unsafe-or-truncated-periapsis'}[fault]
        assert expected in rows[-1],(fault,rows[-4:])
    print('PASS: actual vector drift, edited nodes, link loss and invalidated patches veto the assisted handoff')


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


def check_stopped_departure():
    # Boot 015, saved just after XING stopped 0.001854 m/s outside trim.
    env,rows,_,events=setup('2')
    now=7824680.478993117
    env['TIME'].SECONDS=now
    ship=env['SHIP']
    kerbin=ship.BODY
    orbit=ship.ORBIT=saved_orbit(kerbin,6298191.554872453,.8915545767783483,.0075445907980121185,
                                 now,4.9405447901,78.12935863,.43500980651)
    t,p,v=encounter(orbit,env['BODY']('Mun'),now,7845165,now)
    fly=orbit.NEXTPATCH
    assert 277000 < fly.PERIAPSIS < 279000
    fly.HASNEXTPATCH=True
    fly.NEXTPATCH=Orbit(kerbin,p,v,t)
    plan=env['LEXICON']('status','planned','vehicle','4A1','mission','minmus_lander','launch',7772349,
                        'depart',7824641.207,'dv',863.66027,'viaUt',7845165,'arrival',8102962.56576)
    tail=NS(TIME=plan['depart'],DELTAV=NS(MAG=.051854121),alive=True)
    env['fixture_add'](tail)
    report=Text('STATS last-burn phase=XING body=Kerbin ut=7824671.86 plannedDv=863.662111 '
                'residual=0.051854121 reason=live-thrust-axis-trim cutoffFault=residual-outside-tolerance '
                'shutdownAttempted=False thrustStopped=True')
    saved=dict(launch_time=plan['launch'],burn_departure_mun=plan,burn_departure_target='MINMUS',
               burn_departure_time=7824610.299,burn_started='true',burn_pending='true',burn_phase='XING',
               burn_body='Kerbin',burn_mission_id=plan['mission'],burn_launch_time=plan['launch'],
               burn_status='interrupted',burn_node_time=tail.TIME,burn_dv=863.662111,
               burn_abort_time=7824672.519,burn_abort_reason='residual-outside-tolerance',
               burn_abort_residual=tail.DELTAV.MAG,last_burn_report=report)
    for key,value in saved.items():env['stateSet'](key,value)
    for obj,key,bad in [(tail,'TIME',tail.TIME+1),(tail.DELTAV,'MAG',.31),(fly,'PERIAPSIS',19000),
                        (ship,'THRUST',1),(ship.CONTROL,'PILOTMAINTHROTTLE',.1)]:
        prior=getattr(obj,key)
        setattr(obj,key,bad)
        env['phaseXing']()
        setattr(obj,key,prior)
        assert not events and tail.alive and env['maneuverBurnInterrupted']()
    for key,bad in [('burn_abort_reason','operator-abort'),('burn_launch_time',42),('burn_abort_residual',.31)]:
        env['stateSet'](key,bad)
        env['phaseXing']()
        assert not events and tail.alive and env['maneuverBurnInterrupted']()
        env['stateSet'](key,saved[key])
    env['ASSIST_DV_CAP']=7
    env['phaseXing']()
    assert not events and tail.alive and env['maneuverBurnInterrupted']()
    env['ASSIST_DV_CAP']=50
    env['phaseXing']()
    assert not tail.alive and env['sampleIdle']() and env['stateGet']('last_burn_report')==report
    assert events==['alarm Mun','solar','cross Mun','delete Mun',
                    'alarm Kerbin','solar','cross Kerbin','delete Kerbin','BPLANE'],(events,rows[-3:])
    print('PASS: saved 4A1 residual resumes through both SOIs only after validating the actual flyby and owned tail')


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
    check_flight(12000)
    check_flight(15000)
    check_handoff()
    check_choices()
    check_resume()
    check_stopped_departure()
    check_loading()
