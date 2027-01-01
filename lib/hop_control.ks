// Bounded ballistic hop executor. Surface science/review loads hop.ks only.
@LAZYGLOBAL OFF.

LOCAL FUNCTION _hopDirectionToTarget {
    LOCAL upVec IS SHIP:UP:VECTOR.
    LOCAL targetVec IS VXCL(upVec,
        LATLNG(HOP_TARGET_LAT, HOP_TARGET_LNG):POSITION - SHIP:POSITION).
    IF targetVec:MAG < 0.01 {
        LOCAL fallback IS VXCL(upVec, SHIP:FACING:FOREVECTOR).
        IF fallback:MAG < 0.01 { SET fallback TO VCRS(upVec, V(0,0,1)). }
        IF fallback:MAG < 0.01 { SET fallback TO VCRS(upVec, V(1,0,0)). }
        RETURN fallback:NORMALIZED.
    }
    RETURN targetVec:NORMALIZED.
}

LOCAL FUNCTION _hopLivePitch {
    LOCAL surfaceAlt IS stateGetNum("hop_surface_alt",SHIP:ALTITUDE).
    LOCAL tiltFraction IS MAX(0,MIN(1,(SHIP:ALTITUDE-surfaceAlt-5)/50)).
    RETURN 90-(90-HOP_PITCH)*tiltFraction.
}

LOCAL FUNCTION _hopSteer {
    PARAMETER biasDeg.
    LOCAL pitchDeg IS _hopLivePitch().
    RETURN (SHIP:UP:VECTOR * SIN(pitchDeg)
        + hopBiasedTrack(SHIP:UP:VECTOR,_hopDirectionToTarget(),biasDeg) * COS(pitchDeg)):NORMALIZED.
}

LOCAL FUNCTION _hopCaptureThrustLimits {
    LOCAL limits IS LIST().
    FOR eng IN SHIP:ENGINES {
        limits:ADD(LEXICON("UID", eng:UID, "LIMIT", eng:THRUSTLIMIT)).
    }
    RETURN limits.
}

LOCAL FUNCTION _hopAverageThrustLimit {
    LOCAL total IS 0.
    LOCAL count IS 0.
    FOR eng IN SHIP:ENGINES {
        SET total TO total + eng:THRUSTLIMIT.
        SET count TO count + 1.
    }
    IF count = 0 { RETURN 0. }
    RETURN total / count.
}

LOCAL FUNCTION _hopTuneThrustLimit {
    LOCAL targetTotalTwr IS HOP_TWR / MAX(0.2, SIN(_hopLivePitch())).
    LOCAL currentTwr IS shipTwr().
    IF currentTwr <= 0 { RETURN targetTotalTwr. }

    FOR eng IN SHIP:ENGINES {
        IF eng:IGNITION {
            SET eng:THRUSTLIMIT TO MAX(HOP_MIN_THRUST_LIMIT,
                MIN(100, eng:THRUSTLIMIT * targetTotalTwr / currentTwr)).
        }
    }
    RETURN targetTotalTwr.
}

