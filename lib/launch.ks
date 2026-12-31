// Atmospheric launch and MechJeb control. Never needed by a vacuum return.
GLOBAL LAUNCH_KOS_CIRC IS 1.
LOCAL _parkOwnsThrust IS FALSE.

// Save the controller choice before liftoff. A linked reboot of a launch
// already in progress must not change the owner of its insertion burn.
LOCAL FUNCTION _useKosParking {
    RETURN LAUNCH_KOS_CIRC > 0 AND SHIP:BODY:NAME = "Kerbin"
        AND launchSeq:CONTAINS("PARK") AND NOT launchSeq:CONTAINS("SUBORBIT")
        AND RECOVERY_PE < 0 AND PARKING_ALT >= SHIP:BODY:ATM:HEIGHT+8000
        AND PARKING_ALT > MAX(EXTEND_ALT,MAX(FAIRING_ALT,FAIRING_COAST_ALT)).
}

LOCAL FUNCTION _launchAge {
    RETURN TIME:SECONDS - stateGetNum("launch_time", 0).
}

LOCAL FUNCTION _ascentAngleError {
    IF SHIP:VELOCITY:SURFACE:MAG < 1 { RETURN -1. }
    RETURN VANG(SHIP:FACING:FOREVECTOR, SHIP:VELOCITY:SURFACE).
}

LOCAL FUNCTION _launchHasAtmosphere {
    RETURN SHIP:BODY:ATM:EXISTS.
}

LOCAL FUNCTION _launchOnSurface {
    RETURN SHIP:STATUS = "PRELAUNCH"
        OR SHIP:STATUS = "LANDED"
        OR SHIP:STATUS = "SPLASHED".
}

LOCAL FUNCTION _logAscentTelemetry {
    PARAMETER reason.
    mLog("STATS launch telemetry reason=" + reason
        + " age=" + ROUND(_launchAge(),1)
        + " status=" + SHIP:STATUS
        + " massT=" + ROUND(SHIP:MASS,2)
        + " twr=" + ROUND(shipTwr(),2)
        + " availThrust=" + ROUND(SHIP:AVAILABLETHRUST,1)
        + " maxThrust=" + ROUND(SHIP:MAXTHRUST,1)
        + " altKm=" + ROUND(SHIP:ALTITUDE/1000,2)
        + " radarKm=" + ROUND(ALT:RADAR/1000,2)
        + " ApKm=" + ROUND(SHIP:APOAPSIS/1000,2)
        + " PeKm=" + ROUND(SHIP:PERIAPSIS/1000,2)
        + " vSurf=" + ROUND(SHIP:VELOCITY:SURFACE:MAG,1)
        + " vVert=" + ROUND(SHIP:VERTICALSPEED,1)
        + " pitch=" + ROUND(SHIP:FACING:PITCH,1)
        + " roll=" + ROUND(SHIP:FACING:ROLL,1)
        + " heading=" + ROUND(SHIP:FACING:YAW,1)
        + " angleErr=" + ROUND(_ascentAngleError(),1)
        + " phase=" + stateGet("phase", "")).
}

LOCAL FUNCTION _badAscentTrajectory {
    IF NOT _launchHasAtmosphere() { RETURN FALSE. }
    IF _launchAge() < 45 { RETURN FALSE. }
    IF SHIP:ALTITUDE < 1000 { RETURN FALSE. }
    IF SHIP:VELOCITY:SURFACE:MAG < 50 { RETURN FALSE. }
    IF SHIP:VERTICALSPEED > -20 { RETURN FALSE. }
    RETURN SHIP:APOAPSIS < 10000.
}

