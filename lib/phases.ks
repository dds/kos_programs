// ============================================================
// phases.ks  —  Generic phase machine  (0:/lib/phases.ks)
// ============================================================

// --- Config defaults owned by this file ---
GLOBAL KEEP_WARP IS 0.
GLOBAL EVA_BIOMES IS "".
GLOBAL COAST_AUTO_WARP IS 0.
GLOBAL COAST_AUTO_WARP_MIN IS 60.
GLOBAL COAST_WARP_5M_LIMIT IS 300.
GLOBAL COAST_WARP_1H_LIMIT IS 3600.
GLOBAL COAST_WARP_5H_LIMIT IS 18000.
GLOBAL COAST_WARP_3D_LIMIT IS 64800.
GLOBAL COAST_WARP_10D_LIMIT IS 216000.
GLOBAL COAST_WARP_50D_LIMIT IS 1080000.
GLOBAL COAST_WARP_MAX_RATE IS 6.
GLOBAL COAST_HEALTH_CHECK IS 1.
GLOBAL PHASES_HAS_SOLAR IS FALSE.
GLOBAL DONE_SOLAR_ALIGN IS 1.

GLOBAL phaseShouldYield IS FALSE.
GLOBAL phaseYieldNotice IS "".
GLOBAL launchSeq IS LIST().
GLOBAL xferSeq IS LIST().

GLOBAL FUNCTION yieldToPrompt {
    PARAMETER notice IS "".
    SET phaseYieldNotice TO notice.
    SET phaseShouldYield TO TRUE.
}

GLOBAL FUNCTION phaseMapSet {
    PARAMETER phaseMap.
    PARAMETER phaseName.
    PARAMETER handler.
    IF phaseMap:HASKEY(phaseName) { phaseMap:REMOVE(phaseName). }
    phaseMap:ADD(phaseName, handler).
}

GLOBAL FUNCTION phaseHandlerMap {
    RETURN LEXICON().
}

GLOBAL FUNCTION phaseBandForPhase {
    PARAMETER phaseName.
    LOCAL phase IS phaseName.
    LOCAL defaultBand IS "".
    IF phase = "" OR phase:CONTAINS("MAIN") {
        SET defaultBand TO "LAUNCH".
    }
    RETURN bootLibBandForPhase(phase, defaultBand).
}

GLOBAL FUNCTION phaseBand {
    RETURN phaseBandForPhase(stateGet("phase", "")).
}

GLOBAL FUNCTION rocketMain {
    PARAMETER seqBuilder.
    PARAMETER phaseMapBuilder.

    LOCAL seq IS phaseSequenceEnsurePrelaunch(seqBuilder:CALL()).
    SET launchSeq TO seq.
    SET xferSeq TO seq.
    bootEnsureInitialPhase(seq).
    runPhases(phaseMapBuilder:CALL()).
}

GLOBAL FUNCTION phaseInLoadedBand {
    PARAMETER phaseName.
    LOCAL requiredBand IS phaseBandForPhase(phaseName).
    RETURN requiredBand <> "" AND requiredBand = stateGet("lib_band", "").
}

GLOBAL FUNCTION phaseParkingReload {
    phaseParking().
    LOCAL nxt IS stateGet("phase", "").
    IF phaseInLoadedBand(nxt) {
        mLog("Parking checkpoint: " + nxt + " already loaded - continuing.").
        RETURN.
    }
    LOCAL requiredBand IS phaseBandForPhase(nxt).
    stateSaveReloadState("PARKING_ORBIT", nxt, requiredBand).
    mLog("Parking orbit reload point - auto-rebooting for " + nxt + ".").
    HUDTEXT("Parking orbit: rebooting for " + nxt + "...",
        5, 2, 15, CYAN, FALSE).
    WAIT 5.
    REBOOT.
}

