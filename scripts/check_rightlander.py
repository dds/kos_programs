"""Replay attitude telemetry through the standalone wheel recovery command."""
import math
import re
from types import SimpleNamespace as NS

from check_codebase import ROOT, mask
from check_entry_landing import call

SOURCE = (ROOT/'cmd/rightlander.ks').read_text()


def attempt(case):
    saved = dict(phase='SURFACE_REVIEW')
    ship = NS(STATUS='LANDED', BODY=NS(ATM=NS(EXISTS=False)),
              THRUST=0, CONTROL=NS(MAINTHROTTLE=0, PILOTMAINTHROTTLE=0, PILOTROTATION=NS(MAG=0)),
              VELOCITY=NS(SURFACE=NS(MAG=.01)), ANGULARVEL=NS(MAG=0),
              FACING=NS(FOREVECTOR=82), UP=NS(VECTOR=0),
              RESOURCES=[NS(NAME='ElectricCharge', AMOUNT=655)],
              PARTS=[NS(HASMODULE=lambda name:name=='ModuleReactionWheel')])
    clock = NS(SECONDS=0)
    keys = NS(HASCHAR=False)
    events = []
    env = dict(STAGE=NS(NUMBER=2),SHIP=ship,TIME=clock, ABORT=False,HASNODE=False,WARP=0,RCS=False,SAS=False,GEAR=True,
               KUNIVERSE=NS(ACTIVEVESSEL=ship,TIMEWARP=NS(ISSETTLED=True)),
               TERMINAL=NS(INPUT=keys), CONSTANT=NS(RADTODEG=180/math.pi),
               STEERINGMANAGER=NS(MAXSTOPPINGTIME=2), RUNONCEPATH=lambda *_:None,
               stateGet=saved.get, VANG=lambda a,b:abs(a-b), ROTATEFROMTO=lambda a,b:1,
               fixture_lock=events.append,fixture_unlock=lambda:events.append('release'))
    # Replace only the attitude product. The simulated angles come from wait().
    source = SOURCE.replace('*initialFacing.', '.')
    for name in ('_rlIdle','_rlTilt','_rlRest'):
        env[name]=lambda *args,name=name:call(source,name,env,*args)
    if case=='power':ship.RESOURCES[0].AMOUNT=1
    if case=='wheel':ship.PARTS=[]
    if case=='upright':ship.FACING.FOREVECTOR=1
    if case=='pending':saved['burn_pending']='true'
    if case=='moving':ship.VELOCITY.SURFACE.MAG=.7
    if case=='throttle':ship.CONTROL.PILOTMAINTHROTTLE=.1
    if case=='gear':env['GEAR']=False
    if case=='rcs':env['RCS']=True
    if case=='phase':saved['phase']='HOP'
    def wait(dt):
        clock.SECONDS+=dt
        if case=='key':keys.HASCHAR=True
        if case=='pilot':ship.CONTROL.PILOTROTATION.MAG=.2
        if case=='speed':ship.ANGULARVEL.MAG=.8
        if case=='wrong-way':ship.FACING.FOREVECTOR=94
        if case=='slow':ship.FACING.FOREVECTOR-=dt
        if case in ('lift','fall'):
            ship.FACING.FOREVECTOR=max(1,82-clock.SECONDS*18)
            if case=='fall' and 'release' in events:ship.FACING.FOREVECTOR=10
    env['fixture_wait']=wait
    call(source,'_cmdRightlander',env)
    assert env['STEERINGMANAGER'].MAXSTOPPINGTIME==2
    return events,clock.SECONDS


if __name__=='__main__':
    assert not re.search(r'\b(?:STAGE\s*\.|LOCK THROTTLE|SET SHIP:|stateSet|stateRemove|REBOOT|ACTIVATE|DECOUPLE)',mask(SOURCE),re.I)
    for case in ('power','wheel','upright','pending','moving','throttle','gear','rcs','phase'):
        assert attempt(case)==([],0),case
    for case in ('lift','fall','key','pilot','speed','wrong-way','stall','slow'):
        events,elapsed=attempt(case)
        assert events[0]=='LOCK STEERING TO aim' and events[-1]=='release'
        assert ('LOCK STEERING TO "kill"' in events)==(case in ('speed','wrong-way'))
        if case=='lift':assert 7<elapsed<8
        if case=='fall':assert 5<elapsed<6
        if case in ('key','pilot'):assert elapsed<.2
        if case=='slow':assert 15<=elapsed<15.2
        if case=='stall':assert 2<=elapsed<2.2
    print('PASS: standalone wheel recovery refuses unsafe starts and releases on stall, motion, timeout, pilot input and settling')
