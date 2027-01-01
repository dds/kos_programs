// ============================================================
// science.ks  —  Science collection library  (0:/lib/science.ks)
// ============================================================

// --- Config defaults owned by this file ---
GLOBAL AUTO_TRANSMIT IS 1.
GLOBAL SCIENCE_OPS_HOLD IS 0.
GLOBAL SCIENCE_OPS_RUN_ALL IS 1.
GLOBAL SCIENCE_SURVEY_POINTS IS LIST().
GLOBAL SCI_LOG_INTERVAL IS 60.
GLOBAL EVA_BIOMES IS "".

GLOBAL scienceActive    IS FALSE.
GLOBAL sciLastBiome     IS "".
GLOBAL sciLastSituation IS "".


GLOBAL FUNCTION scienceInit {
    SET scienceActive TO TRUE.

    IF ADDONS:SCANSAT:AVAILABLE {
        SET sciLastBiome TO ADDONS:SCANSAT:GETBIOME(SHIP:BODY, SHIP:GEOPOSITION).
    } ELSE {
        SET sciLastBiome TO "unknown".
    }
    SET sciLastSituation TO SHIP:STATUS.

    mLog("Science monitor active. Starting Biome=" + sciLastBiome).

    // Set up a pacing clock
    LOCAL checkInterval IS 5. // Check every 5 seconds
    LOCAL nextCheck IS TIME:SECONDS + checkInterval.

    // This trigger now sleeps for 250 frames at a time!
    WHEN scienceActive AND TIME:SECONDS > nextCheck THEN {
        SET nextCheck TO TIME:SECONDS + checkInterval. // Reset clock

        LOCAL currentBiome IS "unknown".
        IF ADDONS:SCANSAT:AVAILABLE {
            SET currentBiome TO ADDONS:SCANSAT:GETBIOME(SHIP:BODY, SHIP:GEOPOSITION).
        }
        LOCAL currentSit IS SHIP:STATUS.

        IF (currentBiome <> sciLastBiome OR currentSit <> sciLastSituation) {
            // ... (keep all your existing science collection/logging logic here) ...
        }

        IF scienceActive {
            PRESERVE.
        }
    }
}

GLOBAL FUNCTION scienceShutdown {
    SET scienceActive TO FALSE.
    mLog("Science monitor deactivated.").
}

GLOBAL FUNCTION scienceRunAll {
    LOCAL ran     IS 0.
    LOCAL skipped IS 0.

    FOR p IN SHIP:PARTS {
        IF p:HASMODULE("ModuleScienceExperiment") {
            LOCAL result IS _runExperiment(p, "ModuleScienceExperiment").
            IF result { SET ran TO ran + 1. }
            ELSE      { SET skipped TO skipped + 1. }
        }
        IF p:HASMODULE("DMModuleScienceAnimate") {
            LOCAL result IS _runExperiment(p, "DMModuleScienceAnimate").
            IF result { SET ran TO ran + 1. }
            ELSE      { SET skipped TO skipped + 1. }
        }
        IF p:HASMODULE("DMBasicScienceModule") {
            LOCAL result IS _runExperiment(p, "DMBasicScienceModule").
            IF result { SET ran TO ran + 1. }
            ELSE      { SET skipped TO skipped + 1. }
        }
    }

    mLog("Science run complete: " + ran + " ran, " + skipped + " skipped/unavailable.").
    HUDTEXT("Science: " + ran + " experiments run", 3, 2, 13, GREEN, FALSE).
    RETURN ran.
}

GLOBAL FUNCTION scienceTransmitAll {
    LOCAL transmitted IS 0.
    FOR p IN SHIP:PARTS {
        IF p:HASMODULE("ModuleScienceContainer") {
            LOCAL modu IS p:GETMODULE("ModuleScienceContainer").
            IF modu:HASEVENT("Transmit Data") {
                modu:DOEVENT("Transmit Data").
                SET transmitted TO transmitted + 1.
                mLog("Transmitting science from " + p:NAME).
            }
        }
        IF p:HASMODULE("ModuleDataTransmitter") {
            LOCAL modu IS p:GETMODULE("ModuleDataTransmitter").
            IF modu:HASEVENT("Transmit Data") {
                modu:DOEVENT("Transmit Data").
                SET transmitted TO transmitted + 1.
            }
        }
    }
    mLog("Science transmission: " + transmitted + " parts transmitting.").
    RETURN transmitted.
}

