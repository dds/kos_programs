"""Execute landing coast/alarm source against a fake KAC store; no KSP VM."""
import math

import check_soi_alarms as soi
import check_landing_braking as braking
from check_codebase import ROOT, function_body

# The numerical fixture normally drops _landingHud* statements. Execute
# the two notice calls here so even the capped-forecast test observes them.
for name in ('_landingHudEtaNotice', '_landingHudNotice'):
    soi.ks.SOURCES = soi.ks.SOURCES.replace(name+'(', 'observe'+name+'(')


class Context(dict):
    HASKEY = dict.__contains__


def fixture():
    env, _, events, alarms, _, _ = soi.fixture()
    for name in ('_landingCoastAlarm', '_landingClearCoastAlarm'):
        env[name] = lambda *args, name=name: soi.ks.call(name, env, *args)
    return env, events, alarms


def check_minmus_coast():
    # Lander2 boot 049. A 120 s lookahead repeatedly produced a 100 s alarm.
    env, raw = braking.fixture(gravity=1765800026/60000**2, horizontal=142.3,
                               down=.67, height=11939)
    ctx = Context(raw, MAX_ACC=18.823, PLAN_ACC=3.371, BRAKE_STAGE_DV=1061,
                  RESERVE_ACC=3.371, TAGGED_RELEASED=False, downrange=62004)
    kac, events, alarms = fixture()
    notices = []
    env.update(TIME=kac['TIME'], _landingCoastAlarm=kac['_landingCoastAlarm'],
               observe_landingHudEtaNotice=lambda *args: notices.append(args),
               LANDING_ECONOMY_BRAKE=1, LANDING_STAGE_BRAKE_CREDIT=1,
               LANDING_RELEASE_AFTER_BRAKE=1,
               lmReleaseBrakeEnvelope=lambda *args: soi.ks.call('lmReleaseBrakeEnvelope', env, *args))
    def tick():
        soi.ks.call('_landingCoastTick', env, ctx)
        assert ctx['STATE'] == 'COAST' and ctx['throttle'] == 0

    for height, down in ((11939,.67), (11157,5.28), (9521,10.43)):
        ctx.update(height=height, DOWN_SPEED=down, V_SPEED=-down)
        gate = env['_landingBrakeGateInfo'](ctx)
        assert gate['V_ETA_LIMITED'] and round(gate['V_ETA']) == 120
        tick()
        assert not alarms and not notices
        env['TIME'].SECONDS += 5

    # A nearer horizontal deadline still counts even with V out of range.
    env['TERRAIN_SAFE_ALT'] = 12000
    ctx['downrange'] = gate['H_GATE'] + gate['BRAKE_LEAD'] + gate['BRAKE_BIAS'] + 90*ctx['H_SPEED']
    tick()
    first = ctx['COAST_ALARM_ID']
    deadline = alarms[first].TIME
    assert abs(deadline-env['TIME'].SECONDS-70) < .01
    env['TIME'].SECONDS += 5
    tick()
    assert alarms[first].TIME == deadline
    # Vertical ETA now resolves and moves the warning earlier.
    ctx.update(height=1500, downrange=40000)
    env['TIME'].SECONDS += 5
    tick()
    second = ctx['COAST_ALARM_ID']
    assert second != first and first not in alarms and alarms[second].TIME < deadline
    env['TIME'].SECONDS = alarms[second].TIME + 1
    kac['DELETEALARM'](second)
    tick()
    assert not alarms
    assert sum(event[0] == 'created' for event in events) == 2
    kac['_landingClearCoastAlarm'](ctx)
    tick()
    assert ctx['COAST_ALARM_ID'] in alarms  # A second coast gets its own warning.
    print('PASS: Lander2 capped forecasts stay quiet, real H/V deadlines can advance a warning, slips and expiry never restart it')


def check_mun_alignment():
    # C1 boot 023: replay the rounded H/V forecasts and the fractional
    # near-threshold estimates from the alarm rows. Keep attitude aligned
    # so an unwanted return to coast cannot hide behind the steering guard.
    env, raw = braking.fixture(horizontal=532.7, down=2.2, height=11386)
    ctx = Context(raw, HUD_NOTICE_LAST=-100, HUD_NOTICE_TEXT='')
    kac, events, alarms = fixture()
    notices = []
    gate = env['_landingBrakeGateInfo'](ctx)
    gate.update(H_NOW=False, V_NOW=False, H_SUPPRESSED=False, V_ETA_LIMITED=False)
    env.update(TIME=kac['TIME'], LANDING_ECONOMY_BRAKE=1,
               _landingCoastAlarm=kac['_landingCoastAlarm'],
               _landingBrakeGateInfo=lambda _: gate,
               _landingBrakeSteeringInfo=lambda _: dict(ALIGNED=True),
               HUDTEXT=lambda text,*_: notices.append(text),
               CEILING=lambda x: str(math.ceil(x)))
    for name in ('_landingHudEtaNotice', '_landingHudNotice', '_landingAdaptiveLogInterval'):
        key = 'observe'+name if name.startswith('_landingHud') else name
        env[key] = lambda *args, name=name: soi.ks.call(name, env, *args)

    def tick(ut, horizontal, vertical, expected):
        env['TIME'].SECONDS = ut
        gate.update(H_ETA=horizontal, V_ETA=vertical)
        state = ctx['STATE']
        soi.ks.call('_landingCoastTick' if state == 'COAST' else '_landingBrakeAlignTick', env, ctx)
        assert ctx['STATE'] == expected and ctx['throttle'] == 0, (ut, ctx)
        if state == 'COAST' and expected != state:
            kac['_landingClearCoastAlarm'](ctx)  # fixture stubs _landingSetState

    tick(6216921, 208, 22.265625, 'COAST')
    tick(6216928, 203, 20.39, 'COAST')
    tick(6216929.5, 201, 19.99, 'BRAKE_ALIGN')
    for row in ((6216932.5,200,20.0390625), (6216937.8,196,20.0390625),
                (6216942.1,192,21.38671875), (6216952,184,24),
                (6217006,139,20), (6217157,1,1.3)):
        tick(*row, 'BRAKE_ALIGN')
    gate['H_NOW'] = True
    tick(6217158.1, 0, 1.3, 'BRAKING_BURN')
    assert notices == ['Braking alignment pending.', 'Braking burn pending.'], notices
    assert not alarms and sum(e[0]=='created' for e in events) == 1

    # A genuinely deferred gate can still coast. A fresh horizontal
    # deadline gets a new warning and never counts down to zero.
    ctx['STATE'] = 'BRAKE_ALIGN'
    gate['H_NOW'] = False
    tick(6217195, 45, 50, 'COAST')
    tick(6217196, 44.42, 49, 'COAST')
    assert len(alarms) == 1 and notices[-1] == 'Braking alignment in about 25 seconds.', (notices, alarms)
    tick(6217220, 20.04, 30, 'COAST')
    tick(6217221, 20, 29, 'BRAKE_ALIGN')
    assert not alarms and notices[-1] == 'Braking alignment pending.'
    print('PASS: C1 alignment survives 20-24 s swings with one alarm, no false countdown and a fresh warning after real deferral')


