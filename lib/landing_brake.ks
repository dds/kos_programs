// landing_brake.ks - BRAKE_ALIGN and BRAKING_BURN guidance track.

LOCAL FUNCTION _landingLogBrakeComplete {
    PARAMETER ctx.
    PARAMETER nextState.
    PARAMETER steerInfo.

    IF NOT ctx["HAS_TARGET"] { RETURN. }
    LOCAL trajErr IS _landingTrajError(ctx).
    IF NOT trajErr["FOUND"] {
        mLog("STATS brake-complete next=" + nextState
            + " targetDist=" + ROUND(lmDistanceToTarget(ctx["TARGET_LAT"],ctx["TARGET_LNG"]),0)
            + " impact=none bias=" + ROUND(LANDING_BRAKE_UNDERSHOOT_BIAS,0)
            + " hs=" + ROUND(ctx["H_SPEED"],1)
            + " vs=" + ROUND(ctx["V_SPEED"],1)).
        RETURN.
    }

    mLog("STATS brake-complete next=" + nextState
        + " targetDist=" + ROUND(lmDistanceToTarget(ctx["TARGET_LAT"],ctx["TARGET_LNG"]),0)
        + " impactLong=" + ROUND(trajErr["ALONG"],0)
        + " cross=" + ROUND(trajErr["CROSS_SIGNED"],0)
        + " dist=" + ROUND(trajErr["DIST"],0)
        + " bias=" + ROUND(LANDING_BRAKE_UNDERSHOOT_BIAS,0)
        + " guard=" + ROUND(steerInfo["GUARD"],2)
        + " hs=" + ROUND(ctx["H_SPEED"],1)
        + " vs=" + ROUND(ctx["V_SPEED"],1)).
}

// Do not hand a close fixed target to the gentle upright controller with
// more momentum than its tilt/thrust budget can arrest before that target.
// This also keeps a short hop's main brake active below APPROACH_HSPEED.
LOCAL FUNCTION _landingApproachNeedsBrake {
    PARAMETER ctx.
    PARAMETER distance IS -1.
    PARAMETER preview IS FALSE.
    IF LANDING_POWERED_LEAD <= 0 OR LANDING_ECONOMY_BRAKE <= 0
            OR LANDING_FLEXIBLE_SITE > 0 OR NOT ctx["HAS_TARGET"]
            OR ctx["DIVERT_PENDING"] OR (NOT preview AND _landingBottomRadar() > TERMINAL_ALT) {
        RETURN FALSE.
    }
    IF distance < 0 {
        SET distance TO lmDistanceToTarget(ctx["TARGET_LAT"],ctx["TARGET_LNG"]).
    }
    RETURN lmApproachNeedsBrake(ctx["H_SPEED"],distance,ctx["MAX_ACC"],ctx["GRAV"]).
}

