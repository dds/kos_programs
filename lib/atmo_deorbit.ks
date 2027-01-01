// Native drag-inclusive impact targeting from a stable atmospheric-body orbit.
// Fit epoch + normal from parking, or prograde + normal at high Ap. No vacuum
// braking lead, atmospheric extrapolation or in-air target search is used.
@LAZYGLOBAL OFF.
GLOBAL ATMO_DEORBIT_PE IS 5000.
GLOBAL ATMO_DEORBIT_PE_TOLERANCE IS 3000.
GLOBAL ATMO_DEORBIT_TOLERANCE IS 1500.
GLOBAL ATMO_DEORBIT_NORMAL_CAP IS 10.
GLOBAL ATMO_DEORBIT_DV_CAP IS 150.
GLOBAL ATMO_DEORBIT_TRIALS IS 64.
GLOBAL ATMO_DEORBIT_ROTATIONS IS 2.

LOCAL FUNCTION _atmoFrame {
    PARAMETER ctx.
    RETURN SHIP = ctx["SHIP"] AND SHIP = KUNIVERSE:ACTIVEVESSEL AND SHIP:BODY = ctx["BODY"]
        AND stateGet("mission_id","") = ctx["MISSION"] AND stateGetNum("launch_time",0) = ctx["LAUNCH"]
        AND stateGet("phase","") = ctx["PHASE"] AND NOT ABORT AND WARP = 0
        AND SHIP:THRUST <= 0.001 AND SHIP:CONTROL:MAINTHROTTLE <= 0 AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0
        AND TARGET_LOCK > 0 AND TARGET_LAT = ctx["LAT"] AND TARGET_LNG = ctx["LNG"].
}

LOCAL FUNCTION _atmoOwns {
    PARAMETER ctx.
    IF NOT _atmoFrame(ctx) OR NOT ALLNODES:CONTAINS(ctx["NODE"]) { RETURN FALSE. }
    LOCAL nd IS ctx["NODE"].
    RETURN ALLNODES:LENGTH = 1 AND ABS(nd:TIME-ctx["EXPECTED"][0]) < 0.00001
        AND ABS(nd:NORMAL-ctx["EXPECTED"][1]) < 0.00001
        AND ABS(nd:PROGRADE-ctx["EXPECTED"][2]) < 0.00001 AND ABS(nd:RADIALOUT) < 0.00001.
}

// A fixed tangent basis at the target, including poles/date-line. The
// Newton solve learns each axis response; no guessed north/south sign.
GLOBAL FUNCTION atmoLandingOffset {
    PARAMETER targetLat, targetLng, impactLat, impactLng.
    LOCAL center IS SHIP:BODY:POSITION.
    LOCAL upVec IS (LATLNG(targetLat,targetLng):ALTITUDEPOSITION(0)-center):NORMALIZED.
    LOCAL hit IS (LATLNG(impactLat,impactLng):ALTITUDEPOSITION(0)-center):NORMALIZED.
    LOCAL axis IS V(0,1,0).
    IF ABS(VDOT(upVec,axis)) > 0.9 { SET axis TO V(1,0,0). }
    LOCAL xAxis IS VCRS(upVec,axis):NORMALIZED.
    LOCAL yAxis IS VCRS(upVec,xAxis):NORMALIZED.
    LOCAL distance IS ARCCOS(MAX(-1,MIN(1,VDOT(upVec,hit))))*CONSTANT:PI/180*SHIP:BODY:RADIUS.
    LOCAL tangent IS VXCL(upVec,hit).
    IF tangent:MAG < 0.000000001 {
        IF distance > 1 { RETURN LEXICON("VALID",FALSE,"DIST",distance). }
        RETURN LEXICON("VALID",TRUE,"DIST",0,"X",0,"Y",0).
    }
    SET tangent TO tangent:NORMALIZED*distance.
    RETURN LEXICON("VALID",TRUE,"DIST",distance,"X",VDOT(tangent,xAxis),"Y",VDOT(tangent,yAxis)).
}

