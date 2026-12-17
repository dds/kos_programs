// Shared powered-descent control law: flight and orbital prediction.
@LAZYGLOBAL OFF.

// A validated powered range is a fixed site's lateral braking deadline,
// independent of the vertical stopping deadline. Legacy/unknown range still
// needs the altitude/V-ETA guard that prevents distant targets causing hover.
GLOBAL FUNCTION lmHorizontalBrakeGateArmed {
    PARAMETER height.
    PARAMETER verticalEta.
    PARAMETER poweredRangeValid.
    RETURN height <= TERRAIN_SAFE_ALT OR verticalEta <= LANDING_BRAKE_ALIGN_LEAD
        OR (poweredRangeValid AND LANDING_POWERED_LEAD > 0
            AND LANDING_ECONOMY_BRAKE > 0 AND LANDING_FLEXIBLE_SITE <= 0).
}

// Spend surplus altitude descending during horizontal arrest, then leave
// enough height to stop the remaining descent on the weaker planned stage.
// Reaction time, full gravity and existing clearance are reserved first.
GLOBAL FUNCTION lmBrakeDescentTarget {
    PARAMETER horizontalSpeed.
    PARAMETER downSpeed.
    PARAMETER height.
    PARAMETER currentAcc.
    PARAMETER planAcc.
    PARAMETER gravAcc.
    PARAMETER delay.
    PARAMETER currentGrav.
    IF planAcc <= gravAcc OR currentAcc <= gravAcc { RETURN 0. }
    LOCAL futureDown IS MAX(0, downSpeed + gravAcc * delay).
    LOCAL availableHeight IS height - downSpeed * delay - gravAcc * delay ^ 2 / 2.
    LOCAL low IS 0.
    // Pure horizontal full thrust is the greatest permitted downward
    // acceleration. This bound prevents an engine-down steering request.
    LOCAL high IS downSpeed + currentGrav * horizontalSpeed / currentAcc.
    LOCAL iteration IS 0.
    UNTIL iteration >= 10 {
        LOCAL terminalDown IS (low + high) / 2.
        LOCAL deltaDown IS futureDown - terminalDown.
        LOCAL speed IS SQRT(horizontalSpeed ^ 2 + deltaDown ^ 2).
        // For any gravity between zero and the surface bound, the exact
        // net limit is concave in g. Its minimum is at an endpoint. This
        // also covers orbital centrifugal support disappearing in the burn.
        LOCAL netAcc IS MIN(planAcc,
            lmBrakeFullNetAcc(horizontalSpeed, deltaDown, planAcc, gravAcc)).
        LOCAL stopTime IS speed / MAX(0.001, netAcc) * MAX(1, BURN_MARGIN).
        // The flare uses the unchanged 80%-net envelope, including residual
        // lateral speed, reaction/staging delay, burn margin and clearance.
        LOCAL flare IS lmBrakeEnvelope(APPROACH_HSPEED, terminalDown,
            planAcc, gravAcc, delay).
        LOCAL usedHeight IS (futureDown + terminalDown) * stopTime / 2
            + flare["V"].
        IF netAcc > 0 AND usedHeight <= availableHeight {
            SET low TO terminalDown.
        } ELSE { SET high TO terminalDown. }
        SET iteration TO iteration + 1.
    }
    RETURN -low.
}

