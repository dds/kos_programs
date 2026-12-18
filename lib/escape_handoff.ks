// Mission-level acceptance of an achieved escape, independent of node trim.
// No burn/staging/planning here. Strict cutoff evidence remains unchanged.
@LAZYGLOBAL OFF.
GLOBAL ESCAPE_RESIDUAL_RECOVERY_DV IS 1.

LOCAL FUNCTION _escapeCorrectionMode {
    PARAMETER seq.
    LOCAL idx IS 0.
    UNTIL idx >= seq:LENGTH {
        IF seq[idx] = "ESCAPE" {
            IF idx+2 < seq:LENGTH AND seq[idx+1] = "COAST"
                    AND LIST("MCC","SHAPE"):CONTAINS(seq[idx+2]) { RETURN seq[idx+2]. }
            RETURN "".
        }
        SET idx TO idx+1.
    }
    RETURN "".
}

LOCAL FUNCTION _escapeHandoffIdle {
    RETURN stateGet("phase","") = "ESCAPE" AND NOT ABORT AND NOT phaseShouldYield
        AND WARP = 0 AND SHIP = KUNIVERSE:ACTIVEVESSEL
        AND SHIP:THRUST >= 0 AND SHIP:THRUST <= 0.001
        AND SHIP:CONTROL:MAINTHROTTLE <= 0 AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0.
}

LOCAL FUNCTION _escapeHold {
    PARAMETER reason.
    mLogWarn("STATS escape handoff decision=hold reason="+reason).
    RETURN FALSE.
}

// A shallow Kerbin return can wait for correction at SOI entry. Never
// authorize a deeper pass, a missed atmosphere or a different mission.
LOCAL FUNCTION _escapeShallowReturn {
    PARAMETER actual, targetPe.
    LOCAL parent IS actual:BODY.
    IF NOT (parent:NAME = "Kerbin" AND parent:ATM:EXISTS
            AND stateGet("mission_id","") = "kerbin_return"
            AND CAPTURE_PE = targetPe AND MCC_AEROBRAKE_SAFE_PE_MIN > 0
            AND MCC_AEROBRAKE_SAFE_PE_MIN <= targetPe AND targetPe <= MCC_AEROBRAKE_SAFE_PE_MAX
            AND actual:PERIAPSIS > MCC_AEROBRAKE_SAFE_PE_MAX
            AND actual:PERIAPSIS < parent:ATM:HEIGHT) {
        RETURN _escapeHold("outside-return-corridor Pe="+actual:PERIAPSIS+" target="+targetPe).
    }
    LOCAL startEta IS 0.
    IF SHIP:BODY <> parent {
        SET startEta TO SHIP:ORBIT:NEXTPATCHETA.
        IF NOT (startEta > 0 AND startEta < 1e30) { RETURN _escapeHold("invalid-soi-time"). }
    } ELSE IF NOT (SHIP:ALTITUDE > parent:ATM:HEIGHT) { RETURN _escapeHold("already-in-atmosphere"). }
    LOCAL lead IS actual:ETA:PERIAPSIS-startEta.
    IF NOT (lead > 600 AND lead < 1e30) { RETURN _escapeHold("late-mcc lead="+lead). }
    // Vis-viva at apoapsis gives an optimistic cost, not a burn plan.
    // Require margin here and let MCC verify its live node and flown Pe.
    LOCAL ra IS parent:RADIUS+actual:APOAPSIS.
    LOCAL rp IS parent:RADIUS+actual:PERIAPSIS.
    LOCAL goal IS parent:RADIUS+targetPe.
    LOCAL estimate IS SQRT(2*parent:MU/ra)*(SQRT(rp/(rp+ra))-SQRT(goal/(goal+ra))).
    LOCAL budget IS returnMccBudget().
    IF NOT (estimate > 0 AND budget >= 2*estimate) {
        RETURN _escapeHold("mcc-budget estimate="+estimate+" available="+budget).
    }
    RETURN TRUE.
}