LOCAL FUNCTION _atmoRead {
    PARAMETER ctx.
    LOCAL out IS LEXICON("VALID",FALSE,"DIST",1e30,"REASON","node-changed","AFTER",-1).
    IF NOT _atmoOwns(ctx) { RETURN out. }
    SET out["REASON"] TO "no-tr-impact".
    IF NOT ADDONS:TR:HASIMPACT { RETURN out. }
    LOCAL impactUt IS TIME:SECONDS+ADDONS:TR:TIMETILLIMPACT.
    LOCAL afterBurn IS impactUt-ctx["NODE"]:TIME.
    SET out["AFTER"] TO afterBurn.
    SET out["REASON"] TO "impact-time".
    IF NOT (afterBurn > 0 AND impactUt < 1e30) { RETURN out. }
    // A high-Ap return reaches the atmosphere just before half a revolution.
    // Exclude stale results from another pass and later aerobraking laps.
    IF ctx:HASKEY("DIRECT") {
        LOCAL period IS SHIP:ORBIT:PERIOD.
        IF afterBurn < 0.4*period OR afterBurn > 0.8*period { RETURN out. }
    }
    LOCAL hit IS ADDONS:TR:IMPACTPOS.
    SET out TO atmoLandingOffset(ctx["LAT"],ctx["LNG"],hit:LAT,hit:LNG).
    SET out["REASON"] TO "impact-geometry". SET out["AFTER"] TO afterBurn.
    SET out["UT"] TO ctx["NODE"]:TIME. SET out["NORMAL"] TO ctx["NODE"]:NORMAL.
    SET out["PROGRADE"] TO ctx["NODE"]:PROGRADE.
    SET out["PE"] TO ctx["NODE"]:ORBIT:PERIAPSIS.
    SET out["IMPACT_UT"] TO impactUt. SET out["LAT"] TO hit:LAT. SET out["LNG"] TO hit:LNG.
    RETURN out.
}

// TR publishes asynchronously. Leave the node untouched while waiting.
// Only the first checkout reference gets the longer cold-start allowance.
LOCAL FUNCTION _atmoForecast {
    PARAMETER ctx, budget.
    LOCAL start IS TIME:SECONDS.
    WAIT 0.5.
    LOCAL result IS _atmoRead(ctx).
    UNTIL result["VALID"] OR TIME:SECONDS >= start+budget OR NOT _atmoOwns(ctx) {
        WAIT 0.2.
        SET result TO _atmoRead(ctx).
    }
    IF NOT _atmoOwns(ctx) { SET ctx["CANCELLED"] TO TRUE. RETURN result. }
    IF ctx:HASKEY("DIRECT") AND NOT result["VALID"] {
        mLogSummary("STATS checkout forecast reason="+result["REASON"]+" Pe="+ROUND(ctx["NODE"]:ORBIT:PERIAPSIS)
            +" nodeUt="+ROUND(ctx["NODE"]:TIME,1)+" impactAfterBurn="+ROUND(result["AFTER"],1)
            +" elapsed="+ROUND(TIME:SECONDS-start,1)).
    }
    RETURN result.
}

LOCAL FUNCTION _atmoPut {
    PARAMETER ctx, epoch, normal, prograde.
    LOCAL out IS LEXICON("VALID",FALSE,"DIST",1e30,"REASON","trial-limits").
    IF NOT _atmoOwns(ctx) { SET ctx["CANCELLED"] TO TRUE. RETURN out. }
    IF ctx["TRIALS"] >= ATMO_DEORBIT_TRIALS OR epoch < ctx["LOW"] OR epoch > ctx["HIGH"]
            OR epoch <= TIME:SECONDS+300 OR ABS(normal) > ATMO_DEORBIT_NORMAL_CAP
            OR SQRT(normal^2+prograde^2) > ATMO_DEORBIT_DV_CAP { RETURN out. }
    // The freshly added reference node already has these components.
    IF ctx["EXPECTED"][0] <> epoch { SET ctx["NODE"]:TIME TO epoch. }
    IF ctx["EXPECTED"][1] <> normal { SET ctx["NODE"]:NORMAL TO normal. }
    IF ctx["EXPECTED"][2] <> prograde { SET ctx["NODE"]:PROGRADE TO prograde. }
    SET ctx["EXPECTED"] TO LIST(epoch,normal,prograde).
    SET ctx["TRIALS"] TO ctx["TRIALS"]+1.
    LOCAL budget IS 0.5.
    IF ctx:HASKEY("DIRECT") {
        SET budget TO 1.5.
        IF ctx["TRIALS"] = 1 { SET budget TO 5. }
    }
    RETURN _atmoForecast(ctx,budget).
}

