// Transfer-only SOI alarms and coast polling.

// waitForSOI — block until the ship enters the target body's sphere of influence.
//
// KSP uses a patched-conic approximation for orbital mechanics. Each body has
// a sphere of influence (SOI) — when your trajectory crosses from one body's
// SOI into another, kOS reports a different SHIP:ORBIT:BODY. This function
// polls until that transition happens.
//
// The pollInterval controls how often we check (default 5s). A shorter interval
// catches the transition faster but wastes more CPU. For most transfers this
// doesn't matter since the transition is instantaneous from the game's perspective.
GLOBAL FUNCTION ensureSoiAlarm {
    PARAMETER targetBody.
    PARAMETER soiUt.
    PARAMETER msg IS "Auto-created by waitForSOI. Fly safe.".

    IF NOT ADDONS:KAC:AVAILABLE { RETURN "". }
    IF NOT (soiUt > TIME:SECONDS AND soiUt < 1e30) { RETURN "". }
    LOCAL alarmName IS "SOI: " + targetBody:NAME.
    LOCAL fullName IS kacShipAlarmName(alarmName).

    LOCAL oldTarget IS stateGet("soi_alarm_target", "").
    LOCAL oldUt IS stateGetNum("soi_alarm_ut", 0).
    LOCAL oldId IS stateGet("soi_alarm_id", "").

    IF oldTarget = targetBody:NAME AND oldId <> ""
            AND ABS(oldUt - soiUt) < 60 {
        LOCAL alarms IS LISTALARMS("All").
        FOR a IN alarms {
            IF a:ID = oldId {
                IF a:NAME = fullName AND a:TIME > TIME:SECONDS
                        AND ABS(a:TIME - soiUt) < 60 {
                    mLog("KAC SOI alarm already set for " + targetBody:NAME
                        + " in " + ROUND(soiUt - TIME:SECONDS, 0) + "s.").
                    RETURN oldId.
                }
                DELETEALARM(oldId).
                SET oldId TO "".
            }
        }
    }

    IF oldId <> "" { DELETEALARM(oldId). }
    LOCAL alarmId IS kacEnsureAlarm(alarmName, soiUt, msg).
    stateSet("soi_alarm_target", targetBody:NAME).
    stateSet("soi_alarm_ut", soiUt).
    stateSet("soi_alarm_id", alarmId).
    mLog("STATS soi-alarm target=" + targetBody:NAME + " ut=" + soiUt
        + " eta=" + ROUND(soiUt - TIME:SECONDS, 0) + " alarm=" + alarmId).
    RETURN alarmId.
}

GLOBAL FUNCTION waitForSOI {
    PARAMETER targetBody.
    PARAMETER pollInterval IS 5.
    mLog("Waiting for SOI: " + targetBody:NAME).

    // Set a KAC alarm at the SOI transition so time warp stops automatically.
    // NEXTPATCHETA gives seconds until the next SOI boundary crossing.
    LOCAL kacAlarmId IS "".
    LOCAL soiUt IS 0.
    IF SHIP:ORBIT:HASNEXTPATCH {
        SET soiUt TO TIME:SECONDS + SHIP:ORBIT:NEXTPATCHETA.
        IF ADDONS:KAC:AVAILABLE { SET kacAlarmId TO ensureSoiAlarm(targetBody, soiUt). }
    }
    IF PHASES_HAS_SOLAR { orientForSolar(FALSE,TRUE,FALSE,soiUt). }
    LOCAL solarRef IS trySolarHoldTick(-1).
    IF soiUt > TIME:SECONDS {
        IF PHASES_HAS_SOLAR
                AND shipHasSolarPanels()
                AND solarRef <= 0 {
            mLogWarn("SOI coast: auto-warp skipped; no solar flow after orient.").
        } ELSE IF coastHealthCheck("SOI coast pre-warp") {
            LOCAL waitSeconds IS MAX(0, soiUt - TIME:SECONDS).
            IF COAST_HEALTH_CHECK > 0
                    AND waitSeconds >= COAST_AUTO_WARP_MIN * 2 {
                LOCAL midUt IS TIME:SECONDS + waitSeconds / 2.
                LOCAL healthAlarmId IS coastEnsureHealthAlarm(
                    midUt, "SOI coast health").
                mLog("SOI coast: midpoint health check in T+"
                    + ROUND(midUt - TIME:SECONDS, 0) + "s.").
                IF coastAutoWarp(midUt, "SOI coast midpoint", healthAlarmId) {
                    UNTIL TIME:SECONDS >= midUt
                            OR SHIP:ORBIT:BODY:NAME = targetBody:NAME {
                        SET solarRef TO trySolarHoldTick(solarRef).
                        WAIT MIN(pollInterval, MAX(1, midUt - TIME:SECONDS)).
                    }
                    IF healthAlarmId <> "" { DELETEALARM(healthAlarmId). }
                    IF WARP > 0 {
                        SET WARP TO 0.
                        WAIT UNTIL KUNIVERSE:TIMEWARP:ISSETTLED.
                        WAIT 1.
                    }
                    SET solarRef TO trySolarHoldTick(solarRef).
                    IF SHIP:ORBIT:BODY:NAME <> targetBody:NAME
                            AND coastHealthCheck("SOI coast midpoint") {
                        coastAutoWarp(soiUt, "SOI coast", kacAlarmId).
                    }
                }
            } ELSE {
                coastAutoWarp(soiUt, "SOI coast", kacAlarmId).
            }
        }
    }

    UNTIL SHIP:ORBIT:BODY:NAME = targetBody:NAME {
        SET solarRef TO trySolarHoldTick(solarRef).
        WAIT pollInterval.
    }

    WAIT 2.  // Let physics catch up.

    mLog("SOI entered: " + targetBody:NAME).

    // Clean up the alarm now that we've arrived.
    IF kacAlarmId <> "" {
        DELETEALARM(kacAlarmId).
    }
    FOR key IN LIST("soi_alarm_id", "soi_alarm_target", "soi_alarm_ut") {
        stateRemove(key).
    }
}
