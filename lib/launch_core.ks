// Shared LAUNCH and PARK handlers, ascent staging and physical cutoff.
@LAZYGLOBAL OFF.

// --- Config defaults owned by this file ---
GLOBAL PARKING_ALT IS 80000.
GLOBAL LAUNCH_INCLINATION IS 0.
GLOBAL LAUNCH_AZIMUTH IS 0.
GLOBAL LAUNCH_STAGE_LIMIT IS 0.
GLOBAL LAUNCH_SOLID_STAGE_FRAC IS 0.
GLOBAL ASCENT_STAGED IS FALSE.
GLOBAL FAIRING_ALT IS 72000.
GLOBAL FAIRING_COAST_ALT IS 0.
GLOBAL EXTEND_ALT IS 73500.
GLOBAL RECOVERY_PE IS -1.
GLOBAL ORBIT_STAY_TIME IS 0.
// Launch escape system: if a part is tagged ABORT_TOWER_TAG, the PARK
// phase turns retrograde and fires ABORT_TOWER_AG (decouple + jettison
// motor) once a stable parking orbit is reached. No tagged part => skip.
GLOBAL ABORT_TOWER_TAG IS "abortsystem".
GLOBAL ABORT_TOWER_AG IS 1.
GLOBAL ABORT_TOWER_ALIGN_DEG IS 5.

LOCAL _stagingArmed IS FALSE.
LOCAL _noThrustStages IS 0.
LOCAL _solidStageNumber IS -1.
LOCAL _solidStagePeak IS 0.
LOCAL _ascentStageReason IS "".
LOCAL _ascentStageSolidFrac IS -1.

LOCAL FUNCTION _launchSolidStageFrac {
    LOCAL frac IS LAUNCH_SOLID_STAGE_FRAC.
    IF frac > 1 { SET frac TO frac / 100. }
    RETURN MAX(0, MIN(1, frac)).
}

// One cheap state read per tick for the ascent watcher's WHEN
// condition (was five) — also a mitigation candidate for the
// mainline starvation seen during MJ's coast (ANTS stall).
GLOBAL FUNCTION bootLibAscentWatchPhase {
    LOCAL ph IS stateGet("phase", "").
    RETURN ph = "LAUNCH" OR ph = "FAIR" OR ph = "ANTS"
        OR ph = "PARK" OR ph = "SUBORBIT".
}

GLOBAL FUNCTION ascentStageAttemptPending {
    IF NOT _stagingArmed { RETURN FALSE. }
    IF STAGE:NUMBER <= MAX(0,LAUNCH_STAGE_LIMIT) { RETURN FALSE. }
    IF _noThrustStages >= 2 { RETURN FALSE. }
    IF SHIP:BODY:ATM:EXISTS { RETURN atmosphericStagePending(). }
    RETURN bootLibAscentWatchPhase().
}

GLOBAL FUNCTION ascentRunPostStageHook {
    LOCAL postStageHook IS stateGet("post_stage_hook", ""):TRIM.
    IF postStageHook <> "" {
        IF EXISTS(postStageHook) {
            mLog("Running post-stage hook: " + postStageHook + ".").
            RUNPATH(postStageHook).
        } ELSE {
            mLogWarn("Post-stage hook not found: " + postStageHook + ".").
        }
    }
}

GLOBAL FUNCTION ascentNeedsStage {
    SET _ascentStageReason TO "".
    SET _ascentStageSolidFrac TO -1.

    LOCAL stageNum IS STAGE:NUMBER.
    IF stageNum <> _solidStageNumber {
        SET _solidStageNumber TO stageNum.
        SET _solidStagePeak TO 0.
    }

    LOCAL solidStageFrac IS _launchSolidStageFrac().
    IF solidStageFrac > 0 {
        LOCAL solidFuel IS STAGE:SOLIDFUEL.
        IF solidFuel > _solidStagePeak {
            SET _solidStagePeak TO solidFuel.
        }
        IF _solidStagePeak > 0 {
            SET _ascentStageSolidFrac TO solidFuel / _solidStagePeak.
            IF solidFuel <= _solidStagePeak * solidStageFrac {
                SET _ascentStageReason TO "solid-fuel-low".
                RETURN TRUE.
            }
        }
    }

    LOCAL engs IS LIST().
    LIST ENGINES IN engs.
    FOR eng IN engs {
        IF eng:FLAMEOUT {
            SET _ascentStageReason TO "flameout".
            RETURN TRUE.
        }
    }
    IF SHIP:MAXTHRUST = 0 {
        SET _ascentStageReason TO "no-max-thrust".
        RETURN TRUE.
    }
    RETURN FALSE.
}

