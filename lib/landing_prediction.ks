// Bounded vacuum brake/flare forecast using the shared live control law.
@LAZYGLOBAL OFF.

// Calibrate cross-product handedness against increasing native longitude.
// Surface-frame equations then include Coriolis and centrifugal forces.
GLOBAL FUNCTION landingRotationVector {
    LOCAL pole IS (LATLNG(90,0):ALTITUDEPOSITION(0)-SHIP:BODY:POSITION):NORMALIZED.
    LOCAL equator IS LATLNG(0,0):ALTITUDEPOSITION(0)-SHIP:BODY:POSITION.
    LOCAL east IS LATLNG(0,0.01):ALTITUDEPOSITION(0)-SHIP:BODY:POSITION-equator.
    IF VDOT(VCRS(pole,equator),east) < 0 { SET pole TO -pole. }
    IF ABS(SHIP:BODY:ROTATIONPERIOD) < 0.01 { RETURN pole*0. }
    RETURN pole*(2*CONSTANT:PI/SHIP:BODY:ROTATIONPERIOD).
}

LOCAL FUNCTION _landingPredictionCommand {
    PARAMETER pos.
    PARAMETER vel.
    PARAMETER maxAcc.
    PARAMETER planAcc.
    PARAMETER elevation.
    PARAMETER targetPosition IS V(0,0,0).
    PARAMETER released IS FALSE.
    LOCAL upVec IS pos:NORMALIZED.
    LOCAL verticalSpeed IS VDOT(vel,upVec).
    LOCAL hVel IS VXCL(upVec,vel).
    LOCAL height IS pos:MAG-SHIP:BODY:RADIUS-elevation.
    LOCAL surfaceG IS SHIP:BODY:MU/SHIP:BODY:RADIUS^2.
    LOCAL effectiveG IS MAX(0.01,SHIP:BODY:MU/pos:MAG^2-hVel:MAG^2/pos:MAG).
    LOCAL command IS pos*0.
    LOCAL terminalBrake IS height <= TERMINAL_ALT AND targetPosition:MAG > 0
        AND LANDING_POWERED_LEAD > 0 AND LANDING_ECONOMY_BRAKE > 0
        AND LANDING_FLEXIBLE_SITE <= 0 AND lmApproachNeedsBrake(hVel:MAG,
            VXCL(upVec,targetPosition-pos):MAG,maxAcc,effectiveG).
    IF hVel:MAG > APPROACH_HSPEED OR terminalBrake {
        LOCAL lateralGuidance IS hVel:MAG > APPROACH_HSPEED AND targetPosition:MAG > 0
            AND LANDING_POWERED_LEAD > 0 AND LANDING_FLEXIBLE_SITE <= 0
            AND planAcc*COS(15) > surfaceG.
        LOCAL descentAcc IS planAcc.
        IF lateralGuidance { SET descentAcc TO descentAcc*COS(15). }
        LOCAL desiredVs IS lmBrakeDescentTarget(hVel:MAG,MAX(0,-verticalSpeed),height,
            maxAcc,descentAcc,surfaceG,MAX(0,LANDING_BRAKE_REACTION_TIME),effectiveG).
        SET command TO lmEconomyBrakeThrust(hVel,verticalSpeed,desiredVs,upVec,maxAcc,effectiveG).
        IF lateralGuidance {
            SET command TO lmBrakeLateralThrust(command,hVel,targetPosition-pos,upVec,planAcc,effectiveG).
        }
    } ELSE {
        LOCAL envelope IS lmBrakeEnvelope(hVel:MAG,MAX(0,-verticalSpeed),planAcc,
            surfaceG,MAX(0,LANDING_BRAKE_REACTION_TIME)).
        IF height > envelope["V"] AND height > TERMINAL_ALT { RETURN pos*0. }
        LOCAL desiredVs IS -lmDescentSpeed(height,TOUCHDOWN_SPEED,UPRIGHT_ALT,HIGH_DESCENT_SPEED).
        SET command TO lmBrakeThrust(hVel,verticalSpeed,desiredVs,upVec,maxAcc,effectiveG).
        IF released AND targetPosition:MAG > 0 AND LANDING_POWERED_LEAD > 0
                AND LANDING_ECONOMY_BRAKE > 0 AND LANDING_FLEXIBLE_SITE <= 0 AND planAcc*COS(15) > surfaceG {
            SET command TO lmFlareThrust(command,hVel,targetPosition-pos,upVec,maxAcc,effectiveG,height,-verticalSpeed).
        }
    }
    // Flight clamps throttle to one even when gravity support alone exceeds
    // available thrust. A forecast may never turn that request into a hover.
    IF command:MAG > maxAcc { RETURN command:NORMALIZED*MAX(0,maxAcc). }
    RETURN command.
}

