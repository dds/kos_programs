"""Exercise the Duna flight source on synthetic conics and a test atmosphere."""
import math
import re
from types import SimpleNamespace as NS

import check_assist_search as search
import check_assist_midcourse as mcc
from check_codebase import ROOT, function_body, mask
from check_espoir_fleet import Items, Map, Number, profile
from check_minmus_kolniya import execute

SOURCE = (ROOT/'lib/duna_pass.ks').read_text()
ROOTS = function_body((ROOT/'lib/mission_type.ks').read_text(), 'missionTypeConditionalRoots')


def install(env, planet, name='duna_orbital_surveyor'):
    env.update(profile(name))
    env["fixture_log"]=env.get("mLogSummary")
    env.update(DUNA_HAS_PASS_PREVIEW=True, CONSTANT=NS(DEGTORAD=math.pi/180,E=math.e),
               COS=lambda a:math.cos(math.radians(a)), SIN=lambda a:math.sin(math.radians(a)),
               LN=math.log, ROUND=lambda *a:Number(round(*a)), configLiteral=str)
    planet.ATM = NS(EXISTS=True, HEIGHT=Number(50000), MOLARMASS=.042,
                    ALTITUDEPRESSURE=lambda alt:241*math.exp((20000-alt)/5000)/101325,
                    ALTITUDETEMPERATURE=lambda alt:200)
    def bind(fn):
        body=function_body(SOURCE, fn).replace("mLogSummary(", "fixture_log(")
        params=re.findall(r'PARAMETER ([\w, ]+)\.',body)[0].split(', ')
        return lambda *args:execute(body.split(".",1)[1],dict(env,**dict(zip(params,args))))
    for fn in re.findall(r'FUNCTION (\w+)',SOURCE):
        env[fn]=bind(fn)


def check_profiles():
    for name in ('duna_lander','duna_impactor','duna_science_impact','ike_lander',
                 'duna_orbital_surveyor','ike_orbital_surveyor'):
        cfg=profile(name)
        assert cfg['DUNA_PASS_PREVIEW']==[20000,25000,30000,35000,40000]
        assert cfg['ASSIST_MIDCOURSE_PREVIEW']==1 and cfg['CAPTURE_MIN_PE']>50000
        for band in ('XFER_BPLANE','XFER_ARRIVE','ASSIST_COAST','LANDING'):
            args=dict(cfg,bandKey=band,LIST=lambda:Items(),stateGet=lambda *a:Map(),
                      FLYBY_RETURN_SEARCH=0,missionTypeDetect=lambda:'interplanetary',
                      MISSION_ASSIST_SCIENCE=0)
            if band=='LANDING':
                args.setdefault('LANDING_FLEXIBLE_SITE',0)
                args['SEQUENCE']=Items()
            roots=execute(ROOTS,args)
            assert ('duna_pass' in roots)==(band!='LANDING')
            assert ('assist_midcourse' in roots)==(band=='XFER_BPLANE')
            assert ('duna_arrival' in roots)==(band=='XFER_ARRIVE')
            assert 'duna_trial' not in roots
            args['stateGet']=lambda *a:Map(step='armed')
            assert ('duna_trial' in execute(ROOTS,args))==(band=='XFER_ARRIVE')
        args.update(bandKey='XFER_ARRIVE',TARGET_='Ike')
        assert 'duna_pass' not in execute(ROOTS,args)
    assert not re.search(r'\b(?:executeManeuver|STAGE|LOCK|UNLOCK|WAIT|ADD |REMOVE |stateSet|NODE\()',mask(SOURCE))
    print('PASS: Espoir Duna and Ike profiles and aliases compare before powered capture, with no landing or local Ike dependency')


