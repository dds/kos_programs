// Optional ESCAPE branch. The direct planner owns the reference price.
// Save only scalar evidence. Never infer a completed burn from a missing node.
@LAZYGLOBAL OFF.

LOCAL FUNCTION _mrMission {
    RETURN RETURN_MUN_ASSIST > 0 AND stateGetNum("launch_time",0) > 0
        AND stateGet("mission_id","") = "kerbin_return" AND stateGet("phase","") = "ESCAPE"
        AND stateGet("target","") = "KERBIN" AND NOT phaseShouldYield
        AND xferSeq:LENGTH >= 3 AND xferSeq[0] = "ESCAPE" AND xferSeq[1] = "COAST" AND xferSeq[2] = "MCC"
        AND ESCAPE_PE > 0 AND RETURN_ESCAPE_PE_TOLERANCE > 0
        AND MCC_AEROBRAKE_SAFE_PE_MIN > 0 AND ESCAPE_PE >= MCC_AEROBRAKE_SAFE_PE_MIN
        AND ESCAPE_PE <= MCC_AEROBRAKE_SAFE_PE_MAX AND MCC_AEROBRAKE_SAFE_PE_MAX < BODY("Kerbin"):ATM:HEIGHT.
}

LOCAL FUNCTION munReturnIdle {
    PARAMETER craftRef.
    RETURN SHIP = craftRef AND _mrMission() AND sampleIdle() AND SHIP:BODY:NAME = "Minmus"
        AND SHIP:STATUS = "ORBITING" AND NOT SHIP:ORBIT:HASNEXTPATCH
        AND SHIP:PERIAPSIS >= 10000 AND SHIP:APOAPSIS <= 25000 AND SHIP:ORBIT:ECCENTRICITY < 0.03.
}

LOCAL FUNCTION _mrAffordable {
    PARAMETER dv, directDv.
    // Charge 10 m/s for correction before requiring 25 m/s net savings.
    LOCAL duration IS arrivalBurnSeconds(dv).
    RETURN dv > 0 AND dv+35 <= directDv AND directDv < 1e30
        AND duration > 0 AND duration < SHIP:ORBIT:PERIOD/10
        AND STAGE:NUMBER >= BURN_STAGE_LIMIT AND STAGE:DELTAV:VACUUM >= dv+10
        AND STAGE:DELTAV:VACUUM < 1e30 AND returnMccBudget() >= 10
        AND SHIP:DELTAV:VACUUM >= dv+10+MCC_RETURN_RESERVE_DV.
}

LOCAL FUNCTION munReturnProof {
    PARAMETER nd, directDv.
    LOCAL home IS BODY("Kerbin").
    LOCAL via IS BODY("Mun").
    LOCAL route IS LIST(LEXICON("BODY","Mun","MIN_PE",25000),
        LEXICON("BODY","Kerbin","MODE","ENTRY","MIN_PE",MCC_AEROBRAKE_SAFE_PE_MIN,"MAX_PE",MCC_AEROBRAKE_SAFE_PE_MAX)).
    LOCAL proof IS assistTrace(nd,route,LIST(via,home),0,"","Minmus").
    IF NOT proof["OK"] OR NOT _mrAffordable(proof["NODE_DV"],directDv) { RETURN 0. }
    LOCAL post IS proof["PATCH"].
    LOCAL arrival IS arrivalPatchRadiusUt(post,home:ATM:HEIGHT,proof["ENTRY"]).
    IF NOT (post:ECCENTRICITY < 1 AND NOT post:HASNEXTPATCH AND arrival > proof["ENTRY"]+1200
            AND ABS(post:PERIAPSIS-ESCAPE_PE) <= RETURN_ESCAPE_PE_TOLERANCE) { RETURN 0. }
    RETURN LEXICON("stamp",rendezvousStamp(nd),"dv",proof["NODE_DV"],"direct",directDv,
        "viaUt",proof["LEGS"][0]["PE_UT"],"viaPe",proof["LEGS"][0]["PE"],"entry",arrival,
        "pe",post:PERIAPSIS,"miss",1800*returnKscPenalty(nd,home,post),
        "launch",stateGetNum("launch_time",0),"core",CORE:PART:UID,"stage",STAGE:NUMBER,
        "target",ESCAPE_PE,"status","planned").
}

