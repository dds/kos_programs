// FAIR and ANTS hardware operations on the outbound stack.
@LAZYGLOBAL OFF.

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

// Inboard radar panels cannot swing through the carrier. Index the entire
// tagged branch, including panels on children of the experiment or battery.
LOCAL FUNCTION _launchStowedPanels {
    LOCAL ids IS LIST().
    LOCAL pending IS SHIP:PARTSTAGGED("scansat_decoupler2").
    LOCAL i IS 0.
    UNTIL i >= pending:LENGTH {
        LOCAL part_ IS pending[i].
        ids:ADD(part_:UID).
        FOR child IN part_:CHILDREN { pending:ADD(child). }
        SET i TO i+1.
    }
    RETURN ids.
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
    LOCAL stowed IS _launchStowedPanels().
    IF stowed:LENGTH > 0 { mLog("Keeping scansat_core2 panels folded until clear."). }
    FOR p IN SHIP:PARTS {
        IF p:HASMODULE("ModuleDeployableSolarPanel") AND NOT stowed:CONTAINS(p:UID) {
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