GLOBAL FUNCTION atmoLandingStep {
    PARAMETER current, axisProbe, normalProbe, atApo IS FALSE.
    LOCAL out IS LEXICON("OK",FALSE,"SHIFT",0,"NORMAL",0).
    IF NOT current["VALID"] OR NOT axisProbe["VALID"] OR NOT normalProbe["VALID"] { RETURN out. }
    LOCAL dt IS axisProbe["UT"]-current["UT"].
    IF atApo { SET dt TO axisProbe["PROGRADE"]-current["PROGRADE"]. }
    LOCAL dn IS normalProbe["NORMAL"]-current["NORMAL"].
    IF ABS(dt) < 0.001 OR ABS(dn) < 0.001 { RETURN out. }
    LOCAL xt IS (axisProbe["X"]-current["X"])/dt.
    LOCAL yt IS (axisProbe["Y"]-current["Y"])/dt.
    LOCAL xn IS (normalProbe["X"]-current["X"])/dn.
    LOCAL yn IS (normalProbe["Y"]-current["Y"])/dn.
    LOCAL determinant IS xt*yn-xn*yt.
    IF NOT (ABS(determinant) > 0.000001 AND ABS(determinant) < 1e30) { RETURN out. }
    SET out["SHIFT"] TO (-current["X"]*yn+current["Y"]*xn)/determinant.
    SET out["NORMAL"] TO (-current["Y"]*xt+current["X"]*yt)/determinant.
    SET out["OK"] TO ABS(out["SHIFT"]) < 1e30 AND ABS(out["NORMAL"]) < 1e30.
    RETURN out.
}

// Repeating the same impulse one revolution later rotates its footprint
// west by one orbital period of body rotation. Rank only. Every accepted
// pass still needs its own live Trajectories prediction and preburn checks.
LOCAL FUNCTION _atmoRankApsides {
    PARAMETER ctx, reference.
    LOCAL period IS SHIP:ORBIT:PERIOD.
    LOCAL spin IS SHIP:BODY:ROTATIONPERIOD.
    LOCAL index IS 1.
    UNTIL index >= TARGET_DEORBIT_SCAN_ORBITS {
        LOCAL delta IS reference["LNG"]-ctx["LNG"]-360*period*index/spin.
        LOCAL angle IS ARCCOS(MAX(-1,MIN(1,COS(delta)))).
        LOCAL miss IS angle*CONSTANT:PI/180*SHIP:BODY:RADIUS.
        // Try nearby passes in time order before waiting days for a closer seed.
        LOCAL rank IS MAX(0,miss-4*ATMO_DEORBIT_TOLERANCE)+index.
        ctx["APSIDES"]:ADD(LEXICON("UT",reference["UT"]+period*index,"DIST",rank)).
        SET index TO index+1.
    }
}

// At apoapsis the transverse speed fixes the opposite apsis. Subtract
// the normal component in quadrature to keep the same osculating Pe.
LOCAL FUNCTION _atmoApoImpulse {
    PARAMETER peAlt, normal.
    LOCAL ra IS SHIP:BODY:RADIUS+SHIP:APOAPSIS.
    LOCAL rp IS SHIP:BODY:RADIUS+SHIP:PERIAPSIS.
    LOCAL entryRadius IS SHIP:BODY:RADIUS+peAlt.
    LOCAL factor IS 2*SHIP:BODY:MU/ra.
    RETURN SQRT(factor*entryRadius/(ra+entryRadius)-normal^2)-SQRT(factor*rp/(ra+rp)).
}

