// ============================================================
// landing_deorbit_lead.ks - Link the ballistic and powered landing footprints.
// (0:/lib/landing_deorbit_lead.ks)
// Bounded orbital prediction only; never loads the powered-descent FSM.
// ============================================================
@LAZYGLOBAL OFF.

GLOBAL FUNCTION landingDeorbitLegacyLead {
    PARAMETER overrideAim IS 0.
    LOCAL aimM IS 15000.
    IF overrideAim > 0 { SET aimM TO overrideAim. }
    RETURN LEXICON("VALID",TRUE,"AIM",aimM,"MIN",10000,"MAX",20000,
        "REASON","legacy","RANGE",-1,"BALLISTIC",-1,"IGNITION_UT",0).
}

LOCAL FUNCTION _landingLeadStateAt {
    PARAMETER ut.
    PARAMETER targetElevation.
    PARAMETER hullClearance.
    PARAMETER apses IS 0.
    LOCAL positionVec IS lmGroundPositionAt(ut).
    LOCAL velocityVec IS (positionVec-lmGroundPositionAt(ut-0.5))/0.5.
    IF apses <> 0 {
        // A half-second difference across physics ticks can inject tens
        // of m/s radially. Rotation has no radial component. Use the
        // post-node ellipse for magnitude, preserving the sampled branch.
        LOCAL r IS positionVec:MAG.
        LOCAL rp IS apses["RP"].
        LOCAL ra IS apses["RA"].
        IF NOT (r > 0 AND r >= rp-1 AND r <= ra+1) { RETURN 0. }
        LOCAL radial IS SQRT(MAX(0,2*SHIP:BODY:MU*(ra-r)*(r-rp)/(ra+rp)))/r.
        IF VDOT(positionVec,velocityVec) < 0 { SET radial TO -radial. }
        SET velocityVec TO VXCL(positionVec,velocityVec)+positionVec:NORMALIZED*radial.
    }
    RETURN landingLeadSample(positionVec,velocityVec,lmGroundGeoAt(ut),targetElevation,hullClearance).
}

// The archive comparison supplies a separate rotating-frame conic. Keep
// the height datum and both ignition gates identical to flight planning.
GLOBAL FUNCTION landingLeadSample {
    PARAMETER positionVec.
    PARAMETER velocityVec.
    PARAMETER geo.
    PARAMETER targetElevation.
    PARAMETER hullClearance.
    LOCAL upVec IS positionVec:NORMALIZED.
    LOCAL asl IS positionVec:MAG-SHIP:BODY:RADIUS.
    LOCAL terrain IS geo:TERRAINHEIGHT.
    RETURN LEXICON("HS",VXCL(upVec,velocityVec):MAG,
        "DOWN",MAX(0,-VDOT(velocityVec,upVec)),
        "HEIGHT",MIN(asl-targetElevation,asl-terrain-hullClearance),
        "POS",positionVec,"VEL",velocityVec,"LAT",geo:LAT,"LNG",geo:LNG,"ASL",asl,"TERRAIN",terrain,"HULL",hullClearance).
}

// Enclose every box corner about CoM, in any future attitude. Subtracting
// ALT:RADAR and BOTTOMALTRADAR mixes KSP and kOS terrain samples; their
// difference is not a physical hull dimension (native RO9 reported >2km).
// Snapshot the expensive vessel bounds once per forecast, not per gate probe.
GLOBAL FUNCTION _landingLeadHullClearance {
    PARAMETER vesselBounds.
    PARAMETER centerOfMass.
    RETURN vesselBounds:EXTENTS:MAG+(vesselBounds:ABSCENTER-centerOfMass):MAG.
}