GLOBAL FUNCTION runPhases {
    PARAMETER phaseMap.
    SET phaseShouldYield TO FALSE.
    SET phaseYieldNotice TO "".
    LOCAL lastPhase IS "".
    LOCAL repeats IS 0.

    UNTIL FALSE {
        LOCAL phase IS stateGet("phase", "DONE").
        LOCAL handled IS FALSE.
        // A handler returning without advancing, yielding, or
        // rebooting would spin here silently (e.g. a sticky ABORT
        // flag making early-returns). Three strikes -> hold.
        IF phase = lastPhase {
            SET repeats TO repeats + 1.
            IF repeats >= 3 {
                mLogError("Phase " + phase + " returned " + repeats
                    + "x without progress — holding. (Sticky ABORT?"
                    + " Clear with SET ABORT TO FALSE.)").
                yieldToPrompt().
                RETURN.
            }
        } ELSE {
            SET lastPhase TO phase.
            SET repeats TO 0.
        }
        // Re-pin the active phase at entry. Phase handlers may wait,
        // reboot, or yield before they reach nextPhase(); reboot must
        // resume the phase that actually started running.
        stateSet("phase", phase).
        mLogPhase(phase).
        _logPhaseStats(phase).
        IF phaseMap:HASKEY(phase) {
            phaseMap[phase]:CALL().
            IF phaseShouldYield { RETURN. }
            SET handled TO TRUE.
        }
        IF NOT handled AND phase = "DONE" {
            phaseDone().
            RETURN.
        }
        IF NOT handled {
            LOCAL loadedBand IS stateGet("lib_band", "").
            LOCAL requiredBand IS bootLibBandForPhase(phase, "").
            IF requiredBand = loadedBand {
                dependencyBindPhase(phaseMap, phase).
                IF phaseMap:HASKEY(phase) {
                    phaseMap[phase]:CALL().
                    IF phaseShouldYield { RETURN. }
                    SET handled TO TRUE.
                }
                IF NOT handled {
                    mLogError("Phase " + phase + " handler missing in loaded band " + loadedBand + ".").
                    PRINT " ".
                    PRINT "  PHASE HANDLER MISSING: " + phase.
                    PRINT "  Loaded band: " + loadedBand + ".".
                    PRINT "  Check dependencies.ks and loaded libraries.".
                    yieldToPrompt().
                    RETURN.
                }
            } ELSE {
                stateSaveReloadState("PHASE_BAND_CHANGE", phase, requiredBand).
                mLog("Phase " + phase + " requires a different library band. Reboot to continue.").
                // Band changes auto-reboot: reboots are the system's
                // resumable primitive, and waiting on an operator was
                // flight-found fatal in atmosphere and merely annoying
                // everywhere else. The 5s notice gives a watching
                // operator time to react.
                HUDTEXT("Band change: rebooting for " + phase + "...",
                    5, 2, 15, CYAN, FALSE).
                mLogWarn("Auto-rebooting into band " + requiredBand
                    + " for phase " + phase + ".").
                WAIT 5.
                REBOOT.
            }
        }
    }
}

LOCAL FUNCTION _logPhaseStats {
    PARAMETER phase.
    mLog("STATS phase entry phase=" + phase
        + " body=" + SHIP:BODY:NAME
        + " status=" + SHIP:STATUS
        + " PeKm=" + ROUND(SHIP:PERIAPSIS/1000,1)
        + " ApKm=" + ROUND(SHIP:APOAPSIS/1000,1)
        + " inc=" + ROUND(SHIP:ORBIT:INCLINATION,2)
        + " ecc=" + ROUND(SHIP:ORBIT:ECCENTRICITY,4)
        + " band=" + stateGet("lib_band", "")
        + " free=" + ROUND(CORE:VOLUME:FREESPACE,0)).
    IF phase = "LAND_DEORBIT" AND CORE:VOLUME:FREESPACE < 60000 {
        mLogWarn("STATS deorbit storage below goal free=" + CORE:VOLUME:FREESPACE + " goal=60000").
    }
}

