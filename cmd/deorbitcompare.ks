// RUNPATH("0:/cmd/deorbitcompare.ks"). Idle LAND_DEORBIT, keep the node.
// Elliptic propagation ignores the attached node when surveying other passes.
// Only the retained row uses native post-node positions and TR impact timing.
@LAZYGLOBAL OFF.

LOCAL FUNCTION _dcStable {
    PARAMETER ctx.
    IF ABORT OR WARP <> 0 OR NOT KUNIVERSE:TIMEWARP:ISSETTLED
            OR SHIP <> ctx["SHIP"] OR SHIP <> KUNIVERSE:ACTIVEVESSEL
            OR NOT HOMECONNECTION:ISCONNECTED OR NOT HASNODE OR ALLNODES:LENGTH <> 1
            OR NEXTNODE <> ctx["NODE"] OR SHIP:BODY <> ctx["BODY"]
            OR SHIP:STATUS <> "ORBITING" OR STAGE:NUMBER <> ctx["STAGE"]
            OR SHIP:THRUST > 0.001 OR SHIP:CONTROL:MAINTHROTTLE > 0
            OR SHIP:CONTROL:PILOTMAINTHROTTLE > 0 { RETURN FALSE. }
    LOCAL nd IS NEXTNODE.
    RETURN ABS(nd:TIME-ctx["UT"]) < 0.1 AND ABS(nd:PROGRADE-ctx["PRO"]) < 0.001
        AND ABS(nd:NORMAL-ctx["NORMAL"]) < 0.001 AND ABS(nd:RADIALOUT-ctx["RAD"]) < 0.001
        AND TIME:SECONDS < ctx["STOP"] AND KUNIVERSE:REALTIME < ctx["WALL"].
}

// Perifocal axes from the snapshot. Use a circular limit for a zero eccentricity.
LOCAL FUNCTION _dcOrbit {
    PARAMETER epoch.
    PARAMETER pos.
    PARAMETER vel.
    LOCAL mu IS SHIP:BODY:MU.
    LOCAL momentum IS VCRS(pos,vel).
    LOCAL inverse IS 2/pos:MAG-VDOT(vel,vel)/mu.
    LOCAL eccentric IS VCRS(vel,momentum)/mu-pos:NORMALIZED.
    LOCAL ecc IS eccentric:MAG.
    IF inverse <= 0 OR ecc >= 0.99 OR momentum:MAG < 1 { RETURN 0. }
    LOCAL major IS 1/inverse.
    LOCAL axisX IS pos:NORMALIZED.
    IF ecc > 0.00000001 { SET axisX TO eccentric:NORMALIZED. }
    LOCAL axisY IS VCRS(momentum:NORMALIZED,axisX).
    LOCAL minor IS SQRT(1-ecc^2).
    LOCAL anomaly IS ARCTAN2(VDOT(pos,axisY)/minor,VDOT(pos,axisX)+major*ecc).
    RETURN LEXICON("UT",epoch,"X",axisX,"Y",axisY,"A",major,"B",minor,"E",ecc,
        "M",anomaly-ecc*SIN(anomaly)*180/CONSTANT:PI,"N",SQRT(mu/major^3)*180/CONSTANT:PI).
}

LOCAL FUNCTION _dcState {
    PARAMETER orbit_.
    PARAMETER ut.
    LOCAL mean_ IS orbit_["M"]+orbit_["N"]*(ut-orbit_["UT"]).
    LOCAL anomaly IS mean_.
    LOCAL ecc IS orbit_["E"].
    LOCAL delta IS 1.
    LOCAL i IS 0.
    UNTIL ABS(delta) < 0.000001 OR i >= 10 {
        SET delta TO (anomaly-mean_-ecc*SIN(anomaly)*180/CONSTANT:PI)/(1-ecc*COS(anomaly)).
        SET anomaly TO anomaly-delta. SET i TO i+1.
    }
    LOCAL x IS COS(anomaly).
    LOCAL y IS SIN(anomaly).
    LOCAL pos IS orbit_["A"]*((x-ecc)*orbit_["X"]+orbit_["B"]*y*orbit_["Y"]).
    LOCAL vel IS SQRT(SHIP:BODY:MU/orbit_["A"])/(1-ecc*x)
        *(-y*orbit_["X"]+orbit_["B"]*x*orbit_["Y"]).
    RETURN LEXICON("P",pos,"V",vel).
}