def check_physics():
    env,nd,route,*_=search.fixture()
    ike,planet=env['assistRouteBodies'](route)
    install(env,planet)
    mu=planet.MU
    rows=[env['_dunaPassRow'](planet,800**2,pe) for pe in env['DUNA_PASS_PREVIEW']]
    assert all(r['targetDv']>r['bindDv']>0 and r['betaBind']>r['betaTarget']>0 for r in rows)
    assert rows[0]['pa']==241 and rows[0]['betaBind']>rows[-1]['betaBind']
    for row in rows:
        # Independent quadrature in radius, r = rp + x^2 to remove the turning singularity.
        rp=planet.RADIUS+row['pe']
        ra=planet.RADIUS+env['TARGET_AP']
        vi=math.sqrt(800**2+2*mu/rp)
        h=rp*vi
        step=math.sqrt(50000-row['pe'])/2000
        column=0
        for n in range(2000):
            x=(n+.5)*step
            r=rp+x*x
            v2=800**2+2*mu/r
            rho=planet.ATM.ALTITUDEPRESSURE(r-planet.RADIUS)*101325*.042/(200*8.31446)
            column+=4*x*step*rho*math.sqrt(v2/(v2-(h/r)**2))
        assert math.isclose(row['betaBind'],column/(2*math.log(vi/math.sqrt(2*mu/rp))),rel_tol=.003)
        v=vi-row['targetDv']
        assert abs(2/(2/rp-v*v/mu)-rp-ra)<300
        va=v*rp/ra+row['raisePeDv']
        assert abs(2/(2/ra-va*va/mu)-ra-planet.RADIUS-env['CAPTURE_PE'])<400
    print('PASS: Duna air column agrees with independent radial integration, drag targets and the first Ap Pe lift reproduce parking radii')


def check_flight():
    env,nd,target,state,world,rows,results,*_=mcc.fixture()
    install(env,target,'ike_lander')
    assert not env['dunaPassRoute'](env['MISSION_ASSIST_ROUTE'],target)
    env['dunaPassReview']('midcourse',nd)
    assert any('retarget-Ike-after-drag' in line for line in rows)
    env['SHIP'].BODY=target
    env['SHIP'].ORBIT=nd.ORBIT.NEXTPATCH
    env['dunaPassReview']('capture-soi',0)
    assert 'checkpoint=capture-soi' in rows[-1]
    rows.clear()
    for key,val in [('ABORT',True),('WARP',2)]:
        env[key]=val
        env['dunaPassReview']('capture-soi',0)
        env[key]=0
    env['SHIP'].ORBIT.ECCENTRICITY=.9
    env['dunaPassReview']('capture-soi',0)
    assert not rows
    env,nd,target,state,world,rows,results,*_=mcc.fixture()
    install(env,target)
    nd.RADIALOUT=10
    env['dunaPassReview']('assist-soi',nd)
    assert 'via=Ike' in rows[-1] and 'patchPe=310000' in rows[-1]
    for fault in ('bad_moon','lost_goal'):
        rows.clear()
        world[fault]=True
        env['dunaPassReview']('assist-soi',nd)
        assert not rows
        world[fault]=False
    print('PASS: post-Ike energy replaces truncated Duna Pe, unsafe or lost exits skip, Ike transfer requires retargeting after drag')


TRIAL=(ROOT/'lib/duna_trial.ks').read_text()


def trial_fixture(name='duna_lander'):
    env,_,planet,state,*_=mcc.fixture(True)
    install(env,planet,name)
    state.update(phase='CAPTURE',mission_id=name,launch_time=10)
    eta=NS(PERIAPSIS=800,APOAPSIS=250)
    patch=NS(PERIAPSIS=env['CAPTURE_PE'],INCLINATION=env['CAPTURE_INC'],ECCENTRICITY=1.8,
             ETA=eta,HASNEXTPATCH=False)
    ship=env['SHIP']
    ship.NAME='test';ship.MASS=1.0;ship.BODY=planet;ship.ORBIT=patch;ship.PERIAPSIS=patch.PERIAPSIS
    ship.APOAPSIS=-1
    env.update(ETA=eta, STAGE=NS(NUMBER=3,DELTAV=NS(VACUUM=1800)),shipPowerFraction=lambda:1,
               capturePeriapsisOk=lambda p:env['CAPTURE_MIN_PE']<=p<=env['CAPTURE_MAX_PE'])
    def bind(fn):
        code=function_body(TRIAL,fn)
        params=re.findall(r'PARAMETER ([\w, ]+)\.',code)
        code=re.sub(r'PARAMETER [\w, ]+\.','',code)
        code=code.replace('REMOVE nd.', 'fixture_remove(nd).')
        return lambda *args:execute(code,dict(env,**dict(zip(params[0].split(', ') if params else [],args))))
    for fn in re.findall(r'FUNCTION (\w+)',TRIAL):
        env[fn]=bind(fn)
    return env,state