LOCAL FUNCTION _escapeHandoffPatch {
    PARAMETER originName.
    PARAMETER mode.
    PARAMETER targetPe.
    PARAMETER peTolerance.
    LOCAL bodies IS LIST().
    LIST BODIES IN bodies.
    LOCAL origin IS 0.
    FOR candidate IN bodies { IF candidate:NAME = originName { SET origin TO candidate. } }
    IF origin = 0 { _escapeHold("unknown-origin"). RETURN 0. }
    IF NOT origin:HASBODY { _escapeHold("no-parent"). RETURN 0. }
    LOCAL parent IS origin:BODY.
    IF getTarget("") <> parent:NAME { _escapeHold("wrong-target"). RETURN 0. }
    LOCAL actual IS SHIP:ORBIT.
    IF SHIP:BODY = origin {
        // Examine the flown orbit, never the old node's predicted orbit.
        IF NOT actual:HASNEXTPATCH OR actual:NEXTPATCH:BODY <> parent { _escapeHold("no-parent-patch"). RETURN 0. }
        SET actual TO actual:NEXTPATCH.
    } ELSE IF SHIP:BODY <> parent { _escapeHold("wrong-body"). RETURN 0. }
    IF NOT (actual:BODY = parent AND actual:ECCENTRICITY >= 0 AND actual:ECCENTRICITY < 1
            AND actual:PERIAPSIS > 0 AND actual:APOAPSIS >= actual:PERIAPSIS
            AND actual:APOAPSIS+parent:RADIUS < parent:SOIRADIUS
            AND NOT actual:HASNEXTPATCH) { _escapeHold("unsafe-parent-orbit"). RETURN 0. }
    IF mode = "SHAPE" {
        LOCAL floorAlt IS 10000.
        IF DEFINED SHAPE_MIN_PE { SET floorAlt TO MAX(0,SHAPE_MIN_PE). }
        IF parent:ATM:EXISTS { SET floorAlt TO MAX(floorAlt,parent:ATM:HEIGHT+10000). }
        IF NOT (floorAlt >= 0 AND floorAlt < 1e30 AND actual:PERIAPSIS >= floorAlt) { _escapeHold("shape-floor"). RETURN 0. }
    } ELSE IF mode = "MCC" {
        IF NOT (targetPe > 0 AND targetPe < 1e30 AND peTolerance > 0 AND peTolerance < 1e30) {
            _escapeHold("invalid-entry-policy"). RETURN 0.
        }
        IF ABS(actual:PERIAPSIS-targetPe) > peTolerance {
            IF NOT _escapeShallowReturn(actual,targetPe) { RETURN 0. }
        }
    } ELSE { RETURN 0. }
    RETURN actual.
}

LOCAL FUNCTION _escapeHandoffNodeOwned {
    PARAMETER receipt.
    RETURN NOT HASNODE OR (ALLNODES:LENGTH = 1
        AND ABS(NEXTNODE:TIME-receipt["NODE_UT"]) < 0.5
        AND NEXTNODE:DELTAV:MAG >= 0 AND NEXTNODE:DELTAV:MAG <= receipt["LIMIT"]).
}

LOCAL FUNCTION _escapeHandoffCurrent {
    PARAMETER receipt.
    RETURN _escapeHandoffIdle() AND receipt["MISSION"] = stateGet("mission_id","")
        AND receipt["MISSION"] <> "" AND receipt["LAUNCH"] = stateGetNum("launch_time",0).
}

