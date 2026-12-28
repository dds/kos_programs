"""Replay 4A1 controls and throttle-lock ticks. Ground contacts require KSP."""
import math
import re
from types import SimpleNamespace as NS

from check_codebase import ROOT, mask
from check_entry_landing import call
from check_runtime_contracts import KList

SOURCE=(ROOT/'cmd/rightpulse.ks').read_text()
# Stand in for the attitude product and expose the guard at lock creation.
TEST=SOURCE.replace('*initialFacing.', '.').replace(
    'LOCK THROTTLE TO _rpPower(guard).','start_lock(guard).')


def attempt(case):
    saved=dict(vehicle='4A1',phase='SURFACE_REVIEW')
    motor=NS(NAME='restock-engine-125-pug',POSITION=0,IGNITION=True,FLAMEOUT=False,
             THROTTLELOCK=False,ALLOWSHUTDOWN=True,AVAILABLETHRUST=25)
    ship=NS(STATUS='LANDED',BODY=NS(ATM=NS(EXISTS=False)),MASS=2.9,THRUST=0,
            ENGINES=KList([motor]),ROOTPART=NS(POSITION=83.6),
            MODULESNAMED=lambda _: KList([] if case=='wheel' else [1]),
            CONTROL=NS(MAINTHROTTLE=0,PILOTMAINTHROTTLE=0,PILOTROTATION=NS(MAG=0)),
            VELOCITY=NS(SURFACE=NS(MAG=.01)),ANGULARVEL=NS(MAG=0),
            FACING=NS(FOREVECTOR=83.6),UP=NS(VECTOR=0),
            RESOURCES=[NS(NAME='ElectricCharge',AMOUNT=655)])
    clock=NS(SECONDS=0)
    keys=NS(HASCHAR=False)
    events=[]
    locks=[]
    outputs=[]
    def stop():
        events.append('cutoff')
        ship.THRUST=ship.CONTROL.MAINTHROTTLE=0
        return case!='fault'
    env=dict(SHIP=ship,STAGE=NS(NUMBER=2),TIME=clock,ABORT=False,HASNODE=False,WARP=0,
             RCS=False,SAS=False,GEAR=True,CONFIG=NS(SUPPRESSAUTOPILOT=False),
             KUNIVERSE=NS(ACTIVEVESSEL=ship,TIMEWARP=NS(ISSETTLED=True)),
             TERMINAL=NS(INPUT=keys),CONSTANT=NS(RADTODEG=180/math.pi),
             STEERINGMANAGER=NS(MAXSTOPPINGTIME=2),RUNPATH=lambda *_:None,
             BOOT_LIB_RAN=KList([] if case=='library' else ['thrust_cutoff']),
             bootLibLoad=lambda _:None,action=case if case in ('check','typo') else 'pulse',
             stateGet=saved.get,VANG=lambda a,b:abs(a-b),ROTATEFROMTO=lambda a,b:1,
             start_lock=locks.append,thrustCutoffOk=stop,
             fixture_lock=events.append,fixture_unlock=lambda:events.append('release'))
    for name in ('_rpControl','_rpRest','_rpTilt','_rpPower'):
        env[name]=lambda *args,name=name:call(TEST,name,env,*args)
    if case=='battery':ship.RESOURCES[0].AMOUNT=1
    if case=='misaligned':ship.ROOTPART.POSITION=10
    if case=='down':ship.FACING.FOREVECTOR=ship.ROOTPART.POSITION=91
    if case=='pending':saved['burn_pending']='true'
    if case=='hop':saved['hop_route_active']=True
    if case=='phase':saved['phase']='HOP'
    if case=='stage':ship.ENGINES.append(motor)
    if case=='inactive':motor.IGNITION=False
    if case=='fixed':motor.THROTTLELOCK=True
    if case=='sas':env['SAS']=True
    if case=='wrong':motor.NAME='booster'
    def wait(dt):
        clock.SECONDS+=dt or .02
        if not locks:
            if case=='preload':ship.FACING.FOREVECTOR=80
            if case=='cancel':keys.HASCHAR=True
        elif 'cutoff' not in events:
            if outputs:
                if case=='abort':env['ABORT']=True
                if case=='key':keys.HASCHAR=True
                if case=='pilot':ship.CONTROL.PILOTROTATION.MAG=.25
                if case=='slide':ship.VELOCITY.SURFACE.MAG=.46
                if case=='spin':ship.ANGULARVEL.MAG=.19
                if case=='air':ship.STATUS='FLYING'
                if case=='worse':ship.FACING.FOREVECTOR+=1
                if case=='lift':ship.FACING.FOREVECTOR-=4
            power=env['_rpPower'](locks[0])
            outputs.append(power)
            ship.THRUST=power*25
            ship.CONTROL.MAINTHROTTLE=power
    env['fixture_wait']=wait
    call(TEST,'_cmdRightpulse',env)
    assert env['STEERINGMANAGER'].MAXSTOPPINGTIME==2
    if case in ('cancel','preload'):
        assert not locks and events==['LOCK STEERING TO aim','release']
    elif case in ('time','abort','key','pilot','slide','spin','air','worse','lift','fault'):
        assert len(locks)==1 and events==['LOCK STEERING TO aim','LOCK THROTTLE TO 0','cutoff','release']
        assert 0<sum(outputs)*25/ship.MASS*.02<=.40001 and ship.THRUST==0
        if case not in ('time','fault'):
            assert len(outputs)==2 and outputs[-1]==0
            ship.STATUS='LANDED'
            ship.VELOCITY.SURFACE.MAG=ship.ANGULARVEL.MAG=ship.CONTROL.PILOTROTATION.MAG=0
            ship.FACING.FOREVECTOR=83.6
            env['ABORT']=keys.HASCHAR=False
            assert env['_rpPower'](locks[0])==0
        if case=='fault':assert clock.SECONDS<1.3
    else:
        assert not events and not locks and clock.SECONDS==0,case


if __name__=='__main__':
    assert not re.search(r'\b(?:STAGE\s*\.|ACTIVATE|DECOUPLE|REBOOT|stateSet|stateRemove|SET SHIP:)',mask(SOURCE),re.I)
    for case in ('check','typo','wheel','battery','misaligned','down','pending','hop','phase','stage',
                 'inactive','fixed','sas','wrong','library','cancel','preload','time','abort','key',
                 'pilot','slide','spin','air','worse','lift','fault'):
        attempt(case)
    print('PASS: Pug pulse preconditions, one-shot cutoff, pilot override and motion limits')