GLOBAL FUNCTION _landingBrakeSteeringInfo {
    PARAMETER ctx.

    LOCAL height IS _landingBurnHeight(ctx).
    LOCAL targetVs IS -lmDescentSpeed(height,
        TOUCHDOWN_SPEED, UPRIGHT_ALT, HIGH_DESCENT_SPEED).
    // Pre-point for terminal arrest while coasting through the final
    // reaction interval. The gate and actual facing still own ignition.
    LOCAL preview IS FALSE.
    IF LANDING_RELEASE_AFTER_BRAKE > 0 AND ctx["TAGGED_RELEASED"]
            AND ctx["STATE"] = "BRAKE_ALIGN" AND ctx["H_SPEED"] <= APPROACH_HSPEED
            AND height > TERMINAL_ALT AND height-TERMINAL_ALT <= ctx["DOWN_SPEED"]*LANDING_BRAKE_REACTION_TIME {
        SET preview TO _landingApproachNeedsBrake(ctx,-1,TRUE).
        IF preview { SET height TO TERMINAL_ALT. }
    }
    IF ctx["H_SPEED"] > APPROACH_HSPEED { SET targetVs TO 0. }
    LOCAL fullVector IS LANDING_ECONOMY_BRAKE > 0
        AND (ctx["H_SPEED"] > APPROACH_HSPEED OR preview OR _landingApproachNeedsBrake(ctx)).
    LOCAL fixedSite IS LANDING_ECONOMY_BRAKE > 0 AND LANDING_POWERED_LEAD > 0
        AND LANDING_FLEXIBLE_SITE <= 0 AND ctx["HAS_TARGET"]
        AND NOT ctx["DIVERT_PENDING"] AND ctx["PLAN_ACC"]*COS(15) > ctx["BRAKE_GRAV"].
    LOCAL flare IS fixedSite AND NOT fullVector AND LANDING_RELEASE_AFTER_BRAKE > 0 AND ctx["TAGGED_RELEASED"].
    LOCAL lateralGuidance IS fixedSite AND ((fullVector AND ctx["H_SPEED"] > APPROACH_HSPEED) OR flare).
    LOCAL thrustVec IS ctx["UP_VEC"] * 0.
    LOCAL lateralYaw IS 0.
    LOCAL lateralRange IS -1.
    LOCAL lateralMiss IS 0.
    IF fullVector {
        LOCAL descentAcc IS ctx["PLAN_ACC"].
        IF lateralGuidance { SET descentAcc TO descentAcc*COS(15). }
        SET targetVs TO lmBrakeDescentTarget(ctx["H_SPEED"], ctx["DOWN_SPEED"], height,
            ctx["MAX_ACC"], descentAcc, ctx["BRAKE_GRAV"],
            MAX(0, LANDING_BRAKE_REACTION_TIME), ctx["GRAV"]).
        SET thrustVec TO lmEconomyBrakeThrust(ctx["H_VEL"], ctx["V_SPEED"],
            targetVs, ctx["UP_VEC"], ctx["MAX_ACC"], ctx["GRAV"]).
    } ELSE {
        IF ctx["DIVERT_PENDING"] {
            SET targetVs TO -MIN(HIGH_DESCENT_SPEED, MAX(0, LANDING_DIVERT_SEARCH_DESCENT)).
            IF ctx["DIVERT_SEARCH"]["EXHAUSTED"] { SET targetVs TO 0. }
        }
        SET thrustVec TO lmBrakeThrust(ctx["H_VEL"], ctx["V_SPEED"],
            targetVs, ctx["UP_VEC"], ctx["MAX_ACC"], ctx["GRAV"]).
    }
    IF lateralGuidance {
        // The accepted elevation avoids a terrain query on each powered tick.
        LOCAL targetOffset IS LATLNG(ctx["TARGET_LAT"],ctx["TARGET_LNG"]):ALTITUDEPOSITION(ctx["TARGET_ELEVATION"])
            -ctx["POSITION"].
        SET lateralRange TO VXCL(ctx["UP_VEC"],targetOffset):MAG.
        IF flare {
            LOCAL baseline IS thrustVec.
            SET thrustVec TO lmFlareThrust(thrustVec,ctx["H_VEL"],targetOffset,ctx["UP_VEC"],
                ctx["MAX_ACC"],ctx["GRAV"],height,ctx["DOWN_SPEED"]).
            SET lateralGuidance TO (thrustVec-baseline):MAG > 0.0001.
        } ELSE {
            SET thrustVec TO lmBrakeLateralThrust(thrustVec,ctx["H_VEL"],targetOffset,
                ctx["UP_VEC"],ctx["PLAN_ACC"],ctx["GRAV"]).
        }
        LOCAL horizontalThrust IS VXCL(ctx["UP_VEC"],thrustVec).
        IF ctx["H_SPEED"] > 0.01 {
            SET lateralMiss TO VXCL(ctx["H_VEL"],VXCL(ctx["UP_VEC"],targetOffset)):MAG.
            IF horizontalThrust:MAG > 0.001 {
                SET lateralYaw TO VANG(-ctx["H_VEL"],horizontalThrust).
            }
        }
    }
    LOCAL steeringTarget IS ctx["UP_VEC"].
    IF thrustVec:MAG > 0.001 { SET steeringTarget TO thrustVec:NORMALIZED. }
    _landingSetSteering(ctx, steeringTarget).
    LOCAL throttleCommand IS 0.
    IF ctx["MAX_ACC"] > 0 {
        SET throttleCommand TO MIN(1, thrustVec:MAG / ctx["MAX_ACC"]).
    }
    // A stopping deadline cannot make thrust in the wrong direction useful.
    // Own this guard with the vector so state entry, live braking and a new
    // stage all receive the same zero command until attitude has caught up.
    LOCAL alignErr IS VANG(SHIP:FACING:FOREVECTOR, steeringTarget).
    LOCAL facingUp IS VDOT(SHIP:FACING:FOREVECTOR, ctx["UP_VEC"]).
    LOCAL aligned IS alignErr <= 15 AND facingUp >= 0.
    IF NOT aligned { SET throttleCommand TO 0. }
    IF NOT aligned AND NOT ctx["BRAKE_ALIGN_BLOCKED"] {
        mLog("STATS landing-brake alignment hold err=" + ROUND(alignErr,1)
            + " up=" + ROUND(facingUp,3)
            + " height=" + ROUND(height,0)
            + " hs=" + ROUND(ctx["H_SPEED"],1)
            + " vs=" + ROUND(ctx["V_SPEED"],1)
            + " acc=" + ROUND(ctx["MAX_ACC"],2)).
    } ELSE IF aligned AND ctx["BRAKE_ALIGN_BLOCKED"] {
        mLog("STATS landing-brake alignment ready err=" + ROUND(alignErr,1)
            + " height=" + ROUND(height,0) + " acc=" + ROUND(ctx["MAX_ACC"],2)).
    }
    SET ctx["BRAKE_ALIGN_BLOCKED"] TO NOT aligned.
    LOCAL trajErr IS _landingTrajError(ctx).
    RETURN LEXICON(
        "IMPACT_ERR", trajErr["DIST"],
        "CROSS_ERR", trajErr["CROSS_SIGNED"],
        "CROSS_ABS", trajErr["CROSS"],
        "ALIGN_ERR", alignErr,
        "ALIGNED", aligned,
        "BIAS", 0,
        "GUARD", 1,
        "HARD", ctx["H_SPEED"] > APPROACH_HSPEED OR fullVector,
        "LATERAL", lateralGuidance,
        "LATERAL_YAW", lateralYaw,
        "LATERAL_MISS", lateralMiss,
        "LATERAL_RANGE", lateralRange,
        "TARGET_VS", targetVs,
        "THROTTLE", throttleCommand
    ).
}

