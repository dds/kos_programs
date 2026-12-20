"""Shared bounded lateral braking: source/3D staged physics, not a native flight."""
import math
from functools import lru_cache
from types import SimpleNamespace as NS

from check_landing_prediction import environment,recorded_stack,Vec,independent_inertial_capture
from check_landing_braking import fixture,call
from check_codebase import ROOT,function_body
from check_runtime_contracts import KList


def check_thrust_bounds():
    env,_=fixture()
    up=Vec((0,0,1))
    for hs in (0,1,18,18.01,25,120,541):
        for error in (-1e6,-2000,0,1200,1e6):
            for acc in (2.45,40.):
                vel=Vec((hs,0,0));offset=Vec((12000,error,1000))
                base=call('lmEconomyBrakeThrust',env,vel,-38,-28,up,acc,1.63)
                thrust=call('lmBrakeLateralThrust',env,base,vel,offset,up,acc,1.63)
                assert abs(thrust[2]-base[2])<1e-10
                assert abs(thrust.MAG-base.MAG)<1e-10
                assert thrust.MAG<=acc+1e-9 and thrust[2]>=0
                assert thrust[0]<=1e-10
                if hs>18:
                    assert abs(thrust[1])<=-thrust[0]*math.tan(math.radians(15))+1e-9
                    assert thrust[1]*error>=0
                else:assert (thrust-base).MAG<1e-10
    print('PASS: lateral steering preserves vertical thrust and total magnitude across both stages, never accelerates along travel or exceeds15deg; low-speed handoff and zero-error command are unchanged')


@lru_cache(maxsize=None)
def recorded():
    env=environment();env['LANDING_POWERED_LEAD']=1
    pos=Vec((208461.,0,0));vel=Vec((-38.3,0,541.));stack=recorded_stack()
    baseline=env['landingPredictBrake'](pos,vel,stack,4113.1358,.5)
    assert baseline['VALID']
    return pos,vel,stack,baseline


@lru_cache(maxsize=None)
def run_case(error):
    env=environment();env['LANDING_POWERED_LEAD']=1
    pos,vel,stack,baseline=recorded()
    target=(baseline['POSITION'].NORMALIZED*204113.1358+Vec((0,error,0))).NORMALIZED*204113.1358
    result=env['landingPredictBrake'](pos,vel,stack,4113.1358,.5,target)
    assert result['VALID'],result
    old=(baseline['POSITION'].NORMALIZED-target.NORMALIZED).MAG*200000
    miss=(result['POSITION'].NORMALIZED-target.NORMALIZED).MAG*200000
    assert miss<300 and result['HS']<=1 and result['HEIGHT']>3
    assert result['STAGES_USED']==2 and result['IMPULSE']-baseline['IMPULSE']<15
    if error:assert miss<old/4
    else:assert miss<50
    print('PASS: staged Mun lateral%+dm -> %.1fm capture miss (unguided%.1fm), extra impulse%.2fm/s; no hover, two permitted engines only' %
          (error,miss,old,result['IMPULSE']-baseline['IMPULSE']))
    return env,pos,vel,stack,target,result


def check_live_predictor_and_attitude():
    env,ctx=fixture(gravity=1.63,horizontal=541,down=38.3,height=4348)
    predict=environment();predict['LANDING_POWERED_LEAD']=1
    pos,vel,stack,_=recorded()
    target=Vec((204000.,1200.,14000.)).NORMALIZED*204113.1358
    effective=65138397520.7807/pos.MAG**2-541**2/pos.MAG
    env.update(LANDING_POWERED_LEAD=1,LANDING_ECONOMY_BRAKE=1,
               LATLNG=lambda *_:NS(ALTITUDEPOSITION=lambda _:target),
               _landingBurnHeight=lambda _:pos.MAG-204113.1358)
    ctx.update(POSITION=pos,UP_VEC=pos.NORMALIZED,H_VEL=Vec((0,0,541.)),
               MAX_ACC=stack['STAGES'][0]['THRUST']/stack['MASS'],PLAN_ACC=stack['RESERVE_ACC'],
               BRAKE_GRAV=65138397520.7807/200000**2,GRAV=effective)
    info=call('_landingBrakeSteeringInfo',env,ctx)
    env['SHIP'].FACING.FOREVECTOR=ctx['steering']
    info=call('_landingBrakeSteeringInfo',env,ctx)
    command=predict['_landingPredictionCommand'](pos,vel,ctx['MAX_ACC'],ctx['PLAN_ACC'],4113.1358,target)
    actual=ctx['steering']*ctx['MAX_ACC']*info['THROTTLE']
    assert info['LATERAL'] and info['LATERAL_MISS']>1000 and 0<info['LATERAL_YAW']<=15.0001
    assert (actual-command).MAG<1e-8
    env['SHIP'].FACING.FOREVECTOR=-ctx['steering']
    assert call('_landingBrakeSteeringInfo',env,ctx)['THROTTLE']==0
    for blocked in ('flexible','no-target','divert','legacy'):
        env['LANDING_FLEXIBLE_SITE']=int(blocked=='flexible')
        env['LANDING_POWERED_LEAD']=int(blocked!='legacy')
        ctx.update(HAS_TARGET=blocked!='no-target',DIVERT_PENDING=blocked=='divert')
        assert not call('_landingBrakeSteeringInfo',env,ctx)['LATERAL']
    print('PASS: flight and predictor return identical guided thrust; actual-facing cutoff still blocks wrong attitude and flexible/blind/divert/legacy paths retain their control law')