GLOBAL FUNCTION launchAtmospheric {
    SET SAS TO FALSE.
    mLog("Configuring MechJeb ascent...").

    IF NOT ADDONS:MJ:AVAILABLE {
        mLogError("MechJeb not available — cannot auto-launch.").
        HUDTEXT("ERROR: MechJeb unavailable!", 10, 2, 18, RED, FALSE).
        RETURN.
    }

    mLog("MechJeb core running: " + ADDONS:MJ:CORE:RUNNING).

    LOCAL asc IS ADDONS:MJ:ASCENT.
    SET asc:ENABLED               TO FALSE.
    SET asc:DESIREDALTITUDE       TO PARKING_ALT.
    SET asc:DESIREDINCLINATION    TO LAUNCH_INCLINATION.
    SET asc:AUTOSTAGE             TO FALSE.
    SET asc:AUTOSTAGELIMIT        TO 0.
    SET asc:AUTODEPLOYANTENNAS    TO FALSE.
    SET asc:AUTODEPLOYSOLARPANELS TO FALSE.
    SET asc:AUTOWARP              TO FALSE.
    IF _launchOnSurface() {
        stateRemove("launch_circ_plan").
        stateSet("launch_kos_circ",_useKosParking()).
    }
    SET asc:SKIPCIRCULARIZATION TO stateGet("launch_kos_circ",FALSE).
    mLog("STATS launch kosCircularization="+stateGet("launch_kos_circ",FALSE)).

    mLog("MechJeb ascent armed. Alt=" + ROUND(PARKING_ALT/1000,0)
        + "km  inc=" + LAUNCH_INCLINATION
        + "°  az=" + LAUNCH_AZIMUTH + "°").

    WHEN bootLibAscentWatchPhase() AND NOT _launchOnSurface() THEN {
        LOCAL abortTriggered IS FALSE.

        IF stateGet("launch_vs_nonpos_logged", "false") <> "true"
                AND _launchAge() > 10
                AND SHIP:ALTITUDE > 100
                AND SHIP:VELOCITY:SURFACE:MAG > 10
                AND SHIP:VERTICALSPEED <= 0 {
            stateSet("launch_vs_nonpos_logged", "true").
            _logAscentTelemetry("vertical-speed-nonpositive").
        }

        IF _badAscentTrajectory() {
            SET abortTriggered TO TRUE.
            mLogError("Abort: anomalous trajectory — Ap=" + ROUND(SHIP:APOAPSIS/1000,1)
                + "km Vs=" + ROUND(SHIP:VERTICALSPEED,1)
                + "m/s alt=" + ROUND(SHIP:ALTITUDE/1000,1) + "km").
            _logAscentTelemetry("abort-anomalous-trajectory").
        }

        IF _launchHasAtmosphere()
                AND SHIP:ALTITUDE < 40000
                AND SHIP:VELOCITY:SURFACE:MAG > 10
                AND VANG(SHIP:FACING:FOREVECTOR, SHIP:VELOCITY:SURFACE) > 45 {
            SET abortTriggered TO TRUE.
            mLogError("Abort: attitude divergence — "
                + ROUND(VANG(SHIP:FACING:FOREVECTOR, SHIP:VELOCITY:SURFACE),1) + "deg off prograde").
            _logAscentTelemetry("abort-attitude-divergence").
        }

        IF stateGet("phase","") <> "SUBORBIT"
                AND SHIP:MAXTHRUST = 0 AND _launchAge() > 60
                AND SHIP:STATUS = "SUB_ORBITAL"
                AND NOT ascentStageAttemptPending()
                AND SHIP:PERIAPSIS < SHIP:BODY:ATM:HEIGHT {
            SET abortTriggered TO TRUE.
            mLogError("Abort: thrust exhausted before orbit (Pe "
                + ROUND(SHIP:PERIAPSIS/1000,1) + "km).").
            _logAscentTelemetry("abort-thrust-exhausted").
        }

        IF ABORT { SET abortTriggered TO TRUE. mLogError("Abort: manual trigger."). }

        IF abortTriggered {
            launchAbort().
            RETURN.
        }

        PRESERVE.
    }

    IF NOT _launchOnSurface() {
        mLogWarn("LAUNCH entered while already " + SHIP:STATUS
            + "; resuming ascent without countdown or staging.").
        IF stateGetNum("launch_time", 0) = 0 {
            stateSet("launch_time", TIME:SECONDS).
        }
        SET asc:ENABLED TO TRUE.
        armAscentStaging().
        nextPhase(launchSeq).
        RETURN.
    }

    stateSet("launch_site_lat", SHIP:GEOPOSITION:LAT).
    stateSet("launch_site_lng", SHIP:GEOPOSITION:LNG).
    stateSet("launch_vs_nonpos_logged", "false").

    LOCK THROTTLE TO 0.
    IF NOT launchWaitForLiftoff() { RETURN. }

    SET asc:DESIREDINCLINATION TO LAUNCH_INCLINATION.
    SET asc:ENABLED TO TRUE.
    UNLOCK THROTTLE.
    STAGE.
    stateSet("launch_time", TIME:SECONDS).
    mLog("STATS launch liftoff ut=" + ROUND(TIME:SECONDS, 3)
        + " plannedUt=" + stateGetNum("prelaunch_plane_ut", 0)
        + " inc=" + LAUNCH_INCLINATION).
    stateRemove("launch_window").
    mLog("Launch — STAGE fired.").
    HUDTEXT("Launch!", 3, 2, 18, YELLOW, FALSE).
    WAIT 0.5.
    ascentRunPostStageHook().

    armAscentStaging().

    nextPhase(launchSeq).
}