GLOBAL FUNCTION disarmAscentStaging {
    SET _stagingArmed TO FALSE.
}

GLOBAL FUNCTION armAscentStaging {
    IF _stagingArmed { RETURN. }
    SET _stagingArmed TO TRUE.

    WHEN _stagingArmed AND ascentNeedsStage() THEN {
        LOCAL ph IS stateGet("phase","").
        IF ph = "DONE" OR ph = "ABORT" { RETURN. }
        // Null-safety order matters — flight-found: an
        // out-of-fuel final staging during PARK was followed by
        // 'object reference not set' (MJ suffixes can throw once
        // the unit's stage is gone) and, with no engines left,
        // needs-stage stays true forever and would machine-gun
        // STAGE through chute/decoupler stages.
        IF STAGE:NUMBER <= MAX(0,LAUNCH_STAGE_LIMIT) { RETURN. }
        // Allow staging during any ascent phase even if MJ2 dropped
        // out mid-circularization (e.g. methane booster may burn past
        // the gravity turn all the way to near-orbit; MJ2 disables
        // itself when it detects no thrust, but we still need to
        // separate the spent stage and ignite the upper stage).
        IF NOT bootLibAscentWatchPhase() { RETURN. }
        IF _noThrustStages >= 2 {
            mLogError("Two stagings without thrust — no engines"
                + " left; disarming ascent staging.").
            RETURN.
        }
        LOCAL reason IS _ascentStageReason.
        IF reason = "" { SET reason TO "needs-stage". }
        LOCAL solidDetail IS "".
        IF _ascentStageSolidFrac >= 0 {
            SET solidDetail TO " solid="
                + ROUND(_ascentStageSolidFrac * 100, 1) + "%".
        }
        mLog("Ascent auto-stage (" + reason + solidDetail + ") at alt="
            + ROUND(SHIP:ALTITUDE/1000,1) + "km.").
        HUDTEXT("Staging!", 2, 2, 14, YELLOW, FALSE).
        STAGE.
        SET _solidStageNumber TO -1.
        SET _solidStagePeak TO 0.
        SET _ascentStageReason TO "".
        SET _ascentStageSolidFrac TO -1.
        WAIT 0.5.
        IF SHIP:MAXTHRUST > 0 {
            SET _noThrustStages TO 0.
            IF SHIP:BODY:ATM:EXISTS AND bootLibAscentWatchPhase() {
                resumeAtmosphericAscent().
            }
        } ELSE {
            SET _noThrustStages TO _noThrustStages + 1.
        }
        PRESERVE.
    }

    IF SHIP:BODY:ATM:EXISTS AND RECOVERY_PE >= 0 { armRecoveryStaging(). }

    mLog("Ascent staging armed.").
}

LOCAL FUNCTION _launchSetPhase {
    PARAMETER next.
    LOCAL current IS stateGet("phase", "").
    stateSet("phase", next).
    mLog("Phase: " + current + " -> " + next).
    archivePhaseLog().
}

LOCAL FUNCTION _vacuumLaunchCompletePhase {
    IF launchSeq:CONTAINS("PARK") {
        _launchSetPhase("PARK").
        RETURN.
    }
    IF launchSeq:CONTAINS("RETURN_SETUP") {
        _launchSetPhase("RETURN_SETUP").
        RETURN.
    }
    nextPhase(launchSeq).
}