// Rotate about the calibrated native longitude axis. Both vectors and
// their epoch belong to the same snapshot, even during a long comparison.
LOCAL FUNCTION _dcRotate {
    PARAMETER vec.
    PARAMETER ctx.
    PARAMETER seconds_.
    LOCAL pole IS ctx["OMEGA"]:NORMALIZED.
    LOCAL theta IS seconds_*ctx["OMEGA"]:MAG*180/CONSTANT:PI.
    RETURN COS(theta)*vec+SIN(theta)*VCRS(pole,vec)+(1-COS(theta))*VDOT(pole,vec)*pole.
}

LOCAL FUNCTION _dcMiss {
    PARAMETER ctx.
    PARAMETER ut.
    LOCAL vehicle_ IS _dcState(ctx["PARK"],ut).
    RETURN VANG(vehicle_["P"],_dcRotate(ctx["SITE"],ctx,ut-ctx["NOW"])).
}

LOCAL FUNCTION _dcCandidate {
    PARAMETER ctx.
    PARAMETER passUt.
    LOCAL burnUt IS passUt-ctx["PERIOD"]/4.
    LOCAL state_ IS _dcState(ctx["PARK"],burnUt).
    LOCAL pos IS state_["P"].
    LOCAL vel IS state_["V"].
    LOCAL aim IS _dcRotate(ctx["SITE"],ctx,passUt-ctx["NOW"]).
    LOCAL trial IS deorbitTurnEstimate(pos,vel,aim,ctx["SITE"]:MAG,15000).
    IF NOT trial["VALID"] { RETURN 0. }
    LOCAL axis IS VCRS(pos,vel):NORMALIZED.
    IF VDOT(axis,aim) < 0 { SET axis TO -axis. }
    LOCAL path_ IS _dcOrbit(burnUt,pos,vel-trial["RETRO"]*vel:NORMALIZED+trial["LATERAL"]*axis).
    IF path_ = 0 { RETURN 0. }
    // Descending crossing of the target terrain datum.
    LOCAL ecc IS path_["E"].
    IF ecc <= 0 OR ABS(1-ctx["SITE"]:MAG/path_["A"]) > ecc { RETURN 0. }
    LOCAL anomaly IS -ARCCOS((1-ctx["SITE"]:MAG/path_["A"])/ecc).
    LOCAL arc IS anomaly-ecc*SIN(anomaly)*180/CONSTANT:PI-path_["M"].
    LOCAL coast IS MOD(arc+720,360)/path_["N"].
    IF coast <= 1 OR coast > 1800 { RETURN 0. }
    SET trial["UT"] TO burnUt. SET trial["ARRIVE"] TO burnUt+coast.
    SET trial["PATH"] TO path_.
    RETURN trial.
}

LOCAL FUNCTION _dcSample {
    PARAMETER ctx.
    PARAMETER trial.
    PARAMETER ut.
    LOCAL pos IS V(0,0,0).
    LOCAL vel IS pos.
    IF trial["PATH"] = 0 {
        SET pos TO lmGroundPositionAt(ut).
        SET vel TO lmGroundVelocityAt(ut).
    } ELSE {
        LOCAL state_ IS _dcState(trial["PATH"],ut).
        // GEOPOSITIONOF and the gate target use current body-fixed axes.
        LOCAL elapsed IS TIME:SECONDS-ut.
        SET pos TO _dcRotate(state_["P"],ctx,elapsed).
        SET vel TO _dcRotate(state_["V"],ctx,elapsed)-VCRS(ctx["OMEGA"],pos).
    }
    LOCAL geo IS SHIP:BODY:GEOPOSITIONOF(pos+SHIP:BODY:POSITION).
    RETURN landingLeadSample(pos,vel,geo,ctx["ELEV"],ctx["HULL"]).
}

