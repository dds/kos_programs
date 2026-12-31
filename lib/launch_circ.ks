// launch_circ.ks — shared finite insertion burn for the LAUNCH band.
@LAZYGLOBAL OFF.

// Horizontal (circularization) burn direction at the current point:
// orbital velocity with its radial component removed — perpendicular
// to "up", in-plane, prograde. Burning THIS raises periapsis toward
// apoapsis without the radial component that live SHIP:PROGRADE gains
// once past apoapsis (which would pour dV into apoapsis instead).
LOCAL FUNCTION _circBurnVec {
    LOCAL horiz IS VXCL(SHIP:UP:VECTOR, SHIP:VELOCITY:ORBIT).
    IF horiz:MAG < 1 { RETURN SHIP:VELOCITY:ORBIT. }
    RETURN horiz.
}

// HUD countdown cadence: tighten as ignition nears (mirrors the
// landing HUD notices).
LOCAL FUNCTION _circHudInterval {
    PARAMETER etaSeconds.
    IF etaSeconds <= 10 { RETURN 1. }
    IF etaSeconds <= 30 { RETURN 5. }
    RETURN 10.
}

LOCAL FUNCTION _circSafeThrottle {
    PARAMETER command.
    PARAMETER control.
    // Evaluated by the flight-control lock, not only the planning loop.
    // Once a limit trips, falling Pe or a stale command cannot re-ignite.
    IF control["REASON"] <> "" { RETURN 0. }
    IF ABORT { SET control["REASON"] TO "abort". }
    IF SHIP:PERIAPSIS >= control["TARGET_PE"] {
        SET control["REASON"] TO "parking-periapsis".
    }
    IF TIME:SECONDS >= control["DEADLINE"] {
        SET control["REASON"] TO "time-limit".
    }
    IF control["APPLIED_DV"] >= control["DV_CAP"] {
        SET control["REASON"] TO "dv-limit".
    }
    IF control["KERBIN"] {
        IF NOT launchParkingMatches(control["PLAN"]) OR WARP <> 0
                OR SHIP:ALTITUDE <= SHIP:BODY:ATM:HEIGHT OR SHIP:APOAPSIS >= PARKING_ALT*1.10 {
            SET control["REASON"] TO "insertion-context".
        }
        IF command > 0 AND VANG(SHIP:FACING:FOREVECTOR,control["AIM"]) > 10 { RETURN 0. }
    }
    IF control["REASON"] <> "" { RETURN 0. }
    RETURN MAX(0, MIN(1, command)).
}

