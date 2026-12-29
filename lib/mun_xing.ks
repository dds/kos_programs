// Optional Kerbin -> Mun -> Minmus departure. The original mission keeps
// ownership of BPLANE, capture and every subsequent phase.
@LAZYGLOBAL OFF.
GLOBAL MUN_XING_READY IS TRUE.

LOCAL FUNCTION _mxHold {
    PARAMETER reason.
    mLogError("STATS mun-xing decision=hold reason="+reason).
    yieldToPrompt("Mun assist held. "+reason+". Inspect the flight plan before resuming.").
    RETURN TRUE.
}

LOCAL FUNCTION _mxProfile {
    RETURN MUN_ASSIST_REVIEW > 0 AND stateGet("phase","") = "XING"
        AND stateGet("target","") = "MINMUS" AND stateGet("mission_id","") <> ""
        AND transferCorrectionFollows(xferSeq) AND BPLANE_ARRIVAL_MODE = "ORBIT"
        AND CAPTURE_DIR = "POLAR" AND CAPTURE_INC = 90
        AND (CAPTURE_PE = 15000 OR CAPTURE_PE = 12000)
        AND TARGET_AP = CAPTURE_PE AND CAPTURE_LAN < 0 AND CAPTURE_AOP < 0
        AND capturePeriapsisOk(CAPTURE_PE-500) AND capturePeriapsisOk(CAPTURE_PE).
}

LOCAL FUNCTION _mxParking {
    RETURN SHIP:BODY:NAME = "Kerbin" AND SHIP:STATUS = "ORBITING"
        AND NOT SHIP:ORBIT:HASNEXTPATCH AND SHIP:PERIAPSIS > SHIP:BODY:ATM:HEIGHT
        AND SHIP:APOAPSIS <= 150000 AND SHIP:ORBIT:ECCENTRICITY <= 0.02
        AND SHIP:ORBIT:INCLINATION <= 10 AND stateGetNum("burn_departure_time",-1) < 0.
}

LOCAL FUNCTION _mxBound {
    PARAMETER plan.
    RETURN _mxProfile() AND plan["mission"] = stateGet("mission_id","")
        AND plan["vehicle"] = stateGet("vehicle","") AND plan["launch"] = stateGetNum("launch_time",0)
        AND NOT phaseShouldYield.
}

// Charge the full correction allowance to the transfer stage, then protect
// the configured landing/return reserve in addition to capture.
LOCAL FUNCTION _mxBudget {
    PARAMETER dv, captureDv, directDv.
    LOCAL cost IS dv+captureDv.
    LOCAL need IS cost+ASSIST_RESERVE_DV.
    IF NOT (dv > 0 AND dv <= 1100 AND captureDv > 0 AND directDv < 1e30
            AND ASSIST_MIN_GAIN >= 0 AND cost+ASSIST_MIN_GAIN <= directDv) { RETURN "insufficient-estimated-gain". }
    IF NOT (CAPTURE_RESERVE_DV >= 0 AND ASSIST_RESERVE_DV >= 0
            AND STAGE:NUMBER >= BURN_STAGE_LIMIT AND STAGE:DELTAV:VACUUM >= need AND STAGE:DELTAV:VACUUM < 1e30
            AND SHIP:DELTAV:VACUUM >= need+CAPTURE_RESERVE_DV AND SHIP:DELTAV:VACUUM < 1e30) { RETURN "stage-or-reserve". }
    LOCAL duration IS arrivalBurnSeconds(dv).
    IF NOT (duration > 0 AND duration < SHIP:ORBIT:PERIOD/10) { RETURN "departure-duration". }
    RETURN "ok".
}

LOCAL FUNCTION _mxMenu {
    PARAMETER ctx, plan, reason.
    UNTIL NOT TERMINAL:INPUT:HASCHAR { TERMINAL:INPUT:GETCHAR(). }
    PRINT "MINMUS DEPARTURE  (estimated departure + capture)".
    PRINT "1  Direct flight via the normal XING planner".
    IF ctx["direct"] <> 0 {
        PRINT "   ~"+ROUND(plan["direct"],1)+" m/s, arrival in "+ROUND((ctx["direct"]["arrival"]-TIME:SECONDS)/3600,1)+" h".
    }
    IF reason = "ok" {
        LOCAL row IS ctx["solution"].
        PRINT "2  Approve and fly via the Mun".
        PRINT "   "+ROUND(row["dv"],1)+" + "+ROUND(row["capture"],1)+" m/s, estimated saving "+ROUND(plan["direct"]-row["dv"]-row["capture"],1)+" m/s".
        PRINT "   Depart in "+ROUND((plan["depart"]-TIME:SECONDS)/60,1)+" min, arrive in "+ROUND((plan["arrival"]-TIME:SECONDS)/3600,1)+" h".
        PRINT "   Mun Pe "+ROUND(row["viaPe"]/1000,1)+" km, Minmus Pe "+ROUND(row["pe"]/1000,2)+" km, inc "+ROUND(row["inc"],2)+" deg".
        PRINT "   Experimental. Correction costs may reduce savings.".
    } ELSE { PRINT "2  Mun assist unavailable ("+reason+")". }
    PRINT "3  Return to prompt without a burn".
    UNTIL NOT (_mxBound(plan) AND _mxParking() AND sampleIdle() AND SHIP = ctx["ship"]) {
        IF TERMINAL:INPUT:HASCHAR {
            LOCAL choice IS TERMINAL:INPUT:GETCHAR().
            IF choice = "1" OR choice = "3" OR (choice = "2" AND reason = "ok") { RETURN choice. }
            PRINT "Choose an available route or press 3.".
        }
        WAIT 0.2.
    }
    RETURN "".
}