GLOBAL FUNCTION nextPhase {
    PARAMETER seq.

    // A shared cutoff fault (or another explicit hold) cannot be erased by
    // a legacy caller advancing unconditionally after its helper returns.
    IF phaseShouldYield { RETURN stateGet("phase", ""). }
    LOCAL current IS stateGet("phase", seq[0]).
    LOCAL i IS 0.
    UNTIL i >= seq:LENGTH {
        IF seq[i] = current {
            IF i + 1 < seq:LENGTH {
                LOCAL nxt IS seq[i + 1].
                stateSet("phase", nxt).
                // Clear only AFTER the next phase is durable. A save
                // between burn cleanup and here still knows XING flew.
                IF current = "XING" { stateRemovePrefix("burn_departure_"). }
                mLog("Phase: " + current + " -> " + nxt).
                archivePhaseLog().
                RETURN nxt.
            } ELSE {
                stateSet("phase", "DONE").
                IF current = "XING" { stateRemovePrefix("burn_departure_"). }
                archivePhaseLog().
                RETURN "DONE".
            }
        }
        SET i TO i + 1.
    }
    mLogError("Phase " + current + " not in sequence — holding current phase.").
    stateSet("phase", current).
    archivePhaseLog().
    RETURN current.
}

GLOBAL FUNCTION archivePhaseLog {
    IF HOMECONNECTION:ISCONNECTED {
        archiveLog().
        mLog("Phase log archived.").
    } ELSE {
        mLog("Phase log archive skipped: no KSC link.").
    }
}

// Guarded solar orient for coasts: a no-op unless the solar lib
// loaded this boot and the ship is on a stable trajectory in
// space. Safe to call from anywhere in the preamble's reach.
// KEEP_WARP = 1: do not drop out of warp for BIOME crossings
// during orbit stays (EVA_BIOMES announcements become HUD-only).
// Mission-critical warp stops — burn windows, alarms, reentry —
// are always unconditional.
GLOBAL FUNCTION kacShipAlarmName {
    PARAMETER almName.
    RETURN SHIP:NAME + ": " + almName.
}

// Reboot-safe KAC alarm: reuse a same-name alarm if its time is
// already right, replace it if stale, create it otherwise —
// phase re-entry after a reboot must not mint duplicates
// (flight-found: a stack of 'Return window' alarms).
GLOBAL FUNCTION kacEnsureAlarm {
    PARAMETER almName.
    PARAMETER almUt.
    PARAMETER almNote.
    PARAMETER reuseTolerance IS 60.
    IF NOT ADDONS:KAC:AVAILABLE { RETURN "". }
    LOCAL fullName IS kacShipAlarmName(almName).
    LOCAL alarms IS LISTALARMS("All").
    FOR a IN alarms {
        IF a:NAME = fullName {
            IF a:TIME > TIME:SECONDS AND ABS(a:TIME - almUt) < MAX(0.01,reuseTolerance) { RETURN a:ID. }
            DELETEALARM(a:ID).
        }
    }
    LOCAL alm IS ADDALARM("Raw", almUt, fullName, almNote).
    SET alm:ACTION TO "KillWarp".
    RETURN alm:ID.
}

GLOBAL FUNCTION maneuverEnsureBurnAlarm {
    PARAMETER burnStartUt.
    PARAMETER burnDv.
    PARAMETER label.
    PARAMETER leadSeconds IS 60.
    LOCAL alarmUt IS burnStartUt - leadSeconds.
    IF alarmUt <= TIME:SECONDS { RETURN "". }
    LOCAL alarmId IS kacEnsureAlarm(label,
        alarmUt,
        "dV " + ROUND(burnDv,1) + "m/s. Auto-created by maneuver planner.").
    IF alarmId <> "" {
        mLog("KAC alarm set for " + label + " in "
            + ROUND(alarmUt - TIME:SECONDS, 0) + "s.").
    }
    RETURN alarmId.
}

GLOBAL FUNCTION warpHoldEnabled {
    RETURN KEEP_WARP > 0.
}

GLOBAL FUNCTION warpKacGuarded {
    PARAMETER alarmId IS "".
    PARAMETER label IS "warp".

    IF NOT ADDONS:KAC:AVAILABLE {
        mLogWarn(label + ": warp skipped; KAC unavailable.").
        RETURN FALSE.
    }
    LOCAL alarms IS LISTALARMS("All").
    IF alarmId <> "" {
        FOR a IN alarms {
            IF a:ID = alarmId AND a:TIME > TIME:SECONDS { RETURN TRUE. }
        }
        mLogWarn(label + ": warp skipped; KAC alarm missing or expired.").
        RETURN FALSE.
    }
    FOR a IN alarms {
        IF a:TIME > TIME:SECONDS { RETURN TRUE. }
    }
    mLogWarn(label + ": warp skipped; no future KAC alarm set.").
    RETURN FALSE.
}