def check_independent_guided_physics():
    env,pos,vel,stack,target,predicted=run_case(1200)
    reference,seconds,mass=independent_inertial_capture(env,stack,pos,vel,dt=.5,target=target)
    assert (predicted['POSITION']-reference).MAG<120
    assert abs(predicted['SECONDS']-seconds)<3 and abs(predicted['MASS']-mass)<.003
    coarse=env['landingPredictBrake'](pos,vel,stack,4113.1358,1.,target)
    assert coarse['VALID'] and (coarse['POSITION']-predicted['POSITION']).MAG<50
    lead=function_body((ROOT/'lib/landing_deorbit_lead.ks').read_text(),'landingDeorbitLeadPolicy')
    assert 'stack,elevation,1,targetPosition,hullClearance)' in lead
    assert lead.index('LOCAL targetPosition')<lead.index('landingPredictBrake(')
    print('PASS: guided rotating-frame midpoint capture matches independent inertial RK4/mass/staging physics within120m; half-step convergence and target wiring are checked')


def check_minmus_flats():
    env=environment();env['LANDING_POWERED_LEAD']=1
    world=env['SHIP'].BODY
    world.RADIUS=60000;world.MU=1.7658e9;world.ROTATIONPERIOD=40400
    pos=Vec((66000,0,0));vel=Vec((-25.,0,160.))
    stack=dict(VALID=True,MASS=1.,RESERVE_ACC=2.,STAGES=KList([
        dict(THRUST=2.,EXHAUST=290*9.80665,FUEL=.3,DROP=0.)]))
    original=env['landingPredictBrake'](pos,vel,stack,0,.5)
    assert original['VALID']
    target=(original['POSITION'].NORMALIZED*60000+Vec((0,1200,0))).NORMALIZED*60000
    guided=env['landingPredictBrake'](pos,vel,stack,0,.5,target)
    assert guided['VALID'] and guided['STAGES_USED']==1
    miss=(guided['POSITION'].NORMALIZED-target.NORMALIZED).MAG*60000
    assert miss<50 and guided['IMPULSE']-original['IMPULSE']<10
    print('PASS: rotating Minmus single-stage/sea-level Flats case corrects1.2km to%.1fm without inventing transfer fuel or skipping guidance at zero terrain elevation' % miss)