// The saved intent can only fly its own node. At ignition, allow movement
// of the distant encounter only within the post-flyby correction allowance.
LOCAL FUNCTION _mxIgnition {
    PARAMETER nd.
    LOCAL plan IS stateGet("burn_departure_mun",LEXICON()).
    IF plan:LENGTH = 0 OR NOT _mxBound(plan) OR NOT _mxParking() OR NOT sampleControlsIdle()
            OR NOT rendezvousOwned(SHIP,nd,plan["stamp"]) OR STAGE:NUMBER <> plan["stage"]
            OR ABS(nd:DELTAV:MAG-plan["dv"]) > 0.5
            OR _mxBudget(nd:DELTAV:MAG,plan["capture"],plan["direct"]) <> "ok" { RETURN FALSE. }
    RETURN munExitCheck(plan,nd:ORBIT,nd:TIME).
}

LOCAL FUNCTION _mxCoast {
    PARAMETER plan.
    IF NOT _mxBound(plan) OR NOT maneuverDepartureFlown() OR NOT sampleControlsIdle()
            OR stateGet("burn_departure_target","") <> "MINMUS"
            OR ABS(stateGetNum("burn_departure_time",-1)-plan["depart"]) > 180 {
        RETURN _mxHold("check-departure-and-controls").
    }
    // A flown departure may have missed the executor's final trim tolerance.
    // Validate the actual passage before removing any tail, then check again
    // with a clean flight plan before starting the SOI wait.
    IF maneuverBurnInterrupted() {
        IF SHIP:BODY:NAME <> "Kerbin" OR plan["status"] <> "planned"
                OR stateGet("burn_status","") <> "interrupted"
                OR stateGet("burn_mission_id","") <> plan["mission"]
                OR stateGetNum("burn_launch_time",-1) <> plan["launch"]
                OR NOT (plan["depart"] <= TIME:SECONDS
                    AND ABS(stateGetNum("burn_node_time",-1)-plan["depart"]) < 0.5
                    AND ABS(stateGetNum("burn_dv",-1)-plan["dv"]) <= 0.5)
                OR NOT munExitCheck(plan,SHIP:ORBIT,TIME:SECONDS)
                OR NOT xingVerifiedTail() OR NOT _mxBound(plan) OR NOT sampleControlsIdle() {
            RETURN _mxHold("check-interrupted-mun-departure").
        }
        maneuverAcceptHandoff("verified-mun-flyby").
    }
    IF NOT sampleIdle() { RETURN _mxHold("check-departure-and-controls"). }
    IF SHIP:BODY:NAME = "Kerbin" AND plan["status"] <> "flyby" {
        IF NOT munExitCheck(plan,SHIP:ORBIT,TIME:SECONDS) { RETURN _mxHold("check-live-mun-approach"). }
        IF NOT flybyCross(BODY("Mun"),"Mun assist") { RETURN _mxHold("mun-entry"). }
    }
    IF SHIP:BODY:NAME = "Mun" {
        LOCAL fly IS SHIP:ORBIT.
        IF NOT (fly:ECCENTRICITY > 1 AND fly:PERIAPSIS >= 25000 AND fly:HASNEXTPATCH
                AND fly:NEXTPATCH:BODY:NAME = "Kerbin" AND fly:NEXTPATCH:PERIAPSIS > fly:NEXTPATCH:BODY:ATM:HEIGHT
                AND ABS(TIME:SECONDS+fly:ETA:PERIAPSIS-plan["viaUt"]) < 12000) {
            RETURN _mxHold("unsafe-live-flyby").
        }
        SET plan TO plan:COPY.
        SET plan["status"] TO "flyby".
        stateSet("burn_departure_mun",plan).
        IF NOT flybyCross(BODY("Kerbin"),"Mun assist") { RETURN _mxHold("mun-exit"). }
    }
    IF SHIP:BODY:NAME <> "Kerbin" OR plan["status"] <> "flyby" OR NOT _mxBound(plan)
            OR NOT sampleIdle() OR SHIP:PERIAPSIS <= SHIP:BODY:ATM:HEIGHT
            OR TIME:SECONDS+600 >= plan["arrival"]
            OR (SHIP:ORBIT:HASNEXTPATCH AND (SHIP:ORBIT:NEXTPATCH:BODY:NAME <> "Minmus"
                OR SHIP:ORBIT:NEXTPATCHETA <= 600)) {
        RETURN _mxHold("check-live-mun-exit").
    }
    LOCAL arrival IS plan["arrival"].
    IF SHIP:ORBIT:HASNEXTPATCH { SET arrival TO TIME:SECONDS+SHIP:ORBIT:NEXTPATCHETA. }
    stateSet("xing_arrival_ut",arrival).
    stateSet("xing_arrival_target","Minmus").
    mLogSummary("STATS mun-xing decision=bplane patch="+SHIP:ORBIT:HASNEXTPATCH+" arrivalUt="+arrival).
    nextPhase(xferSeq).
    RETURN TRUE.
}