LOCAL FUNCTION _atmoFit {
    PARAMETER ctx, epoch, retro.
    LOCAL best IS _atmoPut(ctx,epoch,0,-retro).
    LOCAL atApo IS ctx:HASKEY("APSIDES").
    IF atApo {
        IF ctx["TRIALS"] = 1 {
            // The attached propulsion stack can skip at nominal Pe. Try
            // deeper in-corridor seeds before ranking later revolutions.
            FOR depth IN LIST(0.5,0.95) {
                IF best["VALID"] OR ctx["CANCELLED"] { BREAK. }
                LOCAL seedPe IS ATMO_DEORBIT_PE-depth*ATMO_DEORBIT_PE_TOLERANCE.
                SET best TO _atmoPut(ctx,epoch,0,_atmoApoImpulse(seedPe,0)).
            }
            IF best["VALID"] {
                SET ctx["REFERENCE_P"] TO best["PROGRADE"].
                _atmoRankApsides(ctx,best).
                mLogSummary("STATS checkout direct referenceUt="+epoch+" miss="+ROUND(best["DIST"])
                    +" futurePasses="+ctx["APSIDES"]:LENGTH+" Pe="+ROUND(best["PE"])).
            }
        }
        IF best["DIST"] > 200000 { RETURN best. }
    }
    LOCAL iteration IS 0.
    UNTIL NOT best["VALID"] OR best["DIST"] <= ATMO_DEORBIT_TOLERANCE
            OR ctx["TRIALS"] >= ATMO_DEORBIT_TRIALS-6 OR ctx["CANCELLED"] OR iteration >= 8 {
        LOCAL dt IS 10.
        IF best["UT"]+dt > ctx["HIGH"] { SET dt TO -dt. }
        LOCAL dn IS 1.
        IF best["NORMAL"]+dn > ATMO_DEORBIT_NORMAL_CAP { SET dn TO -dn. }
        LOCAL dp IS 0.
        IF atApo {
            SET dt TO 0.
            SET dp TO 0.4.
            IF best["PE"] > ATMO_DEORBIT_PE { SET dp TO -dp. }
        }
        LOCAL tProbe IS _atmoPut(ctx,best["UT"]+dt,best["NORMAL"],best["PROGRADE"]+dp).
        IF atApo AND NOT tProbe["VALID"] AND NOT ctx["CANCELLED"] {
            SET tProbe TO _atmoPut(ctx,best["UT"],best["NORMAL"],best["PROGRADE"]-dp).
        }
        LOCAL nProbe IS _atmoPut(ctx,best["UT"],best["NORMAL"]+dn,best["PROGRADE"]).
        LOCAL step IS atmoLandingStep(best,tProbe,nProbe,atApo).
        IF NOT step["OK"] { BREAK. }
        LOCAL shiftT IS MAX(-SHIP:ORBIT:PERIOD/12,MIN(SHIP:ORBIT:PERIOD/12,step["SHIFT"])).
        LOCAL shiftN IS MAX(-5,MIN(5,step["NORMAL"])).
        LOCAL improved IS FALSE.
        FOR fraction IN LIST(1,0.5,0.25) {
            LOCAL trialUt IS MAX(ctx["LOW"],MIN(ctx["HIGH"],best["UT"]+fraction*shiftT)).
            LOCAL trialN IS MAX(-ATMO_DEORBIT_NORMAL_CAP,MIN(ATMO_DEORBIT_NORMAL_CAP,best["NORMAL"]+fraction*shiftN)).
            LOCAL trialP IS best["PROGRADE"].
            IF atApo {
                LOCAL margin IS 0.95*ATMO_DEORBIT_PE_TOLERANCE.
                SET trialP TO MAX(_atmoApoImpulse(ATMO_DEORBIT_PE-margin,trialN),
                    MIN(_atmoApoImpulse(ATMO_DEORBIT_PE+margin,trialN),trialP+fraction*step["SHIFT"])).
            }
            LOCAL candidate IS _atmoPut(ctx,trialUt,trialN,trialP).
            IF candidate["VALID"] {
                IF candidate["DIST"] < best["DIST"] { SET best TO candidate. SET improved TO TRUE. BREAK. }
            }
        }
        IF NOT improved { BREAK. }
        SET iteration TO iteration+1.
    }
    IF best["VALID"] AND NOT ctx["CANCELLED"] {
        SET best TO _atmoPut(ctx,best["UT"],best["NORMAL"],best["PROGRADE"]).
    }
    RETURN best.
}

LOCAL FUNCTION _atmoGroundDistance {
    PARAMETER ctx, epoch.
    IF NOT _atmoFrame(ctx) OR HASNODE OR ctx["GEOMETRY"] >= 4096 { RETURN 1e30. }
    SET ctx["GEOMETRY"] TO ctx["GEOMETRY"]+1.
    LOCAL point IS lmGroundGeoAt(epoch).
    RETURN geoDistance(point:LAT,point:LNG,ctx["LAT"],ctx["LNG"]).
}

LOCAL FUNCTION _atmoPasses {
    PARAMETER ctx.
    LOCAL passes IS LIST().
    LOCAL period IS SHIP:ORBIT:PERIOD.
    LOCAL startUt IS TIME:SECONDS+900+period/2.
    LOCAL span IS MAX(4*period,MIN(3,MAX(1,ATMO_DEORBIT_ROTATIONS))*ABS(SHIP:BODY:ROTATIONPERIOD)).
    LOCAL step IS MAX(period/32,span/2048).
    IF ctx["PHASE"] = "KSC_DEORBIT" {
        SET startUt TO MAX(startUt,TIME:SECONDS+TARGET_DEORBIT_MIN_LEAD+period/2).
        SET span TO TARGET_DEORBIT_SCAN_ORBITS*period.
        SET step TO MIN(period/8,span/MIN(2048,TARGET_DEORBIT_SCAN_SAMPLES)).
    }
    LOCAL before IS _atmoGroundDistance(ctx,startUt).
    LOCAL middle IS _atmoGroundDistance(ctx,startUt+step).
    LOCAL epoch IS startUt+2*step.
    UNTIL epoch > startUt+span OR ctx["GEOMETRY"] >= 4050 OR NOT _atmoFrame(ctx) {
        LOCAL after IS _atmoGroundDistance(ctx,epoch).
        IF middle < before AND middle <= after {
            LOCAL lo IS epoch-2*step. LOCAL hi IS epoch.
            LOCAL index IS 0.
            UNTIL index >= 12 OR ctx["GEOMETRY"] >= 4050 {
                LOCAL left IS lo+(hi-lo)/3. LOCAL right IS hi-(hi-lo)/3.
                IF _atmoGroundDistance(ctx,left) < _atmoGroundDistance(ctx,right) { SET hi TO right. }
                ELSE { SET lo TO left. }
                SET index TO index+1.
            }
            LOCAL passUt IS (lo+hi)/2.
            LOCAL distance IS _atmoGroundDistance(ctx,passUt).
            LOCAL light IS landingPlanningLight(ctx["LAT"],ctx["LNG"],passUt,TRUE).
            IF light["OK"] AND distance < 30000 {
                LOCAL candidate IS LEXICON("UT",passUt,"DIST",distance).
                IF passes:LENGTH < 8 { passes:ADD(candidate). }
                ELSE {
                    LOCAL worst IS 0. LOCAL rank IS 1.
                    UNTIL rank >= passes:LENGTH {
                        IF passes[rank]["DIST"] > passes[worst]["DIST"] { SET worst TO rank. }
                        SET rank TO rank+1.
                    }
                    IF distance < passes[worst]["DIST"] { SET passes[worst] TO candidate. }
                }
            }
        }
        SET before TO middle. SET middle TO after. SET epoch TO epoch+step.
        IF MOD(ctx["GEOMETRY"],8) = 0 { WAIT 0. }
    }
    RETURN passes.
}

