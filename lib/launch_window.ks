// ============================================================
// launch_window.ks — Shared plane timing (0:/lib/launch_window.ks)
// Only geometry and final liftoff timing; PRELAUNCH owns planning/UI.
// ============================================================

@LAZYGLOBAL OFF.

// Seconds before the geometric plane crossing to lift off. Calibrate
// per vehicle from PARK telemetry; never include reboot/loading time.
GLOBAL PRELAUNCH_PLANE_LEAD IS 0.
GLOBAL LAUNCH_PLANE_LEAD IS -1.
GLOBAL LAUNCH_WINDOW_TOLERANCE IS 2.

GLOBAL FUNCTION _vesselNamed {
    PARAMETER nm.
    LOCAL vs IS LIST().
    LIST TARGETS IN vs.
    LOCAL found IS 0.
    FOR tv IN vs {
        IF tv:NAME = nm AND tv <> SHIP {
            IF found <> 0 { RETURN 0. }
            SET found TO tv.
        }
    }
    RETURN found.
}

// Surface-only profiles must never launch from a pad, replay a landing
// route, or stage through a dock/return stack. Recheck after the long wait.
GLOBAL FUNCTION surfaceRdvReady {
    PARAMETER atLiftoff IS FALSE, peerName IS "".
    IF peerName = "" { SET peerName TO RENDEZVOUS_TARGET. }
    IF SHIP:STATUS <> "LANDED" OR SHIP:BODY:ATM:EXISTS OR SHIP:BODY:NAME:TOUPPER <> TARGET_
            OR SHIP <> KUNIVERSE:ACTIVEVESSEL OR WARP <> 0 OR NOT KUNIVERSE:TIMEWARP:ISSETTLED
            OR ABORT OR HASNODE OR RCS OR SHIP:VELOCITY:SURFACE:MAG > 0.5 OR SHIP:THRUST > 0.001
            OR SHIP:CONTROL:MAINTHROTTLE > 0 OR SHIP:CONTROL:PILOTMAINTHROTTLE > 0
            OR stateGet("burn_pending","false") = "true" OR stateGet("burn_started","false") = "true"
            OR stateGet("deorbit_burn_started","false") = "true"
            OR stateGet("hop_route_active",FALSE) OR stateGet("rendezvous_active",FALSE) {
        mLogError("Surface rendezvous requires settled contact on "+TARGET_+" at 1x, RCS off, no node, hop or interrupted burn.").
        RETURN FALSE.
    }
    LOCAL peer IS _vesselNamed(peerName).
    IF peer = 0 OR peer:BODY <> SHIP:BODY OR peer:STATUS <> "ORBITING" OR peer:ORBIT:HASNEXTPATCH
            OR peer:ORBIT:PERIAPSIS < MAX(10000,1.1*PARKING_ALT+1000)
            OR NOT launchPlaneReachable(SHIP:LATITUDE,peer:ORBIT:INCLINATION) {
        mLogError("Check target "+peerName+" name, reachable plane and clearance above parking.").
        RETURN FALSE.
    }
    IF atLiftoff {
        LOCAL inc IS peer:ORBIT:INCLINATION.
        LOCAL crossingEta IS launchPlaneEta(LAUNCH_INCLINATION >= 0,peer:ORBIT:LAN,inc).
        LOCAL period_ IS SHIP:BODY:ROTATIONPERIOD.
        LOCAL delta IS ABS(crossingEta-launchPlaneLead()).
        IF ABS(ABS(LAUNCH_INCLINATION)-inc) > 0.5
                OR (inc >= 0.01 AND inc <= 179.99 AND MIN(delta,ABS(period_-delta)) > period_/720) {
            mLogError("Target plane changed. Replan the rendezvous from PRELAUNCH.").
            RETURN FALSE.
        }
    }
    LOCAL ports IS SHIP:PARTSTAGGED("docking_port").
    LOCAL weightKn IS SHIP:MASS*SHIP:BODY:MU/(SHIP:BODY:RADIUS+SHIP:ALTITUDE)^2.
    IF SHIP:AVAILABLETHRUST <= weightKn AND NOT surfaceLaunchLimits() {
        mLogError("Cannot verify active engine limits for rendezvous."). RETURN FALSE.
    }
    IF ports:LENGTH <> 1 OR NOT ports[0]:ISTYPE("DockingPort") OR ports[0]:STATE <> "Ready"
            OR SHIP:RCS:LENGTH = 0 OR SHIP:AVAILABLETHRUST <= weightKn {
        mLogError("Need one ready docking_port, RCS hardware and active engines with liftoff TWR > 1.").
        RETURN FALSE.
    }
    RETURN TRUE.
}

