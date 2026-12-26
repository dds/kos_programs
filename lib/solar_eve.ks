// Flight consumes an explicitly approved scalar quote. The expensive
// date search and flyby solver remain on the archive.
@LAZYGLOBAL OFF.

LOCAL FUNCTION _eveBound {
    PARAMETER plan.
    RETURN plan:HASKEY("via") AND plan["via"] = "Eve" AND plan["mission"] = "moho_flyby"
        AND plan["mission"] = stateGet("mission_id","") AND plan["core"] = CORE:PART:UID
        AND plan["launch"] = stateGetNum("launch_time",0) AND stateGet("sample_return",FALSE)
        AND stateGet("phase","") = "SOLAR_RETURN" AND stateGet("target","") = "KERBIN"
        AND CAPTURE_PE = 100000 AND TARGET_AP = 9500000 AND ABS(plan["stamp"][0]-plan["depart"]) < 0.000001
        AND plan["depart"] < plan["viaUt"] AND plan["viaUt"] < plan["arrival"].
}

LOCAL FUNCTION _eveProof {
    PARAMETER nd, plan, available.
    LOCAL via IS BODY("Eve").
    LOCAL home IS BODY("Kerbin").
    IF NOT _eveBound(plan) OR SHIP:BODY <> SUN OR NOT sampleControlsIdle()
            OR NOT rendezvousOwned(SHIP,nd,plan["stamp"]) OR NOT sampleStored()
            OR (SHIP:ORBIT:HASNEXTPATCH AND TIME:SECONDS+SHIP:ORBIT:NEXTPATCHETA <= plan["depart"]) {
        RETURN FALSE.
    }
    LOCAL route IS LIST(LEXICON("BODY","Eve","MIN_PE",via:ATM:HEIGHT+10000),
        LEXICON("BODY","Kerbin","MIN_PE",95000,"MAX_PE",105000,"AP",TARGET_AP)).
    LOCAL proof IS assistEvaluate(nd,route,LIST(via,home),0).
    IF NOT proof["OK"] { RETURN FALSE. }
    LOCAL fly IS proof["LEGS"][0].
    LOCAL hit IS proof["LEGS"][1].
    RETURN ABS(fly["PE_UT"]-plan["viaUt"]) < 3600 AND ABS(hit["PE_UT"]-plan["arrival"]) < 86400
        AND ABS(fly["PE"]-plan["viaPe"]) <= 5000 AND hit["PE_UT"]-hit["ENTRY"] > 600
        AND proof["COST"] <= plan["cost"]+1 AND proof["COST"]+SAMPLE_RETURN_RESERVE <= available
        AND rendezvousOwned(SHIP,nd,plan["stamp"]) AND sampleControlsIdle() AND NOT phaseShouldYield.
}

GLOBAL FUNCTION eveVerify {
    PARAMETER plan, available, retain.
    IF NOT _solarIdle() OR NOT _eveBound(plan) OR plan["depart"] <= TIME:SECONDS+300 { RETURN FALSE. }
    LOCAL craftRef IS SHIP.
    LOCAL s IS plan["stamp"].
    LOCAL nd IS NODE(s[0],s[1],s[2],s[3]).
    ADD nd. WAIT 0.1.
    LOCAL valid IS _eveProof(nd,plan,available).
    IF valid AND retain {
        SET plan["approvedNode"] TO s.
        RETURN TRUE.
    }
    RETURN rendezvousRelease(craftRef,nd,s) AND _solarIdle() AND valid.
}

GLOBAL FUNCTION eveIgnition {
    PARAMETER nd.
    LOCAL plan IS stateGet("sample_plan",LEXICON()).
    RETURN stateGet("sample_released",FALSE) AND stateGet("sample_departure_attempt",FALSE)
        AND _eveProof(nd,plan,SHIP:DELTAV:VACUUM).
}

// Never infer a completed burn from a missing node. Only the successful
// executor writes "inbound". A reboot outside a witnessed flyby holds.
GLOBAL FUNCTION eveCoast {
    PARAMETER saved, home.
    LOCAL plan IS saved:COPY.
    IF NOT _eveBound(plan) OR NOT stateGet("sample_departure_attempt",FALSE)
            OR NOT stateGet("sample_released",FALSE) OR NOT sampleIdle()
            OR NOT sampleStored() OR phaseShouldYield { RETURN FALSE. }
    LOCAL via IS BODY("Eve").
    IF SHIP:BODY = SUN AND plan["coast"] = "inbound" {
        LOCAL path IS SHIP:ORBIT.
        IF NOT path:HASNEXTPATCH OR path:NEXTPATCH:BODY <> via OR path:PERIAPSIS <= 0 { RETURN FALSE. }
        LOCAL fly IS path:NEXTPATCH.
        IF NOT (arrivalPatchPeUt(fly,TIME:SECONDS+path:NEXTPATCHETA) > TIME:SECONDS
                AND fly:ECCENTRICITY > 1 AND fly:PERIAPSIS >= via:ATM:HEIGHT+10000
                AND ABS(TIME:SECONDS+fly:ETA:PERIAPSIS-plan["viaUt"]) < 86400
                AND fly:HASNEXTPATCH AND fly:NEXTPATCH:BODY = SUN AND fly:NEXTPATCH:PERIAPSIS > 0) {
            RETURN FALSE.
        }
        IF NOT flybyCross(via,"Eve entry") { RETURN FALSE. }
    }
    IF SHIP:BODY = via {
        LOCAL live IS SHIP:ORBIT.
        IF NOT (live:ECCENTRICITY > 1 AND live:PERIAPSIS >= via:ATM:HEIGHT+10000
                AND live:HASNEXTPATCH AND live:NEXTPATCH:BODY = SUN AND live:NEXTPATCH:PERIAPSIS > 0
                AND live:NEXTPATCHETA > MAX(0,live:ETA:PERIAPSIS)
                AND ABS(TIME:SECONDS+live:ETA:PERIAPSIS-plan["viaUt"]) < 86400) { RETURN FALSE. }
        SET plan["coast"] TO "flyby".
        stateSet("sample_plan",plan).
        IF NOT flybyCross(SUN,"Eve exit") { RETURN FALSE. }
    }
    IF plan["coast"] <> "flyby" OR NOT _eveBound(plan) OR NOT _solarIdle() OR NOT sampleStored()
            OR NOT SHIP:ORBIT:HASNEXTPATCH OR SHIP:ORBIT:NEXTPATCH:BODY <> home
            OR SHIP:ORBIT:NEXTPATCHETA <= 600 { RETURN FALSE. }
    LOCAL hit IS SHIP:ORBIT:NEXTPATCH.
    LOCAL peUt IS arrivalPatchPeUt(hit,TIME:SECONDS+SHIP:ORBIT:NEXTPATCHETA).
    IF NOT (peUt > TIME:SECONDS AND ABS(peUt-plan["arrival"]) < 86400 AND hit:ECCENTRICITY > 1
            AND hit:PERIAPSIS > home:ATM:HEIGHT AND hit:PERIAPSIS < TARGET_AP) { RETURN FALSE. }
    LOCAL v2 IS home:MU*(hit:ECCENTRICITY-1)/(home:RADIUS+hit:PERIAPSIS).
    LOCAL capture IS solarCaptureCost(home,CAPTURE_PE,TARGET_AP,v2).
    mLogSummary("STATS eve-return actualPe="+hit:PERIAPSIS+" captureDv="+capture+" remaining="+SHIP:DELTAV:VACUUM).
    RETURN capture > 0 AND capture+SAMPLE_RETURN_RESERVE <= SHIP:DELTAV:VACUUM.
}