// A waypoint supplies coordinates only. Sample the short great-circle route
// at sea-level radii so neither a map pin's altitude nor longitude wrap
// changes the terrain profile. All heights in the model are above liftoff.
LOCAL FUNCTION _hopTerrainPlan {
    PARAMETER distance.
    PARAMETER ceilingM.
    LOCAL base IS SHIP:ALTITUDE.
    LOCAL destination IS LATLNG(HOP_TARGET_LAT,HOP_TARGET_LNG).
    LOCAL rise IS destination:TERRAINHEIGHT-base.
    LOCAL rejected IS LEXICON("OK",FALSE,"REASON","invalid terrain or thrust").
    IF NOT (ABS(rise) < SHIP:BODY:RADIUS AND HOP_TWR > 1) { RETURN rejected. }
    IF distance > 24000 AND SHIP:BODY:NAME = "Minmus" {
        PRINT "Checking long Minmus hop trajectory and terrain before ignition.".
        RETURN hopBallisticPlan(distance,rise,ceilingM).
    }
    LOCAL extended IS distance > SHIP:BODY:RADIUS/4.
    LOCAL samples IS MAX(16,MIN(64,CEILING(distance/100))).
    IF extended { SET samples TO MAX(samples,MIN(120,CEILING(distance/200))). }
    LOCAL origin IS LATLNG(SHIP:LATITUDE,SHIP:LONGITUDE):ALTITUDEPOSITION(0).
    LOCAL span IS destination:ALTITUDEPOSITION(0)-origin.
    LOCAL samplesM IS LIST().
    LOCAL ridge IS MAX(0,rise).
    LOCAL i IS 1.
    UNTIL i >= samples {
        LOCAL ground IS SHIP:BODY:GEOPOSITIONOF(origin+span*(i/samples)):TERRAINHEIGHT-base.
        IF ABORT OR NOT (ABS(ground) < SHIP:BODY:RADIUS) { RETURN rejected. }
        samplesM:ADD(ground).
        SET ridge TO MAX(ridge,ground).
        SET i TO i+1.
    }

    LOCAL nominal IS MAX(500,distance*0.25).
    LOCAL plan IS LEXICON("OK",TRUE,"RISE",rise,"RIDGE",ridge,"PITCH",HOP_PITCH,
        "CAP",MIN(ceilingM,nominal),"FLOOR",0,"DV",0,"SECONDS",0,"BIAS",0).
    IF ridge <= 0 AND NOT extended { RETURN plan. }

    // Estimate the powered climb at the requested vertical TWR, allowing
    // for the initial upright pitch ramp. Then fly a free parabola to the
    // destination elevation. Raise the arc until the sampled route clears.
    LOCAL g IS SHIP:BODY:MU/SHIP:BODY:RADIUS^2.
    LOCAL net IS g*(HOP_TWR-1).
    LOCAL ramp IS SQRT(2*30/net).
    LOCAL margin IS MAX(100,TERRAIN_MIN_CLEARANCE).
    // On long legs the pitch ramp and powered climb supply part of the
    // range. Search from below the impulsive apex for the lowest clear
    // arc at or above the requested pitch, even across level ground.
    LOCAL stepM IS MAX(100,ceilingM/20).
    IF extended {
        SET nominal TO MAX(500,distance/5).
        SET stepM TO MAX(100,ceilingM/50).
    }
    LOCAL apex IS MAX(nominal,ridge+MAX(3*margin,MIN(800,distance*0.15))).
    SET apex TO MIN(apex,ceilingM).
    SET rejected["REASON"] TO "terrain exceeds hop ceiling".
    UNTIL apex < ridge+margin OR ABORT {
        LOCAL burnSec IS SQRT(2*apex/(net*HOP_TWR)).
        LOCAL lateralSec IS MAX(0,burnSec-ramp).
        LOCAL coastUp IS net*burnSec/g.
        LOCAL fallSec IS SQRT(2*(apex-rise)/g).
        LOCAL hs IS distance/(lateralSec/2+coastUp+fallSec).
        LOCAL pitchDeg IS ARCTAN2(g*HOP_TWR*lateralSec,hs).
        IF pitchDeg > 80 OR burnSec > HOP_MAX_BURN_SECONDS {
            SET rejected["REASON"] TO "terrain requires excessive pitch or burn time".
            RETURN rejected.
        }
        LOCAL clearArc IS pitchDeg >= HOP_PITCH.
        SET i TO 1.
        UNTIL i >= samples OR NOT clearArc {
            LOCAL f IS i/samples.
            LOCAL travelSec IS f*distance/hs.
            LOCAL height IS apex-0.5*g*(travelSec-lateralSec/2-coastUp)^2.
            IF travelSec < lateralSec/2 {
                SET height TO 0.5*net*(ramp+SQRT(2*lateralSec*travelSec))^2.
            }
            // Taper clearance at the two surface contacts.
            SET clearArc TO height >= samplesM[i-1]+margin*4*f*(1-f).
            SET i TO i+1.
        }
        IF clearArc {
            IF shipTwr()*SIN(pitchDeg) < HOP_TWR {
                SET rejected["REASON"] TO "insufficient thrust for terrain arc".
                RETURN rejected.
            }
            SET plan["PITCH"] TO pitchDeg.
            SET plan["CAP"] TO MIN(ceilingM,apex+MAX(150,0.15*apex)).
            SET plan["FLOOR"] TO MAX(ridge+margin,apex*0.9).
            SET plan["DV"] TO SQRT((g*HOP_TWR*burnSec)^2+hs^2).
            SET plan["SECONDS"] TO burnSec.
            RETURN plan.
        }
        IF apex >= ceilingM { RETURN rejected. }
        SET apex TO MIN(ceilingM,apex+stepM).
    }
    RETURN rejected.
}