GLOBAL FUNCTION atmosphericStagePending {
    IF NOT ADDONS:MJ:AVAILABLE { RETURN FALSE. }
    IF NOT ADDONS:MJ:ASCENT:ENABLED
            AND NOT bootLibAscentWatchPhase() { RETURN FALSE. }
    RETURN TRUE.
}

GLOBAL FUNCTION resumeAtmosphericAscent {
    // Don't let an upper-stage ignition return throttle control to MJ.
    IF _parkOwnsThrust { RETURN. }
    IF stateGet("launch_kos_circ",FALSE) AND SHIP:APOAPSIS >= PARKING_ALT*0.99
            AND SHIP:ALTITUDE > SHIP:BODY:ATM:HEIGHT { RETURN. }
    IF ADDONS:MJ:AVAILABLE AND NOT ADDONS:MJ:ASCENT:ENABLED {
        SET ADDONS:MJ:ASCENT:ENABLED TO TRUE.
        mLog("MJ ascent re-enabled after staging.").
    }
}

GLOBAL FUNCTION armRecoveryStaging {
    WHEN SHIP:PERIAPSIS >= RECOVERY_PE
            AND ADDONS:MJ:AVAILABLE AND ADDONS:MJ:ASCENT:ENABLED THEN {
        mLog("Recovery staging: Pe=" + ROUND(SHIP:PERIAPSIS/1000,1) + "km, ejecting stage.").
        HUDTEXT("Recovery staging!", 3, 2, 14, YELLOW, FALSE).
        SET ADDONS:MJ:ASCENT:ENABLED TO FALSE.
        LOCK THROTTLE TO 0.
        WAIT 0.3.
        STAGE.
        WAIT 0.5.
        mLog("Ascent complete post-staging, raising Pe now.").
        LOCK STEERING TO SHIP:PROGRADE.
        LOCK THROTTLE TO 1.
        WAIT UNTIL SHIP:PERIAPSIS >= PARKING_ALT * 0.95.
        thrustCutoffOk().
        UNLOCK STEERING.
        SET SAS TO TRUE.
        orbitSummary().
        stateSet("phase", "PARK").
    }
}

// Match the original node settings, never the shrinking live burn vector.
// Test attachment first because deleting a node invalidates its suffixes.
GLOBAL FUNCTION launchParkingMatches {
    PARAMETER plan.
    IF SHIP <> KUNIVERSE:ACTIVEVESSEL { RETURN FALSE. }
    IF plan = 0 { RETURN NOT HASNODE. }
    IF NOT HASNODE OR NEXTNODE <> plan["NODE"] OR ALLNODES:LENGTH <> 1 { RETURN FALSE. }
    LOCAL nd IS plan["NODE"].
    RETURN ABS(nd:TIME-plan["UT"]) < 0.001 AND ABS(nd:PROGRADE-plan["DV"]) < 0.001
        AND ABS(nd:NORMAL) < 0.001 AND ABS(nd:RADIALOUT) < 0.001.
}