def check_approval():
    env,state=trial_fixture('duna_orbital_surveyor')
    patch=env['SHIP'].ORBIT
    patch.PERIAPSIS=env['SHIP'].PERIAPSIS=78720
    patch.INCLINATION,patch.ECCENTRICITY=90.74,3.11001
    assert abs(env['dunaDirectCaptureDv']()-887)<1
    assert not env['dunaTrialQuote'](40000) and 'duna_trial' not in state
    for name in ('duna_lander','duna_orbital_surveyor','ike_lander','ike_orbital_surveyor'):
        env,state=trial_fixture(name)
        quote=env['dunaTrialQuote']
        q=quote(40000)
        assert q['direct']>q['capture']>0 and q['targetLoss']>0 and q['betaTarget']>0
        assert 0 < q['breakEvenLoss'] < q['targetLoss']
        assert q['goal'] < q['breakEvenAp'] < q['ap']
        assert math.isclose(q['noDrag']-q['direct'],q['lower']+q['lift'],abs_tol=.01)
        assert env['dunaTrialMatches'](q,quote(40000))
        assert not env['dunaTrialMatches'](q,quote(35000))
        assert not quote(29000) and not quote(46000)
        assert not env['dunaTrialFunded'](Map(q,stageDv=q['noDrag']))
        assert not env['dunaTrialFunded'](Map(q,shipDv=q['noDrag']+q['reserve']))
        for k,v in [('ABORT',True),('WARP',1),('HASNODE',True)]:
            orig=env[k];env[k]=v
            assert not quote(40000)
            env[k]=orig
        state['burn_pending']='true'
        assert not quote(40000)
        state.pop('burn_pending')
        env['STAGE'].NUMBER-=1
        assert not env['dunaTrialMatches'](q,quote(40000))
        env['ETA'].PERIAPSIS=599
        assert not quote(40000)
        assert 'duna_trial' not in state
    print('PASS: four powered capture quotes conserve no-drag costs and reject changed altitude, stage, fuel, controls and late approach')


def check_sequence():
    for fault in ('','expired','capture','lower','pass','raise','low-power','replay','encounter'):
        env,state=trial_fixture()
        q=env['dunaTrialQuote'](40000)
        ship=env['SHIP']
        actions=[]
        def save(record,step):
            record['step']=step
            state['duna_trial']=record.COPY
        def burn(record,kind,alt):
            actions.append(kind)
            if kind==fault:return False
            ship.STATUS='ORBITING'
            ship.ORBIT.ECCENTRICITY=.2
            if kind=='capture':
                ship.APOAPSIS=alt
                ship.ORBIT.HASNEXTPATCH=fault=='encounter'
            else:ship.PERIAPSIS=alt
            return True
        def fly(record):
            actions.append('pass')
            ship.APOAPSIS=250000
            state['duna_last_pass']=record.COPY
            return fault!='pass'
        env.update(_dunaTrialSave=save,_dunaTrialBurn=burn,_dunaTrialPass=fly,
                   shipPowerFraction=lambda:.25 if fault=='low-power' else 1,
                   dunaTrialReport=lambda:actions.append('report'))
        run=env['_dunaTrialRun']
        assert not run(q) and not actions
        q['step']='approved'
        if fault=='expired':q['ut']-=301
        if fault=='replay':q['step']='raising'
        result=run(q)
        expected=['capture','lower','pass','raise','report']
        if not fault:
            assert result and actions==expected
            assert state['duna_last_pass']['trimEstimate']<q['trim']
        else:
            if fault in ('expired','replay'):expected=[]
            elif fault in ('low-power','encounter'):expected=['capture']
            else:expected=expected[:expected.index(fault)+1]
            assert not result and actions==expected,(fault,actions)
            if fault in ('capture','lower','raise'):
                assert not run(state['duna_trial']) and actions==expected
    print('PASS: one approval buys capture, Pe lowering, pass and recovery in order. Refuse replay, expiry, intervening encounters and low power')


