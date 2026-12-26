// Opportunistic mission branch. Ordinary powered flight is the fallback.
@LAZYGLOBAL OFF.

LOCAL FUNCTION _assistFallback {
    PARAMETER reason.
    mLogSummary("STATS assist mission decision=fallback reason=" + reason).
    // Skip the coast-only phase. A reboot between these durable transitions
    // sees no active flight and makes the same fallback without a new search.
    IF nextPhase(xferSeq) = "ASSIST_COAST" { nextPhase(xferSeq). }
    ELSE { assistFlightHold("assist-coast-missing-from-sequence"). }
}

LOCAL FUNCTION _assistApproved {
    PARAMETER flight. PARAMETER evidence.
    IF NOT HASNODE OR ALLNODES:LENGTH <> 1 OR SHIP <> KUNIVERSE:ACTIVEVESSEL OR NOT assistFlightIdle() { RETURN FALSE. }
    IF flight:HASKEY("arrivalPeUt") {
        LOCAL seconds IS arrivalBurnSeconds(NEXTNODE:DELTAV:MAG).
        IF NOT (seconds >= 0 AND seconds < 1e30 AND SHIP:BODY:NAME = "Duna"
                AND NEXTNODE:TIME+seconds/2+120 < MIN(flight["arrivalPeUt"],evidence["LEGS"][0]["PE_UT"])) { RETURN FALSE. }
    }
    RETURN NEXTNODE:DELTAV:MAG > 0.3 AND NEXTNODE:DELTAV:MAG <= flight["mccCap"]
        AND evidence["COST"] <= flight["mccMax"] AND ASSIST_MIDCOURSE_REVIEW > 0
        AND stateGet("duna_trial",LEXICON()):LENGTH = 0
        AND MISSION_ASSIST_ROUTE:LENGTH = flight["route"]:LENGTH
        AND configLiteral(LIST(MISSION_ASSIST_ROUTE,assistContinuationSettings())) = flight["mccPolicy"].
}

LOCAL FUNCTION _assistIgnition {
    PARAMETER nd.
    LOCAL flight IS stateGet("assist_flight",LEXICON()).
    IF NOT flight:HASKEY("mccMax") OR flight["status"] <> "burning" OR NOT assistFlightBound(flight)
            OR NOT assistFlightNodeMatches(flight) OR NEXTNODE <> nd OR WARP <> 0 OR ABORT { RETURN FALSE. }
    LOCAL bodies IS assistRouteBodies(flight["route"]).
    IF bodies:LENGTH <> flight["route"]:LENGTH { RETURN FALSE. }
    LOCAL proof IS assistEvaluate(nd,flight["route"],bodies,0).
    RETURN assistFlightAffordable(flight,proof) AND _assistApproved(flight,proof)
        AND assistFlightNodeMatches(flight) AND NEXTNODE = nd.
}