GLOBAL FUNCTION launchParkingForecast {
    PARAMETER plan.
    IF NOT launchParkingMatches(plan) { RETURN FALSE. }
    IF plan = 0 { RETURN NOT SHIP:ORBIT:HASNEXTPATCH. }
    LOCAL nd IS plan["NODE"].
    RETURN nd:ORBIT:BODY = SHIP:BODY AND NOT nd:ORBIT:HASNEXTPATCH
        AND nd:ORBIT:PERIAPSIS > SHIP:BODY:ATM:HEIGHT
        AND ABS(nd:ORBIT:PERIAPSIS-SHIP:APOAPSIS) < 2000
        AND ABS(nd:ORBIT:APOAPSIS-SHIP:APOAPSIS) < 2000.
}

// Only reuse a saved node if it is still this launch's unflown Ap burn.
LOCAL FUNCTION _parkingResume {
    LOCAL saved IS stateGet("launch_circ_plan",0).
    IF saved = 0 OR NOT HASNODE OR saved["STARTED"] OR saved["LAUNCH"] <> stateGetNum("launch_time",0)
            OR saved["ALT"] <> PARKING_ALT OR saved["UT"] <= TIME:SECONDS { RETURN FALSE. }
    RETURN launchParkingMatches(LEXICON("NODE",NEXTNODE,"UT",saved["UT"],"DV",saved["DV"])).
}

GLOBAL FUNCTION launchParkingNode {
    PARAMETER epoch.
    PARAMETER dv.
    LOCAL nd IS 0.
    IF HASNODE {
        IF NOT _parkingResume() OR ABS(NEXTNODE:TIME-epoch) > 2
                OR ABS(NEXTNODE:PROGRADE-dv) > 0.5 { RETURN 0. }
        SET nd TO NEXTNODE.
        SET epoch TO nd:TIME.
        SET dv TO nd:PROGRADE.
    } ELSE {
        SET nd TO NODE(epoch,0,0,dv).
        ADD nd.
        WAIT 0.02.
    }
    LOCAL plan IS LEXICON("NODE",nd,"UT",epoch,"DV",dv).
    IF NOT launchParkingForecast(plan) { RETURN 0. }
    stateSet("launch_circ_plan",LEXICON("UT",epoch,"DV",dv,"ALT",PARKING_ALT,
        "LAUNCH",stateGetNum("launch_time",0),"STARTED",FALSE)).
    mLog("STATS launch circularize node ut="+ROUND(epoch,2)+" dv="+ROUND(dv,2)
        +" PeKm="+ROUND(nd:ORBIT:PERIAPSIS/1000,2)+" ApKm="+ROUND(nd:ORBIT:APOAPSIS/1000,2)).
    RETURN plan.
}