def check_pass_measurement():
    env,state=trial_fixture()
    q=env['dunaTrialQuote'](40000)
    ship=env['SHIP']
    ship.ORBIT.ECCENTRICITY=.4
    ship.PERIAPSIS=40000
    ship.APOAPSIS=600000
    ship.ALTITUDE=55000
    ship.VERTICALSPEED=-100
    ship.PARTS=[]
    ship.AIRSPEED=1100
    ship.VELOCITY=NS(ORBIT=NS(MAG=1100))
    ship.SRFRETROGRADE=NS(FOREVECTOR=1)
    ship.FACING=NS(FOREVECTOR=1)
    env['ETA'].PERIAPSIS=150
    q['passUt']=env['TIME'].SECONDS+150
    path=iter([(49999,1100,.0001,-100),(40000,1090,.001,0),(50001,1080,0,100)])
    def wait(dt):
        ship.ALTITUDE,ship.VELOCITY.ORBIT.MAG,ship.Q,ship.VERTICALSPEED=next(path)
        env['TIME'].SECONDS+=dt
    events=[]
    env.update(fixture_wait=wait,fixture_unlock=lambda:events.append('unlock'),
               fixture_lock=events.append,VANG=lambda *_:1.25)
    code=function_body(TRIAL,'_dunaTrialPass').replace('SAS OFF.', 'SET SAS TO FALSE.').replace('SAS ON.', 'SET SAS TO TRUE.')
    code=re.sub(r'KUNIVERSE:DEBUGLOG\(.*?\)\)\.','',code,flags=re.S)
    assert execute(code,dict(env,record=q))
    data=state['duna_last_pass']
    assert data['peakQAtm']==.001 and data['minAlt']==40000 and data['peakRetroError']==1.25
    assert 19.99<data['lossDv']<20.01 and data['effectiveBeta']>0 and data['exited']
    assert math.isclose(env['dunaTrialLoss'](q,data['effectiveBeta']),data['lossAtPe'])
    assert math.isclose(data['peakQPa'],101.325)
    assert env['dunaTrialLoss'](q,0)==-1
    assert len(events)==2 and 'SRFRETROGRADE' in events[0] and events[-1]=='unlock'
    print('PASS: synthetic atmospheric crossing logs minimum altitude, maximum pressure, alignment and altitude-corrected drag loss')


def check_command():
    source=(ROOT/'cmd/dunapass.ks').read_text()
    body=function_body(source,'_cmdDunapass').replace('RUNPATH("1:/lib/boot_lib").','').replace('RUNPATH(path_).','')
    env,state=trial_fixture()
    env.update(bootPreamble=lambda:None,bootLibLoad=lambda *_:None,DUNA_HAS_TRIAL=True,
               bootArchivePath=str,bootMissionProfileId=lambda _,mid:mid,EXISTS=lambda _:True,
               bootMissionProfileIntent=lambda *_:None,applyMissionOverrides=lambda:None,
               stateRemove=lambda key:state.pop(key,None))
    def run(action,pe=40):
        execute(body,dict(env,action=action,peKm=pe,effectiveBeta=0))
        return state.get('duna_trial',{}).get('step')
    state['phase']='COAST_1HALF'
    assert run('arm')=='armed' and run('approve')=='armed'
    state['phase']='CAPTURE'
    assert run('review')=='review' and run('approve',35)=='review'
    env['TIME'].SECONDS+=301
    assert run('approve')=='review'
    assert run('review')=='review' and run('approve')=='approved'
    assert run('cancel') is None
    state['duna_trial']=Map(step='lowering')
    assert run('cancel')=='lowering' and run('review')=='lowering'
    print('PASS: arm is a review stop only, approval expires and binds altitude, cancellation never clears a committed trial')


def check_burn_guards():
    for fault in ('', 'stage-fuel', 'reserve', 'foreign', 'bad-pe', 'ike', 'late', 'abort'):
        env,state=trial_fixture()
        ship=env['SHIP']
        q=env['dunaTrialQuote'](40000)
        ship.ORBIT.ECCENTRICITY=.4
        ship.APOAPSIS=600000
        ship.STATUS='ORBITING'
        conic=NS(BODY=ship.BODY,HASNEXTPATCH=fault=='ike',ECCENTRICITY=.4,
                 APOAPSIS=600000,PERIAPSIS=25000 if fault=='bad-pe' else 40000)
        nd=NS(ORBIT=conic,DELTAV=NS(MAG=12),ETA=30 if fault=='late' else 280)
        def lower(pe):
            env['NEXTNODE']=nd
            env['HASNODE']=True
            env['ALLNODES'].append(nd)
            if fault=='foreign':env['ALLNODES'].append(NS())
            return nd
        if fault=='stage-fuel':env['STAGE'].DELTAV.VACUUM=15
        if fault=='reserve':ship.DELTAV.VACUUM=705
        if fault=='abort':env['ABORT']=True
        burns=[]
        def fire():
            burns.append(nd)
            env['HASNODE']=False
            ship.PERIAPSIS=40000
            return True
        env.update(BURN_STAGE_MANUAL_WAIT=120,BURN_STAGE_MAX_EVENTS=4,planLowerPe=lower,
                   executeManeuver=fire)
        # Simulate asynchronous changes between node creation and validation.
        def refresh(dt):
            context.update({k:env[k] for k in ('HASNODE','NEXTNODE')})
        code=function_body(TRIAL,'_dunaTrialBurn').replace('REMOVE nd.', 'fixture_remove(nd).')
        code=code.replace('PARAMETER record, kind, targetAlt.','')
        context=dict(env,record=q,kind='lower',targetAlt=40000,fixture_wait=refresh)
        ok=execute(code,context)
        assert ok==(not fault) and len(burns)==int(not fault),(fault,burns)
        assert context['BURN_STAGE_MAX_EVENTS']==4 and context['BURN_STAGE_MANUAL_WAIT']==120
        if fault=='foreign':assert len(env['ALLNODES'])==2
    print('PASS: Pe lowering keeps stage fuel, reserve and chronology checks, preserves foreign nodes and rejects a future Ike encounter')