GLOBAL FUNCTION phaseAssist {
    LOCAL phaseIndex IS 0.
    UNTIL phaseIndex >= xferSeq:LENGTH OR xferSeq[phaseIndex] = "ASSIST" { SET phaseIndex TO phaseIndex+1. }
    IF phaseIndex+2 >= xferSeq:LENGTH OR xferSeq[phaseIndex+1] <> "ASSIST_COAST" {
        assistFlightHold("invalid-assist-sequence"). RETURN.
    }
    IF NOT assistFlightIdle() { assistFlightHold("unsafe-planning-context"). RETURN. }
    SET WARP TO 0.
    WAIT UNTIL KUNIVERSE:TIMEWARP:ISSETTLED OR ABORT.
    LOCAL flight IS stateGet("assist_flight",LEXICON()).
    IF flight:LENGTH = 0 {
        IF HASNODE { assistFlightHold("existing-maneuver"). RETURN. }
        IF MISSION_ASSIST_ROUTE:LENGTH = 0 { _assistFallback("disabled"). RETURN. }
        LOCAL bodies IS assistRouteBodies(MISSION_ASSIST_ROUTE).
        IF bodies:LENGTH <> MISSION_ASSIST_ROUTE:LENGTH {
            assistFlightHold("invalid-route"). RETURN.
        }
        LOCAL settings IS assistContinuationSettings().
        IF settings:LENGTH = 0 { assistFlightHold("invalid-terminal-continuation"). RETURN. }
        LOCAL evidence IS assistEvaluate(0,MISSION_ASSIST_ROUTE,bodies).
        IF NOT evidence["OK"] { _assistFallback(evidence["REASON"]). RETURN. }
        SET flight TO assistNewFlight(settings).
        IF NOT assistFlightAffordable(flight,evidence) { _assistFallback("native-route-budget-or-timing"). RETURN. }
        // Entry costs zero. Refinement cannot improve that cost; adopt only
        // the existing safe/free moon science pass without buying a detour.
        IF assistGoalMode(MISSION_ASSIST_ROUTE) = "ORBIT" {
            LOCAL result IS planAssistRefinement(MISSION_ASSIST_ROUTE).
            IF NOT assistFlightIdle() { assistFlightHold("planning-interrupted"). RETURN. }
            IF result["OK"] {
                LOCAL nd IS result["NODE"].
                SET flight TO assistStorePlan(flight,nd).
            } ELSE {
                IF HASNODE { assistFlightHold("planning-node-changed"). RETURN. }
                // No profitable correction is needed to preserve an already
                // safe complete itinerary. Re-prove the raw unburned route.
                SET evidence TO assistEvaluate(0,MISSION_ASSIST_ROUTE,bodies).
                IF NOT assistFlightAffordable(flight,evidence) { _assistFallback("native-route-changed"). RETURN. }
            }
        }
        IF flight["status"] = "coast" { SET flight TO assistFlightStore(flight,"coast"). }
    }
    IF NOT assistFlightBound(flight) { assistFlightHold("saved-flight-mismatch"). RETURN. }
    IF flight["status"] <> "planned" AND flight["status"] <> "burning" AND flight["status"] <> "coast" {
        assistFlightHold("invalid-plan-status"). RETURN.
    }
    LOCAL bodies IS assistRouteBodies(flight["route"]).
    IF bodies:LENGTH <> flight["route"]:LENGTH { assistFlightHold("saved-route-invalid"). RETURN. }
    IF flight["status"] = "planned" {
        IF NOT assistFlightNodeMatches(flight) { assistFlightHold("saved-node-mismatch"). RETURN. }
        LOCAL evidence IS assistEvaluate(NEXTNODE,flight["route"],bodies).
        IF NOT assistFlightAffordable(flight,evidence) { assistFlightHold("preburn-route-budget-or-timing"). RETURN. }
        IF flight:HASKEY("mccMax") AND NOT _assistApproved(flight,evidence) {
            assistFlightHold("approved-correction-changed"). RETURN.
        }
        LOCAL baseline IS assistEvaluate(0,flight["route"],bodies).
        IF NOT assistFlightIdle() OR NOT assistFlightNodeMatches(flight) {
            assistFlightHold("correction-changed-during-validation"). RETURN.
        }
        IF baseline["OK"] AND evidence["COST"]+ASSIST_MIN_GAIN > baseline["COST"] {
            // A stale preview must not spend fuel on an improvement that
            // disappeared while rebooted. The existing native route remains.
            REMOVE NEXTNODE.
            SET flight TO assistFlightStore(flight,"coast").
            mLogSummary("STATS assist correction decision=skip reason=gain-no-longer-present").
        } ELSE {
            LOCAL duration IS arrivalBurnSeconds(NEXTNODE:DELTAV:MAG).
            LOCAL boundary IS 0.
            IF SHIP:ORBIT:HASNEXTPATCH { SET boundary TO TIME:SECONDS+SHIP:ORBIT:NEXTPATCHETA. }
            IF flight:HASKEY("arrivalPeUt") { SET boundary TO arrivalPatchPeUt(SHIP:ORBIT,TIME:SECONDS). }
            IF NOT (duration >= 0 AND duration < 1e30
                    AND NEXTNODE:TIME-duration/2 > TIME:SECONDS+30
                    AND NEXTNODE:TIME+duration/2+120 < boundary) {
                assistFlightHold("correction-window-changed"). RETURN.
            }
            SET flight TO assistFlightStore(flight,"burning").
            IF flight:HASKEY("mccMax") {
                IF NOT executeManeuver(0,_assistIgnition@) { assistFlightHold("correction-incomplete"). RETURN. }
            } ELSE IF NOT executeManeuver() { assistFlightHold("correction-incomplete"). RETURN. }
        }
    }
    IF HASNODE OR NOT assistFlightIdle() { assistFlightHold("unfinished-correction"). RETURN. }
    LOCAL evidence IS assistEvaluate(0,flight["route"],bodies).
    IF NOT assistFlightAffordable(flight,evidence) {
        assistFlightHold("postburn-native-route-or-budget"). RETURN.
    }
    // A reboot after executor cleanup revalidates the actual route instead
    // of burning again. A remaining interrupted node always requires review.
    SET flight TO assistFlightStore(flight,"coast").
    mLogSummary("STATS assist mission decision=coast captureDv=" + evidence["CAPTURE_DV"]
        + " reserveDv=" + flight["reserve"] + " remainingDv=" + SHIP:DELTAV:VACUUM).
    nextPhase(xferSeq).
}