GLOBAL FUNCTION escapeBurnRecover {
    PARAMETER seq.
    PARAMETER targetPe.
    PARAMETER peTolerance.
    IF NOT _escapeHandoffIdle()
            OR NOT (ESCAPE_RESIDUAL_RECOVERY_DV > 0 AND ESCAPE_RESIDUAL_RECOVERY_DV <= 1) {
        RETURN _escapeHold("controls-or-recovery-limit").
    }
    LOCAL mode IS _escapeCorrectionMode(seq).
    IF mode = "" { RETURN _escapeHold("missing-correction-phase"). }
    LOCAL receipt IS stateGet("escape_burn_handoff",LEXICON()).
    LOCAL replay IS receipt:LENGTH > 0.
    IF replay {
        FOR field IN LIST("MISSION","LAUNCH","ORIGIN","NODE_UT","RESIDUAL","LIMIT","PLANNED","MODE","PE") {
            IF NOT receipt:HASKEY(field) { RETURN _escapeHold("missing-receipt-field "+field). }
        }
        IF receipt["MISSION"] <> stateGet("mission_id","")
                OR receipt["LAUNCH"] <> stateGetNum("launch_time",0)
                OR receipt["MODE"] <> mode OR receipt["PE"] <> targetPe
                OR NOT (receipt["LIMIT"] > 0 AND receipt["LIMIT"] <= ESCAPE_RESIDUAL_RECOVERY_DV
                    AND receipt["PLANNED"] > 0 AND receipt["PLANNED"] < 1e30
                    AND receipt["LIMIT"] <= receipt["PLANNED"]*0.01
                    AND receipt["NODE_UT"] > 0 AND receipt["NODE_UT"] <= TIME:SECONDS
                    AND receipt["RESIDUAL"] >= 0 AND receipt["RESIDUAL"] <= receipt["LIMIT"]) { RETURN _escapeHold("invalid-receipt"). }
        IF stateGet("burn_pending","false") = "true"
                AND stateGetNum("burn_node_time",-1) <> receipt["NODE_UT"] { RETURN _escapeHold("different-burn"). }
    } ELSE {
        LOCAL planned IS stateGetNum("burn_dv",-1).
        LOCAL residual IS stateGetNum("burn_abort_residual",-1).
        LOCAL started IS stateGetNum("burn_start_time",-1).
        LOCAL aborted IS stateGetNum("burn_abort_time",-1).
        LOCAL report IS stateGet("last_burn_report","").
        IF NOT (maneuverBurnInterrupted() AND stateGet("burn_status","") = "interrupted"
                AND stateGet("burn_mission_id","") = stateGet("mission_id","")
                AND stateGet("mission_id","") <> ""
                AND stateGetNum("burn_launch_time",-1) = stateGetNum("launch_time",0)
                AND stateGet("burn_abort_reason","") = "residual-outside-tolerance"
                AND planned > 0 AND planned < 1e30
                AND ESCAPE_RESIDUAL_RECOVERY_DV > 0 AND ESCAPE_RESIDUAL_RECOVERY_DV <= 1
                AND residual >= 0 AND residual <= MIN(ESCAPE_RESIDUAL_RECOVERY_DV,planned*0.01)
                AND started >= stateGetNum("launch_time",0) AND aborted >= started AND aborted <= TIME:SECONDS
                AND stateGetNum("burn_node_time",-1) > 0 AND stateGetNum("burn_node_time",-1) <= TIME:SECONDS
                AND TIME:SECONDS < 1e30
                AND report:CONTAINS("phase=ESCAPE ")
                AND report:CONTAINS("body="+stateGet("burn_body","")+" ")
                AND report:CONTAINS("cutoffFault=residual-outside-tolerance ")
                AND report:CONTAINS("shutdownAttempted=False thrustStopped=True")
                AND (report:CONTAINS("reason=live-node-trim ")
                    OR report:CONTAINS("reason=live-thrust-axis-trim ")
                    OR report:CONTAINS("reason=live-vector-passed-target "))) { RETURN _escapeHold("cutoff-evidence residual="+residual+" planned="+planned). }
        SET receipt TO LEXICON("MISSION",stateGet("mission_id",""),"LAUNCH",stateGetNum("launch_time",0),
            "ORIGIN",stateGet("burn_body",""),"NODE_UT",stateGetNum("burn_node_time",-1),
            "RESIDUAL",residual,"LIMIT",MIN(ESCAPE_RESIDUAL_RECOVERY_DV,planned*0.01),
            "PLANNED",planned,"MODE",mode,"PE",targetPe).
    }
    IF NOT _escapeHandoffNodeOwned(receipt) { RETURN _escapeHold("unowned-node"). }
    IF _escapeHandoffPatch(receipt["ORIGIN"],mode,targetPe,peTolerance) = 0 { RETURN FALSE. }
    IF NOT thrustCutoffOk() { RETURN _escapeHold("cutoff-unverified"). }
    IF NOT _escapeHandoffCurrent(receipt) OR NOT _escapeHandoffNodeOwned(receipt)
            OR mode <> _escapeCorrectionMode(seq) { RETURN _escapeHold("context-changed"). }
    IF _escapeHandoffPatch(receipt["ORIGIN"],mode,targetPe,peTolerance) = 0 { RETURN FALSE. }
    IF NOT replay { stateSet("escape_burn_handoff",receipt). }
    // Receipt before node/marker cleanup makes an interrupted handoff
    // resumable without ever replanning/repeating a flown departure.
    LOCAL actual IS _escapeHandoffPatch(receipt["ORIGIN"],mode,targetPe,peTolerance).
    IF actual = 0 { RETURN FALSE. }
    IF NOT _escapeHandoffCurrent(receipt) OR NOT _escapeHandoffNodeOwned(receipt)
            OR mode <> _escapeCorrectionMode(seq) { RETURN _escapeHold("context-changed"). }
    maneuverAcceptHandoff("accept-achieved-escape").
    IF HASNODE OR stateGet("burn_pending","false") = "true" OR stateGet("burn_started","false") = "true"
            OR NOT _escapeHandoffCurrent(receipt) { RETURN _escapeHold("cleanup-incomplete"). }
    mLogSummary("STATS escape handoff decision=accept-achieved-escape residual="+receipt["RESIDUAL"]
        +" target="+actual:BODY:NAME+" Pe="+actual:PERIAPSIS+" Ap="+actual:APOAPSIS
        +" correction="+mode+" replay="+replay).
    RETURN TRUE.
}