LOCAL FUNCTION _windowNorm360 {
    PARAMETER angle.
    RETURN MOD(MOD(angle, 360) + 360, 360).
}

GLOBAL FUNCTION launchPlaneReachable {
    PARAMETER latitude_, inclination_.
    RETURN ABS(latitude_) <= MIN(inclination_, 180 - inclination_)
        AND ABS(latitude_) < 90.
}

GLOBAL FUNCTION launchPlaneEta {
    PARAMETER ascendingNode, targetLan, targetInc.
    IF NOT launchPlaneReachable(SHIP:LATITUDE, targetInc) { RETURN -1. }
    // Equatorial planes have no unique crossing/LAN.
    IF targetInc <= 0 OR targetInc >= 180 { RETURN 0. }
    LOCAL relLng IS 0.
    IF ABS(targetInc - 90) > 0.001 {
        LOCAL ratio IS TAN(SHIP:LATITUDE) / TAN(targetInc).
        SET relLng TO ARCSIN(MAX(-1, MIN(1, ratio))).
    }
    IF NOT ascendingNode { SET relLng TO 180 - relLng. }
    LOCAL nodeAngle IS _windowNorm360(targetLan + relLng
        - SHIP:BODY:ROTATIONANGLE - SHIP:LONGITUDE).
    RETURN nodeAngle / 360 * SHIP:BODY:ROTATIONPERIOD.
}

GLOBAL FUNCTION launchPlaneWindow {
    PARAMETER targetLan, targetInc, leadTime, minimumWait IS 0.
    IF NOT launchPlaneReachable(SHIP:LATITUDE, targetInc) { RETURN 0. }
    LOCAL best IS 0.
    LOCAL bestWait IS -1.
    LOCAL epoch IS TIME:SECONDS.
    FOR ascendingNode IN LIST(TRUE, FALSE) {
        LOCAL waitTime IS launchPlaneEta(ascendingNode, targetLan, targetInc) - leadTime.
        UNTIL waitTime >= minimumWait {
            SET waitTime TO waitTime + SHIP:BODY:ROTATIONPERIOD.
        }
        IF bestWait < 0 OR waitTime < bestWait {
            SET bestWait TO waitTime.
            SET best TO LEXICON("wait", waitTime, "ut", epoch + waitTime,
                "inc", (CHOOSE targetInc IF ascendingNode ELSE -targetInc),
                "node", (CHOOSE "AN" IF ascendingNode ELSE "DN")).
        }
    }
    RETURN best.
}

GLOBAL FUNCTION launchPlaneLead {
    IF LAUNCH_PLANE_LEAD >= 0 { RETURN LAUNCH_PLANE_LEAD. }
    RETURN MAX(0, PRELAUNCH_PLANE_LEAD).
}