// Terrain can arm the vertical gate over a ridge and disarm it over the
// flats. Bracket the first sampled trigger before refining its time.
// The read-only comparison supplies the same samples from its own conic.
GLOBAL FUNCTION landingLeadIgnition {
    PARAMETER startUt.
    PARAMETER endUt.
    PARAMETER targetLat.
    PARAMETER targetLng.
    PARAMETER elevation.
    PARAMETER activeAcc.
    PARAMETER planAcc.
    PARAMETER stageDv.
    PARAMETER gravAcc.
    PARAMETER delay.
    PARAMETER stack.
    PARAMETER hullClearance.
    PARAMETER sampler IS 0.
    PARAMETER ctx IS 0.
    PARAMETER trial IS 0.
    LOCAL lo IS startUt.
    LOCAL hi IS endUt.
    LOCAL ut IS lo.
    LOCAL lowest IS 1e30.
    LOCAL probes IS 0.
    LOCAL bracketed IS FALSE.
    LOCAL ignition IS LEXICON().
    UNTIL ABORT OR probes >= 1024 {
        LOCAL sample IS 0.
        IF sampler = 0 {
            SET sample TO _landingLeadStateAt(ut,elevation,hullClearance,ctx).
            IF sample = 0 { RETURN LEXICON("VALID",FALSE,"REASON","position-outside-node-orbit"). }
        }
        ELSE {
            SET sample TO sampler:CALL(ctx,trial,ut).
            IF sample = 0 { RETURN LEXICON("VALID",FALSE,"REASON","context"). }
        }
        SET probes TO probes+1.
        IF landingLeadGate(sample,targetLat,targetLng,elevation,activeAcc,planAcc,stageDv,gravAcc,delay,stack) {
            IF ut = startUt { RETURN LEXICON("VALID",FALSE,"REASON","no-coast-before-powered-stop"). }
            SET bracketed TO TRUE.
            SET hi TO ut.
            SET ignition TO sample.
        } ELSE {
            IF ut >= endUt { RETURN LEXICON("VALID",FALSE,"REASON","no-ignition-gate"). }
            SET lo TO ut.
            // The coarse upper bracket can extend beyond ignition.
            // Count only confirmed coast samples and the final boundary.
            SET lowest TO MIN(lowest,sample["ASL"]-sample["TERRAIN"]-hullClearance).
        }
        IF bracketed {
            IF hi-lo <= 0.05 {
                SET lowest TO MIN(lowest,ignition["ASL"]-ignition["TERRAIN"]-hullClearance).
                RETURN LEXICON("VALID",TRUE,"UT",hi,"SAMPLE",ignition,"LOWEST",lowest,"PROBES",probes).
            }
            SET ut TO (lo+hi)/2.
        } ELSE {
            // Match the terrain survey cadence low down, tighten near the
            // stop envelope and avoid dense sampling high above the terrain.
            LOCAL stride IS 2.
            IF sample["HEIGHT"]-sample["V_GATE"] < 500 {
                SET stride TO 0.5.
            } ELSE IF sample["ASL"] > TERRAIN_SAFE_ALT+sample["V_GATE"]+hullClearance {
                SET stride TO 10.
            }
            SET ut TO MIN(endUt,lo+stride).
        }
    }
    IF ABORT { RETURN LEXICON("VALID",FALSE,"REASON","abort"). }
    RETURN LEXICON("VALID",FALSE,"REASON","coast-sample-budget").
}

