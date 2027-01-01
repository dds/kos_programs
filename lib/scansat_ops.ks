// ============================================================
// scansat_ops.ks - SCANsat payload phase implementation
// (0:/lib/scansat_ops.ks)
// ============================================================

// --- Config defaults owned by this file ---
GLOBAL SCANSAT_DECOUPLER_TAG IS "".
GLOBAL SCANSAT_DISPOSE_CARRIER IS 0.
GLOBAL SCANSAT_DISPOSE_BEFORE_RELEASE IS 0.
GLOBAL SCANSAT_STAGE_AFTER_RELEASE IS 0.
GLOBAL SCANSAT_DISPOSE_PE IS -1.
GLOBAL SCANSAT_DISPOSE_MAX_TIME IS 600.
GLOBAL SCANSAT_RECOVERY_PE IS -1.
GLOBAL SCANSAT_RECOVERY_AP IS -1.
GLOBAL SCANSAT_AUTO_DEORBIT IS 0.
GLOBAL SCANSAT_DEORBIT_PE IS -1.
GLOBAL SCANSAT_DEORBIT_MAX_TIME IS 600.
// Legacy profile keys now control monitoring and the low-charge warning only.
GLOBAL SCANSAT_POWER_GUARD IS 0.
GLOBAL SCANSAT_POWER_LOW IS 0.2.
GLOBAL SCANSAT_POWER_RESUME IS 0.5.
GLOBAL SCANSAT_TARGET_COVERAGE IS -1.
GLOBAL SCANSAT_REQUIRED_TYPES IS LIST().
GLOBAL SOLAR_REORIENT_PERIOD IS 0.

LOCAL FUNCTION _payloadSeq {
    RETURN launchSeq.
}

GLOBAL FUNCTION phaseScanSatOps {
    UNLOCK STEERING.
    IF NOT thrustCutoffOk() { RETURN FALSE. }
    SET SAS TO TRUE.

    orbitSummary().
    mLog("SCANsat payload on station at " + getTarget() + ".").

    LOCAL tag IS SCANSAT_DECOUPLER_TAG.
    LOCAL recovered IS stateGet("scansat_recovered", "false") = "true".
    IF recovered OR stateGet("scansat_released_time", "") <> "" {
        IF NOT recovered {
            mLog("STATS scansat-ops resume PeKm=" + ROUND(SHIP:PERIAPSIS/1000,1)
                + " ApKm=" + ROUND(SHIP:APOAPSIS/1000,1)).
            stateSet("scansat_recovered", "true").
        }
        _scanSatOnStation().
        RETURN.
    }

    // Aim before separating hardware. An attached mapper aims on station.
    IF tag <> "" OR SCANSAT_DISPOSE_BEFORE_RELEASE > 0 OR SCANSAT_DISPOSE_CARRIER > 0 {
        orientForSolar(FALSE,TRUE).
    }
    IF tag <> "" AND SHIP:PARTSTAGGED(tag):LENGTH = 0 {
        mLogWarn("SCANsat decoupler tag '" + tag
            + "' missing in ops; assuming payload was already released.").
        stateSet("scansat_released_time", TIME:SECONDS).
        stateSet("scansat_recovered", "true").
        _scanSatOnStation().
        RETURN.
    }

    IF SCANSAT_DISPOSE_BEFORE_RELEASE > 0 {
        IF NOT _scanSatImpactThenRecover(tag) { RETURN. }
        nextPhase(_payloadSeq()).
        RETURN.
    }

    IF tag <> "" {
        LOCAL released IS _releaseTaggedPayload(tag, "SCANsat").
        IF NOT released {
            mLogError("SCANsat release failed - tag '" + tag
                + "' missing or not decouplable.").
            HUDTEXT("ERROR: SCANsat not released", 8, 2, 16, RED, FALSE).
            RETURN.
        }
        mLog("SCANsat payload released.").
        HUDTEXT("SCANsat released", 5, 2, 16, GREEN, FALSE).
    } ELSE {
        mLog("SCANsat mapper stays attached.").
    }

    stateSet("scansat_released_time", TIME:SECONDS).

    IF SCANSAT_DISPOSE_CARRIER > 0 {
        _disposeScanSatCarrier().
        nextPhase(_payloadSeq()).
    } ELSE {
        _scanSatOnStation().
    }
}

