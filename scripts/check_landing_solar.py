"""Exercise flight roll and panel readout code with independent attitude geometry."""
import math
import re
from types import SimpleNamespace as NS

import numpy as np

from check_codebase import ROOT, closure, dependency_tables, function_body, mask
from check_deorbit_geometry import Vec, dot, exclude
from check_espoir_fleet import Items, Number, Text
from check_relay_constellation import Record, invoke
from check_solar_steering import Direction, angle, rotation

TERMINAL = (ROOT/'lib/landing_terminal.ks').read_text()
MAIN = (ROOT/'lib/landing_main.ks').read_text()
READOUT = (ROOT/'lib/solar_readout.ks').read_text()


def look(forward, top):
    z = forward.NORMALIZED
    y = exclude(z,top).NORMALIZED
    return Direction(np.column_stack((np.cross(y,z),y,z)))


def fixture():
    saved = dict(solar_axis=Items(map(Number,(1,0,0))),solar_axis_peak=1,solar_axis_distance=1e10,
                 solar_axis_panels=1,solar_axis_scaled=1)
    module = NS(fields={'energy flow':.5})
    module.HASFIELD = module.fields.__contains__
    module.GETFIELD = module.fields.__getitem__
    scans=[]; events=[]
    panel = NS(HASMODULE=lambda name:scans.append(name) or True,GETMODULE=lambda _:module)
    ship = NS(PARTS=[panel],FACING=Direction(np.eye(3)),STATUS='SUB_ORBITAL')
    ctx = Record(dict(STATE='APPROACH',UP_VEC=Vec((0,0,1)),DISCARD_PENDING=False,STAGE_UNTIL=0,
               SOLAR_AXIS=Vec((0,0,0)),SOLAR_STAGE=-1,SOLAR_SAMPLED=False,SOLAR_TOP=Vec((0,0,0)),
               H_SPEED=0,height=20,TARGET_THROTTLE=.42).items())
    env = dict(SHIP=ship,SUN=NS(POSITION=Vec((0,1e10,0))),STAGE=NS(NUMBER=2),TIME=NS(SECONDS=5),
               V=lambda *args:Vec(args),LIST=Items,LEXICON=lambda *xs:Record(zip(xs[::2],xs[1::2])),
               stateGet=saved.get,stateGetNum=saved.get,fixture_text=Text,ROUND=round,ABS=abs,MAX=max,MIN=min,
               COS=lambda x:math.cos(math.radians(x)),SIN=lambda x:math.sin(math.radians(x)),
               ARCTAN2=lambda y,x:math.degrees(math.atan2(y,x)),VXCL=exclude,VDOT=dot,VANG=angle,
               LOOKDIRUP=look,UPRIGHT_ALT=3,LANDING_FINAL_HOVER_ALT=15,LANDING_FINAL_HOVER_HSPEED=.3,
               _landingBottomRadar=lambda:ctx['height'],shipPowerFraction=lambda:.5,
               landingDiagnosticRecord=lambda c,row:events.append(row))
    for name in ('solarPanelInfo','solarCacheReference','shipSolarFlow','_landingSolarAxis',
                 '_landingSolarRollSteering','_landingSolarSample'):
        source=TERMINAL if name.startswith('_landing') else READOUT
        env[name]=lambda *args,name=name,source=source:invoke(source,name,env,*args)
    return env,ctx,saved,ship,events,scans,module


def check_roll_geometry():
    rng=np.random.default_rng(6237)
    for stage in ('COAST','BRAKE_ALIGN','BRAKING_BURN','APPROACH','TARGET_REFINE','HOVER_REFINE','VERTICAL_DESCENT'):
        for values in ((1,0,0),(-1,0,0),(0,-1,0),(.36,-.48,.8),(.6,.8,0)):
            env,c,saved,ship,_,scans,_=fixture()
            c['STATE']=stage
            saved['solar_axis']=Items(map(Number,values))
            ship.FACING=rotation(rng.normal(size=3),rng.uniform(-math.pi,math.pi))
            fwd=ship.FACING.FOREVECTOR
            sun=Vec(rng.normal(size=3)).NORMALIZED
            env['SUN'].POSITION=sun*1e10
            assert exclude(fwd,sun).MAG>.1
            for _ in range(14):
                target=env['_landingSolarRollSteering'](c,fwd)
                assert angle(target.FOREVECTOR,fwd)<1e-5
                assert angle(ship.FACING.TOPVECTOR,target.TOPVECTOR)<=15.00001
                ship.FACING=target
            # Maximum over all possible rolls for a fixed thrust axis.
            axis=Vec(values)
            best=axis.Z*dot(fwd,sun)+math.hypot(axis.X,axis.Y)*exclude(fwd,sun).MAG
            assert abs(dot(target*axis,sun)-best)<1e-8
            assert len(scans)==1 and c['TARGET_THROTTLE']==.42
    print('PASS: 35 landing attitudes preserve thrust and converge to the best roll with one panel check per stage')