GLOBAL FUNCTION scienceStatus {
    // FIXED: Swapped out SHIP:BIOME and SHIP:SITUATION to prevent crashes
    mLog("Science status:"
        + "  body="      + SHIP:ORBIT:BODY:NAME
        + "  biome="     + sciLastBiome
        + "  situation=" + SHIP:STATUS).

    LOCAL available IS 0.
    LOCAL deployed  IS 0.
    LOCAL inoperable IS 0.

    FOR p IN SHIP:PARTS {
        FOR modName IN LIST("ModuleScienceExperiment",
                            "DMModuleScienceAnimate",
                            "DMBasicScienceModule") {
            IF p:HASMODULE(modName) {
                LOCAL modu IS p:GETMODULE(modName).
                // FIXED: Changed 'mod' references to 'modu'
                IF modu:HASFIELD("Deployed") AND modu:GETFIELD("Deployed") = "True" {
                    SET deployed TO deployed + 1.
                } ELSE IF modu:HASFIELD("Inoperable") AND modu:GETFIELD("Inoperable") = "True" {
                    SET inoperable TO inoperable + 1.
                } ELSE IF _experimentAvailable(modu) {
                    SET available TO available + 1.
                }
            }
        }
    }

    mLog("  Experiments: " + available + " available  "
        + deployed + " deployed  "
        + inoperable + " inoperable").

    IF ADDONS:SCANSAT:AVAILABLE {
        scienceScanStatus().
    }
}

GLOBAL FUNCTION scienceCollectAll {
    FOR p IN SHIP:PARTS {
        IF p:HASMODULE("ModuleScienceExperiment") {
            LOCAL modu IS p:GETMODULE("ModuleScienceExperiment").
            IF modu:HASEVENT("Collect Data") { modu:DOEVENT("Collect Data"). }
            IF modu:HASEVENT("Reset Experiment") { modu:DOEVENT("Reset Experiment"). }
        }
    }
    mLog("All experiments collected/reset.").
}

GLOBAL FUNCTION phaseScienceOps {
    UNLOCK STEERING.
    LOCK THROTTLE TO 0.
    UNLOCK THROTTLE.
    SET SAS TO TRUE.
    orbitSummary().
    scienceStatus().
    // A survey flight may reserve its empty thermometers for the sites.
    LOCAL ran IS 0.
    IF SCIENCE_OPS_RUN_ALL <> 0 { SET ran TO scienceRunAll(). }
    WAIT 10.
    scienceStatus().
    mLog("STATS science-ops body=" + SHIP:BODY:NAME
        + " status=" + SHIP:STATUS
        + " PeKm=" + ROUND(SHIP:PERIAPSIS / 1000, 1)
        + " ApKm=" + ROUND(SHIP:APOAPSIS / 1000, 1)
        + " ran=" + ran).
    IF SCIENCE_OPS_HOLD <> 0 {
        missionExcursionCommands().
        mLog("STATS science-ops result=survey-hold remainingDv="
            + ROUND(SHIP:DELTAV:VACUUM, 1)).
        mLog("Science hold: inspect stored data and complete any required readings before advancing.").
        FOR site IN SCIENCE_SURVEY_POINTS {
            PRINT "Temperature site: lat " + site[0] + ", lon " + site[1]
                + ", above " + (site[2] / 1000) + " km ASL.".
        }
        PRINT "Review stored science and remaining fuel before advancing to the next phase.".
        LOCAL current IS stateGet("phase", "").
        LOCAL i IS 0.
        UNTIL i >= xferSeq:LENGTH {
            IF xferSeq[i] = current {
                IF i + 1 < xferSeq:LENGTH {
                    PRINT "To continue to " + xferSeq[i + 1] + ", run:".
                    PRINT "RUNPATH(" + CHAR(34) + "0:/cmd/setphase.ks" + CHAR(34)
                        + ", " + CHAR(34) + xferSeq[i + 1] + CHAR(34) + ").".
                    PRINT "REBOOT.".
                }
                BREAK.
            }
            SET i TO i + 1.
        }
        yieldToPrompt(). RETURN.
    }
    nextPhase(xferSeq).
}