GLOBAL FUNCTION setWarpWithKac {
    PARAMETER warpRate.
    PARAMETER label IS "warp".
    PARAMETER alarmId IS "".

    IF warpRate <= 0 {
        SET WARP TO 0.
        RETURN TRUE.
    }
    IF NOT warpKacGuarded(alarmId, label) { RETURN FALSE. }
    SET WARP TO warpRate.
    RETURN TRUE.
}

GLOBAL FUNCTION idealCoastWarpRate {
    PARAMETER waitSeconds.
    LOCAL remaining IS MAX(0, waitSeconds).
    LOCAL maxRate IS MIN(6, MAX(0, COAST_WARP_MAX_RATE)).

    IF remaining < COAST_AUTO_WARP_MIN { RETURN 0. }
    IF remaining < COAST_WARP_5M_LIMIT { RETURN MIN(maxRate, 2). }
    IF remaining <= COAST_WARP_1H_LIMIT { RETURN MIN(maxRate, 3). }
    IF remaining <= COAST_WARP_5H_LIMIT { RETURN MIN(maxRate, 4). }
    IF remaining < COAST_WARP_3D_LIMIT { RETURN MIN(maxRate, 4). }
    IF remaining < COAST_WARP_10D_LIMIT { RETURN MIN(maxRate, 5). }
    IF remaining < COAST_WARP_50D_LIMIT { RETURN MIN(maxRate, 6). }
    RETURN MIN(maxRate, 6).
}

GLOBAL FUNCTION coastAutoWarp {
    PARAMETER endUt.
    PARAMETER label IS "coast".
    PARAMETER alarmId IS "".

    LOCAL waitSeconds IS MAX(0, endUt - TIME:SECONDS).
    IF COAST_AUTO_WARP > 0 AND waitSeconds >= COAST_AUTO_WARP_MIN {
        LOCAL warpRate IS idealCoastWarpRate(waitSeconds).
        IF warpRate > 0
                AND setWarpWithKac(warpRate, label + " auto-warp", alarmId) {
            mLog(label + ": auto-warp " + warpRate
                + " for " + ROUND(waitSeconds, 0) + "s.").
            RETURN TRUE.
        }
    }
    RETURN FALSE.
}

GLOBAL FUNCTION coastEnsureHealthAlarm {
    PARAMETER healthUt.
    PARAMETER label IS "Coast health".

    IF healthUt <= TIME:SECONDS { RETURN "". }
    LOCAL alarmId IS kacEnsureAlarm(label,
        healthUt,
        "Auto-created by coast health check.").
    IF alarmId <> "" {
        mLog("KAC alarm set for " + label + " in "
            + ROUND(healthUt - TIME:SECONDS, 0) + "s.").
    }
    RETURN alarmId.
}

LOCAL FUNCTION _coastHealthPoll {
    PARAMETER label.
    PARAMETER statusFull.
    PARAMETER statusCharging.
    PARAMETER fullEc.
    PARAMETER dT.
    PARAMETER minDelta.
    PARAMETER deadlineUt IS 0.

    IF deadlineUt > 0 { SET dT TO MIN(dT, MAX(0, deadlineUt-TIME:SECONDS)). }
    IF dT <= 0 OR ABORT { RETURN FALSE. }
    LOCAL charge IS shipPowerFraction().
    IF charge >= fullEc {
        WAIT dT.
        SET charge TO shipPowerFraction().
        IF charge >= fullEc {
            LOCAL flow IS shipSolarFlow().
            IF flow = 0 {
                mLog("STATS coast health label=" + label
                    + " status=full-no-flow charge="
                    + ROUND(charge * 100, 1)
                    + "pct flow=" + ROUND(flow, 2)).
                RETURN FALSE.
            }
            mLog("STATS coast health label=" + label
                + " status=" + statusFull
                + " charge=" + ROUND(charge * 100, 1)
                + "pct flow=" + ROUND(flow, 2)).
            RETURN TRUE.
        }
    }
    IF deadlineUt > 0 { SET dT TO MIN(dT, MAX(0, deadlineUt-TIME:SECONDS)). }
    IF dT <= 0 OR ABORT { RETURN FALSE. }
    IF shipBatteriesCharging(dT, minDelta) {
        SET charge TO shipPowerFraction().
        mLog("STATS coast health label=" + label
            + " status=" + statusCharging
            + " charge=" + ROUND(charge * 100, 1)
            + "pct flow=" + ROUND(shipSolarFlow(), 2)).
        RETURN TRUE.
    }
    RETURN FALSE.
}

