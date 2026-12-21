// ============================================================
// launch.ks  —  Reusable ascent phases  (0:/lib/launch.ks)
// ============================================================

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

// Vacuum (airless) ascent + circularization now lives in ascent.ks
// so the LAUNCH band does not load the maneuver-node executor. This
// remains the LAUNCH-phase entry for airless bodies; it drives the
// ascent then advances the phase.
GLOBAL FUNCTION phaseVacuumLaunch {
    IF NOT ascentAirlessToOrbit() { RETURN. }
    _vacuumLaunchCompletePhase().
}

GLOBAL FUNCTION phaseLaunch {
    IF MISSION_TYPE = "surface_rdv" {
        IF _launchHasAtmosphere() OR SHIP:BODY:NAME:TOUPPER <> TARGET_ {
            mLogError("Surface rendezvous on wrong body."). yieldToPrompt(). RETURN.
        }
        SET ASCENT_STAGED TO FALSE.
        SET LAUNCH_STAGE_LIMIT TO STAGE:NUMBER.
    }
    IF NOT _launchHasAtmosphere() {
        phaseVacuumLaunch().
        RETURN.
    }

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
    SET asc:SKIPCIRCULARIZATION   TO FALSE.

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

GLOBAL FUNCTION phaseFairing {
    IF stateGet("fairing_deployed","false") = "true" {
        mLog("Fairing already deployed.").
        nextPhase(launchSeq).
        RETURN.
    }
    IF SHIP:PARTSTAGGED("main_fairing"):LENGTH = 0 {
        mLog("FAIR: no main_fairing part — skipping.").
        nextPhase(launchSeq).
        RETURN.
    }
    LOCAL fairingAlt IS FAIRING_ALT.
    IF fairingAlt < 10000 {
        mLogWarn("Unsafe FAIRING_ALT=" + fairingAlt + "m; using 71500m.").
        SET fairingAlt TO 71500.
    }
    IF SHIP:ALTITUDE < fairingAlt {
        LOCAL early IS FAIRING_COAST_ALT >= 10000 AND FAIRING_COAST_ALT < fairingAlt.
        LOCAL quietSince IS -1.
        LOCAL quietStage IS -1.
        IF early {
            mLog("FAIR: waiting for coast from " + FAIRING_COAST_ALT/1000
                + "km or release at " + fairingAlt/1000 + "km.").
        } ELSE {
            mLog("Waiting for fairing alt " + fairingAlt/1000 + "km...").
        }
        // Keep the normal release and stable-orbit exit even on a continuous burn.
        UNTIL ABORT OR SHIP:ALTITUDE >= fairingAlt
                OR (SHIP:STATUS = "ORBITING" AND SHIP:PERIAPSIS > SHIP:BODY:ATM:HEIGHT) {
            // Ignore brief throttle cuts and the pause between stages.
            IF early AND SHIP:ALTITUDE >= FAIRING_COAST_ALT AND SHIP:VERTICALSPEED >= 0
                    AND SHIP:Q >= 0 AND SHIP:Q <= 0.001 AND STAGE:READY
                    AND SHIP:CONTROL:MAINTHROTTLE <= 0 AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0
                    AND SHIP:THRUST >= 0 AND SHIP:THRUST <= 0.001 {
                IF quietSince < 0 OR STAGE:NUMBER <> quietStage {
                    SET quietSince TO TIME:SECONDS.
                    SET quietStage TO STAGE:NUMBER.
                } ELSE IF TIME:SECONDS - quietSince >= 0.5 { BREAK. }
            } ELSE {
                SET quietSince TO -1.
            }
            WAIT 0.1.
        }
    }
    IF ABORT { RETURN. }
    _deployFairing().
    nextPhase(launchSeq).
}

GLOBAL FUNCTION phaseFair {
    phaseFairing().
}

GLOBAL FUNCTION phaseExtendAnts {
    // Nothing deployable -> nothing to wait for. Fixed antennas
    // and fixed panels need no altitude gate (flight-found: a
    // craft with only fixed antennas stalled here twice).
    LOCAL deployables IS FALSE.
    IF SHIP:PARTSTAGGED("extend_bay"):LENGTH > 0 {
        SET deployables TO TRUE.
    }
    FOR p IN SHIP:PARTS {
        IF p:HASMODULE("ModuleDeployableAntenna")
                OR p:HASMODULE("ModuleDeployableSolarPanel") {
            SET deployables TO TRUE.
        }
    }
    IF NOT deployables {
        mLog("ANTS: nothing deployable aboard — skipping.").
        nextPhase(launchSeq).
        RETURN.
    }

    LOCAL extendAlt IS EXTEND_ALT.
    IF extendAlt < 10000 {
        mLogWarn("Unsafe EXTEND_ALT=" + extendAlt + "m; using 73000m.").
        SET extendAlt TO 73000.
    }
    IF SHIP:ALTITUDE < extendAlt {
        mLog("Waiting for deploy alt " + ROUND(extendAlt/1000,0) + "km...").
        // Narrated wait: if this ever stalls again, the log says
        // exactly what state it was stuck looking at.
        LOCAL nextNote IS TIME:SECONDS + 60.
        UNTIL SHIP:ALTITUDE >= extendAlt OR ABORT
                OR (SHIP:STATUS = "ORBITING"
                    AND SHIP:PERIAPSIS > SHIP:BODY:ATM:HEIGHT) {
            IF TIME:SECONDS > nextNote {
                SET nextNote TO TIME:SECONDS + 60.
                mLog("ANTS hold: alt="
                    + ROUND(SHIP:ALTITUDE / 1000, 1) + "km of "
                    + ROUND(extendAlt / 1000, 1) + "km  status="
                    + SHIP:STATUS + "  Pe="
                    + ROUND(SHIP:PERIAPSIS / 1000, 1) + "km.").
            }
            WAIT 1.
        }
    }
    IF ABORT { RETURN. }
    _openExtendBays().
    FOR p IN SHIP:PARTS {
        IF p:HASMODULE("ModuleDeployableSolarPanel") {
            LOCAL sm IS p:GETMODULE("ModuleDeployableSolarPanel").
            IF sm:HASEVENT("Extend Solar Panel") { sm:DOEVENT("Extend Solar Panel"). }
        }
    }
    mLog("Solar panels deployed.").
    FOR p IN SHIP:PARTS {
        IF p:HASMODULE("ModuleDeployableAntenna") {
            LOCAL am IS p:GETMODULE("ModuleDeployableAntenna").
            IF am:HASEVENT("Extend Antenna") { am:DOEVENT("Extend Antenna"). }
        }
    }
    mLog("Antennas deployed.").
    // Stall instrumentation — flight-found twice: the mainline
    // froze between the line above and nextPhase for ~40s during
    // MJ's coast to Ap (triggers kept running; a staging event
    // unfroze it). These brackets pin which side of nextPhase the
    // next occurrence sits on.
    mLog("ANTS complete — advancing.").
    nextPhase(launchSeq).
    mLog("ANTS handler done.").
}

LOCAL FUNCTION _openExtendBays {
    LOCAL opened IS 0.
    LOCAL missing IS 0.
    FOR p IN SHIP:PARTSTAGGED("extend_bay") {
        IF p:HASMODULE("ModuleAnimateGeneric") {
            LOCAL bm IS p:GETMODULE("ModuleAnimateGeneric").
            IF bm:HASEVENT("Open") {
                bm:DOEVENT("Open").
                SET opened TO opened + 1.
            } ELSE IF bm:HASEVENT("Open Doors") {
                bm:DOEVENT("Open Doors").
                SET opened TO opened + 1.
            } ELSE IF bm:HASEVENT("Deploy") {
                bm:DOEVENT("Deploy").
                SET opened TO opened + 1.
            } ELSE {
                SET missing TO missing + 1.
            }
        } ELSE {
            SET missing TO missing + 1.
        }
    }
    IF opened > 0 OR missing > 0 {
        mLog("Extend bays opened: " + opened + "  unavailable: " + missing + ".").
        WAIT 1.
    }
}

GLOBAL FUNCTION phaseAnts {
    phaseExtendAnts().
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
    WAIT UNTIL _isParkingOrbitStable() OR ABORT.
    IF ABORT { RETURN. }
    IF NOT _parkingControllerHandoff() { RETURN. }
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
    // The broad orbit gate can pass before MJ finishes its circularization
    // node. The installed bridge exposes ASCENT, but not NODE. MJ ascent
    // completes only after its circularization node has finished.
    IF _launchHasAtmosphere() AND ADDONS:MJ:AVAILABLE {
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

// ── Staging ──────────────────────────────────────────────────

// ── Private helpers ──────────────────────────────────────────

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
    RETURN SHIP:PERIAPSIS > PARKING_ALT * 0.90
        AND SHIP:APOAPSIS < PARKING_ALT * 1.10
        AND SHIP:APOAPSIS > PARKING_ALT * 0.90.
}

LOCAL FUNCTION _deployFairing {
    LOCAL parts IS SHIP:PARTSTAGGED("main_fairing").
    IF parts:LENGTH = 0 {
        mLogWarn("No part tagged 'main_fairing' — skipping fairing deploy.").
        RETURN.
    }
    LOCAL fairingPart IS parts[0].
    IF NOT fairingPart:HASMODULE("ModuleProceduralFairing") {
        mLogWarn("main_fairing has no ModuleProceduralFairing.").
        RETURN.
    }
    LOCAL myMod IS fairingPart:GETMODULE("ModuleProceduralFairing").
    IF myMod:HASEVENT("Deploy") {
        myMod:DOEVENT("Deploy").
        stateSet("fairing_deployed", "true").
        mLog("Fairing deployed at " + ROUND(SHIP:ALTITUDE/1000,1) + "km."
            + " qAtm=" + ROUND(SHIP:Q,6) + " thrustKN=" + ROUND(SHIP:THRUST,3)).
    } ELSE {
        mLogWarn("Fairing Deploy event not available.").
    }
}

GLOBAL FUNCTION phasePark {
    phaseParking().
}

// ── Reboot recovery ─────────────────────────────────────────
// Resolving MJ:ASCENT binds its staging API even on a read. Vacuum
// guidance arms its own watcher at liftoff or on in-flight resume.
IF _launchHasAtmosphere() AND stateGetNum("boot_count", 0) > 1 {
    IF ADDONS:MJ:AVAILABLE AND ADDONS:MJ:ASCENT:ENABLED {
        armAscentStaging().
    }
}