LOCAL FUNCTION _landingPredictionGravity {
    PARAMETER pos.
    PARAMETER vel.
    PARAMETER omega.
    RETURN -SHIP:BODY:MU*pos/pos:MAG^3
        - 2*VCRS(omega,vel)-VCRS(omega,VCRS(omega,pos)).
}

// Midpoint integration to braking/flare capture, not an assertion of safe
// touchdown on unknown terrain. Attitude is ideal; the live 15-degree and
// engine-up guards are never bypassed. No expensive simulation in a lock or
// powered guidance tick. Bound both integration steps and execution time.
GLOBAL FUNCTION landingPredictBrake {
    PARAMETER pos.
    PARAMETER vel.
    PARAMETER stack.
    PARAMETER elevation.
    PARAMETER stepSeconds IS 1.
    PARAMETER targetPosition IS V(0,0,0).
    PARAMETER hullClearance IS -1.
    // Manual reports leave CPU settings untouched. Permit more elapsed
    // time on slow processors, with identical integration bounds.
    PARAMETER diagnosticOnly IS FALSE.
    LOCAL failure IS LEXICON("VALID",FALSE,"REASON","prediction-budget").
    IF NOT stack["VALID"] { RETURN stack. }
    LOCAL omega IS landingRotationVector().
    LOCAL massNow IS stack["MASS"].
    LOCAL stageIndex IS 0.
    LOCAL item IS stack["STAGES"][0].
    LOCAL fuelLeft IS item["FUEL"].
    LOCAL elapsed IS 0.
    LOCAL impulse IS 0.
    LOCAL pauseLeft IS 0.
    LOCAL released IS FALSE.
    LOCAL iteration IS 0.
    LOCAL taggedSite IS LANDING_RELEASE_AFTER_BRAKE > 0 AND LANDING_FLEXIBLE_SITE <= 0
        AND targetPosition:MAG > 0 AND stack["STAGES"]:LENGTH > 1.
    LOCAL checkPath IS (taggedSite OR diagnosticOnly) AND hullClearance >= 0 AND TERRAIN_VALIDATE.
    // A staged, terrain-checked pass samples at most 50 m apart, including
    // the coast to flare. Preserve that resolution even on long Mun descents.
    LOCAL secondsLimit IS 20.
    IF checkPath { SET secondsLimit TO 40. }
    IF diagnosticOnly { SET secondsLimit TO 100. }
    LOCAL limitKind IS "model-steps".
    LOCAL radius IS SHIP:BODY:RADIUS.
    LOCAL samples IS 0.
    LOCAL minClear IS -1.
    LOCAL flareHeight IS -1.
    LOCAL started IS TIME:SECONDS.
    UNTIL iteration >= 1024 OR elapsed >= 900 OR ABORT {
        LOCAL upVec IS pos:NORMALIZED.
        LOCAL modelAsl IS pos:MAG-radius.
        LOCAL height IS modelAsl-elevation.
        // Already in the rotating surface frame. Include ignition, the
        // unpowered arc and capture, using the full pre-release hull bound.
        IF checkPath {
            LOCAL ground IS SHIP:BODY:GEOPOSITIONOF(pos+SHIP:BODY:POSITION):TERRAINHEIGHT.
            LOCAL clearance IS modelAsl-ground-hullClearance.
            IF NOT (clearance >= MAX(0,TERRAIN_MIN_CLEARANCE) AND clearance < 1e30) {
                SET failure["REASON"] TO "powered-terrain-clearance".
                IF NOT diagnosticOnly {
                    mLogWarn("STATS deorbit powered-terrain blocked t="+ROUND(elapsed,1)
                        +" terrain="+ROUND(ground,1)+" clearance="+ROUND(clearance,1)).
                }
                RETURN failure.
            }
            IF samples = 0 OR clearance < minClear { SET minClear TO clearance. }
            SET samples TO samples+1.
            SET height TO MIN(height,clearance).
        }
        LOCAL hs IS VXCL(upVec,vel):MAG.
        LOCAL vs IS VDOT(vel,upVec).
        IF LANDING_RELEASE_AFTER_BRAKE > 0 AND stageIndex = 0 AND stack["STAGES"]:LENGTH > 1
                AND hs <= APPROACH_HSPEED {
            LOCAL retainedMass IS massNow-item["DROP"]-fuelLeft.
            LOCAL nextItem IS stack["STAGES"][1].
            LOCAL gate IS lmBrakeEnvelope(hs,MAX(0,-vs),nextItem["THRUST"]/MAX(0.01,retainedMass),SHIP:BODY:MU/SHIP:BODY:RADIUS^2,
                MAX(LANDING_BRAKE_REACTION_TIME,1+2*MAX(0.05,LANDING_STAGE_SETTLE))).
            IF NOT (retainedMass > 0 AND height > gate["V"]) {
                SET failure["REASON"] TO "tagged-release-clearance". RETURN failure.
            }
            SET released TO TRUE.
            SET massNow TO retainedMass. SET stageIndex TO 1.
            SET item TO nextItem. SET fuelLeft TO item["FUEL"].
            SET pauseLeft TO 2*MAX(0.05,LANDING_STAGE_SETTLE).
        }
        IF height <= TERMINAL_ALT AND hs <= TERMINAL_HSPEED
                AND ABS(vs+lmDescentSpeed(height,TOUCHDOWN_SPEED,UPRIGHT_ALT,HIGH_DESCENT_SPEED)) <= 5 {
            RETURN LEXICON("VALID",TRUE,"REASON","brake-capture","POSITION",pos,
                "LIMIT_SEC",secondsLimit,
                "VELOCITY",vel,"SECONDS",elapsed,"IMPULSE",impulse,"MASS",massNow,
                "HEIGHT",height,"HS",hs,"VS",vs,"STEPS",iteration,"STAGES_USED",stageIndex+1,
                "FUEL_LEFT",fuelLeft,"PATH_SAMPLES",samples,"MIN_CLEAR",minClear,"FLARE_HEIGHT",flareHeight).
        }
        IF height <= MAX(1,UPRIGHT_ALT) { SET failure["REASON"] TO "uncaptured-at-surface". RETURN failure. }
        LOCAL maxAcc IS item["THRUST"]/massNow.
        LOCAL planAcc IS maxAcc.
        IF stageIndex = 0 AND stack["RESERVE_ACC"] > 0 {
            SET planAcc TO MIN(maxAcc,stack["RESERVE_ACC"]).
        }
        LOCAL step IS MAX(0.05,MIN(2,stepSeconds)).
        IF hs < APPROACH_HSPEED*2 { SET step TO MIN(step,0.25). }
        IF checkPath { SET step TO MIN(step,50/MAX(1,vel:MAG)). }
        // Resolve transfer cutoff before integrating the long ballistic drift.
        IF taggedSite AND stageIndex = 0 AND hs > APPROACH_HSPEED AND maxAcc > 0 {
            SET step TO MIN(step,MIN(0.2,MAX(0.05,(hs-APPROACH_HSPEED)/maxAcc))).
        }
        LOCAL datum IS elevation.
        IF checkPath { SET datum TO modelAsl-height. }
        LOCAL command IS _landingPredictionCommand(pos,vel,maxAcc,planAcc,datum,targetPosition,released).
        LOCAL flow IS command:MAG*massNow/item["EXHAUST"].
        IF pauseLeft > 0 { SET command TO pos*0. SET flow TO 0. SET step TO MIN(step,pauseLeft). }
        IF flow > 0 { SET step TO MIN(step,fuelLeft/flow). }
        LOCAL midpointMass IS massNow-flow*step/2.
        LOCAL accel IS command+_landingPredictionGravity(pos,vel,omega).
        LOCAL midpointPos IS pos+vel*step/2.
        LOCAL midpointVel IS vel+accel*step/2.
        LOCAL midpointAcc IS item["THRUST"]/midpointMass.
        LOCAL midpointPlan IS midpointAcc.
        IF stageIndex = 0 AND stack["RESERVE_ACC"] > 0 {
            SET midpointPlan TO MIN(midpointAcc,stack["RESERVE_ACC"]).
        }
        LOCAL midpointCommand IS _landingPredictionCommand(midpointPos,midpointVel,midpointAcc,midpointPlan,datum,targetPosition,released).
        // The live controller holds a command between ticks. At a discrete
        // brake/coast boundary, midpoint reevaluation must not erase the
        // initial powered step (or integrate a position kick with no impulse).
        // Keep its throttle/direction through this step; switch next tick.
        IF command:MAG > 0.001 AND midpointCommand:MAG <= 0.001 {
            SET midpointCommand TO command*midpointAcc/MAX(0.001,maxAcc).
        }
        SET command TO midpointCommand.
        IF pauseLeft > 0 { SET command TO pos*0. }
        IF stageIndex > 0 AND flareHeight < 0 AND command:MAG > 0.001 { SET flareHeight TO height. }
        // Bound midpoint fuel use at the exact depletion event.
        LOCAL used IS MIN(fuelLeft,command:MAG*midpointMass/item["EXHAUST"]*step).
        IF step > 0 { SET command TO command*MIN(1,used/MAX(0.000000001,command:MAG*midpointMass/item["EXHAUST"]*step)). }
        SET pos TO pos+midpointVel*step.
        SET vel TO vel+(command+_landingPredictionGravity(midpointPos,midpointVel,omega))*step.
        SET impulse TO impulse+command:MAG*step.
        SET massNow TO massNow-used.
        SET fuelLeft TO MAX(0,fuelLeft-used).
        SET elapsed TO elapsed+step.
        SET pauseLeft TO MAX(0,pauseLeft-step).
        IF fuelLeft <= 0.00000001 {
            IF stageIndex+1 >= stack["STAGES"]:LENGTH {
                SET failure["REASON"] TO "landing-fuel-exhausted". RETURN failure.
            }
            SET massNow TO massNow-item["DROP"].
            SET stageIndex TO stageIndex+1.
            SET item TO stack["STAGES"][stageIndex].
            SET fuelLeft TO item["FUEL"].
            SET pauseLeft TO 2*MAX(0.05,LANDING_STAGE_SETTLE).
        }
        SET iteration TO iteration+1.
        IF TIME:SECONDS-started > secondsLimit { SET limitKind TO "elapsed-seconds". BREAK. }
        IF diagnosticOnly AND (WARP <> 0 OR SHIP <> KUNIVERSE:ACTIVEVESSEL OR NOT HASNODE
                OR NOT HOMECONNECTION:ISCONNECTED) { SET failure["REASON"] TO "diagnostic-context". RETURN failure. }
    }
    IF ABORT { SET failure["REASON"] TO "abort". RETURN failure. }
    IF elapsed >= 900 { SET limitKind TO "modeled-seconds". }
    SET failure["LIMIT"] TO limitKind.
    SET failure["LIMIT_SEC"] TO secondsLimit.
    SET failure["ELAPSED"] TO TIME:SECONDS-started.
    SET failure["SECONDS"] TO elapsed.
    SET failure["STEPS"] TO iteration.
    RETURN failure.
}
