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
    // A coast setting requires quiet flight even during a continuous
    // ascent burn. Older cached Espoir profiles requested 65 km.
    LOCAL coast IS FAIRING_COAST_ALT > 0.
    IF coast {
        SET fairingAlt TO MAX(fairingAlt, MAX(FAIRING_COAST_ALT, SHIP:BODY:ATM:HEIGHT+2000)).
        mLog("FAIR: waiting for vacuum coast above "+fairingAlt/1000+"km.").
    } ELSE {
        mLog("Waiting for fairing alt " + fairingAlt/1000 + "km...").
    }
    LOCAL quietSince IS -1.
    LOCAL quietStage IS -1.
    UNTIL ABORT {
        LOCAL stable IS SHIP:STATUS = "ORBITING" AND SHIP:PERIAPSIS > SHIP:BODY:ATM:HEIGHT.
        LOCAL highEnough IS SHIP:ALTITUDE >= fairingAlt OR stable.
        IF highEnough AND NOT coast { BREAK. }
        IF highEnough AND SHIP:ALTITUDE > SHIP:BODY:ATM:HEIGHT AND SHIP:Q = 0
                AND (stable OR (SHIP:VERTICALSPEED >= 0 AND STAGE:READY))
                AND SHIP:CONTROL:MAINTHROTTLE <= 0 AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0
                AND SHIP:THRUST >= 0 AND SHIP:THRUST <= 0.001 {
            IF quietSince < 0 OR STAGE:NUMBER <> quietStage {
                SET quietSince TO TIME:SECONDS.
                SET quietStage TO STAGE:NUMBER.
            } ELSE IF TIME:SECONDS - quietSince >= 2 { BREAK. }
        } ELSE {
            SET quietSince TO -1.
        }
        WAIT 0.1.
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
    LOCAL stowed IS stowedRelayParts().
    IF stowed:LENGTH > 0 { mLog("STATS ANTS scansat_core2 antennas and panels reserved for deployment after separation."). }
    LOCAL deployables IS FALSE.
    IF SHIP:PARTSTAGGED("extend_bay"):LENGTH > 0 {
        SET deployables TO TRUE.
    }
    FOR p IN SHIP:PARTS {
        IF NOT stowed:CONTAINS(p:UID) AND (p:HASMODULE("ModuleDeployableAntenna")
                OR p:HASMODULE("ModuleDeployableSolarPanel")) {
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
    IF FAIRING_COAST_ALT > 0 AND SHIP:PARTSTAGGED("main_fairing"):LENGTH > 0 {
        // Re-run the clearance wait even when rebooting directly into ANTS.
        LOCAL clearSince IS TIME:SECONDS.
        UNTIL ABORT {
            IF SHIP:ALTITUDE <= SHIP:BODY:ATM:HEIGHT OR SHIP:Q <> 0 {
                SET clearSince TO TIME:SECONDS.
            } ELSE IF TIME:SECONDS-clearSince >= 5 { BREAK. }
            WAIT 0.1.
        }
        IF ABORT { RETURN. }
        LOCAL basePart IS SHIP:PARTSTAGGED("main_fairing")[0].
        IF stateGet("fairing_deployed","false") <> "true"
                OR NOT basePart:HASMODULE("ModuleProceduralFairing")
                OR basePart:GETMODULE("ModuleProceduralFairing"):HASEVENT("Deploy") {
            mLogWarn("ANTS: fairing release unconfirmed. Keeping hardware folded through PARK.").
            nextPhase(launchSeq). RETURN.
        }
    }
    _openExtendBays().
    IF ABORT { RETURN. }
    mLog("STATS launch extend altM="+ROUND(SHIP:ALTITUDE,1)
        +" qAtm="+SHIP:Q+" thrustKN="+ROUND(SHIP:THRUST,3)).
    FOR p IN SHIP:PARTS {
        IF p:HASMODULE("ModuleDeployableSolarPanel") AND NOT stowed:CONTAINS(p:UID) {
            LOCAL sm IS p:GETMODULE("ModuleDeployableSolarPanel").
            IF sm:HASEVENT("Extend Solar Panel") { sm:DOEVENT("Extend Solar Panel"). }
        }
    }
    mLog("Solar panels deployed.").
    extendCarrierAntennas(stowed).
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
        mLog("STATS launch fairing deployed altM=" + ROUND(SHIP:ALTITUDE,1)
            + " qAtm=" + ROUND(SHIP:Q,6) + " thrustKN=" + ROUND(SHIP:THRUST,3)).
    } ELSE {
        mLogWarn("Fairing Deploy event not available.").
    }
}