// For a tangential escape, project the outgoing asymptote against the
// Minmus orbital velocity. The direct orbit has a different turn angle.
LOCAL FUNCTION _mrWindow {
    PARAMETER ctx, periRadius.
    LOCAL moon IS SHIP:BODY.
    LOCAL home IS moon:BODY.
    LOCAL via IS ctx["via"].
    LOCAL r IS moon:ORBIT:SEMIMAJORAXIS.
    LOCAL distance IS via:ORBIT:SEMIMAJORAXIS.
    LOCAL a IS (r+periRadius)/2.
    LOCAL e IS 1-periRadius/a.
    LOCAL sweep IS ARCCOS((distance-a*(1-e^2))/(e*distance)).
    LOCAL anomaly IS ARCCOS((distance/a-1)/e).
    LOCAL dt IS (anomaly*CONSTANT:DEGTORAD+e*SIN(anomaly))*SQRT(a^3/home:MU).
    LOCAL relRate IS 360/via:ORBIT:PERIOD-360/moon:ORBIT:PERIOD.
    LOCAL mp IS moon:POSITION-home:POSITION.
    LOCAL upAxis IS VCRS(via:POSITION-home:POSITION,via:VELOCITY:ORBIT):NORMALIZED.
    LOCAL angle IS ARCTAN2(VDOT(upAxis,VCRS(mp,via:POSITION-home:POSITION)),VDOT(mp,via:POSITION-home:POSITION)).
    LOCAL waitSec IS MOD(sweep-360*dt/via:ORBIT:PERIOD-angle+1440,360)/relRate.
    LOCAL speed IS SQRT(home:MU/r)*(1-SQRT(periRadius/a)).
    LOCAL rp IS SHIP:ORBIT:SEMIMAJORAXIS.
    LOCAL circular IS SQRT(moon:MU/rp).
    LOCAL dv IS SQRT(2*circular^2+speed^2)-circular.
    LOCAL bend IS ARCCOS(-1/(1+rp*speed^2/moon:MU)).
    LOCAL start IS SHIP:POSITION-moon:POSITION.
    LOCAL pole IS VCRS(start,SHIP:VELOCITY:ORBIT):NORMALIZED.
    LOCAL epoch IS TIME:SECONDS+waitSec.
    FOR i IN LIST(1,2) {
        LOCAL aim IS -VELOCITYAT(moon,epoch):ORBIT.
        LOCAL phaseDeg IS ARCTAN2(VDOT(pole,VCRS(start,aim)),VDOT(start,aim))-bend.
        LOCAL turns IS ROUND((epoch-TIME:SECONDS)/ctx["period"]-phaseDeg/360).
        SET epoch TO TIME:SECONDS+(turns+phaseDeg/360)*ctx["period"].
    }
    RETURN LIST(epoch,dv).
}

// Extrapolate only the incoming Kerbin conic to the Mun's orbital
// radius. Its signed along-orbit and vertical errors remain continuous
// when KSP adds a flyby patch. No extrapolation can authorize a burn.
LOCAL FUNCTION _mrMiss {
    PARAMETER path, via.
    LOCAL home IS via:BODY.
    LOCAL r IS path:POSITION-home:POSITION.
    LOCAL v0 IS path:VELOCITY:ORBIT.
    LOCAL h IS VCRS(r,v0).
    LOCAL eVec IS VCRS(v0,h)/home:MU-r:NORMALIZED.
    LOCAL p IS h:MAG^2/home:MU.
    IF NOT (path:BODY = home AND eVec:MAG > 0.01 AND ABS(eVec:MAG-path:ECCENTRICITY) < 0.0001
            AND path:ECCENTRICITY < 1 AND path:PERIAPSIS > home:ATM:HEIGHT) { RETURN 0. }
    LOCAL distance IS via:ORBIT:SEMIMAJORAXIS.
    LOCAL c IS (p/distance-1)/eVec:MAG.
    IF ABS(c) >= 1 { RETURN 0. }
    LOCAL s IS SQRT(1-c^2).
    LOCAL crossing IS TIME:SECONDS+path:ETA:PERIAPSIS-conicTimeFromPe(eVec:MAG,p,home:MU,c,s).
    IF crossing <= TIME:SECONDS { RETURN 0. }
    LOCAL radial IS (POSITIONAT(via,crossing)-home:POSITION):NORMALIZED.
    LOCAL tangent IS VELOCITYAT(via,crossing):ORBIT:NORMALIZED.
    LOCAL pos IS distance*(c*eVec:NORMALIZED-s*VCRS(h:NORMALIZED,eVec:NORMALIZED)).
    IF VDOT(radial,pos) < 0.6*distance { RETURN 0. }
    RETURN LIST(VDOT(tangent,pos),VDOT(VCRS(radial,tangent),pos)).
}