// Direct circularization still needs its own alarm. An unrelated future
// alarm cannot protect this burn, and KAC does not restart a stopped script.
// Keep the resident clock wait even when KAC is unavailable.
LOCAL FUNCTION _ascentWaitForCircularize {
    PARAMETER igniteUt.
    PARAMETER dv.
    PARAMETER targetPe.
    PARAMETER plan.
    PARAMETER mode.
    LOCAL alarmId IS maneuverEnsureBurnAlarm(igniteUt,dv,"Ascent circularize").
    mLog("STATS ascent circularize wait mode="+mode+" ignitionUt=" + ROUND(igniteUt,1)
        + " eta=" + ROUND(MAX(0,igniteUt-TIME:SECONDS),1) + " alarm=" + alarmId).
    // Only a long, engine-off vacuum coast can spare a solar turn. Protect
    // the final minute for steering even in eclipse or without a KAC alarm.
    LOCAL solarCoast IS PHASES_HAS_SOLAR AND igniteUt > TIME:SECONDS+180
        AND NOT ABORT AND SHIP:PERIAPSIS < targetPe AND SHIP = KUNIVERSE:ACTIVEVESSEL
        AND WARP = 0 AND NOT SHIP:BODY:ATM:EXISTS AND SHIP:VERTICALSPEED > 0
        AND SHIP:THRUST >= 0 AND SHIP:THRUST <= 0.001
        AND SHIP:CONTROL:MAINTHROTTLE <= 0 AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0.
    IF solarCoast {
        LOCAL initialCharge IS shipPowerFraction().
        LOCAL aimed IS orientForSolar(FALSE,TRUE,FALSE,igniteUt-75).
        mLog("STATS ascent circularize solar aimed="+aimed+" chargeBefore="+initialCharge
            +" chargeAfter="+shipPowerFraction()+" flow="+shipSolarFlow()).
    }
    IF NOT ABORT AND alarmId <> "" AND igniteUt > TIME:SECONDS+60 {
        coastAutoWarp(igniteUt-60,"Circularize coast",alarmId).
    } ELSE {
        SET WARP TO 0.
        WAIT UNTIL KUNIVERSE:TIMEWARP:ISSETTLED.
    }
    LOCAL nextHud IS 0.
    LOCAL valid IS TRUE.
    UNTIL TIME:SECONDS >= igniteUt OR ABORT OR SHIP:PERIAPSIS >= targetPe {
        IF SHIP:BODY:ATM:EXISTS AND NOT launchParkingMatches(plan) {
            SET valid TO FALSE.
            mLogError("PARK: vessel or circularization node changed during coast. No ignition.").
            BREAK.
        }
        IF solarCoast AND TIME:SECONDS >= igniteUt-60 {
            SET WARP TO 0.
            WAIT UNTIL KUNIVERSE:TIMEWARP:ISSETTLED.
            LOCK STEERING TO _circBurnVec().
            SET solarCoast TO FALSE.
            mLog("STATS ascent circularize realign charge="+shipPowerFraction()+" flow="+shipSolarFlow()).
        }
        IF TIME:SECONDS >= nextHud {
            LOCAL etaIg IS MAX(0,igniteUt-TIME:SECONDS).
            HUDTEXT("Circularize burn in " + ROUND(etaIg,0) + "s",
                2,2,16,YELLOW,FALSE).
            SET nextHud TO TIME:SECONDS+_circHudInterval(etaIg).
        }
        WAIT MIN(0.5,MAX(0,igniteUt-TIME:SECONDS)).
    }
    SET WARP TO 0.
    WAIT UNTIL KUNIVERSE:TIMEWARP:ISSETTLED.
    IF solarCoast AND NOT ABORT { LOCK STEERING TO _circBurnVec(). }
    IF alarmId <> "" { DELETEALARM(alarmId). }
    RETURN valid AND NOT ABORT.
}