LOCAL FUNCTION _atmoAccepted {
    PARAMETER result, lat, lng, nd.
    IF NOT result["VALID"] { RETURN FALSE. }
    SET result["REASON"] TO "distance".
    IF NOT (result["DIST"] <= ATMO_DEORBIT_TOLERANCE) { RETURN FALSE. }
    SET result["REASON"] TO "entry-pe".
    IF NOT (result["PE"] > 0 AND result["PE"] < SHIP:BODY:ATM:HEIGHT
            AND ABS(result["PE"]-ATMO_DEORBIT_PE) <= ATMO_DEORBIT_PE_TOLERANCE) { RETURN FALSE. }
    SET result["REASON"] TO "burn-limits".
    IF NOT (ABS(nd:NORMAL) <= ATMO_DEORBIT_NORMAL_CAP
            AND nd:DELTAV:MAG >= 0.3 AND nd:DELTAV:MAG <= ATMO_DEORBIT_DV_CAP) { RETURN FALSE. }
    LOCAL ready IS entryLandingPreflight(nd:DELTAV:MAG).
    IF NOT ready["OK"] { SET result["REASON"] TO ready["REASON"]. RETURN FALSE. }
    LOCAL limitGrade IS TAN(LANDING_TERRAIN_MAX_SLOPE).
    SET result["REASON"] TO "target-slope".
    LOCAL grade IS landingTerrainGrade(lat,lng,100).
    IF NOT (grade >= 0 AND grade <= limitGrade) {
        mLogSummary("STATS atmo-deorbit target grade="+grade+" limit="+limitGrade).
        RETURN FALSE.
    }
    SET result["REASON"] TO "impact-slope".
    SET grade TO landingTerrainGrade(result["LAT"],result["LNG"],100).
    IF NOT (grade >= 0 AND grade <= limitGrade) {
        mLogSummary("STATS atmo-deorbit impact grade="+grade+" limit="+limitGrade+" burnUT="+result["UT"]).
        RETURN FALSE.
    }
    LOCAL light IS landingPlanningLight(lat,lng,result["IMPACT_UT"],TRUE).
    SET result["REASON"] TO light["REASON"].
    RETURN light["OK"].
}

// A parking-orbit pass can cross several hills inside the KSC radius.
// Shift the unflown burn on this pass only. Never move the requested site
// or edit a retained node, a fixed-apoapsis return or a preburn forecast.
LOCAL FUNCTION _atmoNearby {
    PARAMETER ctx, seed.
    LOCAL nd IS ctx["NODE"].
    FOR offset IN LIST(-1,1,-2,2,-4,4) {
        IF ctx["TRIALS"] >= ATMO_DEORBIT_TRIALS OR NOT _atmoOwns(ctx) { BREAK. }
        LOCAL epoch IS seed["UT"]+offset.
        IF epoch >= ctx["LOW"] AND epoch <= ctx["HIGH"] {
            LOCAL hit IS _atmoPut(ctx,epoch,seed["NORMAL"],seed["PROGRADE"]).
            IF ctx["CANCELLED"] { BREAK. }
            IF _atmoAccepted(hit,ctx["LAT"],ctx["LNG"],nd) {
                mLogSummary("STATS atmo-deorbit terrain retry shiftSec="+offset+" distance="+hit["DIST"]).
                RETURN hit.
            }
        }
    }
    RETURN LEXICON().
}