LOCAL FUNCTION _dcForecast {
    PARAMETER ctx.
    PARAMETER trial.
    LOCAL stack IS landingBrakeStackAt(ctx["STACK"],ctx["MASS"],trial["DV"]).
    IF NOT stack["VALID"] { RETURN stack["REASON"]. }
    LOCAL activeAcc IS stack["STAGES"][0]["THRUST"]/stack["MASS"].
    LOCAL planAcc IS activeAcc.
    LOCAL stageDv IS 0.
    IF ctx["RESERVE_ACC"] > 0 AND ctx["RESERVE_ACC"] < activeAcc {
        SET planAcc TO ctx["RESERVE_ACC"].
        SET stageDv TO ctx["STAGE_DV"]-trial["DV"].
        IF stageDv <= 0 { RETURN "stage-budget". }
    }
    LOCAL gravAcc IS SHIP:BODY:MU/SHIP:BODY:RADIUS^2.
    IF planAcc <= gravAcc { RETURN "underpowered". }
    LOCAL delay IS MAX(LANDING_BRAKE_REACTION_TIME,1+2*MAX(0.05,LANDING_STAGE_SETTLE)).
    LOCAL lo IS trial["UT"]+1.
    LOCAL hi IS trial["ARRIVE"].
    LOCAL i IS 0.
    UNTIL i > 12 OR ABORT {
        LOCAL ut IS (lo+hi)/2.
        IF i = 0 { SET ut TO lo. }
        LOCAL sample IS _dcSample(ctx,trial,ut).
        IF landingLeadGate(sample,ctx["LAT"],ctx["LNG"],ctx["ELEV"],activeAcc,
                planAcc,stageDv,gravAcc,delay,stack) {
            IF i = 0 { RETURN "no-coast". }
            SET hi TO ut.
        } ELSE { SET lo TO ut. }
        SET i TO i+1.
    }
    // Coarse coast sampling supplements the predictor's powered path checks.
    LOCAL lowest IS 1e30.
    SET i TO 1.
    UNTIL i > 48 OR ABORT {
        LOCAL sample IS _dcSample(ctx,trial,trial["UT"]+(hi-trial["UT"])*i/48).
        SET lowest TO MIN(lowest,sample["ASL"]-sample["TERRAIN"]-ctx["HULL"]).
        SET i TO i+1.
    }
    SET trial["COAST"] TO lowest.
    IF lowest < TERRAIN_MIN_CLEARANCE { RETURN "coast-terrain". }
    IF NOT _dcStable(ctx) OR TIME:SECONDS+100 > ctx["STOP"] { RETURN "context". }
    LOCAL ignition IS _dcSample(ctx,trial,hi).
    LOCAL targetPos IS LATLNG(ctx["LAT"],ctx["LNG"]):ALTITUDEPOSITION(ctx["ELEV"])-SHIP:BODY:POSITION.
    LOCAL result IS landingPredictBrake(ignition["POS"],ignition["VEL"],stack,ctx["ELEV"],1,
        targetPos,ctx["HULL"],TRUE).
    IF NOT result["VALID"] { RETURN result["REASON"]. }
    SET trial["MISS"] TO VANG(targetPos,result["POSITION"])*SHIP:BODY:RADIUS*CONSTANT:PI/180.
    SET trial["BRAKE"] TO result["IMPULSE"].
    SET trial["TOTAL"] TO trial["DV"]+result["IMPULSE"].
    SET trial["RETAIN"] TO landingLeadRetainedDv(stack,result).
    SET trial["CLEAR"] TO result["MIN_CLEAR"].
    SET trial["CAPTURE"] TO hi+result["SECONDS"].
    IF TARGET_DEORBIT_RESERVE_DV > 0 AND (trial["RETAIN"] < TARGET_DEORBIT_RESERVE_DV
            OR ctx["AVAILABLE"]-trial["TOTAL"] < TARGET_DEORBIT_RESERVE_DV) { RETURN "reserve". }
    IF trial["MISS"] > ctx["TOL"] { RETURN "approach-miss". }
    IF trial["CLEAR"] < TERRAIN_MIN_CLEARANCE { RETURN "powered-clearance-unverified". }
    RETURN "estimated".
}