GLOBAL FUNCTION landingLeadGate {
    PARAMETER sample.
    PARAMETER targetLat.
    PARAMETER targetLng.
    PARAMETER elevation.
    PARAMETER activeAcc.
    PARAMETER planAcc.
    PARAMETER stageDv.
    PARAMETER gravAcc.
    PARAMETER delay.
    PARAMETER stack.
    LOCAL envelope IS lmStagedBrakeEnvelope(sample["HS"],sample["DOWN"],
        activeAcc,planAcc,stageDv,gravAcc,delay,TRUE).
    IF LANDING_RELEASE_AFTER_BRAKE > 0 AND stack["STAGES"]:LENGTH > 1 {
        LOCAL handoff IS lmReleaseBrakeEnvelope(sample["HS"],sample["DOWN"],activeAcc,planAcc,gravAcc,delay).
        SET envelope["V"] TO MAX(envelope["V"],handoff["V"]).
    }
    SET sample["V_GATE"] TO envelope["V"].
    IF sample["HEIGHT"] <= envelope["V"] { RETURN TRUE. }
    IF LANDING_FLEXIBLE_SITE > 0 { RETURN FALSE. }
    LOCAL velocityVec IS sample["VEL"].
    LOCAL positionVec IS sample["POS"].
    LOCAL hVel IS VXCL(positionVec:NORMALIZED,velocityVec).
    IF hVel:MAG <= APPROACH_HSPEED { RETURN FALSE. }
    LOCAL targetVec IS LATLNG(targetLat,targetLng):ALTITUDEPOSITION(elevation)-SHIP:BODY:POSITION.
    LOCAL downrange IS VDOT(VXCL(positionVec:NORMALIZED,targetVec-positionVec),hVel:NORMALIZED).
    IF downrange <= 0 { RETURN sample["HEIGHT"] <= TERRAIN_SAFE_ALT. }
    // Nominal range is capped by H. Drift adds at most one extra bias.
    // Skip the 32-bin fuel integration while even that bound is too short.
    IF downrange > envelope["H"]+BRAKE_MARGIN+MAX(0,LANDING_BRAKE_GATE_LEAD_DIST)
            +2*MAX(0,LANDING_BRAKE_UNDERSHOOT_BIAS) { RETURN FALSE. }
    LOCAL nominal IS lmNominalBrakeRange(sample["HS"],activeAcc,planAcc,stageDv,gravAcc,0,
        SHIP:BODY:RADIUS,sample["ASL"],2*MAX(0.05,LANDING_STAGE_SETTLE),stack).
    IF nominal < 0 { RETURN FALSE. }
    LOCAL etaLo IS 0.
    // The fixed-site modeled deadline does not depend on V-ETA. Avoid a
    // nested twelve-sample search when that extra condition is irrelevant.
    IF NOT lmHorizontalBrakeGateArmed(sample["HEIGHT"],999999,stack["VALID"]) {
        LOCAL etaHi IS MAX(120,LANDING_BRAKE_ALIGN_LEAD*2).
        LOCAL iteration IS 0.
        UNTIL iteration >= 12 {
            LOCAL coastTime IS (etaLo+etaHi)/2.
            LOCAL future IS lmStagedBrakeEnvelope(sample["HS"],sample["DOWN"]+gravAcc*coastTime,
                activeAcc,planAcc,stageDv,gravAcc,delay,TRUE).
            LOCAL futureHeight IS sample["HEIGHT"]-sample["DOWN"]*coastTime-gravAcc*coastTime^2/2.
            IF futureHeight <= future["V"] { SET etaHi TO coastTime. }
            ELSE { SET etaLo TO coastTime. }
            SET iteration TO iteration+1.
        }
        IF NOT lmHorizontalBrakeGateArmed(sample["HEIGHT"],etaLo,stack["VALID"]) { RETURN FALSE. }
    }
    RETURN downrange <= _landingLeadRange(sample,MIN(envelope["H"],nominal),hVel,targetVec,
        activeAcc,planAcc,stageDv,gravAcc,stack).
}

// Share the ignition offsets and post-release drift with the coarse search.
LOCAL FUNCTION _landingLeadRange {
    PARAMETER sample.
    PARAMETER nominal.
    PARAMETER hVel.
    PARAMETER targetVec.
    PARAMETER activeAcc.
    PARAMETER planAcc.
    PARAMETER stageDv.
    PARAMETER gravAcc.
    PARAMETER stack.
    LOCAL hGate IS nominal+BRAKE_MARGIN
        + MAX(0,LANDING_BRAKE_GATE_LEAD_DIST)+MAX(0,LANDING_BRAKE_UNDERSHOOT_BIAS).
    IF LANDING_RELEASE_AFTER_BRAKE > 0 AND stack["STAGES"]:LENGTH > 1 AND stageDv >= sample["HS"] {
        LOCAL positionVec IS sample["POS"].
        LOCAL side IS VXCL(hVel,VXCL(positionVec:NORMALIZED,targetVec-positionVec)):MAG.
        SET hGate TO hGate+lmReleaseDriftLead(sample["HEIGHT"],sample["DOWN"],sample["HS"],
            activeAcc,planAcc,gravAcc,nominal,side).
    }
    RETURN hGate.
}

// Count only propellant still on the modeled landing engine at capture.
GLOBAL FUNCTION landingLeadRetainedDv {
    PARAMETER stack.
    PARAMETER forecast.
    IF forecast["STAGES_USED"] <> stack["STAGES"]:LENGTH { RETURN -1. }
    LOCAL engine_ IS stack["STAGES"][forecast["STAGES_USED"]-1].
    IF forecast["MASS"] > forecast["FUEL_LEFT"] AND forecast["FUEL_LEFT"] > 0 {
        RETURN engine_["EXHAUST"]*LN(forecast["MASS"]/(forecast["MASS"]-forecast["FUEL_LEFT"])).
    }
    RETURN 0.
}