GLOBAL FUNCTION atmoLandingNodeReady {
    PARAMETER nd, lat, lng.
    LOCAL plan IS stateGet("atmo_deorbit_plan",LEXICON()).
    IF plan:LENGTH = 0 { RETURN FALSE. }
    IF plan["body"] <> SHIP:BODY:NAME OR plan["lat"] <> lat OR plan["lng"] <> lng { RETURN FALSE. }
    LOCAL phase IS "ATMO_DEORBIT".
    IF plan:HASKEY("phase") { SET phase TO plan["phase"]. }
    IF phase = "KSC_DEORBIT" AND launchSeq:CONTAINS("ALTITUDE_CHECK") AND NOT checkoutReturnReady() {
        RETURN FALSE.
    }
    LOCAL ctx IS LEXICON("SHIP",SHIP,"BODY",SHIP:BODY,"MISSION",plan["mission"],"LAUNCH",plan["launch"],"PHASE",phase,
        "NODE",nd,"LAT",lat,"LNG",lng,"EXPECTED",LIST(plan["ut"],plan["normal"],plan["prograde"])).
    IF NOT _atmoOwns(ctx) OR NOT _atmoOrbitSafe(phase) OR nd:TIME <= TIME:SECONDS+30 { RETURN FALSE. }
    LOCAL budget IS 0.5.
    IF _atmoDirectCheckout(phase) {
        SET ctx["DIRECT"] TO TRUE.
        SET budget TO 3.
    }
    LOCAL result IS _atmoForecast(ctx,budget).
    LOCAL accepted IS _atmoAccepted(result,lat,lng,nd).
    IF NOT _atmoOwns(ctx) { RETURN FALSE. }
    mLogSummary("STATS atmo-deorbit validation accepted=" + accepted + " distance=" + result["DIST"]
        + " tolerance=" + ATMO_DEORBIT_TOLERANCE + " reason=" + result["REASON"]).
    RETURN accepted.
}

// Only the altitude ride returns from high Ap. Tundra first lowers both
// apsides and needs the ordinary ground-pass search and validation.
LOCAL FUNCTION _atmoDirectCheckout {
    PARAMETER phase.
    RETURN phase = "KSC_DEORBIT" AND launchSeq:CONTAINS("ALTITUDE_CHECK")
        AND stateGet("mission_id","") = "kerbin_checkout".
}

LOCAL FUNCTION _atmoOrbitSafe {
    PARAMETER phase.
    IF phase = "KSC_DEORBIT" {
        RETURN SHIP:BODY:NAME = "Kerbin" AND landingReviewOrbitSafe(1000)
            AND stateGet("burn_pending","false") <> "true".
    }
    RETURN phase = "ATMO_DEORBIT" AND landingReviewOrbitSafe().
}

LOCAL FUNCTION _atmoHold {
    PARAMETER reason.
    mLogError("STATS atmo-deorbit decision=hold reason=" + reason + "; orbit/node retained").
    PRINT "Atmospheric deorbit held: " + reason + ". No replacement burn authorized.".
    yieldToPrompt().
}

GLOBAL FUNCTION phaseAtmoDeorbit {
    SET WARP TO 0.
    WAIT UNTIL KUNIVERSE:TIMEWARP:ISSETTLED OR ABORT.
    IF stateGet("landing_site_context","") <> landingOrbitContext() OR NOT TARGET_LOCK {
        stateSet("phase","LANDING_REVIEW"). yieldToPrompt(). RETURN.
    }
    runAtmosphericDeorbit("ATMO_DEORBIT").
}