def check_lifecycle():
    env, events, alarms = fixture()
    now = env['TIME'].SECONDS
    unrelated = env['ADDALARM']('Raw', now+400, 'Other craft: landing', '')
    soi_alarm = env['kacEnsureAlarm']('SOI: Minmus', now+300, '')
    ctx = Context(HAS_TARGET=True)
    update = env['_landingCoastAlarm']
    update(ctx, 90)
    first = ctx['COAST_ALARM_ID']
    assert alarms[first].TIME == now+90 and alarms[first].ACTION == 'KillWarp'
    assert alarms[first].NAME == 'RO9: Landing braking alignment'
    count = len(events)
    env['TIME'].SECONDS += 1
    update(ctx, 70)
    assert len(events) == count  # No addon scan/create on every guidance tick.
    env['TIME'].SECONDS += 4
    update(ctx, 85)
    assert ctx['COAST_ALARM_ID'] == first and len(events) == count
    env['TIME'].SECONDS += 5
    update(ctx, 50)  # 30 s shift, inside the ordinary helper's 60 s reuse band.
    second = ctx['COAST_ALARM_ID']
    assert second != first and first not in alarms
    assert alarms[second].TIME == env['TIME'].SECONDS+50
    reboot = Context(HAS_TARGET=True)
    update(reboot, 50)
    assert reboot['COAST_ALARM_ID'] == second  # Reboot reuses the owned alarm.
    env['DELETEALARM'](second)
    env['TIME'].SECONDS += 5
    update(reboot, 45)
    assert reboot['COAST_ALARM_ID'] in alarms  # Recover manual alarm deletion.
    update(reboot, 0)
    assert reboot['COAST_ALARM_ID'] == ''
    assert set(alarms) == {unrelated.ID, soi_alarm}
    env['_landingClearCoastAlarm'](reboot)
    assert set(alarms) == {unrelated.ID, soi_alarm}
    print('PASS: landing alarm creates, reuses, retimes within 60 s, survives reboot and recovers deletion; cleanup preserves SOI/other-craft alarms')


def check_fallback_and_wiring():
    env, _, alarms = fixture()
    ctx = Context(HAS_TARGET=False)
    for eta in (-1, 0, 999999, math.nan, math.inf):
        env['_landingCoastAlarm'](ctx, eta)
        assert not alarms
    env['ADDONS'].KAC.AVAILABLE = False
    env['_landingCoastAlarm'](ctx, 90)
    assert not alarms and ctx['COAST_ALARM_UNAVAILABLE']
    env['ADDONS'].KAC.AVAILABLE = True
    env['TIME'].SECONDS += 5
    env['_landingCoastAlarm'](ctx, 85)
    assert alarms[ctx['COAST_ALARM_ID']].NAME == 'RO9: Landing braking burn'
    # Actual COAST exit prefix must release its alarm before entering another track.
    source = (ROOT/'lib/landing_main.ks').read_text()
    prefix = function_body(source, '_landingSetState').split('_landingStateLog(', 1)[0]
    ctx['STATE'] = 'COAST'
    soi.ks.run(soi.ks.parse(prefix), dict(env,ctx=ctx,nextState='BRAKE_ALIGN',reason='fixture'))
    assert not alarms
    coast = function_body((ROOT/'lib/landing_coast.ks').read_text(), '_landingCoastTick')
    assert coast.index('nextBrakeEta - LANDING_BRAKE_ALIGN_LEAD') < coast.index('_landingCoastAlarm(')
    assert coast.index('_landingCoastAlarm(') < coast.index('_landingHudText(')
    main = function_body(source, 'landExecute')
    assert main.index('_landingClearCoastAlarm(ctx).') > main.index('WAIT tickRate.')
    helper = function_body(source, '_landingCoastAlarm')
    assert not any(x in helper for x in ('WAIT ', 'SET WARP', 'orientForSolar(', 'enterSolarCoast('))
    print('PASS: invalid/past ETAs create no alarm; no-KAC keeps resident guidance, recovery works; live COAST exit/finish/abort cleanup is wired without waits, solar or auto-warp')


if __name__ == '__main__':
    check_minmus_coast()
    check_mun_alignment()
    check_lifecycle()
    check_fallback_and_wiring()