// Sample geometric availability separately from the mission's arrival
// thresholds. A setting Sun or Kerbin can make an otherwise cheap pass poor.
LOCAL FUNCTION _dcCoverage {
    PARAMETER ctx.
    PARAMETER trial.
    LOCAL sunSec IS 0.
    LOCAL radioSec IS 0.
    LOCAL marginSec IS 0.
    LOCAL dt IS 0.
    UNTIL dt > 3600 OR ABORT {
        LOCAL ut IS trial["ARRIVE"]+dt.
        LOCAL light IS landingLightAt(ctx["LAT"],ctx["LNG"],ut,0,1).
        LOCAL direct IS light["KERBIN"] > 0 AND light["REASON"] <> "kerbin-occulted".
        IF radioSec = dt AND direct { SET radioSec TO dt+120. }
        IF marginSec = dt AND direct AND light["KERBIN"] >= LANDING_KERBIN_MIN_ELEV {
            SET marginSec TO dt+120.
        }
        IF sunSec = dt AND light["SUN"] > 0 {
            LOCAL site IS landingBodyOffsetAt(SHIP:BODY,ut)+landingSurfaceOffsetAt(ctx["LAT"],ctx["LNG"],ut).
            IF _landingSunClear(site,landingBodyOffsetAt(SUN,ut)-site,ut) { SET sunSec TO dt+120. }
        }
        IF (sunSec <= dt AND radioSec <= dt) OR NOT _dcStable(ctx) { BREAK. }
        SET dt TO dt+120.
    }
    SET trial["SUN_MIN"] TO MAX(0,sunSec-120)/60.
    SET trial["RADIO_MIN"] TO MAX(0,radioSec-120)/60.
    SET trial["MARGIN_MIN"] TO MAX(0,marginSec-120)/60.
}

LOCAL FUNCTION _dcScreen {
    PARAMETER ctx.
    PARAMETER trial.
    LOCAL ut IS trial["ARRIVE"].
    LOCAL light IS landingLightAt(ctx["LAT"],ctx["LNG"],ut).
    SET trial["SUN"] TO light["SUN"]. SET trial["KERBIN"] TO light["KERBIN"].
    IF NOT light["OK"] { RETURN light["REASON"]. }
    IF trial["RETRO"] < 2 OR trial["RETRO"] > 120 { RETURN "retro-limit". }
    IF trial["LATERAL"] > TARGET_DEORBIT_NORMAL_DV_CAP { RETURN "normal-limit". }
    IF trial["DV"] > ctx["BUDGET"] { RETURN "fuel". }
    LOCAL window_ IS landingPlanningLight(ctx["LAT"],ctx["LNG"],ut,TRUE).
    IF NOT window_["OK"] { RETURN window_["REASON"]. }
    LOCAL sample IS _dcSample(ctx,trial,ut).
    SET trial["FPA"] TO ARCTAN2(sample["DOWN"],sample["HS"]).
    IF trial["FPA"] < DEORBIT_MIN_FPA { RETURN "shallow". }
    RETURN "candidate".
}