GLOBAL FUNCTION runAtmosphericDeorbit {
    PARAMETER phase.
    IF phase <> stateGet("phase","") OR ABORT OR SHIP <> KUNIVERSE:ACTIVEVESSEL {
        _atmoHold("inactive-or-aborted"). RETURN.
    }
    LOCAL maxMiss IS 5000.
    IF phase = "KSC_DEORBIT" { SET maxMiss TO 15000. }
    LOCAL saved IS stateGet("atmo_deorbit_plan",LEXICON()).
    IF saved:LENGTH > 0 AND saved["mission"] = stateGet("mission_id","")
            AND ((saved:HASKEY("phase") AND saved["phase"] = phase)
                OR (NOT saved:HASKEY("phase") AND phase = "ATMO_DEORBIT"))
            AND saved["launch"] = stateGetNum("launch_time",0) AND saved["body"] = SHIP:BODY:NAME {
        IF NOT HASNODE AND SHIP:BODY:ATM:EXISTS AND SHIP:PERIAPSIS < SHIP:BODY:ATM:HEIGHT {
            // A completed/partly flown entry cannot get another deorbit burn.
            IF NOT thrustCutoffOk() { RETURN. }
            stateRemove("deorbit_burn_started"). nextPhase(launchSeq). RETURN.
        }
    }
    // landingReviewOrbitSafe rejects every pending started burn, including
    // other phases. This band does not load the full maneuver executor.
    IF NOT _atmoOrbitSafe(phase) OR NOT SHIP:BODY:ATM:EXISTS
            OR NOT ADDONS:TR:AVAILABLE OR NOT ADDONS:TR:ISVERTWOTWO
            OR NOT (ATMO_DEORBIT_PE > 0 AND ATMO_DEORBIT_PE < SHIP:BODY:ATM:HEIGHT
                AND ATMO_DEORBIT_PE_TOLERANCE > 0 AND ATMO_DEORBIT_PE_TOLERANCE < ATMO_DEORBIT_PE
                AND ATMO_DEORBIT_TRIALS >= 8 AND ATMO_DEORBIT_TRIALS <= 96
                AND ATMO_DEORBIT_TOLERANCE >= 100 AND ATMO_DEORBIT_TOLERANCE <= maxMiss
                AND ATMO_DEORBIT_NORMAL_CAP > 0 AND ATMO_DEORBIT_NORMAL_CAP <= 20
                AND ATMO_DEORBIT_TRIALS = FLOOR(ATMO_DEORBIT_TRIALS)
                AND ATMO_DEORBIT_DV_CAP > 0 AND ATMO_DEORBIT_DV_CAP <= 300) {
        _atmoHold("unsafe-context-or-configuration"). RETURN.
    }
    LOCAL nd IS 0.
    IF HASNODE {
        SET nd TO NEXTNODE.
        IF NOT atmoLandingNodeReady(nd,TARGET_LAT,TARGET_LNG) { _atmoHold("retained-node-unvalidated"). RETURN. }
    } ELSE {
        LOCAL ready IS entryLandingPreflight().
        IF NOT ready["OK"] { _atmoHold(ready["REASON"]). RETURN. }
        LOCAL ctx IS LEXICON("SHIP",SHIP,"BODY",SHIP:BODY,"MISSION",stateGet("mission_id",""),"PHASE",phase,
            "LAUNCH",stateGetNum("launch_time",0),"LAT",TARGET_LAT,"LNG",TARGET_LNG,
            "TRIALS",0,"GEOMETRY",0,"CANCELLED",FALSE,"NODE",0).
        LOCAL direct IS _atmoDirectCheckout(phase).
        LOCAL passes IS LIST().
        IF direct {
            LOCAL first IS TIME:SECONDS+ETA:APOAPSIS.
            LOCAL lead IS MAX(600,TARGET_DEORBIT_MIN_LEAD).
            IF first < TIME:SECONDS+lead {
                SET first TO first+SHIP:ORBIT:PERIOD*(1+FLOOR((TIME:SECONDS+lead-first)/SHIP:ORBIT:PERIOD)).
            }
            SET ctx["DIRECT"] TO TRUE.
            SET ctx["APSIDES"] TO passes.
            passes:ADD(LEXICON("UT",first,"DIST",0)).
        } ELSE { SET passes TO _atmoPasses(ctx). }
        mLogSummary("STATS atmo-deorbit passes=" + passes:LENGTH + " geometrySamples=" + ctx["GEOMETRY"]
            + " targetLat=" + TARGET_LAT + " targetLng=" + TARGET_LNG).
        LOCAL apo IS SHIP:BODY:RADIUS+SHIP:APOAPSIS.
        LOCAL pe IS SHIP:BODY:RADIUS+ATMO_DEORBIT_PE.
        LOCAL retro IS MAX(2,SQRT(SHIP:BODY:MU/apo)-SQRT(2*SHIP:BODY:MU*pe/(apo*(apo+pe)))).
        IF direct { SET retro TO -_atmoApoImpulse(ATMO_DEORBIT_PE,0). }
        LOCAL accepted IS FALSE.
        LOCAL closest IS 1e30.
        LOCAL rejection IS "no-impact".
        UNTIL passes:LENGTH = 0 OR accepted OR ctx["TRIALS"] >= ATMO_DEORBIT_TRIALS-4 OR NOT _atmoFrame(ctx) {
            LOCAL best IS 0. LOCAL index IS 1.
            UNTIL index >= passes:LENGTH {
                IF passes[index]["DIST"] < passes[best]["DIST"] { SET best TO index. }
                SET index TO index+1.
            }
            LOCAL passUt IS passes[best]["UT"]. passes:REMOVE(best).
            LOCAL epoch IS passUt.
            IF direct {
                SET ctx["LOW"] TO epoch. SET ctx["HIGH"] TO epoch.
            } ELSE {
                SET ctx["LOW"] TO MAX(TIME:SECONDS+600,passUt-SHIP:ORBIT:PERIOD/2).
                IF phase = "KSC_DEORBIT" { SET ctx["LOW"] TO MAX(ctx["LOW"],TIME:SECONDS+TARGET_DEORBIT_MIN_LEAD). }
                SET ctx["HIGH"] TO passUt-30.
                SET epoch TO MAX(ctx["LOW"],passUt-SHIP:ORBIT:PERIOD/4).
            }
            IF HASNODE { _atmoHold("foreign-node"). RETURN. }
            SET nd TO NODE(epoch,0,0,-retro). ADD nd.
            SET ctx["NODE"] TO nd. SET ctx["EXPECTED"] TO LIST(epoch,0,-retro).
            IF NOT direct { ADDONS:TR:SETTARGET(LATLNG(TARGET_LAT,TARGET_LNG)). }
            LOCAL result IS _atmoFit(ctx,epoch,retro).
            IF direct AND ctx:HASKEY("REFERENCE_P") { SET retro TO -ctx["REFERENCE_P"]. }
            IF NOT _atmoOwns(ctx) { _atmoHold("planning-context-changed"). RETURN. }
            LOCAL candidateDv IS nd:DELTAV:MAG.
            SET accepted TO _atmoAccepted(result,TARGET_LAT,TARGET_LNG,nd).
            IF NOT accepted AND phase = "KSC_DEORBIT" AND NOT direct AND result["REASON"] = "impact-slope" {
                mLogSummary("STATS atmo-deorbit retry reason=impact-slope distance="+result["DIST"]
                    +" burnUT="+result["UT"]).
                LOCAL nearby IS _atmoNearby(ctx,result).
                IF nearby:LENGTH > 0 AND _atmoOwns(ctx) {
                    SET result TO nearby. SET accepted TO TRUE. SET candidateDv TO nd:DELTAV:MAG.
                }
            }
            IF NOT _atmoOwns(ctx) { _atmoHold("planning-context-changed"). RETURN. }
            IF result["DIST"] < closest {
                SET closest TO result["DIST"]. SET rejection TO result["REASON"].
            }
            mLogSummary("STATS atmo-deorbit candidate accepted=" + accepted + " distance=" + result["DIST"]
                + " trials=" + ctx["TRIALS"] + " dv=" + candidateDv + " reason="+result["REASON"]
                + " tolerance="+ATMO_DEORBIT_TOLERANCE+" stageDv="+STAGE:DELTAV:VACUUM).
            IF result["VALID"] {
                mLogSummary("STATS atmo-deorbit footprint burnUT=" + result["UT"] + " normal=" + result["NORMAL"]
                    + " Pe=" + result["PE"] + " impactUT=" + result["IMPACT_UT"]
                    + " lat=" + result["LAT"] + " lng=" + result["LNG"]).
            }
            IF NOT accepted { REMOVE nd. SET nd TO 0. }
            IF direct AND NOT ctx:HASKEY("REFERENCE_P") {
                _atmoHold("no-direct-impact-reference"). RETURN.
            }
        }
        IF NOT accepted {
            IF closest < 1e30 {
                mLogWarn("Closest atmospheric footprint missed by "+ROUND(closest)+" m. Rejected for "+rejection+".").
            }
            _atmoHold("no-validated-atmospheric-footprint"). RETURN.
        }
        IF direct AND ADDONS:TR:HASIMPACT { ADDONS:TR:SETTARGET(LATLNG(TARGET_LAT,TARGET_LNG)). }
        SET saved TO LEXICON("mission",ctx["MISSION"],"launch",ctx["LAUNCH"],"body",SHIP:BODY:NAME,"phase",phase,
            "ut",nd:TIME,"normal",nd:NORMAL,"prograde",nd:PROGRADE,"lat",TARGET_LAT,"lng",TARGET_LNG).
        stateSet("atmo_deorbit_plan",saved).
    }
    IF NOT atmoLandingNodeReady(nd,TARGET_LAT,TARGET_LNG) { _atmoHold("preburn-revalidation"). RETURN. }
    IF NOT executeDeorbitNode(nd,TARGET_LAT,TARGET_LNG,atmoLandingNodeReady@,FALSE) {
        _atmoHold("execution-incomplete"). RETURN.
    }
    IF NOT thrustCutoffOk() { RETURN. }
    IF ABORT OR ALLNODES:LENGTH <> 0 OR SHIP <> KUNIVERSE:ACTIVEVESSEL OR SHIP:BODY:NAME <> saved["body"]
            OR NOT (SHIP:PERIAPSIS < SHIP:BODY:ATM:HEIGHT) {
        _atmoHold("actual-entry-unconfirmed"). RETURN.
    }
    stateRemove("deorbit_burn_started").
    bootCacheNextBand().
    nextPhase(launchSeq).
}