// Monitor the map and power without changing any scanner's operating state.
// Only explicit auto-deorbit missions may act on required-type coverage.
LOCAL FUNCTION _scanSatOnStation {
    PRINT "SCANsat control is manual. Enable the sensors you want and check battery load.".
    orientForSolar(FALSE,TRUE).
    LOCAL baseline IS scienceScanCoverage().
    scienceScanStatus(baseline).
    IF SCANSAT_AUTO_DEORBIT > 0 {
        IF _scanSatMonitor(baseline,TRUE) AND NOT ABORT { _scanSatSelfDeorbit(). }
        RETURN.
    }
    IF SCANSAT_POWER_GUARD > 0 AND NOT _scanSatMonitor(baseline,FALSE) { RETURN. }
    IF ABORT { yieldToPrompt(). RETURN. }
    nextPhase(_payloadSeq()).
}

LOCAL FUNCTION _scanSatRequiredTypes {
    IF SCANSAT_REQUIRED_TYPES:LENGTH = 0 {
        RETURN LIST("LOW_RES_ALTIMETRY", "LOW_RES_RESOURCES", "BIOME").
    }
    RETURN SCANSAT_REQUIRED_TYPES.
}

LOCAL FUNCTION _scanSatTypeMatches {
    PARAMETER scanType.
    PARAMETER requiredType.
    LOCAL t IS scanType:TOLOWER.
    LOCAL _r IS requiredType:TOLOWER.
    IF t = _r { RETURN TRUE. }
    IF _r:CONTAINS("alt") {
        RETURN t:CONTAINS("alt")
            AND (t:CONTAINS("low") OR t:CONTAINS("lo")).
    }
    IF _r:CONTAINS("resource") {
        RETURN t:CONTAINS("resource")
            AND (t:CONTAINS("low") OR t:CONTAINS("lo")).
    }
    IF _r:CONTAINS("biome") {
        RETURN t:CONTAINS("biome").
    }
    RETURN t:CONTAINS(_r).
}

LOCAL FUNCTION _scanSatCoverageFor {
    PARAMETER coverage.
    PARAMETER requiredType.
    LOCAL best IS -1.
    FOR scanType IN coverage:KEYS {
        IF _scanSatTypeMatches(scanType, requiredType) {
            SET best TO MAX(best, coverage[scanType]).
        }
    }
    RETURN best.
}

LOCAL FUNCTION _scanSatMapDone {
    PARAMETER coverage, requiredTypes, targetCoverage.
    LOCAL done IS requiredTypes:LENGTH > 0.
    LOCAL line IS "".
    FOR requiredType IN requiredTypes {
        LOCAL pct IS _scanSatCoverageFor(coverage, requiredType).
        SET line TO line + requiredType + "=".
        IF pct < 0 {
            SET line TO line + "missing ".
            SET done TO FALSE.
        } ELSE {
            SET line TO line + ROUND(pct, 1) + "% ".
            IF NOT (pct >= targetCoverage AND pct <= 100) { SET done TO FALSE. }
        }
    }
    mLog("STATS scansat required-coverage target="
        + ROUND(targetCoverage, 1) + " " + line:TRIM).
    RETURN done.
}

// For non-disposal missions preserve the original 95% completion rule
// for types seen gaining coverage. Missing data never implies completion.
LOCAL FUNCTION _scanSatActiveDone {
    PARAMETER baseline, activeTypes, coverage, goal.
    FOR t IN coverage:KEYS {
        IF baseline:HASKEY(t) AND coverage[t] > baseline[t]+0.05 AND NOT activeTypes:CONTAINS(t) {
            activeTypes:ADD(t).
        }
    }
    IF activeTypes:LENGTH = 0 { RETURN FALSE. }
    FOR t IN activeTypes {
        IF NOT coverage:HASKEY(t) OR NOT (coverage[t] >= goal AND coverage[t] <= 100) { RETURN FALSE. }
    }
    RETURN TRUE.
}