LOCAL FUNCTION _dcRow {
    PARAMETER ctx.
    PARAMETER trial.
    PARAMETER reason.
    LOCAL row IS "STATS deorbitcompare "+trial["LABEL"]+" burnUT="+ROUND(trial["UT"],1)
        +" waitH="+ROUND((trial["UT"]-ctx["NOW"])/3600,2)+" arrivalUT="+ROUND(trial["ARRIVE"],1)
        +" dv="+ROUND(trial["DV"],2)+" sun="+ROUND(trial["SUN"],1)
        +" kerbin="+ROUND(trial["KERBIN"],1)+" status="+reason.
    IF trial:HASKEY("FPA") { SET row TO row+" fpa="+ROUND(trial["FPA"],2). }
    IF trial:HASKEY("COAST") { SET row TO row+" coastClearM="+ROUND(trial["COAST"],1). }
    IF trial:HASKEY("MISS") {
        SET row TO row+" brakeDv="+ROUND(trial["BRAKE"],1)+" totalDv="+ROUND(trial["TOTAL"],1)
            +" retainedDv="+ROUND(trial["RETAIN"],1)+" handoffMissM="+ROUND(trial["MISS"],1)
            +" poweredClearM="+ROUND(trial["CLEAR"],1)+" handoffUT="+ROUND(trial["CAPTURE"],1).
    }
    IF trial:HASKEY("SUN_MIN") {
        SET row TO row+" sunMin="+trial["SUN_MIN"]+" directMin="+trial["RADIO_MIN"]
            +" aboveFloorMin="+trial["MARGIN_MIN"].
    }
    diagnosticArchiveLine(ctx["REPORT"],row).
}

// Search the unburned ellipse even beyond the retained burn. A native
// POSITIONAT(SHIP,ut) there would include the existing maneuver.
LOCAL FUNCTION _dcSurvey {
    PARAMETER ctx.
    LOCAL stepSec IS ctx["PERIOD"]/40.
    LOCAL startUt IS ctx["NOW"]+MAX(180,TARGET_DEORBIT_MIN_LEAD)+ctx["PERIOD"]/4.
    LOCAL endUt IS startUt+MIN(64*ctx["PERIOD"],MAX(ctx["PERIOD"]*MAX(4,TARGET_DEORBIT_SCAN_ORBITS),
        ABS(SHIP:BODY:ROTATIONPERIOD)*MIN(2,TARGET_DEORBIT_PASS_LOOKAHEAD_ROTATIONS))).
    LOCAL candidates IS LIST().
    diagnosticArchiveLine(ctx["REPORT"],"Search ends at UT "+ROUND(endUt,1)+" with one quarter-orbit seed per pass.").
    LOCAL ut IS startUt.
    LOCAL left IS _dcMiss(ctx,ut-stepSec).
    LOCAL mid IS _dcMiss(ctx,ut).
    LOCAL count IS 0.
    UNTIL ut > endUt OR ABORT {
        LOCAL right IS _dcMiss(ctx,ut+stepSec).
        IF mid < left AND mid <= right {
            LOCAL lo IS ut-stepSec.
            LOCAL hi IS ut+stepSec.
            UNTIL hi-lo < 0.4 OR ABORT {
                LOCAL part_ IS (hi-lo)/3.
                IF _dcMiss(ctx,lo+part_) < _dcMiss(ctx,hi-part_) { SET hi TO hi-part_. }
                ELSE { SET lo TO lo+part_. }
            }
            LOCAL passUt IS (lo+hi)/2.
            IF passUt >= startUt AND ABS(passUt-ctx["ARRIVE"]) > ctx["PERIOD"]/8 {
                LOCAL trial IS _dcCandidate(ctx,passUt).
                IF trial <> 0 {
                    SET count TO count+1.
                    SET trial["LABEL"] TO "alt"+count.
                    LOCAL reason IS _dcScreen(ctx,trial).
                    IF reason = "candidate" { candidates:ADD(trial). }
                    ELSE { _dcRow(ctx,trial,reason). }
                }
            }
        }
        SET left TO mid. SET mid TO right. SET ut TO ut+stepSec.
        IF NOT _dcStable(ctx) { BREAK. }
    }
    RETURN candidates.
}