GLOBAL FUNCTION phaseScienceOpsLow {
    phaseScienceOps().
}

// Coverage per scan type from the Kos-Scansat addon:
// GETCOVERAGE(body, type) returns 0-100. -1 list = unavailable.
GLOBAL FUNCTION scienceScanCoverage {
    LOCAL cov IS LEXICON().
    IF NOT ADDONS:SCANSAT:AVAILABLE { RETURN cov. }
    LOCAL typesRaw IS ADDONS:SCANSAT:ALLSCANTYPES.
    IF typesRaw:ISTYPE("List") {
        FOR t IN typesRaw {
            cov:ADD(t, ADDONS:SCANSAT:GETCOVERAGE(SHIP:BODY, t)).
        }
    }
    RETURN cov.
}

GLOBAL FUNCTION scienceScanStatus {
    PARAMETER cov IS scienceScanCoverage().
    IF NOT ADDONS:SCANSAT:AVAILABLE {
        mLogWarn("SCANsat not available.").
        RETURN.
    }
    LOCAL line IS "".
    FOR t IN cov:KEYS {
        IF cov[t] > 0 { SET line TO line + t + "=" + ROUND(cov[t], 1) + "% ". }
    }
    IF line = "" { SET line TO "none yet". }
    mLog("Scan coverage @ " + SHIP:BODY:NAME + ": " + line:TRIM).
    mLog("STATS scansat coverage body=" + SHIP:BODY:NAME
        + " " + line:TRIM).
}

GLOBAL FUNCTION scienceScanLoop {
    UNTIL NOT scienceActive {
        scienceScanStatus().
        WAIT SCI_LOG_INTERVAL.
    }
}

LOCAL FUNCTION _runExperiment {
    PARAMETER part.
    PARAMETER modName.

    LOCAL modu IS part:GETMODULE(modName).

    IF NOT _experimentAvailable(modu) { RETURN FALSE. }

    LOCAL runEvents IS LIST(
        "Deploy Experiment",
        "Run Experiment",
        "Collect Data",
        "Observe",
        "Log Data",
        "Take Data"
    ).

    FOR evt IN runEvents {
        // FIXED: Changed 'mod' to 'modu' to match the declared local variable
        IF modu:HASEVENT(evt) {
            modu:DOEVENT(evt).
            
            // FIXED: Swapped out broken suffixes for global tracked variables
            mLog("Science: ran '" + evt + "' on " + part:NAME
                + "  biome=" + sciLastBiome
                + "  situation=" + SHIP:STATUS).

            IF AUTO_TRANSMIT > 0 {
                WAIT 1.
                IF modu:HASEVENT("Transmit Data") { modu:DOEVENT("Transmit Data"). }
            }
            RETURN TRUE.
        }
    }
    RETURN FALSE.
}

LOCAL FUNCTION _experimentAvailable {
    PARAMETER modu.
    IF modu:HASFIELD("Inoperable") AND modu:GETFIELD("Inoperable") = "True" { RETURN FALSE. }
    IF modu:HASFIELD("Deployed")   AND modu:GETFIELD("Deployed")   = "True" { RETURN FALSE. }
    LOCAL runEvents IS LIST(
        "Deploy Experiment", "Run Experiment",
        "Collect Data", "Observe", "Log Data", "Take Data"
    ).
    FOR evt IN runEvents {
        IF modu:HASEVENT(evt) { RETURN TRUE. }
    }
    RETURN FALSE.
}

// ============================================================
// phaseEvaScience — placeholder handler. The EVA science mission
// flow isn't built yet (kOS there is expected to do little more
// than boot and log); this exists so the phase binds instead of
// crashing the binder wherever science+orbit happen to be loaded
// (flight-found via the scansat band). Logs and yields to the
// operator; advance manually with setphase when done.
// ============================================================
GLOBAL FUNCTION phaseEvaScience {
    mLog("EVA_SCIENCE: no automated flow yet — manual ops.").
    mLog("Advance with: RUNPATH('0:/cmd/setphase.ks', '<next>').").
    yieldToPrompt().
}