GLOBAL FUNCTION phaseVacuumLaunch {
    IF NOT ascentAirlessToOrbit() { RETURN. }
    _vacuumLaunchCompletePhase().
}

GLOBAL FUNCTION phaseLaunch {
    IF MISSION_TYPE = "surface_rdv" {
        IF SHIP:BODY:ATM:EXISTS OR SHIP:BODY:NAME:TOUPPER <> TARGET_ {
            mLogError("Surface rendezvous on wrong body."). yieldToPrompt(). RETURN.
        }
        SET ASCENT_STAGED TO FALSE.
        SET LAUNCH_STAGE_LIMIT TO STAGE:NUMBER.
    }
    IF NOT SHIP:BODY:ATM:EXISTS {
        phaseVacuumLaunch().
        RETURN.
    }
    launchAtmospheric().
}

LOCAL FUNCTION _launchAngDiff {
    PARAMETER a.
    PARAMETER b.
    LOCAL d IS a - b.
    UNTIL d <= 180 { SET d TO d - 360. }
    UNTIL d > -180 { SET d TO d + 360. }
    RETURN d.
}

LOCAL FUNCTION _logParkingPlaneResult {
    LOCAL planeTarget IS stateGet("prelaunch_plane_target", "").
    IF planeTarget = "" { RETURN. }
    LOCAL tgtInc IS stateGetNum("prelaunch_plane_inc", SHIP:ORBIT:INCLINATION).
    LOCAL tgtLan IS stateGetNum("prelaunch_plane_lan", SHIP:ORBIT:LAN).
    LOCAL incErr IS _launchAngDiff(SHIP:ORBIT:INCLINATION, tgtInc).
    LOCAL lanErr IS _launchAngDiff(SHIP:ORBIT:LAN, tgtLan).
    LOCAL planeCos IS COS(SHIP:ORBIT:INCLINATION) * COS(tgtInc)
        + SIN(SHIP:ORBIT:INCLINATION) * SIN(tgtInc) * COS(lanErr).
    LOCAL planeErr IS ARCCOS(MAX(-1, MIN(1, planeCos))).
    mLog("Parking plane vs " + planeTarget
        + ": planeErr=" + ROUND(planeErr, 3)
        + " deg, incErr=" + ROUND(incErr, 2)
        + " LANErr=" + ROUND(lanErr, 2) + " deg.").
    mLog("STATS launch-plane result target=" + planeTarget
        + " inc=" + ROUND(SHIP:ORBIT:INCLINATION, 3)
        + " lan=" + ROUND(SHIP:ORBIT:LAN, 3)
        + " targetInc=" + ROUND(tgtInc, 3)
        + " targetLan=" + ROUND(tgtLan, 3)
        + " planeErr=" + ROUND(planeErr, 3)
        + " liftoffUt=" + stateGetNum("launch_time", 0)
        + " plannedUt=" + stateGetNum("prelaunch_plane_ut", 0)
        + " incErr=" + ROUND(incErr, 3)
        + " lanErr=" + ROUND(lanErr, 3)).
}

LOCAL FUNCTION _fireActionGroup {
    PARAMETER n.
    IF n = 1 { AG1 ON. } ELSE IF n = 2 { AG2 ON. }
    ELSE IF n = 3 { AG3 ON. } ELSE IF n = 4 { AG4 ON. }
    ELSE IF n = 5 { AG5 ON. } ELSE IF n = 6 { AG6 ON. }
    ELSE IF n = 7 { AG7 ON. } ELSE IF n = 8 { AG8 ON. }
    ELSE IF n = 9 { AG9 ON. } ELSE IF n = 10 { AG10 ON. }
}