// Spend the integration budget on the cheapest, earliest and highest
// Kerbin elevation options. Prefer the attached plan on exact ties.
LOCAL FUNCTION _dcChoose {
    PARAMETER candidates.
    PARAMETER key.
    LOCAL best IS 0.
    FOR trial IN candidates {
        IF NOT trial:HASKEY("DONE") {
            IF best = 0 { SET best TO trial. }
            ELSE IF key = "KERBIN" {
                IF trial[key] > best[key] { SET best TO trial. }
            } ELSE IF trial[key] < best[key] { SET best TO trial. }
        }
    }
    RETURN best.
}

LOCAL FUNCTION _dcRun {
    PARAMETER ctx.
    LOCAL current IS LEXICON("UT",ctx["UT"],"ARRIVE",ctx["ARRIVE"],"PATH",0,"LABEL","attached",
        "DV",ctx["NODE"]:DELTAV:MAG,"RETRO",-ctx["PRO"],"LATERAL",ABS(ctx["NORMAL"])).
    LOCAL reason IS _dcScreen(ctx,current).
    IF ABS(ctx["RAD"]) > 0.001 { SET reason TO "unsupported-radial". }
    LOCAL options IS LIST(current).
    LOCAL candidates IS _dcSurvey(ctx).
    IF NOT _dcStable(ctx) { RETURN FALSE. }
    FOR key IN LIST("DV","UT","KERBIN") {
        LOCAL trial IS _dcChoose(candidates,key).
        IF trial <> 0 { SET trial["DONE"] TO TRUE. options:ADD(trial). }
    }
    FOR trial IN candidates {
        IF NOT trial:HASKEY("DONE") { _dcRow(ctx,trial,"screen-only"). }
    }
    LOCAL ranked IS LIST().
    FOR trial IN options {
        IF NOT _dcStable(ctx) { RETURN FALSE. }
        IF trial["PATH"] <> 0 { SET reason TO "candidate". }
        IF trial["UT"] <= TIME:SECONDS+MAX(60,TARGET_DEORBIT_MIN_LEAD) { SET reason TO "too-soon". }
        IF reason = "candidate" {
            PRINT "Forecasting "+trial["LABEL"]+" braking and terrain...".
            SET reason TO _dcForecast(ctx,trial).
            IF reason = "context" OR NOT _dcStable(ctx) { RETURN FALSE. }
            _dcCoverage(ctx,trial).
            IF reason = "estimated" { ranked:ADD(trial). }
        }
        _dcRow(ctx,trial,reason).
    }
    IF NOT _dcStable(ctx) { RETURN FALSE. }
    FOR trial IN ranked {
        IF trial:HASKEY("DONE") { trial:REMOVE("DONE"). }
    }
    LOCAL rank IS 0.
    UNTIL rank >= ranked:LENGTH {
        LOCAL pick IS _dcChoose(ranked,"TOTAL").
        SET pick["DONE"] TO TRUE. SET rank TO rank+1.
        diagnosticArchiveLine(ctx["REPORT"],"#"+rank+" "+pick["LABEL"]
            +" wait="+ROUND((pick["UT"]-ctx["NOW"])/3600,2)+"h dv="+ROUND(pick["TOTAL"],1)
            +" miss="+ROUND(pick["MISS"])+"m direct="+pick["RADIO_MIN"]+"m sun="+pick["SUN_MIN"]+"m").
    }
    IF rank = 0 { diagnosticArchiveLine(ctx["REPORT"],"No estimate passed all comparison checks."). }
    RETURN _dcStable(ctx).
}