// The attached node is included by native POSITIONAT propagation. Find the
// first live H/V ignition boundary on that post-node conic, then
// subtract integrated powered travel from remaining ballistic travel. That
// difference is the required phantom-impact lead, not a fixed 15 km.
// Same policy is recomputed for new, retained and pre-burn node admission.
GLOBAL FUNCTION landingDeorbitLeadPolicy {
    PARAMETER nd.
    PARAMETER targetLat.
    PARAMETER targetLng.
    PARAMETER legacyAim IS 15000.
    PARAMETER previewDownfield IS -1.
    LOCAL policy IS landingDeorbitLegacyLead(legacyAim).
    IF LANDING_POWERED_LEAD <= 0 { RETURN policy. }
    SET policy["VALID"] TO FALSE.
    SET policy["REASON"] TO "unsupported-powered-model".
    IF LANDING_ECONOMY_BRAKE <= 0 OR LANDING_STAGE_BRAKE_CREDIT <= 0
            OR SHIP:BODY:ATM:EXISTS OR NOT ADDONS:TR:HASIMPACT { RETURN policy. }
    LOCAL started IS TIME:SECONDS.
    LOCAL vesselBounds IS SHIP:BOUNDS.
    LOCAL hullClearance IS _landingLeadHullClearance(vesselBounds,SHIP:POSITION).
    IF NOT (hullClearance >= 0 AND hullClearance < 1e30) {
        SET policy["REASON"] TO "invalid-vessel-bounds". RETURN policy.
    }
    LOCAL currentAsl IS SHIP:ALTITUDE.
    LOCAL currentRadar IS ALT:RADAR.
    LOCAL legacyRadarHull IS MAX(0,currentRadar-vesselBounds:BOTTOMALTRADAR).
    LOCAL stack IS landingBrakeStackAt(landingBrakeStack(),SHIP:MASS,nd:DELTAV:MAG).
    IF NOT stack["VALID"] {
        SET policy["REASON"] TO stack["REASON"].
        mLogWarn("STATS landing-stack rejected reason=" + stack["REASON"]
            + " currentStage=" + STAGE:NUMBER + " landingFloor=" + vesselLandingStageFloor()
            + " nextEngineStage=" + vesselLandingNextEngineStage()
            + " engineCount=" + SHIP:ENGINES:LENGTH).
        RETURN policy.
    }

    LOCAL activeAcc IS stack["STAGES"][0]["THRUST"]/stack["MASS"].
    LOCAL planAcc IS vesselLandingReserveAcc().
    IF planAcc <= 0 { SET planAcc TO activeAcc. }
    SET planAcc TO MIN(activeAcc,planAcc).
    LOCAL gravAcc IS SHIP:BODY:MU/SHIP:BODY:RADIUS^2.
    IF planAcc <= gravAcc { SET policy["REASON"] TO "underpowered". RETURN policy. }
    LOCAL stageDv IS 0.
    IF activeAcc > planAcc {
        SET stageDv TO vesselLandingBrakeStageDv().
        // The deorbit burn spends transfer propellant BEFORE landing.
        IF stageDv <= nd:DELTAV:MAG {
            SET policy["REASON"] TO "unknown-or-exhausted-transfer-budget". RETURN policy.
        }
        SET stageDv TO stageDv-nd:DELTAV:MAG.
    }
    LOCAL impactUT IS TIME:SECONDS+ADDONS:TR:TIMETILLIMPACT.
    LOCAL impactGeo IS ADDONS:TR:IMPACTPOS.
    LOCAL lo IS nd:TIME+1.
    LOCAL hi IS impactUT.
    IF hi <= lo OR hi-lo > 1800 { SET policy["REASON"] TO "impact-time". RETURN policy. }
    LOCAL elevation IS LATLNG(targetLat,targetLng):TERRAINHEIGHT.
    LOCAL delay IS MAX(LANDING_BRAKE_REACTION_TIME,1+2*MAX(0.05,LANDING_STAGE_SETTLE)).
    LOCAL patch IS nd:ORBIT.
    LOCAL rp IS SHIP:BODY:RADIUS+patch:PERIAPSIS.
    LOCAL ra IS SHIP:BODY:RADIUS+patch:APOAPSIS.
    IF NOT (rp > 0 AND ra > rp AND ra < 1e30) { SET policy["REASON"] TO "invalid-node-ellipse". RETURN policy. }
    LOCAL crossing IS landingLeadIgnition(lo,hi,targetLat,targetLng,elevation,
        activeAcc,planAcc,stageDv,gravAcc,delay,stack,hullClearance,0,LEXICON("RP",rp,"RA",ra)).
    IF NOT crossing["VALID"] { SET policy["REASON"] TO crossing["REASON"]. RETURN policy. }
    SET hi TO crossing["UT"].
    LOCAL ignition IS crossing["SAMPLE"].
    LOCAL targetPosition IS LATLNG(targetLat,targetLng):ALTITUDEPOSITION(elevation)-SHIP:BODY:POSITION.
    LOCAL ballistic IS lmSurfaceTrackOffset(ignition["LAT"],ignition["LNG"],
        impactGeo:LAT,impactGeo:LNG,lmGroundVelocityAt(impactUT)).
    IF NOT ballistic["VALID"] { SET policy["REASON"] TO "no-powered-range". RETURN policy. }
    LOCAL tolerance IS MAX(250,MIN(2500,TARGET_TOLERANCE)).
    IF LANDING_FLEXIBLE_SITE <= 0 { SET tolerance TO MIN(tolerance,MAX(250,APPROACH_RADIUS)). }
    // Temporary search nodes only. A distant miss may steer another
    // probe, but has no validated terrain path, capture or fuel reserve.
    IF previewDownfield >= 0 AND previewDownfield < 1e30
            AND LANDING_FLEXIBLE_SITE <= 0 AND ignition["HS"] > APPROACH_HSPEED {
        LOCAL nominal IS lmNominalBrakeRange(ignition["HS"],activeAcc,planAcc,stageDv,gravAcc,0,
            SHIP:BODY:RADIUS,ignition["ASL"],2*MAX(0.05,LANDING_STAGE_SETTLE),stack).
        IF nominal > 0 AND nominal < 1e30 {
            // Ignition margins are not travel. Only the tagged release
            // model uses the biased range to estimate its subsequent drift.
            LOCAL estimate IS nominal.
            IF LANDING_RELEASE_AFTER_BRAKE > 0 AND stack["STAGES"]:LENGTH > 1 AND stageDv >= ignition["HS"] {
                SET estimate TO _landingLeadRange(ignition,nominal,VXCL(ignition["POS"]:NORMALIZED,ignition["VEL"]),
                    targetPosition,activeAcc,planAcc,stageDv,gravAcc,stack).
            }
            LOCAL aim IS ballistic["DOWNFIELD"]-estimate.
            IF aim > tolerance AND aim < 1e30 AND ABS(previewDownfield-aim) > MAX(10000,estimate/2) {
                mLog("STATS deorbit range-preview aimM=" + ROUND(aim,0) + " rangeM=" + ROUND(estimate,0)
                    + " elapsedSec=" + ROUND(TIME:SECONDS-started,2)).
                RETURN LEXICON("VALID",FALSE,"REASON","range-preview","AIM",aim,
                    "MIN",aim-tolerance,"MAX",aim+tolerance,"LIMIT_SEC",40).
            }
        }
    }
    LOCAL forecast IS landingPredictBrake(ignition["POS"],ignition["VEL"],stack,elevation,1,targetPosition,hullClearance).
    IF NOT forecast["VALID"] {
        SET policy["REASON"] TO forecast["REASON"].
        IF forecast["REASON"] = "prediction-budget" {
            mLogWarn("STATS deorbit prediction-budget limit=" + forecast["LIMIT"]
                + " elapsedSec=" + ROUND(forecast["ELAPSED"],2) + "/" + forecast["LIMIT_SEC"]
                + " modelSteps=" + forecast["STEPS"] + "/1024 modeledSec=" + ROUND(forecast["SECONDS"],1) + "/900").
        }
        RETURN policy.
    }
    LOCAL retainedDv IS -1.
    IF TARGET_DEORBIT_RESERVE_DV > 0 {
        IF forecast["STAGES_USED"] <> stack["STAGES"]:LENGTH {
            SET policy["REASON"] TO "unconfirmed-retained-stage". RETURN policy.
        }
        SET retainedDv TO landingLeadRetainedDv(stack,forecast).
        IF NOT (retainedDv >= TARGET_DEORBIT_RESERVE_DV AND retainedDv < 1e30
                AND SHIP:DELTAV:VACUUM-nd:DELTAV:MAG-forecast["IMPULSE"] >= TARGET_DEORBIT_RESERVE_DV) {
            SET policy["REASON"] TO "approach-reserve".
            mLogWarn("STATS deorbit retainedDv=" + retainedDv + " reserveDv=" + TARGET_DEORBIT_RESERVE_DV).
            RETURN policy.
        }
    }
    LOCAL capturedGeo IS SHIP:BODY:GEOPOSITIONOF(forecast["POSITION"]+SHIP:BODY:POSITION).
    LOCAL travel IS lmSurfaceTrackOffset(ignition["LAT"],ignition["LNG"],capturedGeo:LAT,capturedGeo:LNG,
        ignition["VEL"]).
    LOCAL rangeM IS travel["DOWNFIELD"].
    LOCAL captureError IS lmSurfaceTrackOffset(targetLat,targetLng,capturedGeo:LAT,capturedGeo:LNG,
        ignition["VEL"]).
    IF rangeM < 0 OR NOT travel["VALID"] {
        SET policy["REASON"] TO "no-powered-range". RETURN policy.
    }
    LOCAL leadM IS ballistic["DOWNFIELD"]-rangeM.
    // Require an overshooting ballistic footprint; no negative-lead
    // workaround or relaxation of normal/cross-track/terrain admission.
    IF leadM <= 0 OR rangeM <= 0 {
        SET policy["REASON"] TO "no-positive-powered-lead". RETURN policy.
    }
    SET policy TO LEXICON("VALID",TRUE,"AIM",leadM,
        "MIN",MAX(0,leadM-tolerance),"MAX",leadM+tolerance,
        "REASON","powered-range","RANGE",rangeM,"BALLISTIC",ballistic["DOWNFIELD"],
        "LIMIT_SEC",forecast["LIMIT_SEC"],
        "IGNITION_UT",hi,"CAPTURE_DIST",captureError["DIST"],
        "CAPTURE_CROSS",captureError["SIGNED_CROSS"],"CAPTURE_TOLERANCE",tolerance).
    LOCAL firstEngine IS stack["STAGES"][0].
    LOCAL lastEngine IS stack["STAGES"][stack["STAGES"]:LENGTH-1].
    LOCAL diagnostic IS "STATS deorbit powered-lead aimM=" + ROUND(leadM,0)
        + " rangeM=" + ROUND(rangeM,0) + " ballisticM=" + ROUND(ballistic["DOWNFIELD"],0)
        + " ignitionUT=" + ROUND(hi,1) + " height=" + ROUND(ignition["HEIGHT"],0)
        + " ignitionLat=" + ROUND(ignition["LAT"],5) + " ignitionLng=" + ROUND(ignition["LNG"],5)
        + " asl=" + ROUND(ignition["ASL"],1) + " targetElev=" + ROUND(elevation,1)
        + " localTerrain=" + ROUND(ignition["TERRAIN"],1) + " hull=" + ROUND(ignition["HULL"],2)
        + " hullMode=geometric-radius legacyRadarHull=" + ROUND(legacyRadarHull,2)
        + " originAsl=" + ROUND(currentAsl,1) + " originRadar=" + ROUND(currentRadar,1)
        + " vGate=" + ROUND(ignition["V_GATE"],1) + " vNow=" + (ignition["HEIGHT"] <= ignition["V_GATE"])
        + " nodeUt=" + nd:TIME + " prograde=" + nd:PROGRADE + " normal=" + nd:NORMAL
        + " hs=" + ROUND(ignition["HS"],1) + " down=" + ROUND(ignition["DOWN"],1)
        + " radialModel=ellipse apM=" + ROUND(ra-SHIP:BODY:RADIUS,1) + " peM=" + ROUND(rp-SHIP:BODY:RADIUS,1)
        + " activeAcc=" + ROUND(activeAcc,2) + " planAcc=" + ROUND(planAcc,2)
        + " stageDvAfterDeorbit=" + ROUND(stageDv,1)
        + " nominalIgnitionDelay=0 nominalStageDelay=" + (2*MAX(0.05,LANDING_STAGE_SETTLE))
        + " safetyReaction=" + delay
        + " hLeadM=" + MAX(0,LANDING_BRAKE_GATE_LEAD_DIST)
        + " hBiasM=" + MAX(0,LANDING_BRAKE_UNDERSHOOT_BIAS)
        + " toleranceM=" + tolerance + " elapsed=" + ROUND(TIME:SECONDS-started,2)
        + " captureDownfield=" + ROUND(captureError["DOWNFIELD"],0)
        + " captureCross=" + ROUND(captureError["CROSS"],0)
        + " captureHeight=" + ROUND(forecast["HEIGHT"],0)
        + " captureHs=" + ROUND(forecast["HS"],2) + " captureVs=" + ROUND(forecast["VS"],2)
        + " poweredSeconds=" + ROUND(forecast["SECONDS"],1)
        + " impulseDv=" + ROUND(forecast["IMPULSE"],1) + " endMass=" + ROUND(forecast["MASS"],4)
        + " retainedDv=" + ROUND(retainedDv,1)
        + " startMass=" + ROUND(stack["MASS"],6) + " stages=" + stack["STAGES"]:LENGTH
        + " firstThrust=" + ROUND(firstEngine["THRUST"],4)
        + " firstExhaust=" + ROUND(firstEngine["EXHAUST"],4)
        + " firstFuel=" + ROUND(firstEngine["FUEL"],6) + " firstDrop=" + ROUND(firstEngine["DROP"],6)
        + " lastThrust=" + ROUND(lastEngine["THRUST"],4)
        + " lastExhaust=" + ROUND(lastEngine["EXHAUST"],4)
        + " lastFuel=" + ROUND(lastEngine["FUEL"],6) + " lastDrop=" + ROUND(lastEngine["DROP"],6)
        + " pathSamples=" + forecast["PATH_SAMPLES"] + " minClearM=" + ROUND(forecast["MIN_CLEAR"],1)
        + " secondIgnitionM=" + ROUND(forecast["FLARE_HEIGHT"],1)
        + " modelSteps=" + forecast["STEPS"]
        + " model=variable-mass-controller capture=true".
    SET policy["DIAGNOSTIC"] TO diagnostic.
    mLogDetail(diagnostic).
    mLog("STATS deorbit powered-summary aimM=" + ROUND(leadM,0)
        + " coastProbes=" + crossing["PROBES"] + " ignitionUT=" + ROUND(hi,1)
        + " vNow=" + (ignition["HEIGHT"] <= ignition["V_GATE"])
        + " terrainM=" + ROUND(ignition["TERRAIN"],0)
        + " rangeM=" + ROUND(rangeM,0) + " height=" + ROUND(ignition["HEIGHT"],0)
        + " captureDownfield=" + ROUND(captureError["DOWNFIELD"],0)
        + " captureCross=" + ROUND(captureError["CROSS"],0)
        + " captureDistM=" + ROUND(captureError["DIST"],0)
        + " toleranceM=" + tolerance + " impulseDv=" + ROUND(forecast["IMPULSE"],1)
        + " modelSteps=" + forecast["STEPS"] + " elapsedSec=" + ROUND(TIME:SECONDS-started,2)
        + " hBiasM=" + MAX(0,LANDING_BRAKE_UNDERSHOOT_BIAS)).
    RETURN policy.
}

GLOBAL FUNCTION landingPoweredFootprintReason {
    PARAMETER policy.
    IF policy:HASKEY("VALID") AND NOT policy["VALID"] { RETURN "powered-footprint-unavailable". }
    IF LANDING_POWERED_LEAD <= 0 OR LANDING_FLEXIBLE_SITE > 0 { RETURN "accepted". }
    IF NOT policy:HASKEY("CAPTURE_DIST") OR NOT policy:HASKEY("CAPTURE_CROSS")
            OR NOT policy:HASKEY("CAPTURE_TOLERANCE") {
        RETURN "powered-footprint-unavailable".
    }
    LOCAL tolerance IS policy["CAPTURE_TOLERANCE"].
    IF NOT (tolerance >= 0 AND tolerance < 1e30
            AND policy["CAPTURE_DIST"] >= 0 AND policy["CAPTURE_DIST"] < 1e30
            AND ABS(policy["CAPTURE_CROSS"]) < 1e30) { RETURN "powered-footprint-invalid". }
    IF ABS(policy["CAPTURE_CROSS"]) > tolerance { RETURN "powered-cross-track". }
    IF policy["CAPTURE_DIST"] > tolerance { RETURN "powered-footprint-distance". }
    RETURN "accepted".
}