// Full available thrust along the chosen net velocity-change direction.
// Retain the one-second tail taper and never point the engine downward.
GLOBAL FUNCTION lmEconomyBrakeThrust {
    PARAMETER horizontalVel.
    PARAMETER verticalSpeed.
    PARAMETER targetVs.
    PARAMETER upVec.
    PARAMETER maxAcc.
    PARAMETER gravAcc.
    LOCAL deltaVel IS -horizontalVel + (targetVs - verticalSpeed) * upVec.
    LOCAL thrustVec IS gravAcc * upVec.
    IF deltaVel:MAG > 0.001 {
        LOCAL netAcc IS MIN(lmBrakeFullNetAcc(horizontalVel:MAG,
            targetVs - verticalSpeed, maxAcc, gravAcc),
            deltaVel:MAG / MAX(0.1, LANDING_BRAKE_RESPONSE_TIME)).
        SET thrustVec TO thrustVec + deltaVel:NORMALIZED * netAcc.
    }
    LOCAL upwardAcc IS VDOT(thrustVec, upVec).
    IF upwardAcc < 0 { SET thrustVec TO thrustVec - upwardAcc * upVec. }
    LOCAL pitchFloor IS MAX(0,MIN(2,LANDING_BRAKE_MIN_PITCH)).
    LOCAL magnitude IS thrustVec:MAG.
    LOCAL horizontalThrust IS VXCL(upVec,thrustVec).
    IF horizontalThrust:MAG > 0.001
            AND VDOT(thrustVec,upVec) < magnitude*SIN(pitchFloor) {
        // Rotate at constant magnitude; never increase requested thrust.
        // The live actual-facing guard still forbids engine-down thrust.
        SET thrustVec TO magnitude*(horizontalThrust:NORMALIZED*COS(pitchFloor)
            + upVec*SIN(pitchFloor)).
    }
    RETURN thrustVec.
}

// Bend horizontal braking toward the fixed site while there is still
// useful travel. Do not chase a ballistic TR impact: it intentionally
// overshoots the site. This is geometric pursuit in the surface frame.
// Preserve the vertical command and total thrust; horizontal arrest loses
// at most 1-cos(15deg). The descent schedule reserves that same allowance.
GLOBAL FUNCTION lmBrakeLateralThrust {
    PARAMETER thrustVec.
    PARAMETER horizontalVel.
    PARAMETER targetOffset.
    PARAMETER upVec.
    PARAMETER planAcc.
    PARAMETER gravAcc.
    LOCAL hs IS horizontalVel:MAG.
    IF hs <= APPROACH_HSPEED OR planAcc <= gravAcc { RETURN thrustVec. }
    LOCAL travelDir IS horizontalVel:NORMALIZED.
    LOCAL lateral IS VXCL(travelDir,VXCL(upVec,targetOffset)).
    LOCAL horizontalThrust IS VXCL(upVec,thrustVec).
    LOCAL arrest IS -VDOT(horizontalThrust,travelDir).
    IF lateral:MAG < 0.1 OR arrest <= 0 { RETURN thrustVec. }
    LOCAL fraction IS 0.
    LOCAL fade IS APPROACH_HSPEED.
    IF LANDING_RELEASE_AFTER_BRAKE > 0 AND arrest > 1.5*planAcc {
        // Point residual velocity toward the site before the long coast.
        // Four times the tangent of heading error, capped below. Taper
        // over the last half of release speed to keep turning authority.
        SET fade TO APPROACH_HSPEED/2.
        SET fraction TO 4*lateral:MAG/MAX(1,VDOT(travelDir,targetOffset)).
    } ELSE {
        // A symmetric accelerate/decelerate transfer covers a*t^2/4.
        // Estimate time with the weaker stage's sustained authority.
        LOCAL horizontalAcc IS SQRT(MAX(0,planAcc^2-gravAcc^2)).
        LOCAL remaining IS MAX(5,hs/MAX(0.01,horizontalAcc)).
        SET fraction TO 4*lateral:MAG/(remaining^2*arrest).
    }
    SET fraction TO MIN(SIN(15)/COS(15),fraction).
    // Fade before the terminal handoff, avoiding a heading discontinuity
    // when horizontal speed approaches zero. No hover or powered search.
    SET fraction TO fraction*MIN(1,MAX(0,(hs-APPROACH_HSPEED)/fade)).
    LOCAL aimed IS -travelDir+lateral:NORMALIZED*fraction.
    RETURN VDOT(thrustVec,upVec)*upVec
        + horizontalThrust:MAG*aimed:NORMALIZED.
}