LOCAL FUNCTION _cmdDeorbitcompare {
    IF NOT HOMECONNECTION:ISCONNECTED OR NOT HASNODE OR ALLNODES:LENGTH <> 1
            OR SHIP:BODY:ATM:EXISTS OR SHIP:PERIAPSIS <= 0 OR SHIP:ORBIT:ECCENTRICITY > 0.03
            OR ABS(SHIP:BODY:ROTATIONPERIOD) < 1 OR NEXTNODE:ETA < 600 {
        PRINT "Need a link, near-circular airless parking orbit and one deorbit node at least 600s away.". RETURN.
    }
    LOCAL nd IS NEXTNODE.
    LOCAL ctx IS LEXICON("SHIP",SHIP,"STAGE",STAGE:NUMBER,"BODY",SHIP:BODY,"NODE",nd,
        "UT",nd:TIME,"PRO",nd:PROGRADE,"NORMAL",nd:NORMAL,"RAD",nd:RADIALOUT,
        "STOP",MIN(TIME:SECONDS+540,nd:TIME-360),"WALL",KUNIVERSE:REALTIME+600).
    IF NOT _dcStable(ctx) { PRINT "Use the active vessel at 1x with throttle and Abort off.". RETURN. }
    // Resolve from the archive without bootPreamble's control recovery,
    // library sync, phase transitions or writes to the onboard cache.
    RUNONCEPATH("0:/lib/boot_lib.ks").
    RUNONCEPATH("0:/lib/dependencies.ks").
    LOCAL libs IS LIST().
    LOCAL deps IS dependencyLibs().
    FOR root_ IN LIST("core","landing_light","landing_deorbit_lead","deorbit_targeting","diagnostic_log") {
        bootLibAppendResolved(libs,root_,deps).
    }
    FOR lib_ IN libs {
        IF NOT _dcStable(ctx) { PRINT "Comparison interrupted during load.". RETURN. }
        RUNONCEPATH(bootArchivePath(lib_)).
    }
    IF stateGet("phase","") <> "LAND_DEORBIT" OR stateGet("deorbit_burn_started","false") = "true"
            OR stateGet("burn_started","false") = "true" OR stateGet("burn_pending","false") = "true" {
        PRINT "Requires a stopped LAND_DEORBIT with an unflown node and no pending burn.". RETURN.
    }
    LOCAL vehicle IS stateGet("vehicle","").
    LOCAL mid IS stateGet("mission_id","").
    LOCAL profile IS bootLocalScriptPath("missions/"+vehicle+"/"+bootMissionProfileId(vehicle,mid)).
    IF profile = "" { PRINT "Missing cached mission profile.". RETURN. }
    RUNPATH(profile). bootMissionProfileIntent(vehicle,mid). applyMissionOverrides().
    IF LANDING_TARGET_REVIEW_REQUIRED > 0 AND stateGet("landing_site_context","") <> landingOrbitContext() {
        PRINT "The saved landing site needs review for this flight.". RETURN.
    }
    IF NOT TARGET_LOCK OR TARGET_WAYPOINT <> "" OR LANDING_FLEXIBLE_SITE > 0 OR LANDING_POWERED_LEAD <= 0
            OR LANDING_ECONOMY_BRAKE <= 0 OR LANDING_STAGE_BRAKE_CREDIT <= 0 OR NOT TERRAIN_VALIDATE
            OR ABS(TARGET_LAT) > 90 OR ABS(TARGET_LNG) > 180 OR SHIP:BODY:NAME:TOUPPER <> TARGET_:TOUPPER {
        PRINT "Requires a locked powered landing site on the current body and terrain checks.". RETURN.
    }
    IF NOT _dcStable(ctx) OR NOT ADDONS:TR:AVAILABLE OR NOT ADDONS:TR:ISVERTWOTWO OR NOT ADDONS:TR:HASIMPACT {
        PRINT "Need a stable context and Trajectories 2.2+ impact prediction for the attached node.". RETURN.
    }
    SET ctx["ARRIVE"] TO TIME:SECONDS+ADDONS:TR:TIMETILLIMPACT.
    IF ctx["ARRIVE"] <= ctx["UT"]+1 OR ctx["ARRIVE"] > ctx["UT"]+1800 {
        PRINT "Attached node has no supported impact time.". RETURN.
    }
    SET landingRolePolicy TO vesselLandingRoleInfo().
    LOCAL stack IS landingBrakeStack().
    IF NOT stack["VALID"] { PRINT "Cannot model landing hardware. "+stack["REASON"]. RETURN. }
    LOCAL grade IS landingTerrainGrade(TARGET_LAT,TARGET_LNG,20).
    IF NOT (grade >= 0 AND grade <= TAN(LANDING_TERRAIN_MAX_SLOPE)) { PRINT "Target fails terrain policy.". RETURN. }
    SET ctx["STACK"] TO stack. SET ctx["MASS"] TO SHIP:MASS.
    SET ctx["RESERVE_ACC"] TO vesselLandingReserveAcc(). SET ctx["STAGE_DV"] TO vesselLandingBrakeStageDv().
    SET ctx["BUDGET"] TO _targetDeorbitBudget(). SET ctx["AVAILABLE"] TO SHIP:DELTAV:VACUUM.
    SET ctx["HULL"] TO _landingLeadHullClearance(SHIP:BOUNDS,SHIP:POSITION).
    SET ctx["LAT"] TO TARGET_LAT. SET ctx["LNG"] TO TARGET_LNG.
    SET ctx["ELEV"] TO LATLNG(TARGET_LAT,TARGET_LNG):TERRAINHEIGHT.
    SET ctx["TOL"] TO MAX(250,MIN(2500,MIN(TARGET_TOLERANCE,APPROACH_RADIUS))).
    SET ctx["PERIOD"] TO SHIP:ORBIT:PERIOD.
    IF NOT (ctx["PERIOD"] > 1 AND ctx["PERIOD"] < 1e30 AND ctx["HULL"] >= 0 AND ctx["HULL"] < 1e30) {
        PRINT "Invalid orbit period or hull dimensions.". RETURN.
    }
    SET ctx["OMEGA"] TO landingRotationVector().
    SET ctx["NOW"] TO TIME:SECONDS.
    SET ctx["PARK"] TO _dcOrbit(ctx["NOW"],SHIP:POSITION-SHIP:BODY:POSITION,SHIP:VELOCITY:ORBIT).
    SET ctx["SITE"] TO landingSurfaceOffsetAt(TARGET_LAT,TARGET_LNG,ctx["NOW"]):NORMALIZED*(SHIP:BODY:RADIUS+ctx["ELEV"]).
    IF ctx["PARK"] = 0 OR NOT _dcStable(ctx) { PRINT "Parking snapshot unavailable.". RETURN. }
    LOCAL report IS diagnosticArchiveOpen("deorbitcompare").
    IF NOT report["READY"] { RETURN. }
    SET ctx["REPORT"] TO report.
    diagnosticArchiveLine(report,"STATS deorbitcompare target="+TARGET_LAT+","+TARGET_LNG+" ut="+ctx["NOW"]
        +" ipu="+CONFIG:IPU+" reserve="+TARGET_DEORBIT_RESERVE_DV+" toleranceM="+ctx["TOL"]+" grade="+grade).
    diagnosticArchiveLine(report,"Estimates through brake handoff only. Coverage sampled from ballistic arrival every 2 min to 60 min.").
    diagnosticArchiveLine(report,"Attached uses TR timing. Alternatives use two-body seeds. No flight authorization.").
    IF NOT _dcRun(ctx) { SET report["COMPLETE"] TO FALSE. PRINT "Context changed or deadline reached.". }
    IF diagnosticArchiveClose(report,"deorbitcompare") {
        PRINT "Check the node and remaining time. REBOOT. to resume LAND_DEORBIT.".
    }
}
_cmdDeorbitcompare().
