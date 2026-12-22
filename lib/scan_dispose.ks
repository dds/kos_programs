// No payload deorbit. The operator reboots into this phase only after
// reviewing the two separations. Use the normal executor and its KAC waits.
@LAZYGLOBAL OFF.
GLOBAL FUNCTION phaseScanDispose {
    LOCAL bodyName IS SHIP:BODY:NAME.
    IF NOT scanDisposalReady() OR HASNODE OR NOT (SHIP:AVAILABLETHRUST > 0)
            OR BURN_STAGE_MAX_EVENTS <> 0 OR BURN_STAGE_MANUAL_WAIT <> 0 {
        PRINT "Disposal held. Check both releases, carrier orbit, node and engine.". yieldToPrompt(). RETURN.
    }
    LOCAL pe IS -5000.
    IF bodyName = "Kerbin" { SET pe TO 25000. }
    LOCAL nd IS planLowerPe(pe).
    IF nd:TIME-TIME:SECONDS < 180 { SET nd:TIME TO nd:TIME+SHIP:ORBIT:PERIOD. }
    WAIT 0.5.
    IF NOT HASNODE OR NEXTNODE <> nd OR NOT scanDisposalReady() {
        PRINT "Disposal interrupted. Inspect the maneuver.". yieldToPrompt(). RETURN.
    }
    IF NOT (nd:ORBIT:BODY = SHIP:BODY AND ABS(nd:ORBIT:PERIAPSIS-pe) <= 1000
            AND nd:DELTAV:MAG > 0 AND nd:DELTAV:MAG < 150
            AND STAGE:DELTAV:VACUUM >= nd:DELTAV:MAG+5 AND STAGE:DELTAV:VACUUM < 1e30) {
        REMOVE nd.
        PRINT "Disposal node failed Pe or active stage budget.". yieldToPrompt(). RETURN.
    }
    LOCAL ok IS executeManeuver().
    IF NOT thrustCutoffOk() OR NOT ok OR HASNODE OR SHIP:BODY:NAME <> bodyName
            OR NOT (SHIP:PERIAPSIS < pe+5000) {
        PRINT "Carrier disposal incomplete. Inspect the actual trajectory.". yieldToPrompt(). RETURN.
    }
    mLogSummary("STATS scan-pair carrier disposal body="+bodyName+" Pe="+SHIP:PERIAPSIS).
    nextPhase(xferSeq).
}