LOCAL FUNCTION _scanSatMonitor {
    PARAMETER baseline, disposal.
    LOCAL goal IS 95.
    IF disposal { SET goal TO 99. }
    IF SCANSAT_TARGET_COVERAGE >= 0 { SET goal TO SCANSAT_TARGET_COVERAGE. }
    LOCAL requiredTypes IS _scanSatRequiredTypes().
    LOCAL activeTypes IS LIST().
    LOCAL warned IS FALSE.
    LOCAL lastOrient IS TIME:SECONDS.
    LOCAL reorientPeriod IS 43200.
    IF SOLAR_REORIENT_PERIOD > 0 { SET reorientPeriod TO SOLAR_REORIENT_PERIOD. }
    LOCAL nextStatus IS TIME:SECONDS+600.
    IF disposal {
        mLog("SCANsat self-deorbit requires " + goal + "% for " + requiredTypes:JOIN(", ") + ".").
        SET nextStatus TO 0.
    }
    UNTIL ABORT {
        IF disposal AND stateGet("scansat_deorbit_requested","false") = "true" {
            mLogWarn("SCANsat deorbit override requested before required coverage.").
            RETURN TRUE.
        }
        LOCAL frac IS shipPowerFraction().
        IF NOT warned AND frac <= SCANSAT_POWER_LOW {
            mLogWarn("Low SCANsat battery. Check scanner load and sunlight.").
            HUDTEXT("Low EC. Check scanner load",8,2,15,YELLOW,FALSE).
            SET warned TO TRUE.
        } ELSE IF frac >= SCANSAT_POWER_RESUME { SET warned TO FALSE. }
        IF TIME:SECONDS-lastOrient > reorientPeriod {
            LOCAL savedWarp IS WARP.
            SET WARP TO 0.
            WAIT 2.
            IF NOT ABORT { orientForSolar(FALSE,TRUE). }
            SET lastOrient TO TIME:SECONDS.
            IF savedWarp > 0 AND NOT ABORT {
                setWarpWithKac(savedWarp,"SCANSAT solar reorient restore").
            }
        }
        IF TIME:SECONDS >= nextStatus AND NOT ABORT {
            SET nextStatus TO TIME:SECONDS+600.
            LOCAL coverage IS scienceScanCoverage().
            scienceScanStatus(coverage).
            mLog("STATS scansat manual charge="+ROUND(frac*100,1)+"pct flow="+ROUND(shipSolarFlow(),2)).
            IF disposal {
                IF _scanSatMapDone(coverage,requiredTypes,goal) { RETURN TRUE. }
            } ELSE IF _scanSatActiveDone(baseline,activeTypes,coverage,goal) {
                mLog("STATS scansat mapping complete types="+activeTypes:JOIN(",")).
                RETURN TRUE.
            }
        }
        WAIT 5.
    }
    yieldToPrompt().
    RETURN FALSE.
}

