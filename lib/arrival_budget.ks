// One correction ledger across heliocentric cruise and the arrival SOI.
@LAZYGLOBAL OFF.
// Existing encounters and flyby acquisition share the trim budget.
// Other missing patches use the recovery cap. Negative disables a limit.
GLOBAL BPLANE_TRIM_DV_CAP IS -1.
GLOBAL BPLANE_TRIM_TOTAL_DV_CAP IS -1.
GLOBAL BPLANE_TRIM_RESERVE_DV IS -1.
GLOBAL BPLANE_CAPTURE_MARGIN IS -1.

GLOBAL FUNCTION _bplaneTrimSpent {
    PARAMETER targetBody.
    LOCAL id IS targetBody:NAME + ":" + stateGetNum("launch_time", 0).
    IF stateGet("bplane_budget_id", "") <> id {
        stateSet("bplane_budget_id", id).
        stateSet("bplane_budget_spent", 0).
    }
    LOCAL spent IS stateGetNum("bplane_budget_spent", 0).
    LOCAL reserved IS stateGet("bplane_budget_reservation",LEXICON()).
    IF reserved:HASKEY("ID") AND reserved["ID"] = id AND reserved["TOTAL"] > spent {
        // Complete a reservation whose second write was interrupted.
        SET spent TO reserved["TOTAL"].
        stateSet("bplane_budget_spent",spent).
    }
    RETURN spent.
}

GLOBAL FUNCTION _bplaneTrimCap {
    PARAMETER targetBody, phaseCap.
    PARAMETER reservedCredit IS 0.
    IF SHIP:BODY <> targetBody AND findArrivalPatch(0, targetBody) = 0 AND (BPLANE_ARRIVAL_MODE <> "FLYBY" OR BPLANE_PE_ONLY = 0) { RETURN phaseCap. }
    LOCAL cap IS phaseCap.
    IF BPLANE_TRIM_DV_CAP >= 0 { SET cap TO MIN(cap, BPLANE_TRIM_DV_CAP). }
    IF BPLANE_TRIM_TOTAL_DV_CAP >= 0 {
        SET cap TO MIN(cap, BPLANE_TRIM_TOTAL_DV_CAP - _bplaneTrimSpent(targetBody) + MAX(0,reservedCredit)).
    }
    IF BPLANE_TRIM_RESERVE_DV >= 0 {
        // Stock vacuum dV is an estimate; zero leaves no optional budget.
        SET cap TO MIN(cap, SHIP:DELTAV:VACUUM - BPLANE_TRIM_RESERVE_DV).
    }
    RETURN MAX(0, cap).
}

GLOBAL FUNCTION _bplaneReserveCorrection {
    PARAMETER nd, targetBody.
    IF SHIP:BODY <> targetBody AND findArrivalPatch(0, targetBody) = 0 AND (BPLANE_ARRIVAL_MODE <> "FLYBY" OR BPLANE_PE_ONLY = 0) { RETURN. }
    // Reserve planned cost before ignition; a power cut / partial burn
    // must not reset the allowance on the next boot.
    LOCAL spent IS _bplaneTrimSpent(targetBody).
    LOCAL id IS stateGet("bplane_budget_id","").
    LOCAL reserved IS stateGet("bplane_budget_reservation",LEXICON()).
    LOCAL cost IS nd:DELTAV:MAG.
    LOCAL additional IS cost.
    IF reserved:HASKEY("ID") AND reserved["ID"] = id
            AND ABS(reserved["UT"]-nd:TIME) < 0.01 {
        SET additional TO MAX(0,cost-reserved["COST"]).
    }
    // Persist the pending charge first. Re-entering after a partial write
    // completes it once; changed/new nodes still pay their full admission.
    LOCAL total IS spent+additional.
    IF reserved:HASKEY("ID") AND reserved["ID"] = id
            AND ABS(reserved["UT"]-nd:TIME) < 0.01 {
        SET total TO MAX(spent,reserved["TOTAL"]+additional).
        SET cost TO MAX(cost,reserved["COST"]).
    }
    stateSet("bplane_budget_reservation",LEXICON("ID",id,"UT",nd:TIME,"COST",cost,"TOTAL",total,
        "MISSION",stateGet("mission_id",""),"PHASE",stateGet("phase",""),"BODY",SHIP:BODY:NAME)).
    stateSet("bplane_budget_spent",total).
}