LOCAL FUNCTION _mrTrial {
    PARAMETER ctx, epoch, pro, norm.
    IF epoch < TIME:SECONDS+600 OR pro < 60 OR SQRT(pro^2+norm^2) > ctx["cap"]
            OR ctx["count"] >= 96 OR TIME:SECONDS >= ctx["endUt"] OR KUNIVERSE:REALTIME >= ctx["wallEnd"]
            OR ctx["stop"] { RETURN 0. }
    IF NOT munReturnIdle(ctx["ship"]) { SET ctx["stop"] TO TRUE. RETURN 0. }
    LOCAL nd IS NODE(epoch,0,norm,pro).
    ADD nd.
    LOCAL stamp IS rendezvousStamp(nd).
    SET ctx["count"] TO ctx["count"]+1.
    WAIT 0.08.
    LOCAL row IS 0.
    IF rendezvousOwned(ctx["ship"],nd,stamp) AND sampleControlsIdle() AND nd:ORBIT:HASNEXTPATCH {
        LOCAL path IS nd:ORBIT:NEXTPATCH.
        LOCAL miss IS _mrMiss(path,ctx["via"]).
        IF miss <> 0 {
            SET row TO LEXICON("x",miss[0],"z",miss[1],"pe",-1e30).
            IF path:HASNEXTPATCH AND path:NEXTPATCH:BODY = ctx["via"] {
                LOCAL fly IS path:NEXTPATCH.
                IF fly:PERIAPSIS >= 25000 AND fly:HASNEXTPATCH AND fly:NEXTPATCH:BODY = SHIP:BODY:BODY {
                    SET row["pe"] TO fly:NEXTPATCH:PERIAPSIS.
                    IF ABS(row["pe"]-ESCAPE_PE) <= RETURN_ESCAPE_PE_TOLERANCE {
                        LOCAL option IS munReturnProof(nd,ctx["direct"]).
                        IF option <> 0 {
                            SET ctx["found"] TO ctx["found"]+1.
                            IF ctx["early"] = 0 OR epoch < ctx["early"]["stamp"][0] { SET ctx["early"] TO option. }
                            IF ctx["ksc"] = 0 OR option["miss"] < ctx["ksc"]["miss"] { SET ctx["ksc"] TO option. }
                            SET ctx["hit"] TO TRUE.
                        }
                    }
                }
            }
        }
    }
    IF NOT rendezvousRelease(ctx["ship"],nd,stamp) OR NOT munReturnIdle(ctx["ship"]) {
        SET ctx["stop"] TO TRUE. RETURN 0.
    }
    RETURN row.
}