LOCAL FUNCTION _scanSatSelfDeorbit {
    LOCAL targetPe IS 30000.
    IF SCANSAT_DEORBIT_PE >= 0 {
        SET targetPe TO SCANSAT_DEORBIT_PE.
    }
    IF SHIP:PERIAPSIS < targetPe {
        mLog("SCANsat already on impact trajectory; Pe="
            + ROUND(SHIP:PERIAPSIS / 1000, 1) + "km.").
        stateSet("scansat_deorbit_complete", "true").
        WAIT UNTIL FALSE.
        RETURN.
    }

    mLog("STATS scansat-self-deorbit setup PeKm="
        + ROUND(SHIP:PERIAPSIS/1000,1)
        + " ApKm=" + ROUND(SHIP:APOAPSIS/1000,1)
        + " targetPeKm=" + ROUND(targetPe/1000,1)
        + " availThrust=" + ROUND(SHIP:AVAILABLETHRUST,1)).

    IF SHIP:AVAILABLETHRUST <= 0 {
        mLogError("SCANsat cannot self-deorbit: no available thrust.").
        yieldToPrompt().
        RETURN.
    }

    SET SAS TO FALSE.
    LOCK STEERING TO RETROGRADE.
    LOCAL startT IS TIME:SECONDS.
    UNTIL VANG(SHIP:FACING:FOREVECTOR, SHIP:RETROGRADE:FOREVECTOR) < 5
            OR TIME:SECONDS - startT > 60 {
        WAIT 0.1.
    }

    LOCK THROTTLE TO 1.
    LOCAL maxTime IS 600.
    IF SCANSAT_DEORBIT_MAX_TIME > 0 {
        SET maxTime TO SCANSAT_DEORBIT_MAX_TIME.
    }
    UNTIL SHIP:PERIAPSIS < targetPe
            OR SHIP:AVAILABLETHRUST <= 0
            OR TIME:SECONDS - startT > maxTime {
        LOCK STEERING TO RETROGRADE.
        WAIT 0.1.
    }
    IF NOT thrustCutoffOk() { RETURN FALSE. }
    UNLOCK STEERING.
    SET SAS TO TRUE.

    LOCAL status_ IS "complete".
    IF SHIP:PERIAPSIS >= targetPe AND SHIP:AVAILABLETHRUST <= 0 {
        SET status_ TO "out-of-thrust".
    } ELSE IF SHIP:PERIAPSIS >= targetPe {
        SET status_ TO "timeout".
    }
    mLog("STATS scansat-self-deorbit result status=" + status_
        + " PeKm=" + ROUND(SHIP:PERIAPSIS/1000,1)
        + " ApKm=" + ROUND(SHIP:APOAPSIS/1000,1)
        + " durationS=" + ROUND(TIME:SECONDS - startT,1)).

    stateSet("scansat_deorbit_complete", "true").
    mLog("SCANsat self-deorbit complete. Idling until impact/reentry.").
    WAIT UNTIL FALSE.
}

LOCAL FUNCTION _releaseTaggedPayload {
    PARAMETER tagName.
    PARAMETER label.

    LOCAL parts IS SHIP:PARTSTAGGED(tagName).
    IF parts:LENGTH = 0 { RETURN FALSE. }

    LOCAL dc IS parts[0].
    IF dc:HASMODULE("ModuleDecouple") {
        dc:GETMODULE("ModuleDecouple"):DOEVENT("Decouple").
    } ELSE IF dc:HASMODULE("ModuleAnchoredDecoupler") {
        dc:GETMODULE("ModuleAnchoredDecoupler"):DOEVENT("Decouple").
    } ELSE {
        RETURN FALSE.
    }

    WAIT 0.5.
    mLog(label + " released via '" + tagName + "'. Remaining mass: "
        + ROUND(SHIP:MASS,2) + "t.").
    RETURN TRUE.
}

LOCAL FUNCTION _disposeScanSatCarrier {
    LOCAL targetPe IS 0.
    IF SCANSAT_DISPOSE_PE >= 0 {
        SET targetPe TO SCANSAT_DISPOSE_PE.
    }
    LOCAL maxTime IS 600.
    IF SCANSAT_DISPOSE_MAX_TIME > 0 {
        SET maxTime TO SCANSAT_DISPOSE_MAX_TIME.
    }

    WAIT 1.
    mLog("STATS scansat-dispose setup PeKm=" + ROUND(SHIP:PERIAPSIS/1000,1)
        + " ApKm=" + ROUND(SHIP:APOAPSIS/1000,1)
        + " targetPeKm=" + ROUND(targetPe/1000,1)
        + " availThrust=" + ROUND(SHIP:AVAILABLETHRUST,1)).

    IF SHIP:AVAILABLETHRUST <= 0 {
        mLog("STATS scansat-dispose result status=no-thrust PeKm="
            + ROUND(SHIP:PERIAPSIS/1000,1)).
        RETURN.
    }

    SET SAS TO FALSE.
    LOCK STEERING TO SHIP:RETROGRADE.
    LOCAL startT IS TIME:SECONDS.
    LOCAL aligned IS FALSE.
    UNTIL aligned OR TIME:SECONDS - startT > 45 {
        IF VANG(SHIP:FACING:FOREVECTOR, SHIP:RETROGRADE:FOREVECTOR) < 5 {
            SET aligned TO TRUE.
        }
        WAIT 0.1.
    }

    IF NOT aligned {
        mLogWarn("SCANsat carrier disposal starting with poor retrograde alignment.").
    }

    LOCK THROTTLE TO 1.
    UNTIL SHIP:PERIAPSIS < targetPe
            OR SHIP:AVAILABLETHRUST <= 0
            OR TIME:SECONDS - startT > maxTime {
        LOCK STEERING TO SHIP:RETROGRADE.
        WAIT 0.1.
    }
    IF NOT thrustCutoffOk() { RETURN FALSE. }
    UNLOCK STEERING.
    SET SAS TO TRUE.

    LOCAL status_ IS "complete".
    IF SHIP:PERIAPSIS >= targetPe AND SHIP:AVAILABLETHRUST <= 0 {
        SET status_ TO "out-of-thrust".
    } ELSE IF SHIP:PERIAPSIS >= targetPe {
        SET status_ TO "timeout".
    }
    mLog("STATS scansat-dispose result status=" + status_
        + " PeKm=" + ROUND(SHIP:PERIAPSIS/1000,1)
        + " ApKm=" + ROUND(SHIP:APOAPSIS/1000,1)
        + " duration=" + ROUND(TIME:SECONDS - startT,1)).
}