// Plan the impulse at Ap, then fly the finite burn with live orbit feedback.
// Keep only one staging owner, the existing ascent watcher.
GLOBAL FUNCTION ascentCircularize {
    LOCAL mu IS SHIP:BODY:MU.
    LOCAL bodyR IS SHIP:BODY:RADIUS.
    LOCAL targetPe IS PARKING_ALT * 0.99.
    LOCAL etaAp IS ETA:APOAPSIS.
    LOCAL epoch IS TIME:SECONDS + etaAp.

    LOCAL kerbinLaunch IS SHIP:BODY:ATM:EXISTS.
    IF kerbinLaunch {
        // A slightly low Ap makes the nominal Pe unattainable.
        SET targetPe TO MIN(PARKING_ALT-200,SHIP:APOAPSIS-100).
        IF SHIP:PERIAPSIS >= targetPe { RETURN NOT HASNODE. }
        IF SHIP:PERIAPSIS <= SHIP:BODY:ATM:HEIGHT AND (SHIP:VERTICALSPEED < 0
                OR NOT (etaAp >= 0 AND etaAp < SHIP:ORBIT:PERIOD/2)) {
            mLogError("PARK: missed apoapsis on a suborbital path. Manual recovery required now.").
            RETURN FALSE.
        }
    }
    LOCAL rAp IS bodyR + SHIP:APOAPSIS.
    LOCAL vApCirc IS SQRT(mu / rAp).
    LOCAL vApNow IS SQRT(MAX(0, mu * (2 / rAp - 1 / SHIP:ORBIT:SEMIMAJORAXIS))).
    LOCAL dv IS MAX(0, vApCirc - vApNow).
    LOCAL plan IS 0.
    LOCAL mode IS "direct".
    IF kerbinLaunch AND CAREER():CANMAKENODES {
        SET plan TO launchParkingNode(epoch,dv).
        IF plan = 0 {
            mLogError("PARK: unverified circularization node or forecast. No ignition.").
            RETURN FALSE.
        }
        SET mode TO "node".
        SET dv TO plan["DV"].
        SET epoch TO plan["UT"].
    }
    LOCAL acc0 IS SHIP:AVAILABLETHRUST / MAX(0.01, SHIP:MASS).
    LOCAL burnTime IS 0.
    IF acc0 > 0 { SET burnTime TO dv / acc0. }
    LOCAL lead IS MIN(burnTime / 2, MAX(0, epoch-TIME:SECONDS)).
    LOCAL igniteUt IS epoch - lead.
    LOCAL dvCap IS dv * 1.5 + 20.

    mLog("Circularize: dv=" + ROUND(dv, 1) + "m/s burnT="
        + ROUND(burnTime, 1) + "s lead=" + ROUND(lead, 1)
        + "s etaAp=" + ROUND(ETA:APOAPSIS, 0) + "s.").
    mLog("STATS ascent circularize plan dv=" + ROUND(dv, 1)
        + " ApKm=" + ROUND(SHIP:APOAPSIS / 1000, 2)
        + " PeKm=" + ROUND(SHIP:PERIAPSIS / 1000, 2)
        + " targetPeKm=" + ROUND(targetPe / 1000, 2)
        + " mode="+mode+" ignitionUt=" + ROUND(igniteUt,1)
        + " burnT=" + ROUND(burnTime,2) + " acc=" + ROUND(acc0,2)
        + " stage=" + STAGE:NUMBER + " remainingVacDv=" + ROUND(SHIP:DELTAV:VACUUM,1)).

    SAS OFF.
    IF mode = "node" {
        IF NOT launchParkingMatches(plan) { RETURN FALSE. }
        LOCAL preAim IS plan["NODE"]:BURNVECTOR.
        LOCK STEERING TO preAim.
    } ELSE {
        LOCK STEERING TO _circBurnVec().
    }
    IF NOT _ascentWaitForCircularize(igniteUt,dv,targetPe,plan,mode) {
        thrustCutoffOk().
        UNLOCK STEERING.
        RETURN FALSE.
    }

    IF kerbinLaunch AND (NOT launchParkingForecast(plan)
            OR TIME:SECONDS > igniteUt+5 OR NOT (SHIP:ALTITUDE > SHIP:BODY:ATM:HEIGHT)
            OR NOT KUNIVERSE:TIMEWARP:ISSETTLED) {
        thrustCutoffOk().
        UNLOCK STEERING.
        mLogError("PARK: circularization window or flight context changed. No ignition.").
        RETURN FALSE.
    }
    IF mode = "node" {
        LOCAL saved IS stateGet("launch_circ_plan"):COPY.
        SET saved["STARTED"] TO TRUE.
        stateSet("launch_circ_plan",saved).
    }
    HUDTEXT("Circularizing", 5, 2, 16, GREEN, FALSE).
    // Drive toward the circular-velocity VECTOR at the current radius
    // (horizontal at circular speed); steering the remaining-dV vector
    // also nulls any residual vertical speed, and tapering throttle as
    // it shrinks settles onto the circle instead of overshooting Ap.
    LOCAL appliedDv IS 0.
    LOCAL lastT IS TIME:SECONDS.
    LOCAL nextLog IS TIME:SECONDS.
    LOCAL throt IS 0.
    LOCAL burnTrace IS LIST().
    LOCAL control IS LEXICON("REASON", "", "TARGET_PE", targetPe,
        "KERBIN",kerbinLaunch,"PLAN",plan,"AIM",_circBurnVec(),
        "DEADLINE", TIME:SECONDS + MAX(60, burnTime * 4 + 30),
        "APPLIED_DV", 0, "DV_CAP", dvCap).
    LOCK THROTTLE TO _circSafeThrottle(throt, control).
    UNTIL ABORT OR appliedDv >= dvCap OR SHIP:PERIAPSIS >= targetPe
            OR control["REASON"] <> "" {
        LOCAL rMag IS bodyR + SHIP:ALTITUDE.
        LOCAL vCircVec IS VXCL(SHIP:UP:VECTOR, SHIP:VELOCITY:ORBIT):NORMALIZED
            * SQRT(mu / rMag).
        LOCAL remVec IS vCircVec - SHIP:VELOCITY:ORBIT.
        LOCAL remDv IS remVec:MAG.
        LOCAL nowT IS TIME:SECONDS.
        LOCAL dt IS MAX(0.01, nowT - lastT).
        LOCAL delivered IS SHIP:AVAILABLETHRUST * throt.
        IF kerbinLaunch { SET delivered TO SHIP:THRUST. }
        SET appliedDv TO appliedDv + delivered / MAX(0.01, SHIP:MASS) * (nowT - lastT).
        SET control["APPLIED_DV"] TO appliedDv.
        SET lastT TO nowT.
        IF remDv <= 0.3 {
            SET control["REASON"] TO "velocity-captured".
            BREAK.
        }
        SET control["AIM"] TO remVec.
        LOCK STEERING TO remVec.
        LOCAL currentAcc IS SHIP:AVAILABLETHRUST / MAX(0.01, SHIP:MASS).
        // No minimum throttle floor near cutoff. Allow at least a second
        // of response time, expanding it if script updates were delayed.
        SET throt TO MIN(1, remDv / (MAX(0.1, currentAcc) * MAX(1, 2 * dt))).
        IF SHIP:MAXTHRUST <= 0 AND NOT ascentStageAttemptPending() {
            burnTrace:ADD("Circularize: no thrust and no stage pending; stopping.").
            BREAK.
        }
        IF TIME:SECONDS >= nextLog {
            SET nextLog TO TIME:SECONDS + 2.
            burnTrace:ADD("Circularize: Pe=" + ROUND(SHIP:PERIAPSIS / 1000, 2)
                + "km Ap=" + ROUND(SHIP:APOAPSIS / 1000, 2)
                + "km remDv=" + ROUND(remDv, 1)
                + " thr=" + ROUND(throt, 2)
                + " ecc=" + ROUND(SHIP:ORBIT:ECCENTRICITY, 3) + ".").
        }
        WAIT 0.05.
    }
    IF control["REASON"] = "" {
        // Latch a loop-detected completion before releasing the live lock.
        LOCAL finalCommand IS _circSafeThrottle(0, control).
        IF control["REASON"] = "" { SET control["REASON"] TO "loop-exit". }
    }
    SET throt TO 0.
    IF NOT thrustCutoffOk() { RETURN FALSE. }
    UNLOCK STEERING.
    SET SAS TO TRUE.
    FOR traceLine IN burnTrace { mLog(traceLine). }
    orbitSummary().
    IF appliedDv >= dvCap {
        mLogWarn("Circularize: hit dV cap (" + ROUND(dvCap, 0)
            + "m/s) before target — check ascent profile.").
    }
    mLog("STATS ascent circularize result PeKm="
        + ROUND(SHIP:PERIAPSIS / 1000, 2)
        + " ApKm=" + ROUND(SHIP:APOAPSIS / 1000, 2)
        + " ecc=" + ROUND(SHIP:ORBIT:ECCENTRICITY, 4)
        + " inc=" + ROUND(SHIP:ORBIT:INCLINATION, 2)
        + " appliedDv=" + ROUND(appliedDv, 1)
        + " cutoff=" + control["REASON"]
        + " pilotThrottle=" + SHIP:CONTROL:PILOTMAINTHROTTLE).
    IF kerbinLaunch AND control["REASON"] <> "parking-periapsis"
            AND control["REASON"] <> "velocity-captured" { RETURN FALSE. }
    IF ABORT OR NOT (SHIP:PERIAPSIS >= PARKING_ALT * 0.9) { RETURN FALSE. }
    IF mode = "node" {
        IF NOT launchParkingMatches(plan) OR SHIP:PERIAPSIS <= SHIP:BODY:ATM:HEIGHT
                OR SHIP:APOAPSIS >= PARKING_ALT*1.10 { RETURN FALSE. }
        LOCAL nd IS plan["NODE"].
        REMOVE nd.
        WAIT 0.02.
        IF HASNODE { RETURN FALSE. }
    }
    RETURN TRUE.
}