// Fit two transverse offsets using measured native axes, then solve the
// final Kerbin Pe directly. A close pass alone is never a solution.
LOCAL FUNCTION _mrFit {
    PARAMETER ctx, epoch, seed.
    LOCAL pro IS seed.
    LOCAL norm IS 0.
    SET ctx["hit"] TO FALSE.
    LOCAL row IS _mrTrial(ctx,epoch,pro,norm).
    FOR i IN RANGE(0,6) {
        IF row = 0 OR ctx["hit"] { RETURN. }
        LOCAL stepDv IS 0.025.
        IF row["pe"] > -1e29 { SET stepDv TO 0.001. }
        LOCAL a IS _mrTrial(ctx,epoch,pro+stepDv,norm).
        IF a = 0 OR ctx["hit"] { RETURN. }
        IF row["pe"] > -1e29 AND a["pe"] > -1e29 AND ABS(a["pe"]-row["pe"]) > 1 {
            LOCAL delta IS stepDv*(ESCAPE_PE-row["pe"])/(a["pe"]-row["pe"]).
            LOCAL better IS FALSE.
            FOR scale IN LIST(1,0.5,0.25) {
                LOCAL test IS _mrTrial(ctx,epoch,pro+scale*delta,norm).
                IF ctx["hit"] { RETURN. }
                IF test <> 0 AND ABS(test["pe"]-ESCAPE_PE) < ABS(row["pe"]-ESCAPE_PE) {
                    SET row TO test. SET pro TO pro+scale*delta. SET better TO TRUE. BREAK.
                }
            }
            IF NOT better { RETURN. }
        } ELSE {
            LOCAL b IS _mrTrial(ctx,epoch,pro,norm+stepDv).
            IF b = 0 OR ctx["hit"] { RETURN. }
            LOCAL ax IS a["x"]-row["x"]. LOCAL az IS a["z"]-row["z"].
            LOCAL bx IS b["x"]-row["x"]. LOCAL bz IS b["z"]-row["z"].
            LOCAL det IS ax*bz-bx*az.
            IF ABS(det) < 1 { RETURN. }
            LOCAL shift IS 850000-row["x"].
            SET pro TO pro+stepDv*(shift*bz+row["z"]*bx)/det.
            SET norm TO norm-stepDv*(ax*row["z"]+az*shift)/det.
            SET row TO _mrTrial(ctx,epoch,pro,norm).
        }
    }
}

LOCAL FUNCTION munReturnSearch {
    PARAMETER directDv.
    LOCAL ctx IS LEXICON("ship",SHIP,"via",BODY("Mun"),"period",SHIP:ORBIT:PERIOD,
        "direct",directDv,"cap",directDv-35,"early",0,"ksc",0,"stop",FALSE,"count",0,"found",0,
        "endUt",TIME:SECONDS+60,"wallEnd",KUNIVERSE:REALTIME+90).
    FOR radius IN LIST(7000000,6000000,5000000,4000000,3000000) {
        IF ctx["stop"] OR ctx["count"] >= 96 OR TIME:SECONDS >= ctx["endUt"]
                OR KUNIVERSE:REALTIME >= ctx["wallEnd"] { BREAK. }
        LOCAL seed IS _mrWindow(ctx,radius).
        FOR drift IN LIST(0,-1,1) { _mrFit(ctx,seed[0]+drift*ctx["period"],seed[1]). }
    }
    mLogSummary("STATS mun-return search trials="+ctx["count"]+" found="+ctx["found"]+" directDv="+directDv+" stopped="+ctx["stop"]).
    RETURN ctx.
}

LOCAL FUNCTION _mrBound {
    PARAMETER plan.
    RETURN _mrMission() AND plan["launch"] = stateGetNum("launch_time",0)
        AND plan["core"] = CORE:PART:UID AND plan["target"] = ESCAPE_PE AND sampleControlsIdle().
}

LOCAL FUNCTION _mrCheck {
    PARAMETER plan, nd.
    IF plan:LENGTH = 0 OR NOT _mrBound(plan) OR plan["status"] <> "planned"
            OR NOT rendezvousOwned(SHIP,nd,plan["stamp"]) OR SHIP:BODY:NAME <> "Minmus"
            OR SHIP:STATUS <> "ORBITING" OR SHIP:ORBIT:HASNEXTPATCH OR STAGE:NUMBER <> plan["stage"]
            OR nd:ETA <= 0 OR ABORT { RETURN FALSE. }
    LOCAL now IS munReturnProof(nd,plan["direct"]).
    RETURN now <> 0 AND ABS(now["dv"]-plan["dv"]) <= 0.25 AND ABS(now["viaUt"]-plan["viaUt"]) < 60
        AND ABS(now["entry"]-plan["entry"]) < 120 AND ABS(now["viaPe"]-plan["viaPe"]) < 5000
        AND ABS(now["miss"]-plan["miss"]) < 3 AND _mrBound(plan) AND rendezvousOwned(SHIP,nd,plan["stamp"]).
}