GLOBAL FUNCTION _landingBrakeAlignTick {
    PARAMETER ctx.

    _landingSetThrottle(ctx, 0).
    LOCAL steerInfo IS _landingBrakeSteeringInfo(ctx).
    LOCAL gate IS _landingBrakeGateInfo(ctx).
    LOCAL nextBurnEta IS MIN(gate["H_ETA"], gate["V_ETA"]).
    IF gate["H_OVERSHOT"] OR gate["H_NOW"] OR gate["V_NOW"] {
        SET nextBurnEta TO 0.
    }

    _landingHudText(ctx, "ALIGN d=" + ROUND(gate["DIST"],0)
        + " dr=" + ROUND(gate["DOWNRANGE"],0)
        + " hEta=" + ROUND(gate["H_ETA"],0)
        + " vEta=" + ROUND(gate["V_ETA"],0)
        + " hSupp=" + _landingBoolText(gate["H_SUPPRESSED"])
        + " hModel=" + _landingBoolText(gate["H_MODEL_VALID"])
        + " hOver=" + _landingBoolText(gate["H_OVERSHOT"])
        + " trErr=" + ROUND(steerInfo["IMPACT_ERR"],0)
        + " x=" + ROUND(steerInfo["CROSS_ERR"],0)
        + " aErr=" + ROUND(steerInfo["ALIGN_ERR"],1)
        + " hard=" + _landingBoolText(steerInfo["HARD"]),
        1, 2, 13, YELLOW, FALSE, nextBurnEta).

    // An urgent vertical gate also has to wait for useful thrust direction.
    // Keep steering active and re-evaluate the envelope while throttle is zero.
    IF NOT steerInfo["ALIGNED"] { RETURN. }

    IF ctx["DIVERT_PENDING"] AND LANDING_ECONOMY_BRAKE <= 0 {
        _landingSetState(ctx, "BRAKING_BURN", "local terrain search").
    } ELSE IF gate["V_NOW"] {
        _landingSetState(ctx, "BRAKING_BURN", "vertical burn gate").
    } ELSE IF ctx["HAS_TARGET"] AND gate["H_NOW"] {
        _landingSetState(ctx, "BRAKING_BURN", "downrange <= brake distance").
    } ELSE IF ctx["HAS_TARGET"] AND gate["H_OVERSHOT"] {
        _landingSetState(ctx, "BRAKING_BURN", "target passed below safe altitude").
    } ELSE IF (NOT gate["H_SUPPRESSED"] OR LANDING_ECONOMY_BRAKE > 0)
            AND nextBurnEta > LANDING_BRAKE_ALIGN_LEAD + 5 {
        // Terrain moved C1's estimate between 20 and 24 s. Keep tracking
        // through that swing instead of turning back and rearming KAC.
        _landingSetState(ctx, "COAST", "brake gate deferred").
    } ELSE {
        _landingHudEtaNotice(ctx, "Braking burn", nextBurnEta, YELLOW,
            gate["V_ETA"] < gate["H_ETA"]).
    }
}