// Called after the LAUNCH band has loaded and all slow setup is done.
// A saved PLANE window can be recalculated here without loading planners.
// Rendezvous/transfer windows need PRELAUNCH to re-evaluate their geometry.
GLOBAL FUNCTION launchWaitForLiftoff {
    IF RENDEZVOUS_TARGET <> "" AND NOT launchSeq:CONTAINS("RDV") {
        mLogWarn("Unrequested rendezvous target. Returning to PRELAUNCH before countdown.").
        stateSet("phase","PRELAUNCH"). RETURN FALSE.
    }
    LOCAL plan IS stateGet("launch_window", 0).
    LOCAL timed IS plan <> 0.
    IF MISSION_TYPE = "surface_rdv" AND (NOT timed OR plan["kind"] <> "FIXED") {
        mLogWarn("Missing rendezvous window. Returning to PRELAUNCH.").
        stateSet("phase","PRELAUNCH"). RETURN FALSE.
    }
    LOCAL launchUt IS TIME:SECONDS + 8.
    IF timed {
        IF plan["body"] <> SHIP:BODY:NAME {
            mLogError("Launch window belongs to another body; replanning.").
            stateRemove("launch_window").
            stateSet("phase", "PRELAUNCH").
            RETURN FALSE.
        }
        SET launchUt TO plan["ut"].
    }
    UNTIL ABORT {
        IF timed AND launchUt < TIME:SECONDS + 8 {
            IF plan["kind"] <> "PLANE" {
                mLogWarn("Launch window missed during setup; returning to PRELAUNCH.").
                stateRemove("launch_window").
                stateSet("phase", "PRELAUNCH").
                RETURN FALSE.
            }
            LOCAL win IS launchPlaneWindow(plan["lan"], plan["inc"], plan["lead"], 15).
            IF win = 0 {
                mLogError("Target plane no longer reachable; holding launch.").
                yieldToPrompt().
                RETURN FALSE.
            }
            SET launchUt TO win["ut"].
            // Replace the lexicon: mutating the cached state in place
            // would make stateSet think nothing changed and skip disk I/O.
            SET plan TO LEXICON("kind", "PLANE", "body", plan["body"],
                "ut", launchUt, "launchInc", win["inc"],
                "lan", plan["lan"], "inc", plan["inc"], "lead", plan["lead"]).
            stateSet("launch_window", plan).
            stateSet("prelaunch_plane_ut", launchUt).
            mLogWarn("Launch setup missed the window; next plane crossing selected.").
        }
        IF timed {
            SET LAUNCH_INCLINATION TO plan["launchInc"].
        }
        LOCAL alarmId IS "".
        IF timed AND launchUt - 30 > TIME:SECONDS {
            SET alarmId TO kacEnsureAlarm("Prelaunch window", launchUt - 30,
                "Ascent loaded; waiting for timed liftoff.").
        }
        IF NOT timed {
            mLog("Launch countdown armed: liftoff in 8s; ABORT to hold.").
            SET launchUt TO TIME:SECONDS + 8.
        }
        LOCAL nextNoticeUt IS 0.
        LOCAL lastSecond IS -1.
        UNTIL TIME:SECONDS >= launchUt OR ABORT {
            LOCAL remaining IS launchUt - TIME:SECONDS.
            LOCAL seconds IS CEILING(remaining).
            // Stay quiet during long warps. KAC stops warp at T-30s;
            // final-hour notices use game time and never catch up in a burst.
            IF remaining <= 3600 AND remaining > 10 AND TIME:SECONDS >= nextNoticeUt {
                mLog("Waiting for launch window: liftoff in "
                    + ROUND(remaining / 60, 1) + "min; ABORT to hold.").
                SET nextNoticeUt TO TIME:SECONDS + 900.
            }
            IF remaining <= 10 AND seconds <> lastSecond {
                HUDTEXT("Liftoff in " + seconds + "s - ABORT to hold", 2, 2, 15, WHITE, FALSE).
                IF seconds <= 3 { GETVOICE(0):PLAY(NOTE(440, 0.1)). }
                SET lastSecond TO seconds.
            }
            IF remaining <= 10 { SET WARP TO 0. }
            WAIT MIN(0.2, MAX(0.001, remaining)).
        }
        SET WARP TO 0.
        IF alarmId <> "" { DELETEALARM(alarmId). }
        IF NOT ABORT AND TIME:SECONDS <= launchUt + MAX(0, LAUNCH_WINDOW_TOLERANCE) {
            IF MISSION_TYPE = "surface_rdv" AND NOT surfaceRdvReady(TRUE) {
                yieldToPrompt(). RETURN FALSE.
            }
            RETURN TRUE.
        }
        IF NOT timed { SET launchUt TO TIME:SECONDS + 8. }
        // A warp jump or slow frame can miss the deadline. Re-evaluate
        // before igniting; never convert a timed launch into launch-now.
    }
    mLog("Launch held by operator.").
    yieldToPrompt().
    RETURN FALSE.
}