LOCAL FUNCTION _mrIgnition {
    PARAMETER nd.
    RETURN _mrCheck(stateGet("mun_return_flight",LEXICON()),nd).
}

LOCAL FUNCTION _mrHold {
    PARAMETER reason.
    mLogError("STATS mun-return hold reason="+reason+" body="+SHIP:BODY:NAME).
    yieldToPrompt("Mun return held. "+reason+". Inspect actual trajectory and burn report.").
    RETURN TRUE.
}

LOCAL FUNCTION _mrApproach {
    PARAMETER path, plan.
    LOCAL home IS BODY("Kerbin").
    IF path:BODY <> home OR NOT path:HASNEXTPATCH OR path:PERIAPSIS <= home:ATM:HEIGHT { RETURN FALSE. }
    LOCAL fly IS path:NEXTPATCH.
    RETURN fly:BODY = BODY("Mun") AND fly:PERIAPSIS >= 25000 AND fly:ECCENTRICITY > 1
        AND fly:HASNEXTPATCH AND fly:NEXTPATCH:BODY = home AND NOT fly:NEXTPATCH:HASNEXTPATCH
        AND fly:NEXTPATCH:ECCENTRICITY < 1 AND fly:ETA:PERIAPSIS > path:NEXTPATCHETA
        AND fly:NEXTPATCHETA > fly:ETA:PERIAPSIS AND fly:NEXTPATCH:ETA:PERIAPSIS > fly:NEXTPATCHETA+1200
        AND ABS(TIME:SECONDS+fly:ETA:PERIAPSIS-plan["viaUt"]) < 3600.
}

// The final Kerbin patch can move during a real burn. Require a safe
// flyby and time for the normal MCC. Never coast through a lost encounter.
LOCAL FUNCTION _mrCoast {
    PARAMETER plan.
    LOCAL via IS BODY("Mun").
    LOCAL home IS BODY("Kerbin").
    IF NOT _mrBound(plan) OR NOT sampleIdle() { RETURN _mrHold("controls-or-flight"). }
    IF SHIP:BODY:NAME = "Minmus" {
        IF plan["status"] <> "outbound" OR NOT SHIP:ORBIT:HASNEXTPATCH
                OR NOT _mrApproach(SHIP:ORBIT:NEXTPATCH,plan) { RETURN _mrHold("check-cutoff-trajectory"). }
        IF NOT flybyCross(home,"Minmus exit") { RETURN _mrHold("minmus-exit"). }
    }
    IF SHIP:BODY = home AND plan["status"] = "outbound" {
        IF NOT _mrApproach(SHIP:ORBIT,plan) {
            RETURN _mrHold("check-live-mun-approach").
        }
        IF NOT flybyCross(via,"Mun return flyby") { RETURN _mrHold("mun-entry"). }
    }
    IF SHIP:BODY = via {
        LOCAL fly IS SHIP:ORBIT.
        IF NOT (fly:ECCENTRICITY > 1 AND fly:PERIAPSIS >= 25000 AND fly:HASNEXTPATCH
                AND fly:NEXTPATCH:BODY = home AND NOT fly:NEXTPATCH:HASNEXTPATCH
                AND fly:NEXTPATCH:ECCENTRICITY < 1 AND fly:NEXTPATCHETA > MAX(0,fly:ETA:PERIAPSIS)
                AND ABS(TIME:SECONDS+fly:ETA:PERIAPSIS-plan["viaUt"]) < 3600
                AND fly:NEXTPATCH:ETA:PERIAPSIS > fly:NEXTPATCHETA+1200) { RETURN _mrHold("unsafe-flyby"). }
        SET plan TO plan:COPY.
        SET plan["status"] TO "flyby".
        stateSet("mun_return_flight",plan).
        IF NOT flybyCross(home,"Mun return exit") { RETURN _mrHold("mun-exit"). }
    }
    IF NOT _mrBound(plan) OR NOT sampleIdle() OR SHIP:BODY <> home OR plan["status"] <> "flyby"
            OR SHIP:ORBIT:HASNEXTPATCH OR SHIP:ORBIT:ECCENTRICITY >= 1 OR SHIP:ALTITUDE <= home:ATM:HEIGHT
            OR ETA:PERIAPSIS <= 1200 OR SHIP:VERTICALSPEED >= 0 OR returnMccBudget() <= 0 {
        RETURN _mrHold("check-live-kerbin-return").
    }
    mLogSummary("STATS mun-return handoff=MCC actualPe="+SHIP:PERIAPSIS+" remaining="+SHIP:DELTAV:VACUUM).
    stateSaveReloadState("Mun flyby complete","MCC",bootLibBandForPhase("MCC","MCC")).
    REBOOT.
    RETURN TRUE.
}

