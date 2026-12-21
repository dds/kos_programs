"""Execute parking-controller handoff source; not native MechJeb/KSP."""
from types import SimpleNamespace as NS

import check_landing_guidance as ks
from check_codebase import ROOT, function_body, mask

SOURCE=(ROOT/'lib/launch.ks').read_text()
ASCENT=(ROOT/'lib/launch_core.ks').read_text()
ks.SOURCES+='\n'+SOURCE+'\n'+ASCENT


class IncompatibleMJ:
    AVAILABLE=True

    @property
    def ASCENT(self):
        raise AssertionError('Resolving MJ:ASCENT binds unsupported StagingRules')


def fixture(mode='normal'):
    events=[]
    # Match the installed bridge: there is no top-level NODE suffix.
    mj=NS(AVAILABLE=mode!='no-addon',ASCENT=NS(ENABLED=True))
    if mode=='airless':mj=IncompatibleMJ()
    env=dict(ADDONS=NS(MJ=mj),TIME=NS(SECONDS=0),ABORT=False,HASNODE=True,
             SHIP=NS(PERIAPSIS=72700,APOAPSIS=78000),phaseShouldYield=False,
             _launchHasAtmosphere=lambda:mode!='airless',
             _isParkingOrbitStable=lambda:env['SHIP'].PERIAPSIS>70200,
             yieldToPrompt=lambda:env.update(phaseShouldYield=True))
    env['SHIP'].BODY=NS(ATM=NS(EXISTS=mode!='airless'))
    if mode!='airless':
        env['atmosphericParkingReady']=lambda:ks.call('atmosphericParkingReady',env)
    def wait(seconds):
        env['TIME'].SECONDS+=seconds
        events.append(('wait',seconds))
        if mode=='abort':env['ABORT']=True
        if mode not in ('timeout','abort') and env['TIME'].SECONDS>=2:
            mj.ASCENT.ENABLED=False
            # Emulate MJ removing its own completed circularization node.
            if mode!='foreign-node':env['HASNODE']=False
            env['SHIP'].PERIAPSIS=69900 if mode=='bad-orbit' else 77700
    def cutoff():
        if mode not in ('no-addon','airless'):
            assert not mj.ASCENT.ENABLED
        events.append(('cutoff',))
        if mode=='cutoff':env['phaseShouldYield']=True;return False
        return True
    env.update(fixture_wait=wait,thrustCutoffOk=cutoff)
    return env,events


def check_ascent_reboot():
    recovery=ks.parse(SOURCE[SOURCE.index('// ── Reboot recovery'):])
    for mode,boots,enabled,armed in (
            ('airless',32,False,False),('normal',2,True,True),
            ('normal',1,True,False),('normal',2,False,False),
            ('no-addon',2,True,False)):
        env,events=fixture(mode)
        if mode!='airless':env['ADDONS'].MJ.ASCENT.ENABLED=enabled
        env.update(stateGetNum=lambda *_:boots,armAscentStaging=lambda:events.append('armed'))
        ks.run(recovery,env)
        assert events==(['armed'] if armed else []),mode

    env,_=fixture('airless')
    env['SHIP'].BODY=NS(ATM=NS(EXISTS=False))
    env.update(LAUNCH_STAGE_LIMIT=1,bootLibAscentWatchPhase=lambda:ks.call('bootLibAscentWatchPhase',env))
    for phase,stage,armed,failed,pending in (
            ('LAUNCH',2,True,0,True),('PARK',2,True,1,True),
            ('LAUNCH',1,True,0,False),('LAUNCH',2,True,2,False),
            ('LAUNCH',2,False,0,False),('DONE',2,True,0,False)):
        env.update(stateGet=lambda *_:phase,STAGE=NS(NUMBER=stage),
                   _stagingArmed=armed,_noThrustStages=failed)
        assert ks.call('ascentStageAttemptPending',env)==pending,(phase,stage,armed,failed)
    print('PASS: airless reboot and staging avoid MJ ascent binding, respect staging limits and preserve atmospheric reboot recovery')


def check_controller_completion():
    for mode in ('normal','foreign-node','no-addon','airless'):
        env,events=fixture(mode)
        assert ks.call('_parkingControllerHandoff',env)
        assert not env['phaseShouldYield'] and events[-1]==('cutoff',)
        if mode in ('normal','foreign-node'):assert env['TIME'].SECONDS>=2
        else:assert env['TIME'].SECONDS==0
        assert env['HASNODE']==(mode!='normal')
    source=function_body(ASCENT,'phaseParking')
    assert source.index('_parkingControllerHandoff()')<source.index('nextPhase(launchSeq)')
    assert 'REMOVE' not in mask(function_body(ASCENT,'_parkingControllerHandoff')+function_body(SOURCE,'atmosphericParkingReady'))
    print('PASS: bridge without NODE waits for MJ ascent completion, verifies cutoff before advancing, preserves foreign nodes, and leaves native airless/no-addon insertion independent')


def check_controller_failure():
    for mode in ('timeout','abort','cutoff','bad-orbit'):
        env,events=fixture(mode)
        assert not ks.call('_parkingControllerHandoff',env) and env['phaseShouldYield'],mode
        assert events[-1]==('cutoff',)
        if mode in ('timeout','abort'):
            assert env['HASNODE'] and not env['ADDONS'].MJ.ASCENT.ENABLED
        if mode=='timeout':assert 120<=env['TIME'].SECONDS<120.2
    print('PASS: timeout/Abort stop native ascent before cutoff and preserve nodes; failed cutoff or degraded parking orbit cannot hand off to XING')


if __name__=='__main__':
    check_ascent_reboot()
    check_controller_completion()
    check_controller_failure()