LOCAL FUNCTION _mxFly {
    PARAMETER plan.
    IF NOT _mxBound(plan) OR NOT _mxParking() OR NOT sampleControlsIdle()
            OR NOT HASNODE OR NOT rendezvousOwned(SHIP,NEXTNODE,plan["stamp"])
            OR STAGE:NUMBER <> plan["stage"] OR NEXTNODE:ETA <= 0
            OR stateGet("burn_started","false") = "true" {
        RETURN _mxHold("missing-changed-or-late-node").
    }
    IF stateGet("burn_pending","false") = "true" AND (stateGet("burn_phase","") <> "XING"
            OR stateGet("burn_started","") <> "false" OR stateGet("burn_body","") <> "Kerbin"
            OR stateGet("burn_mission_id","") <> plan["mission"]
            OR stateGetNum("burn_launch_time",-1) <> plan["launch"]
            OR ABS(stateGetNum("burn_node_time",-1)-plan["depart"]) >= 0.5) {
        RETURN _mxHold("unrelated-burn-attempt").
    }
    IF NOT _mxIgnition(NEXTNODE) { RETURN _mxHold("departure-not-validated"). }
    IF NOT executeManeuver(0,_mxIgnition@) AND NOT maneuverBurnInterrupted() {
        RETURN _mxHold("check-executor-result").
    }
    RETURN _mxCoast(plan).
}