def check_fallbacks():
    env,c,saved,ship,events,scans,_=fixture()
    fwd=ship.FACING.FOREVECTOR
    roll=lambda:env['_landingSolarRollSteering'](c,fwd)
    for axis in (Items(),Items([Text('bad'),Number(0),Number(1)]),Items(map(Number,(0,0,0)))):
        saved['solar_axis']=axis
        assert env['_landingSolarAxis']().MAG==0
    saved['solar_axis']=Items(map(Number,(0,0,1)))
    assert angle(roll().TOPVECTOR,ship.FACING.TOPVECTOR)<1e-5 and c['SOLAR_MODE']=='hold'
    saved['solar_axis']=Items(map(Number,(1,0,0)))
    env['STAGE'].NUMBER-=1
    env['SUN'].POSITION=fwd*1e10
    assert c['SOLAR_STAGE']==2 and angle(roll().TOPVECTOR,ship.FACING.TOPVECTOR)<1e-5
    env['SUN'].POSITION=Vec((1e10,0,0))
    ship.PARTS.clear()
    env['STAGE'].NUMBER-=1
    assert np.allclose(roll(),fwd) and c['SOLAR_AXIS'].MAG==0
    c['STATE']='VERTICAL_DESCENT'
    roll()
    assert c['SOLAR_MODE']=='top'
    c.update(height=2,H_SPEED=1)
    assert c['SOLAR_TOP'].MAG==0 and np.allclose(roll(),fwd)
    c['H_SPEED']=0
    held=roll()
    ship.STATUS='LANDED'
    ship.FACING=rotation(fwd,.5)*ship.FACING
    assert angle(roll().TOPVECTOR,held.TOPVECTOR)<1e-5
    env,c,_,ship,_,scans,_=fixture()
    for guard in (dict(STATE='COAST_MCC'),dict(STATE='COAST',STAGE_UNTIL=6),
                  dict(STAGE_UNTIL=0,DISCARD_PENDING=True)):
        c.update(guard)
        assert roll() is fwd
    c['DISCARD_PENDING']=False
    assert np.allclose(env['_landingSolarRollSteering'](c,Vec((1,0,0))),[1,0,0])
    assert not scans
    print('PASS: changed panels, bad cache, axial geometry, stage transition, drift, alignment and contact guards')


def check_trace():
    for fields,ok in (({'energy flow':.5},True),({'energy flow':0},False),({'sun exposure':1},False),({},False)):
        env,c,_,ship,events,_,module=fixture()
        module.fields.clear();module.fields.update(fields)
        env['_landingSolarRollSteering'](c,ship.FACING.FOREVECTOR)
        c['height']=21
        env['_landingSolarSample'](c)
        assert not events
        c['height']=20
        env['_landingSolarSample'](c)
        env['_landingSolarSample'](c)
        assert len(events)==1 and 'generationVerified='+str(ok) in events[0],events
    libs,_,_=dependency_tables((ROOT/'lib/dependencies.ks').read_text())
    live=closure(['landing_main'],libs)
    assert {'solar_readout','power'}<=live and not {'solar','solar_diagnostics'}&live
    assert '_landingSolarRollSteering(ctx,steeringVec)' in function_body(MAIN,'_landingSetSteering')
    for name in ('_landingSolarRollSteering','_landingSolarSample','_landingSolarAxis'):
        assert not re.search(r'\b(WAIT|LOCK|LOG|orientForSolar|stateSet|_landingSetThrottle)\b',
                             mask(function_body(TERMINAL,name)))
    print('PASS: energy generation distinguished from exposure, zero and unavailable fields without search, waits or I/O')


if __name__=='__main__':
    check_roll_geometry()
    check_fallbacks()
    check_trace()