// FAIR and ANTS may finish while the climb is still underway. Take over
// only on the outbound vacuum leg, even if MJ releases steering earlier.
GLOBAL FUNCTION atmosphericInsertion {
    LOCAL top IS SHIP:BODY:ATM:HEIGHT.
    LOCAL deadline IS TIME:SECONDS+600.
    UNTIL ABORT OR TIME:SECONDS >= deadline {
        IF SHIP <> KUNIVERSE:ACTIVEVESSEL { RETURN FALSE. }
        IF SHIP:ALTITUDE > top AND SHIP:Q = 0 {
            IF SHIP:APOAPSIS >= PARKING_ALT { BREAK. }
            IF SHIP:THRUST <= 0.001 AND (SHIP:APOAPSIS >= PARKING_ALT*0.99
                    OR NOT ADDONS:MJ:AVAILABLE OR NOT ADDONS:MJ:ASCENT:ENABLED) { BREAK. }
        }
        IF SHIP:ALTITUDE > top AND SHIP:VERTICALSPEED < 0 { BREAK. }
        WAIT 0.1.
    }
    SET _parkOwnsThrust TO TRUE.
    IF ADDONS:MJ:AVAILABLE AND ADDONS:MJ:ASCENT:ENABLED {
        SET ADDONS:MJ:ASCENT:ENABLED TO FALSE.
    }
    SET WARP TO 0.
    IF NOT thrustCutoffOk(FALSE) { RETURN FALSE. }
    IF ABORT OR TIME:SECONDS >= deadline OR SHIP <> KUNIVERSE:ACTIVEVESSEL
            OR stateGet("burn_pending","false") = "true" OR stateGet("burn_started","false") = "true"
            OR (HASNODE AND NOT _parkingResume())
            OR (NOT HASNODE AND (SHIP:ORBIT:HASNEXTPATCH OR stateGet("launch_circ_plan",0) <> 0))
            OR (ADDONS:MJ:AVAILABLE AND ADDONS:MJ:ASCENT:ENABLED)
            OR NOT (SHIP:ALTITUDE > top AND SHIP:Q = 0 AND SHIP:ORBIT:ECCENTRICITY < 1
                AND SHIP:APOAPSIS > PARKING_ALT*0.90 AND SHIP:APOAPSIS < PARKING_ALT*1.10) {
        mLogError("PARK: unsafe insertion handoff. Check orbit, controls and retained nodes.").
        RETURN FALSE.
    }
    // A reboot after cutoff must not add a second burn to an achieved orbit.
    IF SHIP:PERIAPSIS >= PARKING_ALT*0.99 { RETURN NOT HASNODE. }
    armAscentStaging().
    LOCAL readyBy IS TIME:SECONDS+3.
    UNTIL SHIP:AVAILABLETHRUST > 0 OR ABORT OR TIME:SECONDS >= readyBy { WAIT 0.05. }
    IF ABORT OR NOT (SHIP:AVAILABLETHRUST > 0) {
        mLogError("PARK: no insertion thrust available."). RETURN FALSE.
    }
    mLog("STATS launch parking-handoff status=kos-circularize etaAp="+ROUND(ETA:APOAPSIS,1)).
    RETURN ascentCircularize().
}

GLOBAL FUNCTION atmosphericParkingReady {
    // The broad orbit gate can pass before MJ finishes its circularization
    // node. The installed bridge exposes ASCENT, but not NODE. MJ ascent
    // completes only after its circularization node has finished.
    IF ADDONS:MJ:AVAILABLE {
        LOCAL deadline IS TIME:SECONDS+120.
        LOCAL nextReport IS TIME:SECONDS.
        UNTIL NOT ADDONS:MJ:ASCENT:ENABLED
                OR ABORT OR TIME:SECONDS >= deadline {
            IF TIME:SECONDS >= nextReport {
                mLog("STATS launch parking-handoff status=waiting-mechjeb ascent="
                    + ADDONS:MJ:ASCENT:ENABLED
                    + " hasNode=" + HASNODE + " PeKm=" + ROUND(SHIP:PERIAPSIS/1000,3)).
                SET nextReport TO TIME:SECONDS+5.
            }
            // This is an active ascent controller, not a warp/coast wait.
            WAIT 0.1.
        }
        IF ABORT OR ADDONS:MJ:ASCENT:ENABLED {
            SET ADDONS:MJ:ASCENT:ENABLED TO FALSE.
            IF NOT thrustCutoffOk() { RETURN FALSE. }
            mLogError("PARK: MechJeb completion timed out or was aborted; ascent stopped, node retained for review.").
            yieldToPrompt(). RETURN FALSE.
        }
    }
    RETURN TRUE.
}

// ── Reboot recovery ─────────────────────────────────────────
// Resolving MJ:ASCENT binds its staging API even on a read. Vacuum
// guidance arms its own watcher at liftoff or on in-flight resume.
IF _launchHasAtmosphere() AND stateGetNum("boot_count", 0) > 1 {
    IF ADDONS:MJ:AVAILABLE AND ADDONS:MJ:ASCENT:ENABLED {
        armAscentStaging().
    }
}