GLOBAL FUNCTION munXing {
    PARAMETER saved.
    // TRUE means this branch owns the phase, including every hold.
    IF saved:LENGTH > 0 {
        IF NOT _mxBound(saved) { RETURN _mxHold("mission-changed"). }
        IF maneuverDepartureFlown() { RETURN _mxCoast(saved). }
        RETURN _mxFly(saved).
    }
    IF NOT BOOT_LIB_RAN:CONTAINS("maneuver_targeting") { RETURN _mxHold("reboot-with-link-for-planning"). }
    IF NOT _mxProfile() OR NOT _mxParking() { RETURN FALSE. }
    IF SHIP <> KUNIVERSE:ACTIVEVESSEL { RETURN _mxHold("select-active-vessel"). }
    IF HASNODE OR stateGet("burn_pending","false") = "true"
            OR stateGet("burn_started","false") = "true" { RETURN FALSE. }
    IF NOT sampleIdle() OR phaseShouldYield { RETURN _mxHold("check-controls"). }
    LOCAL ctx IS munSurveyContext().
    SET ctx["captureAlt"] TO CAPTURE_PE.
    LOCAL plan IS LEXICON("mission",stateGet("mission_id",""),"launch",stateGetNum("launch_time",0),
        "vehicle",stateGet("vehicle",""),"status","planned","direct",0,"captureAlt",CAPTURE_PE).
    LOCAL reason IS "link-unavailable".
    IF HOMECONNECTION:ISCONNECTED {
        PRINT "XING comparing direct and Mun-assisted Minmus routes.".
        IF NOT munSurvey(ctx) { RETURN _mxHold("survey-interrupted"). }
        SET reason TO "no-priced-match".
        LOCAL fit IS ctx["fit"].
        IF ctx["direct"] <> 0 { SET plan["direct"] TO ctx["direct"]["cost"]. }
        IF fit <> 0 AND plan["direct"] > 0 {
            SET plan["depart"] TO fit["depart"].
            SET plan["viaUt"] TO fit["viaUt"].
            SET plan["arrival"] TO fit["arrival"].
            munTrace(ctx,plan["depart"],plan["viaUt"],plan["arrival"]).
            SET reason TO ctx["reason"].
            IF ctx["solution"] <> 0 {
                LOCAL row IS ctx["solution"].
                SET reason TO _mxBudget(row["dv"],row["capture"],plan["direct"]).
            }
        }
    }
    IF NOT _mxBound(plan) OR NOT _mxParking() OR NOT sampleIdle() { RETURN _mxHold("review-context-changed"). }
    LOCAL choice IS _mxMenu(ctx,plan,reason).
    mLogSummary("STATS mun-xing review="+reason+" choice="+choice+" directEstimate="+plan["direct"]).
    IF NOT _mxBound(plan) OR NOT _mxParking() OR NOT sampleIdle() OR SHIP <> ctx["ship"] {
        RETURN _mxHold("selection-context-changed").
    }
    IF choice = "1" { RETURN FALSE. }
    IF choice <> "2" OR reason <> "ok" { yieldToPrompt("XING parked. REBOOT. to compare again."). RETURN TRUE. }
    IF NOT HOMECONNECTION:ISCONNECTED OR plan["depart"] <= TIME:SECONDS+600 { RETURN _mxHold("link-or-window"). }
    LOCAL approvedDv IS ctx["solution"]["dv"].
    LOCAL approvedCost IS approvedDv+ctx["solution"]["capture"].
    // Refresh the approved dates. A human can spend minutes at the menu.
    munTrace(ctx,plan["depart"],plan["viaUt"],plan["arrival"],TRUE).
    IF ctx["solution"] = 0 { RETURN _mxHold("refresh-"+ctx["reason"]). }
    // Never recreate the winning node. KSP's distant encounter can shift
    // between removing a probe and adding even identical components.
    LOCAL nd IS ctx["solution"]["node"].
    SET plan["stamp"] TO ctx["solution"]["stamp"].
    IF NOT rendezvousOwned(ctx["ship"],nd,plan["stamp"]) { RETURN _mxHold("changed-flight-node"). }
    LOCAL actual IS assistEvaluate(nd,ctx["route"],LIST(ctx["via"],ctx["dest"]),0).
    IF NOT actual["OK"] {
        SET reason TO actual["REASON"].
    } ELSE IF NOT (ABS(actual["LEGS"][0]["PE_UT"]-plan["viaUt"]) < 12000
            AND ABS(actual["LEGS"][1]["PE_UT"]-plan["arrival"]) < 12000
            AND nd:ORBIT:NEXTPATCH:BODY = ctx["via"]
            AND nd:ORBIT:NEXTPATCH:NEXTPATCH:BODY = ctx["center"]
            AND nd:ORBIT:NEXTPATCH:NEXTPATCH:NEXTPATCH:BODY = ctx["dest"]
            AND nd:ORBIT:NEXTPATCH:NEXTPATCH:NEXTPATCH:ECCENTRICITY > 1) {
        SET reason TO "changed-itinerary".
    } ELSE IF NOT (_mxBound(plan) AND _mxParking() AND sampleControlsIdle()
            AND HOMECONNECTION:ISCONNECTED AND TIME:SECONDS < ctx["deadline"]
            AND KUNIVERSE:REALTIME < ctx["wallEnd"]
            AND stateGet("burn_pending","false") <> "true" AND stateGet("burn_started","false") <> "true") {
        SET reason TO "changed-context".
    }
    IF reason <> "ok" {
        rendezvousRelease(ctx["ship"],nd,plan["stamp"]).
        RETURN _mxHold("flight-"+reason).
    }
    IF NOT rendezvousOwned(ctx["ship"],nd,plan["stamp"]) { RETURN _mxHold("changed-flight-node"). }
    SET plan["stage"] TO STAGE:NUMBER.
    SET plan["dv"] TO nd:DELTAV:MAG.
    SET plan["capture"] TO actual["CAPTURE_DV"].
    SET plan["munPe"] TO actual["LEGS"][0]["PE"].
    SET reason TO _mxBudget(plan["dv"],plan["capture"],plan["direct"]).
    IF reason <> "ok" OR ABS(plan["dv"]-approvedDv) > 0.5
            OR plan["dv"]+plan["capture"] > approvedCost+0.5 OR NOT _mxBound(plan) {
        rendezvousRelease(ctx["ship"],nd,plan["stamp"]).
        RETURN _mxHold("changed-flight-budget").
    }
    stateSet("burn_departure_mun",plan).
    mLogSummary("STATS mun-xing decision=approved departUt="+plan["depart"]+" dv="+plan["dv"]
        +" munPe="+plan["munPe"]+" captureDv="+plan["capture"]+" arrivalUt="+plan["arrival"]).
    RETURN _mxFly(plan).
}