LOCAL FUNCTION _scanSatImpactThenRecover {
    PARAMETER tag.

    LOCAL impactPe IS SCANSAT_DISPOSE_PE.
    IF impactPe < 0 { SET impactPe TO 2000. }

    LOCAL recoveryPe IS SCANSAT_RECOVERY_PE.
    LOCAL recoveryAp IS SCANSAT_RECOVERY_AP.
    IF recoveryPe < 0 { SET recoveryPe TO TARGET_PE. }
    IF recoveryPe < 0 { SET recoveryPe TO 75000. }
    IF recoveryAp < 0 { SET recoveryAp TO TARGET_AP. }
    IF recoveryAp < 0 { SET recoveryAp TO 75000. }

    mLog("STATS scansat-impact-release setup PeKm="
        + ROUND(SHIP:PERIAPSIS/1000,1)
        + " ApKm=" + ROUND(SHIP:APOAPSIS/1000,1)
        + " impactPeKm=" + ROUND(impactPe/1000,1)
        + " recoveryPeKm=" + ROUND(recoveryPe/1000,1)
        + " recoveryApKm=" + ROUND(recoveryAp/1000,1)).

    _disposeScanSatCarrier().

    IF SHIP:PERIAPSIS > impactPe {
        mLogWarn("SCANsat attached disposal did not reach impact Pe; continuing recovery sequence anyway.").
    }

    IF tag <> "" {
        LOCAL released IS _releaseTaggedPayload(tag, "SCANsat").
        IF NOT released {
            mLogError("SCANsat release failed after impact setup - tag '" + tag
                + "' missing or not decouplable.").
            HUDTEXT("ERROR: SCANsat not released", 8, 2, 16, RED, FALSE).
            RETURN FALSE.
        }
    } ELSE {
        mLogWarn("SCANSAT_DECOUPLER_TAG blank - mapper still attached after disposal burn.").
    }

    stateSet("scansat_released_time", TIME:SECONDS).
    mLog("STATS scansat-release result mass=" + ROUND(SHIP:MASS,3)
        + " PeKm=" + ROUND(SHIP:PERIAPSIS/1000,1)
        + " ApKm=" + ROUND(SHIP:APOAPSIS/1000,1)).
    WAIT 0.5.

    IF SCANSAT_STAGE_AFTER_RELEASE > 0 {
        STAGE.
        mLog("SCANsat staged after release.").
        WAIT 1.
        mLog("STATS scansat-stage result mass=" + ROUND(SHIP:MASS,3)
            + " PeKm=" + ROUND(SHIP:PERIAPSIS/1000,1)
            + " ApKm=" + ROUND(SHIP:APOAPSIS/1000,1)
            + " availableThrust=" + ROUND(SHIP:AVAILABLETHRUST,1)).
    }

    SET SAS TO TRUE.
    IF NOT thrustCutoffOk() { RETURN FALSE. }
    WAIT 2.

    stateSet("scansat_recovered", "true").
    mLogWarn("SCANsat released. Orbit correction not available in this band.").
    RETURN TRUE.
}