def check_arrival_menu():
    source=(ROOT/'lib/duna_arrival.ks').read_text()
    menu=function_body(source,'_dunaArrivalChoice').split('.',1)[1]
    review=function_body(source,'dunaArrivalReview')
    for fault in ('1','2','3','4','5','timeout','late','no-link','lost-stage','changed','ike'):
        env,state=trial_fixture('ike_lander' if fault=='ike' else 'duna_lander')
        ship=env['SHIP']
        state['launch_time']=Number(10)
        env['ETA'].PERIAPSIS=800 if fault=='late' else 10000
        calls=[]
        env.update(yieldToPrompt=lambda *_:calls.append('held'),CHAR=chr)
        if fault=='no-link':env['HOMECONNECTION'].ISCONNECTED=False
        if fault=='lost-stage':env['STAGE'].DELTAV.VACUUM=0
        def preview(body,node,check=False):
            assert node==0 and body is ship.BODY
            if check:
                assert state['assist_mcc_preview']['status']=='approved'
                calls.append('recheck')
                return False
            calls.append('preview')
            if fault not in ('timeout','lost-stage'):
                legs=Items([Map(BODY='Ike'),Map(BODY='Duna')])
                if fault=='ike':legs.reverse()
                state['assist_mcc_preview']=Map(status='review',slot=3,legs=legs,expiry=5000)
            return True
        env['previewMidcourseAssist']=preview
        class Keys:
            def __init__(self):self.keys=['4'] # queued input must not fly
            HASCHAR=property(lambda self:bool(self.keys))
            def GETCHAR(self):return self.keys.pop(0)
        keys=Keys()
        env['TERMINAL']=NS(INPUT=keys)
        def wait(dt):
            env['TIME'].SECONDS+=dt
            env['ETA'].PERIAPSIS-=dt
            if not keys.keys and fault!='timeout':
                keys.keys.append(dict(changed='3',ike='4').get(fault,fault))
                if fault=='changed':ship.MASS+=.1
        env['fixture_wait']=wait
        def choose(*args):
            calls.append('menu')
            return execute(menu,dict(env,**dict(zip(('quote','offer','gravity','air','combined'),args))))
        env['_dunaArrivalChoice']=choose
        def run():return execute(review,dict(env,targetBody=ship.BODY))
        direct=fault in ('1','timeout','late','no-link','lost-stage','ike')
        assert run()==direct,(fault,calls,state)
        assert not env['HASNODE'] and 'assist_flight' not in state
        assert ('duna_trial' in state)==(fault=='3')
        if fault=='3':assert state['duna_trial']['step']=='review'
        if fault in ('2','4'):
            assert state['assist_mcc_preview']['combined']==(fault=='4') and calls[-1]=='recheck'
        if fault in ('5','changed'):assert calls[-1]=='held'
        if fault in ('timeout','ike'):assert env['TIME'].SECONDS>=1030
        if fault in ('late','no-link'):assert not calls
        if direct and calls:
            before=list(calls)
            assert run() and calls==before
    print('PASS: Duna SOI menu discards queued input, times out to direct, guards stage, time and link, and separates flyby approval from pass review')


if __name__=='__main__':
    check_profiles()
    check_physics()
    check_flight()
    check_approval()
    check_sequence()
    check_pass_measurement()
    check_command()
    check_burn_guards()
    check_arrival_menu()