// Jettison the launch escape system once in a parking orbit: point
// retrograde, then fire its action group (decouple + jettison motor)
// so it departs clear of the ship. No-op when nothing is tagged.
LOCAL FUNCTION _jettisonAbortTower {
    IF ABORT_TOWER_TAG = "" { RETURN. }
    IF SHIP:PARTSTAGGED(ABORT_TOWER_TAG):LENGTH = 0 { RETURN. }

    mLog("LES jettison: orienting retrograde, then AG" + ABORT_TOWER_AG + ".").
    SAS OFF.
    LOCK STEERING TO RETROGRADE.
    LOCAL deadline IS TIME:SECONDS + 60.
    WAIT UNTIL VANG(SHIP:FACING:FOREVECTOR, RETROGRADE:VECTOR) < ABORT_TOWER_ALIGN_DEG
        OR TIME:SECONDS > deadline.
    _fireActionGroup(ABORT_TOWER_AG).
    WAIT 3.
    UNLOCK STEERING.
    mLog("Launch escape system jettisoned.").
}

GLOBAL FUNCTION phaseParking {
    mLog("Waiting for stable parking orbit...").
    IF SHIP:BODY:ATM:EXISTS AND stateGet("launch_kos_circ",FALSE) {
        LOCAL inserted IS atmosphericInsertion().
        SET _stagingArmed TO FALSE.
        IF NOT inserted {
            mLogError("PARK: insertion incomplete. Check Pe, time to Ap and any retained node before resuming.").
            yieldToPrompt(). RETURN.
        }
    } ELSE {
        WAIT UNTIL _isParkingOrbitStable() OR ABORT.
        IF ABORT { RETURN. }
    }
    IF NOT _parkingControllerHandoff() { RETURN. }
    stateRemove("launch_circ_plan").
    stateRemove("launch_kos_circ").
    // Orbit-insertion timestamp for ORBIT_STAY_TIME holds.
    IF stateGetNum("orbit_start_time", 0) = 0 {
        stateSet("orbit_start_time", ROUND(TIME:SECONDS)).
    }
    orbitSummary().
    _logParkingPlaneResult().
    mLog("Stable parking orbit confirmed.").
    _jettisonAbortTower().
    nextPhase(launchSeq).
}

LOCAL FUNCTION _parkingControllerHandoff {
    IF SHIP:BODY:ATM:EXISTS {
        IF NOT atmosphericParkingReady() { RETURN FALSE. }
    }
    // The burn owner has released control; apply the common physical cutoff
    // before any phase change, archive I/O or reboot. Never remove a node.
    IF NOT thrustCutoffOk() { RETURN FALSE. }
    IF ABORT OR NOT _isParkingOrbitStable() {
        mLogError("PARK: insertion ended outside the parking corridor; keeping phase and nodes for review.").
        yieldToPrompt(). RETURN FALSE.
    }
    mLog("STATS launch parking-handoff status=complete hasNode=" + HASNODE
        + " PeKm=" + ROUND(SHIP:PERIAPSIS/1000,3) + " ApKm=" + ROUND(SHIP:APOAPSIS/1000,3)).
    RETURN TRUE.
}

// ── Abort mode ───────────────────────────────────────────────
// launchAbort is only the trigger: stop propulsion, fire the
// vessel abort action group, mark the ABORT phase, and reboot
// into the isolated abort library.
GLOBAL FUNCTION launchAbort {
    LOCK THROTTLE TO 0.
    SET SHIP:CONTROL:MAINTHROTTLE TO 0.
    SET SHIP:CONTROL:PILOTMAINTHROTTLE TO 0.
    FOR eng IN SHIP:ENGINES {
        IF eng:IGNITION AND eng:ALLOWSHUTDOWN { eng:SHUTDOWN. }
    }

    ABORT ON.
    LOCAL cutoff IS thrustCutoff(FALSE).
    stateSet("phase", "ABORT").
    REBOOT.
}

LOCAL FUNCTION _isParkingOrbitStable {
    RETURN (NOT SHIP:BODY:ATM:EXISTS OR SHIP:PERIAPSIS > SHIP:BODY:ATM:HEIGHT)
        AND SHIP:PERIAPSIS > PARKING_ALT * 0.90
        AND SHIP:APOAPSIS < PARKING_ALT * 1.10
        AND SHIP:APOAPSIS > PARKING_ALT * 0.90.
}

GLOBAL FUNCTION phasePark {
    phaseParking().
}