GLOBAL FUNCTION phaseHop {
    IF NOT thrustCutoffOk() { yieldToPrompt(). RETURN. }
    SET WARP TO 0.
    WAIT UNTIL KUNIVERSE:TIMEWARP:ISSETTLED.
    _hopRestoreSavedLimits().
    IF NOT ADDONS:TR:AVAILABLE {
        PRINT "HOP requires Trajectories.".
        mLogError("HOP: Trajectories unavailable; refusing ballistic hop.").
        RETURN.
    }

    IF stateGet("hop_route_active",FALSE) AND SHIP:BODY:NAME <> stateGet("hop_route_body","") {
        PRINT "HOP held: route belongs to a different body.". yieldToPrompt(). RETURN.
    }
    IF HASNODE OR (SHIP:STATUS = "LANDED" AND SHIP:VELOCITY:SURFACE:MAG > 0.5) {
        PRINT "HOP held: clear the maneuver node and settle the craft first.".
        yieldToPrompt(). RETURN.
    }
    stateSet("phase", "HOP").
    stateSet("lib_band", "HOP").
    stateSet("reload_required", "false").
    IF stateGetNum("launch_time", 0) = 0 {
        stateSet("launch_time", ROUND(TIME:SECONDS)).
    }

    FOR eng IN SHIP:ENGINES {
        IF eng:IGNITION AND (eng:THROTTLELOCK OR eng:MULTIMODE) {
            PRINT "HOP held: an active engine cannot be safely controlled by this hop executor.".
            yieldToPrompt(). RETURN.
        }
    }
    IF SHIP:STATUS = "LANDED" AND NOT stateGet("hop_inflight",FALSE) {
        IF NOT _hopApplyPending() {
            PRINT "HOP held: invalid pending route site.". yieldToPrompt(). RETURN.
        }
    }
    LOCAL startDist IS geoDistance(SHIP:LATITUDE, SHIP:LONGITUDE,
        HOP_TARGET_LAT, HOP_TARGET_LNG).
    LOCAL configMaxAp IS hopCeilingM().
    ADDONS:TR:SETTARGET(LATLNG(HOP_TARGET_LAT, HOP_TARGET_LNG)).

    IF ABORT {
        PRINT "HOP held: Abort is set; clear it deliberately before resuming.".
        yieldToPrompt(). RETURN.
    }
    IF SHIP:STATUS <> "LANDED" {
        // Power loss/reboot cannot repeat the launch burn on a flown arc.
        IF stateGet("hop_inflight",FALSE) {
            _hopPrepLandingAssist(). REBOOT.
        }
        mLogError("HOP held: not landed and no recorded launch to recover.").
        yieldToPrompt(). RETURN.
    }
    IF stateGet("hop_inflight",FALSE) {
        LOCAL reviewPhase IS hopReviewPhase().
        stateSaveReloadState("HOP_SURFACE_RECOVERY",reviewPhase,bootLibBandForPhase(reviewPhase)).
        REBOOT.
    }
    IF SHIP:BODY:ATM:EXISTS OR NOT vesselLandingPrepareRoles() {
        PRINT "HOP held: airless body and valid stage roles required.".
        yieldToPrompt(). RETURN.
    }
    IF NOT hopRouteRangeOk(startDist) OR NOT hopRouteFuelOk(startDist) {
        yieldToPrompt(). RETURN.
    }
    FOR eng IN SHIP:ENGINES {
        IF eng:IGNITION AND eng:STAGE < vesselLandingStageFloor() {
            PRINT "HOP held: a reserved return engine is enabled.". yieldToPrompt(). RETURN.
        }
    }
    // A hop may not stage into the reserved return engine. Require an
    // already enabled throttleable engine; activation/staging is deliberate.
    IF vesselLandingThrust() <= 0 OR STAGE:NUMBER < vesselLandingStageFloor() {
        PRINT "HOP held: enable the permitted landing engine before resuming.".
        yieldToPrompt(). RETURN.
    }

    IF startDist <= HOP_TOLERANCE {
        mLogWarn("HOP already at site "+HOP_TARGET_LAT+","+HOP_TARGET_LNG
            +" range="+ROUND(startDist,1)+" tolerance="+HOP_TOLERANCE+" m. No ignition.").
        IF stateGet("hop_route_active",FALSE) {
            LOCAL reviewPhase IS hopReviewPhase().
            stateSaveReloadState("HOP_ALREADY_AT_SITE",reviewPhase,bootLibBandForPhase(reviewPhase)). REBOOT.
        }
        PRINT "Already inside hop tolerance; rebooting into LAND_ASSIST.".
        mLog("HOP skipped: already inside tolerance.").
        _hopPrepLandingAssist().
        REBOOT.
    }

    IF startDist > 24000 AND hopLongDefaults() {
        SET configMaxAp TO 20000.
        SET HOP_MAX_BURN_SECONDS TO 125.
    }
    LOCAL arc IS _hopTerrainPlan(startDist,configMaxAp).
    IF NOT arc["OK"] {
        mLogError("STATS hop held reason="+arc["REASON"]+" maxRise="+configMaxAp).
        yieldToPrompt(). RETURN.
    }
    LOCAL maxAp IS SHIP:ALTITUDE+MIN(configMaxAp,arc["CAP"]).
    LOCAL minAp IS SHIP:ALTITUDE+arc["FLOOR"].
    IF NOT hopRouteFuelOk(startDist,arc["DV"]) { yieldToPrompt(). RETURN. }
    IF SHIP:BODY:NAME = "Ike" AND stateGet("vehicle","") = "Espoir" {
        IF NOT ikeDescentCached(stateGet("mission_id","")) { yieldToPrompt(). RETURN. }
    }
    // An armed hop may have waited for a reboot. Check again while still idle.
    IF NOT hopConditionsOk(LIST(HOP_TARGET_LAT,HOP_TARGET_LNG)) { yieldToPrompt(). RETURN. }
    SET HOP_PITCH TO arc["PITCH"].
    LOCAL biasDeg IS arc["BIAS"].
    // The radius for skipping a nearby site is too loose for launch cutoff.
    // A downhill hop still loses downrange travel during powered braking.
    LOCAL impactTolerance IS MIN(100,HOP_TOLERANCE).

    PRINT " ".
    PRINT "  BALLISTIC HOP".
    PRINT "  Target lat/lng: " + ROUND(HOP_TARGET_LAT, 5)
        + ", " + ROUND(HOP_TARGET_LNG, 5).
    PRINT "  Range: " + ROUND(startDist, 0) + " m"
        + "  pitch=" + ROUND(HOP_PITCH, 1)
        + " deg  impact tolerance=" + ROUND(impactTolerance, 0) + " m.".
    PRINT "  Limits: burn " + ROUND(HOP_MAX_BURN_SECONDS, 0)
        + "s, Ap " + ROUND(maxAp / 1000, 1) + " km"
        + " (cfg " + ROUND(configMaxAp / 1000, 1) + " km).".

    mLog("STATS hop setup target=" + ROUND(HOP_TARGET_LAT, 5)
        + "," + ROUND(HOP_TARGET_LNG, 5)
        + " range=" + ROUND(startDist, 0)
        + "m pitch=" + ROUND(HOP_PITCH, 1)
        + " biasDeg=" + ROUND(biasDeg, 3)
        + " tolerance=" + ROUND(HOP_TOLERANCE, 0)
        + "m maxBurn=" + ROUND(HOP_MAX_BURN_SECONDS, 0)
        + "s maxApKm=" + ROUND(maxAp / 1000, 1)
        + " cfgMaxApKm=" + ROUND(configMaxAp / 1000, 1)
        + " launchAsl="+ROUND(SHIP:ALTITUDE,1)+" targetAsl="+ROUND(SHIP:ALTITUDE+arc["RISE"],1)
        + " ridgeAsl="+ROUND(SHIP:ALTITUDE+arc["RIDGE"],1)+" minAp="+ROUND(minAp,1)
        + " modelBurn="+ROUND(arc["SECONDS"],1)+" modelDv="+ROUND(arc["DV"],1)
        + " impactTolerance="+impactTolerance).

    stateSet("hop_surface_alt",SHIP:ALTITUDE).
    stateSet("hop_reserve_dv",HOP_RETURN_RESERVE_DV+HOP_LANDING_RESERVE_DV).
    SAS OFF.
    RCS OFF.

    LOCAL steeringTarget IS _hopSteer(biasDeg).
    LOCK STEERING TO steeringTarget.
    LOCAL alignDeadline IS TIME:SECONDS + 12.
    WAIT UNTIL VANG(SHIP:FACING:FOREVECTOR, steeringTarget) < 8
        OR TIME:SECONDS > alignDeadline OR ABORT.

    IF ABORT OR HASNODE OR SHIP:VELOCITY:SURFACE:MAG > 0.5
            OR VANG(SHIP:FACING:FOREVECTOR,steeringTarget) >= 8 {
        thrustCutoffOk(). UNLOCK STEERING.
        PRINT "HOP held: ignition alignment not achieved.".
        yieldToPrompt(). RETURN.
    }
    IF SHIP:MAXTHRUST <= 0 {
        PRINT "HOP failed: no thrust available.".
        mLogError("HOP failed: no thrust available.").
        IF NOT thrustCutoffOk() { RETURN FALSE. }
        UNLOCK STEERING.
        RETURN.
    }

    LOCAL burnStart IS TIME:SECONDS.
    LOCAL nextLog IS TIME:SECONDS.
    LOCAL impactDist IS 999999.
    LOCAL bestDist IS 999999.
    LOCAL bestLat IS 0.
    LOCAL bestLng IS 0.
    LOCAL bestTime IS TIME:SECONDS.
    LOCAL reason IS "operator abort".
    LOCAL abortedHop IS FALSE.
    LOCAL done IS FALSE.
    LOCAL thrustLimits IS _hopCaptureThrustLimits().
    stateSet("hop_thrust_limits",thrustLimits).
    LOCAL targetTotalTwr IS _hopTuneThrustLimit().

    mLog("HOP thrust limiter: targetVerticalTwr=" + ROUND(HOP_TWR, 2)
        + " targetTotalTwr=" + ROUND(targetTotalTwr, 2)
        + " avgLimit=" + ROUND(_hopAverageThrustLimit(), 1)
        + "% twr=" + ROUND(shipTwr(), 2) + ".").

    stateSet("hop_inflight",TRUE).
    LOCAL hopThrottle IS 0.
    LOCK THROTTLE TO hopThrottle.

    UNTIL done {
        SET steeringTarget TO _hopSteer(biasDeg).
        _hopTuneThrustLimit().
        SET hopThrottle TO 0.
        IF NOT ABORT AND VANG(SHIP:FACING:FOREVECTOR,steeringTarget) < 8
                AND VDOT(SHIP:FACING:FOREVECTOR,SHIP:UP:VECTOR) > 0 {
            SET hopThrottle TO 1.
        }
        LOCAL landingBudget IS HOP_LANDING_RESERVE_DV
            + 1.5*SHIP:VELOCITY:SURFACE:MAG.
        IF SHIP:DELTAV:VACUUM <= HOP_RETURN_RESERVE_DV+landingBudget
                OR (SURFACE_RETURN_MIN_DV > 0 AND STAGE:DELTAV:VACUUM <= SURFACE_RETURN_MIN_DV+landingBudget) {
            SET reason TO "return and landing reserve". SET done TO TRUE. SET hopThrottle TO 0.
        }
        IF vesselLandingThrust() <= 0 {
            SET reason TO "no permitted thrust". SET done TO TRUE. SET hopThrottle TO 0.
        }

        IF ABORT {
            SET reason TO "operator abort".
            SET abortedHop TO TRUE.
            SET done TO TRUE.
        }

        SET impactDist TO 999999.
        IF ADDONS:TR:HASIMPACT {
            LOCAL impactPos IS ADDONS:TR:IMPACTPOS.
            SET impactDist TO geoDistance(impactPos:LAT, impactPos:LNG,
                HOP_TARGET_LAT, HOP_TARGET_LNG).
            IF impactDist < bestDist {
                SET bestDist TO impactDist.
                SET bestLat TO impactPos:LAT.
                SET bestLng TO impactPos:LNG.
                SET bestTime TO TIME:SECONDS.
            }

            IF impactDist <= impactTolerance AND SHIP:APOAPSIS >= minAp
                    AND TIME:SECONDS - burnStart > 1 {
                SET reason TO "impact within tolerance".
                SET done TO TRUE.
            } ELSE IF bestDist < startDist
                    AND impactDist > bestDist + 250
                    AND TIME:SECONDS - bestTime > 0.5
                    AND TIME:SECONDS - burnStart > 2 {
                SET reason TO "impact diverging after best".
                SET done TO TRUE.
            } ELSE IF bestDist <= HOP_TOLERANCE * 2
                    AND impactDist > bestDist * 1.25
                    AND TIME:SECONDS - burnStart > 5 {
                SET reason TO "passed best impact".
                SET done TO TRUE.
            }
        }

        IF SHIP:APOAPSIS >= maxAp {
            SET reason TO "max apoapsis".
            SET done TO TRUE.
        } ELSE IF TIME:SECONDS - burnStart >= HOP_MAX_BURN_SECONDS {
            SET reason TO "max burn time".
            SET done TO TRUE.
        }

        IF done { SET hopThrottle TO 0. BREAK. }
        IF TIME:SECONDS >= nextLog {
            SET nextLog TO TIME:SECONDS + 2.
            mLog("HOP burn: t=" + ROUND(TIME:SECONDS - burnStart, 1)
                + "s Ap=" + ROUND(SHIP:APOAPSIS / 1000, 1)
                + "km impact=" + ROUND(impactDist, 0)
                + "m best=" + ROUND(bestDist, 0)
                + "m twr=" + ROUND(shipTwr(), 2)
                + " lim=" + ROUND(_hopAverageThrustLimit(), 1)
                + "% align=" + ROUND(VANG(SHIP:FACING:FOREVECTOR,
                    steeringTarget), 1) + "deg.").
        }

        WAIT 0.1.
    }

    LOCAL stopped IS thrustCutoffOk().
    IF NOT stopped { RETURN. }
    _hopRestoreSavedLimits().

    mLog("STATS hop cutoff reason=" + reason
        + " burn=" + ROUND(TIME:SECONDS - burnStart, 1)
        + " bestDist=" + ROUND(bestDist, 0)
        + " best=" + ROUND(bestLat, 5) + "," + ROUND(bestLng, 5)
        + " lastDist=" + ROUND(impactDist, 0)
        + " ApKm=" + ROUND(SHIP:APOAPSIS / 1000, 1)
        + " PeKm=" + ROUND(SHIP:PERIAPSIS / 1000, 1)).

    IF abortedHop {
        IF stateGet("hop_route_active",FALSE) AND SHIP:BODY:NAME <> stateGet("hop_route_body","") {
            PRINT "HOP held: route belongs to a different body.". yieldToPrompt(). RETURN.
        }
        stateSet("phase", "HOP").
        stateSet("lib_band", "HOP").
        stateSet("reload_required", "false").
        PRINT "HOP aborted; holding HOP phase.".
        mLogError("HOP aborted by operator; holding HOP phase. Clear ABORT before resuming.").
        RETURN.
    }

    PRINT "HOP cutoff: " + reason + ".".
    PRINT "Best impact miss: " + ROUND(bestDist, 0) + " m.".
    PRINT "Rebooting into LAND_ASSIST.".

    _hopPrepLandingAssist().
    REBOOT.
}