GLOBAL FUNCTION munReturnResume {
    PARAMETER plan.
    IF NOT _mrBound(plan) { RETURN _mrHold("flight-changed"). }
    IF plan["status"] = "outbound" OR plan["status"] = "flyby" { RETURN _mrCoast(plan). }
    IF NOT HASNODE OR stateGet("burn_started","false") = "true"
            OR (stateGet("burn_pending","false") = "true" AND NOT returnEscapeScheduled(NEXTNODE))
            OR NOT _mrIgnition(NEXTNODE) { RETURN _mrHold("check-node-or-previous-burn"). }
    LOCAL flown IS executeManeuver(0,_mrIgnition@).
    LOCAL stopped IS thrustCutoffOk().
    IF NOT flown OR NOT stopped OR NOT sampleIdle() {
        RETURN _mrHold("verify-departure").
    }
    SET plan TO plan:COPY.
    SET plan["status"] TO "outbound".
    stateSet("mun_return_flight",plan).
    RETURN _mrCoast(plan).
}

LOCAL FUNCTION _mrPrint {
    PARAMETER label, row.
    mLogSummary("STATS mun-return option="+label+" dv="+row["dv"]+" ut="+row["stamp"][0]
        +" munPe="+row["viaPe"]+" kerbinPe="+row["pe"]+" entry="+row["entry"]+" missDeg="+row["miss"]).
    PRINT label+"  "+ROUND(row["dv"],1)+" m/s, depart in "+ROUND((row["stamp"][0]-TIME:SECONDS)/60)+" min".
    PRINT "  Net saving ~"+ROUND(row["direct"]-row["dv"]-10,1)+" m/s, Mun Pe "+ROUND(row["viaPe"]/1000,1)+" km".
    PRINT "  Kerbin Pe "+ROUND(row["pe"]/1000,2)+" km, KSC track miss "+ROUND(row["miss"],1)+" deg".
    PRINT "  Entry UT "+ROUND(row["entry"]).
}