GLOBAL FUNCTION _landingBrakingTick {
    PARAMETER ctx.

    IF ctx["DISCARD_PENDING"] {
        _landingSetThrottle(ctx,0).
        _landingBrakeSteeringInfo(ctx).
        RETURN.
    }

    IF LANDING_FLEXIBLE_SITE > 0 AND NOT landingReviewReachableSite(ctx) {
        SET landingAbortFlag TO TRUE.
        RETURN.
    }
    LOCAL maxAcc IS ctx["MAX_ACC"].
    LOCAL gravAcc IS ctx["GRAV"].
    LOCAL downSpeed IS ctx["DOWN_SPEED"].
    LOCAL horizontalSpeed IS ctx["H_SPEED"].
    LOCAL burnDist IS lmVerticalBurnDistance(
        downSpeed, maxAcc, gravAcc).
    LOCAL burnHeight IS _landingBurnHeight(ctx).
    LOCAL targetDescent IS lmDescentSpeed(
        burnHeight, TOUCHDOWN_SPEED, UPRIGHT_ALT, HIGH_DESCENT_SPEED).
    LOCAL targetVs IS -targetDescent.
    LOCAL terminalReady IS _landingBottomRadar() <= TERMINAL_ALT.
    LOCAL coastEnvelope IS lmBrakeEnvelope(horizontalSpeed, downSpeed,
        ctx["PLAN_ACC"], ctx["BRAKE_GRAV"], MAX(0, LANDING_BRAKE_REACTION_TIME)).
    IF (NOT ctx["DIVERT_PENDING"] OR LANDING_ECONOMY_BRAKE > 0)
            AND NOT terminalReady AND horizontalSpeed <= APPROACH_HSPEED
            AND NOT (LANDING_RELEASE_AFTER_BRAKE > 0 AND ctx["TAGGED_RELEASED"] AND burnHeight <= TERMINAL_ALT)
            AND burnHeight > coastEnvelope["V"] {
        // An early horizontal arrest must not turn into minutes of hovering
        // or backtracking. Re-enter coast and re-evaluate the full stop gate.
        _landingSetThrottle(ctx, 0).
        IF LANDING_ECONOMY_BRAKE > 0 {
            LOCAL gate IS _landingBrakeGateInfo(ctx).
            IF gate["V_ETA"] <= LANDING_BRAKE_ALIGN_LEAD {
                // Already inside the alignment lead: remain ready for the
                // flare instead of flipping to retrograde and back through
                // COAST/ALIGN every time mass loss moves the stopping gate.
                // This is still unpowered fall, with the same ignition gate
                // and the live attitude guard on every subsequent burn tick.
                _landingBrakeSteeringInfo(ctx).
                _landingHudText(ctx,"FLARE COAST height=" + ROUND(burnHeight,0)
                    + " vEta=" + ROUND(gate["V_ETA"],1),1,2,13,CYAN,FALSE,gate["V_ETA"]).
                RETURN.
            }
        }
        _landingSetState(ctx, "COAST", "velocity captured above terminal corridor").
        RETURN.
    }
    LOCAL distToTarget IS 999999.
    IF ctx["HAS_TARGET"] {
        SET distToTarget TO lmDistanceToTarget(ctx["TARGET_LAT"], ctx["TARGET_LNG"]).
    }

    LOCAL steerInfo IS _landingBrakeSteeringInfo(ctx).
    landingDiagnosticBrake(ctx,steerInfo).
    SET targetVs TO steerInfo["TARGET_VS"].
    LOCAL verticalCaptured IS ABS(ctx["V_SPEED"] - targetVs) <= 5.
    // One vector owns both steering and throttle. Trajectories aiming must
    // not suppress velocity arrest when terrain clearance is running out.
    _landingSetThrottle(ctx, steerInfo["THROTTLE"]).
    LOCAL cutoffReason IS "none".
    IF ctx["TARGET_THROTTLE"] <= 0 {
        IF NOT steerInfo["ALIGNED"] {
            SET cutoffReason TO "alignment".
            IF VDOT(SHIP:FACING:FOREVECTOR,ctx["UP_VEC"]) < 0 {
                SET cutoffReason TO "below-horizon".
            }
        } ELSE IF ctx["DISCARD_PENDING"] { SET cutoffReason TO "separating". }
        ELSE IF TIME:SECONDS < ctx["STAGE_UNTIL"] { SET cutoffReason TO "stage-settle". }
        ELSE IF maxAcc <= 0 { SET cutoffReason TO "no-thrust". }
        ELSE { SET cutoffReason TO "zero-command". }
    }

    LOCAL brakeTransitionEta IS 0.
    IF NOT ctx["HAS_TARGET"] AND burnHeight > HOVER_ALT {
        SET brakeTransitionEta TO (burnHeight - HOVER_ALT) / MAX(1, downSpeed).
    }

    _landingHudText(ctx, "BRAKE d=" + ROUND(distToTarget,0)
        + " trErr=" + ROUND(steerInfo["IMPACT_ERR"],0)
        + " x=" + ROUND(steerInfo["CROSS_ERR"],0)
        + " xAbs=" + ROUND(steerInfo["CROSS_ABS"],0)
        + " aErr=" + ROUND(steerInfo["ALIGN_ERR"],1)
        + " hard=" + _landingBoolText(steerInfo["HARD"])
        + " lateral=" + _landingBoolText(steerInfo["LATERAL"])
        + " latYaw=" + ROUND(steerInfo["LATERAL_YAW"],2)
        + " latMiss=" + ROUND(steerInfo["LATERAL_MISS"],0)
        + " hs=" + ROUND(horizontalSpeed,1)
        + " vs=" + ROUND(ctx["V_SPEED"],1)
        + "/" + ROUND(targetVs,1)
        + " siteSearch=" + _landingBoolText(ctx["DIVERT_PENDING"])
        + " thr=" + ROUND(ctx["TARGET_THROTTLE"],2)
        + " cut=" + cutoffReason
        + " up=" + ROUND(VDOT(SHIP:FACING:FOREVECTOR,ctx["UP_VEC"]),4),
        1, 2, 13, YELLOW, FALSE, brakeTransitionEta, targetVs, 0).

    // A rejected candidate cannot hand control to the old remote target.
    IF ctx["DIVERT_PENDING"] { RETURN. }

    IF NOT ctx["HAS_TARGET"] AND burnHeight > HOVER_ALT {
        _landingHudEtaNotice(ctx, "Vertical descent",
            (burnHeight - HOVER_ALT) / MAX(1, downSpeed), GREEN).
    }

    // Once vertical arrest is secure, retain useful lateral motion for a
    // fixed-site correction instead of first demanding <1m/s in both axes.
    LOCAL lateralCaptured IS NOT _landingApproachNeedsBrake(ctx,distToTarget).
    LOCAL captured IS ctx["HAS_TARGET"] AND terminalReady AND verticalCaptured AND lateralCaptured.
    LOCAL poweredApproach IS captured AND LANDING_POWERED_LEAD > 0 AND LANDING_ECONOMY_BRAKE > 0
        AND LANDING_FLEXIBLE_SITE <= 0 AND horizontalSpeed <= APPROACH_HSPEED.
    // A short hop can already be closing safely inside the approach radius.
    // Slowing to refinement speed first spends the height needed for transit.
    IF poweredApproach AND ctx["HOP"] AND distToTarget > VERTICAL_RADIUS
            AND distToTarget <= APPROACH_RADIUS AND burnHeight > coastEnvelope["V"]
            AND VDOT(ctx["H_VEL"],lmDirectionToTarget(ctx["TARGET_LAT"],ctx["TARGET_LNG"],
                ctx["UP_VEC"],ctx["POSITION"])) > MAX(LANDING_TARGET_REFINE_HSPEED,0.9*horizontalSpeed) {
        _landingLogBrakeComplete(ctx, "APPROACH", steerInfo).
        _landingSetState(ctx, "APPROACH", "hop closing within stopping limits").
    } ELSE IF captured AND (horizontalSpeed <= TERMINAL_HSPEED
            OR (poweredApproach AND distToTarget > APPROACH_RADIUS)) {
        IF distToTarget <= VERTICAL_RADIUS {
            _landingLogBrakeComplete(ctx, "VERTICAL_DESCENT", steerInfo).
            _landingSetState(ctx, "VERTICAL_DESCENT",
                "over-target vertical and horizontal capture").
        } ELSE IF distToTarget > APPROACH_RADIUS {
            _landingLogBrakeComplete(ctx, "APPROACH", steerInfo).
            _landingSetState(ctx, "APPROACH",
                "post-brake miss outside approach radius").
        } ELSE {
            _landingLogBrakeComplete(ctx, "TARGET_REFINE", steerInfo).
            _landingSetState(ctx, "TARGET_REFINE",
                "post-brake lateral stabilization").
        }
    } ELSE IF burnHeight <= burnDist * BURN_MARGIN
            AND burnHeight <= HOVER_ALT
            AND (NOT ctx["HAS_TARGET"]
                OR horizontalSpeed <= LANDING_LOW_ALT_HSPEED) {
        _landingSetState(ctx, "VERTICAL_DESCENT", "low vertical gate").
    } ELSE IF captured AND horizontalSpeed <= APPROACH_HSPEED AND distToTarget <= APPROACH_RADIUS {
        _landingLogBrakeComplete(ctx, "TARGET_REFINE", steerInfo).
        _landingSetState(ctx, "TARGET_REFINE",
            "approach corridor captured for target refinement").
    } ELSE IF NOT ctx["HAS_TARGET"]
            AND terminalReady
            AND verticalCaptured
            AND horizontalSpeed < APPROACH_HSPEED {
        _landingSetState(ctx, "VERTICAL_DESCENT", "blind horizontal velocity killed").
    }
}
