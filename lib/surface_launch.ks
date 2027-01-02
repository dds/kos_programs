// Airless liftoff only. Never activate an engine or touch a later stage.
@LAZYGLOBAL OFF.

LOCAL FUNCTION _surfaceLaunchIdle {
    RETURN NOT ABORT AND NOT HASNODE AND WARP = 0 AND SHIP = KUNIVERSE:ACTIVEVESSEL
        AND NOT SHIP:BODY:ATM:EXISTS AND (SHIP:STATUS = "LANDED" OR SHIP:STATUS = "PRELAUNCH")
        AND SHIP:VELOCITY:SURFACE:MAG <= 0.5 AND SHIP:THRUST >= 0 AND SHIP:THRUST <= 0.001
        AND SHIP:CONTROL:MAINTHROTTLE <= 0 AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0
        AND stateGet("engine_thrust_restore",LIST()):LENGTH = 0.
}

GLOBAL FUNCTION surfaceLaunchLimits {
    IF NOT _surfaceLaunchIdle() { RETURN FALSE. }
    LOCAL changed IS FALSE.
    FOR eng IN SHIP:ENGINES {
        IF eng:IGNITION AND NOT eng:FLAMEOUT AND NOT eng:THROTTLELOCK AND NOT eng:MULTIMODE
                AND eng:THRUSTLIMIT <> 100 {
            SET eng:THRUSTLIMIT TO 100.
            SET changed TO TRUE.
        }
    }
    IF changed {
        SHIP:DELTAV:FORCECALC().
        WAIT 0.1.
    }
    FOR eng IN SHIP:ENGINES {
        IF eng:IGNITION AND NOT eng:FLAMEOUT AND NOT eng:THROTTLELOCK AND NOT eng:MULTIMODE
                AND eng:THRUSTLIMIT <> 100 { RETURN FALSE. }
    }
    RETURN _surfaceLaunchIdle().
}

GLOBAL FUNCTION surfaceLaunchWatch {
    RETURN LEXICON("FAULT","","UNTIL_UT",TIME:SECONDS+2,"THRUST",0).
}

// The physics lock can stop a stale command even while the main loop is
// waiting for a prediction. A trip stays latched until physical cutoff.
GLOBAL FUNCTION surfaceLaunchFailed {
    PARAMETER watch.
    IF watch["FAULT"] <> "" { RETURN TRUE. }
    IF ABORT { SET watch["FAULT"] TO "operator abort". RETURN TRUE. }
    IF SHIP:STATUS = "LANDED" OR SHIP:STATUS = "PRELAUNCH" {
        IF TIME:SECONDS >= watch["UNTIL_UT"] { SET watch["FAULT"] TO "no-liftoff". RETURN TRUE. }
        IF VANG(SHIP:FACING:FOREVECTOR,SHIP:UP:VECTOR) >= 12 {
            SET watch["FAULT"] TO "ground-tilt". RETURN TRUE.
        }
        SET watch["THRUST"] TO SHIP:THRUST.
    }
    RETURN FALSE.
}

GLOBAL FUNCTION surfaceLaunchThrottle {
    PARAMETER command.
    PARAMETER watch.
    IF surfaceLaunchFailed(watch) { RETURN 0. }
    RETURN command.
}