// Called with the just-planned direct node. Returning FALSE leaves the
// ordinary ESCAPE code in control, with its original checks.
GLOBAL FUNCTION munReturnReview {
    PARAMETER nd.
    LOCAL craftRef IS SHIP.
    IF NOT _mrMission() OR NOT sampleControlsIdle() OR SHIP:BODY:NAME <> "Minmus"
            OR SHIP:PERIAPSIS < 10000 OR SHIP:APOAPSIS > 25000 OR SHIP:ORBIT:ECCENTRICITY >= 0.03
            OR stateGet("burn_pending","false") = "true" OR stateGet("burn_started","false") = "true"
            OR NOT nd:ORBIT:HASNEXTPATCH { RETURN FALSE. }
    LOCAL home IS SHIP:BODY:BODY.
    LOCAL path IS nd:ORBIT:NEXTPATCH.
    IF path:BODY <> home OR path:HASNEXTPATCH OR ABS(path:PERIAPSIS-ESCAPE_PE) > RETURN_ESCAPE_PE_TOLERANCE {
        RETURN FALSE.
    }
    LOCAL original IS rendezvousStamp(nd).
    LOCAL directDv IS nd:DELTAV:MAG.
    // Leave an imminent direct departure in place. The comparison alone
    // can take 60 seconds, before the operator has had time to answer.
    IF nd:ETA <= 120 OR directDv <= 95 OR NOT HOMECONNECTION:ISCONNECTED { RETURN FALSE. }
    LOCAL directMiss IS 1800*returnKscPenalty(nd,home,path).
    LOCAL directEntry IS arrivalPatchRadiusUt(path,home:ATM:HEIGHT,TIME:SECONDS+nd:ORBIT:NEXTPATCHETA).
    IF directEntry <= 0 { RETURN FALSE. }
    IF NOT rendezvousRelease(craftRef,nd,original) OR NOT munReturnIdle(craftRef) { RETURN _mrHold("direct-node-changed"). }
    PRINT "Comparing Minmus returns via the Mun. Stay active at 1x.".
    LOCAL ctx IS munReturnSearch(directDv).
    IF ctx["stop"] OR NOT munReturnIdle(craftRef) { RETURN _mrHold("search-interrupted"). }
    LOCAL choice IS "1".
    LOCAL early IS ctx["early"].
    LOCAL ksc IS ctx["ksc"].
    IF early <> 0 {
        LOCAL separate IS ESCAPE_KSC_TARGET > 0 AND ksc["miss"]+0.1 < early["miss"].
        PRINT "MINMUS RETURN".
        PRINT "1  Direct "+ROUND(directDv,1)+" m/s, KSC track miss "+ROUND(directMiss,1)+" deg".
        PRINT "  Depart in "+ROUND((original[0]-TIME:SECONDS)/60)+" min, entry UT "+ROUND(directEntry).
        _mrPrint("2  Earliest Mun assist found",early).
        IF separate { _mrPrint("3  Closest KSC track via Mun",ksc). }
        PRINT "4  Hold. Other choices authorize flight.".
        PRINT "KSC track excludes atmospheric drift.".
        UNTIL NOT TERMINAL:INPUT:HASCHAR { TERMINAL:INPUT:GETCHAR(). }
        SET choice TO "".
        UNTIL choice = "1" OR choice = "2" OR (choice = "3" AND separate) OR choice = "4" {
            IF NOT munReturnIdle(craftRef) { RETURN _mrHold("review-interrupted"). }
            IF TERMINAL:INPUT:HASCHAR { SET choice TO TERMINAL:INPUT:GETCHAR(). }
            WAIT 0.2.
        }
        IF choice = "4" { yieldToPrompt("Return parked. REBOOT to compare again."). RETURN TRUE. }
    } ELSE { PRINT "No verified economical Mun flyby. Rechecking direct return.". }
    IF NOT munReturnIdle(craftRef) OR NOT HOMECONNECTION:ISCONNECTED { RETURN _mrHold("changed-controls-or-link"). }
    LOCAL approved IS early.
    IF choice = "3" { SET approved TO ksc. }
    LOCAL stamp IS original.
    IF choice <> "1" { SET stamp TO approved["stamp"]. }
    IF stamp[0] <= TIME:SECONDS+MAX(60,directDv*SHIP:MASS/MAX(0.001,SHIP:AVAILABLETHRUST)) {
        RETURN _mrHold("departure-expired").
    }
    LOCAL flightNode IS NODE(stamp[0],stamp[1],stamp[2],stamp[3]).
    ADD flightNode. WAIT 0.1.
    IF NOT rendezvousOwned(craftRef,flightNode,stamp) { RETURN _mrHold("node-ownership"). }
    IF choice = "1" {
        IF NOT sampleControlsIdle() OR ABS(flightNode:DELTAV:MAG-directDv) > 0.25
                OR NOT flightNode:ORBIT:HASNEXTPATCH OR flightNode:ORBIT:NEXTPATCH:HASNEXTPATCH {
            RETURN _mrHold("direct-route-changed").
        }
        RETURN FALSE.
    }
    IF NOT _mrCheck(approved,flightNode) {
        rendezvousRelease(craftRef,flightNode,stamp).
        RETURN _mrHold("route-changed-before-approval").
    }
    stateSet("mun_return_flight",approved).
    stateSet("burn_escape_schedule",LEXICON("UT",stamp[0],"RADIAL",stamp[1],"NORMAL",stamp[2],"PRO",stamp[3],"PE",ESCAPE_PE)).
    RETURN munReturnResume(approved).
}

GLOBAL MUN_RETURN_READY IS TRUE.