def check_flare():
    from check_espoir_fleet import profile
    env=environment()
    env.update(profile('mun_lander_return'))
    # C1.1 boot 019. The 54 m TR cross error is a proxy for the missing
    # geometric cross component. Test both signs and a larger displacement.
    pos=Vec((205463.,0,0));vel=Vec((-118.3,0,11.9))
    up=pos.NORMALIZED
    acc=8/2.03646
    body=env['SHIP'].BODY
    g=body.MU/pos.MAG**2-11.9**2/pos.MAG
    live,ctx=fixture(gravity=g,twr=acc/g,horizontal=11.9,down=118.3,height=4666.)
    live.update(profile('mun_lander_return'))
    ctx.update(POSITION=pos,UP_VEC=up,H_VEL=Vec((0,0,11.9)),STATE='BRAKING_BURN',
               TAGGED_RELEASED=True,DIVERT_SEARCH=dict(EXHAUSTED=False),TARGET_ELEVATION=797.,BRAKE_GRAV=body.MU/body.RADIUS**2)
    def site(y):return Vec((200797.,y,464.)).NORMALIZED*200797.
    target=site(54)
    live['LATLNG']=lambda *_:NS(ALTITUDEPOSITION=lambda _:target)
    live['SHIP'].FACING.FOREVECTOR=up
    info=live['_landingBrakeSteeringInfo'](ctx)
    expected=env['_landingPredictionCommand'](pos,vel,acc,acc,797,target,True)
    baseline=env['_landingPredictionCommand'](pos,vel,acc,acc,797,target,False)
    actual=ctx['steering']*(info['THROTTLE']*acc)
    assert info['LATERAL'] and (actual-expected).MAG<1e-8 and expected[1]>0
    assert abs(expected[0]-baseline[0])<1e-10 and expected[2]>baseline[2]
    live['SHIP'].FACING.FOREVECTOR=-ctx['steering']
    assert live['_landingBrakeSteeringInfo'](ctx)['THROTTLE']==0
    for key,val in [('TAGGED_RELEASED',False),('HAS_TARGET',False),('DIVERT_PENDING',True)]:
        ctx[key]=val
        assert not live['_landingBrakeSteeringInfo'](ctx)['LATERAL']
        ctx[key]=not val
    for speed in (0,2,11.9,18):
        for available in (1.5,1.7,2.5,4,15):
            for side in (-5000,-54,0,54,5000):
                h=Vec((0,0,speed))
                base=env['lmBrakeThrust'](h,-118.3,-30,up,available,g)
                guided=env['lmFlareThrust'](base,h,site(side)-pos,up,available,g,4666,118.3)
                assert abs(guided[0]-base[0])<1e-10
                if available<=g:
                    assert (guided-base).MAG==0
                    continue
                assert guided.MAG<=available+1e-9 and guided[1]*side>=0
                assert math.hypot(*guided[1:])<=guided[0]*math.tan(math.radians(10))+1e-9
                if speed==0 and side:assert guided[1]*side>0
    for height,down,base in ((90,120,up*3),(500,0,up*2),(500,50,up*acc),(500,50,up*g)):
        result=env['lmFlareThrust'](base,up*0,target-pos,up,acc,g,height,down)
        assert (result-base).MAG<1e-10
    print('PASS: second-burn flight and prediction agree, preserving upward acceleration, thrust saturation and alignment cutoff')


def check_c11_replay():
    from check_espoir_fleet import profile
    env=environment()
    env.update(profile('mun_lander_return'))
    omega=env['landingRotationVector']()
    def replay(side,guided,lag):
        target=Vec((200797.,side,464.)).NORMALIZED*200797.
        pos=Vec((205463.,0,0));vel=Vec((-118.3,0,11.9))
        mass=2.03646
        facing=pos.NORMALIZED
        dt=.2
        for i in range(450):
            up=pos.NORMALIZED
            height=pos.MAG-200797
            vs=float(vel@up)
            hs=(vel-up*vs).MAG
            assert height>100 and vs<0
            if height<=1000 and hs<=1 and abs(vs+env['lmDescentSpeed'](height,2,3,30))<=5:
                return (up-target.NORMALIZED).MAG*200000, i*dt, 2843.93*math.log(2.03646/mass)
            command=env['_landingPredictionCommand'](pos,vel,8/mass,8/mass,797,target,guided)
            if command.MAG>0:
                gain=dt/(lag+dt)
                facing=(facing*(1-gain)+command.NORMALIZED*gain).NORMALIZED
                if facing@command.NORMALIZED<math.cos(math.radians(15)):command=command*0
                else:command=facing*command.MAG
            a=command+env['_landingPredictionGravity'](pos,vel,omega)
            pos=pos+vel*dt+a*(dt**2/2)
            vel=vel+a*dt
            mass-=mass*command.MAG*dt/2843.93
        raise AssertionError('no safe capture')
    old=replay(54,False,0)
    new=replay(54,True,0)
    assert 130<old[0]<170 and new[0]<10 and new[1]<=old[1]+2 and new[2]<old[2]+3,(old,new)
    for side in (-100,54,100):
        delayed=replay(side,True,.5)
        assert delayed[0]<20 and delayed[2]<old[2]+5,delayed
    print('PASS: C1.1 approximate rotating Mun flare %.1fm -> %.1fm, %.1f -> %.1fm/s impulse, delayed steering <20m' %
        (old[0],new[0],old[2],new[2]))

if __name__=='__main__':
    check_flare()
    check_c11_replay()
    check_thrust_bounds()
    check_live_predictor_and_attitude()
    for cross in (0,1200,2000,-2000):run_case(cross)
    check_independent_guided_physics()
    check_minmus_flats()