GLOBAL FUNCTION coastHealthCheck {
    PARAMETER label IS "coast".
    PARAMETER deadlineUt IS 0.

    IF COAST_HEALTH_CHECK <= 0 { RETURN TRUE. }
    IF NOT PHASES_HAS_SOLAR { RETURN TRUE. }
    IF NOT shipHasSolarPanels() { RETURN TRUE. }
    IF ABORT OR (deadlineUt > 0 AND TIME:SECONDS >= deadlineUt) { RETURN FALSE. }

    LOCAL fullEc IS SOLAR_CHARGE_FULL_EC.
    LOCAL dT IS SOLAR_CHARGE_CHECK_DT.
    LOCAL minDelta IS SOLAR_CHARGE_CHECK_MIN_DELTA.
    IF _coastHealthPoll(label, "full", "charging", fullEc, dT, minDelta, deadlineUt) {
        RETURN TRUE.
    }
    IF ABORT OR (deadlineUt > 0 AND TIME:SECONDS >= deadlineUt) { RETURN FALSE. }

    mLogWarn(label + ": solar flow/charging unhealthy at "
        + ROUND(shipPowerFraction() * 100, 1)
        + "%; checking solar reorient.").
    orientForSolar(FALSE, TRUE, TRUE, deadlineUt).
    IF _coastHealthPoll(label, "reoriented-full", "reoriented-charging",
            fullEc, dT, minDelta, deadlineUt) {
        RETURN TRUE.
    }

    mLogWarn(label + ": health check failed; batteries still not charging "
        + "(charge=" + ROUND(shipPowerFraction() * 100, 1)
        + "pct flow=" + ROUND(shipSolarFlow(), 2) + ").").
    SET SAS TO TRUE.
    HUDTEXT("Coast health: batteries not charging",
        8, 2, 15, YELLOW, FALSE).
    RETURN FALSE.
}

// Guarded solar-hold tick for long coasts: maintains the solar
// attitude (warp-aware re-aims when panel flow sags) wherever
// the solar lib is aboard; a no-op pass-through otherwise.
GLOBAL FUNCTION trySolarHoldTick {
    PARAMETER refFlow.
    PARAMETER deadlineUt IS 0.
    IF (SHIP:STATUS = "ORBITING" OR SHIP:STATUS = "ESCAPING"
            OR SHIP:STATUS = "SUB_ORBITAL")
            AND PHASES_HAS_SOLAR {
        RETURN solarHoldTick(refFlow,deadlineUt).
    }
    RETURN refFlow.
}

GLOBAL FUNCTION phaseDone {
    UNLOCK ALL.
    missionExcursionCommands().
    mLog("Mission complete: " + SHIP:NAME).
    HUDTEXT("Mission Complete", 10, 2, 20, GREEN, FALSE).
    IF SHIP:STATUS = "LANDED" OR SHIP:STATUS = "SPLASHED" {
        SAS OFF.
        mLog("DONE: surface state detected (" + SHIP:STATUS
            + ") — leaving attitude control idle.").
        yieldToPrompt().
        RETURN.
    }

    SET SAS TO TRUE.
    // On-station ships hold their best solar attitude through
    // DONE (cached axis makes this a quick aim, not a search).
    // PHASE DONE = solar brings the lib along at DONE boots.
    IF PHASES_HAS_SOLAR AND DONE_SOLAR_ALIGN > 0 { orientForSolar(). }
    yieldToPrompt().
}
