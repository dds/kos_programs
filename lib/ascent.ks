// ============================================================
// ascent.ks  —  Airless-body ascent + ascent staging  (0:/lib/ascent.ks)
//
// Lifts off any airless body (Mun, Minmus, …) on our own guidance
// and circularizes into the configured PARKING_ALT / LAUNCH_AZIMUTH
// WITHOUT a maneuver node — so the LAUNCH band no longer has to load
// the maneuver/maneuver_plan executor just to park after ascent.
// Atmospheric (Kerbin) ascent still uses MechJeb in launch.ks; the
// auto-staging machinery lives here because it is shared by both.
//
// Reads ascent config (PARKING_ALT, LAUNCH_INCLINATION,
// LAUNCH_AZIMUTH, LAUNCH_SOLID_STAGE_FRAC, ASCENT_STAGED,
// RECOVERY_PE) owned by launch.ks — both libs are always co-loaded
// in the LAUNCH band.
// ============================================================

LOCAL _stagingArmed IS FALSE.
LOCAL _noThrustStages IS 0.
LOCAL _solidStageNumber IS -1.
LOCAL _solidStagePeak IS 0.
LOCAL _ascentStageReason IS "".
LOCAL _ascentStageSolidFrac IS -1.

LOCAL FUNCTION _ascentStopThrottle {
    PARAMETER releaseLock IS TRUE.
    RETURN thrustCutoffOk(releaseLock).
}

LOCAL FUNCTION _ascentOnSurface {
    RETURN SHIP:STATUS = "PRELAUNCH"
        OR SHIP:STATUS = "LANDED"
        OR SHIP:STATUS = "SPLASHED".
}

LOCAL FUNCTION _launchSolidStageFrac {
    LOCAL frac IS LAUNCH_SOLID_STAGE_FRAC.
    IF frac > 1 { SET frac TO frac / 100. }
    RETURN MAX(0, MIN(1, frac)).
}

// One cheap state read per tick for the ascent watcher's WHEN
// condition (was five) — also a mitigation candidate for the
// mainline starvation seen during MJ's coast (ANTS stall).
GLOBAL FUNCTION bootLibAscentWatchPhase {
    LOCAL ph IS stateGet("phase", "").
    RETURN ph = "LAUNCH" OR ph = "FAIR" OR ph = "ANTS"
        OR ph = "PARK" OR ph = "SUBORBIT".
}

GLOBAL FUNCTION ascentStageAttemptPending {
    IF NOT _stagingArmed { RETURN FALSE. }
    IF STAGE:NUMBER <= MAX(0,LAUNCH_STAGE_LIMIT) { RETURN FALSE. }
    IF _noThrustStages >= 2 { RETURN FALSE. }
    IF NOT SHIP:BODY:ATM:EXISTS { RETURN bootLibAscentWatchPhase(). }
    IF NOT ADDONS:MJ:AVAILABLE { RETURN FALSE. }
    IF NOT ADDONS:MJ:ASCENT:ENABLED
            AND NOT bootLibAscentWatchPhase() { RETURN FALSE. }
    RETURN TRUE.
}

GLOBAL FUNCTION ascentRunPostStageHook {
    LOCAL postStageHook IS stateGet("post_stage_hook", ""):TRIM.
    IF postStageHook <> "" {
        IF EXISTS(postStageHook) {
            mLog("Running post-stage hook: " + postStageHook + ".").
            RUNPATH(postStageHook).
        } ELSE {
            mLogWarn("Post-stage hook not found: " + postStageHook + ".").
        }
    }
}

GLOBAL FUNCTION ascentNeedsStage {
    SET _ascentStageReason TO "".
    SET _ascentStageSolidFrac TO -1.

    LOCAL stageNum IS STAGE:NUMBER.
    IF stageNum <> _solidStageNumber {
        SET _solidStageNumber TO stageNum.
        SET _solidStagePeak TO 0.
    }

    LOCAL solidStageFrac IS _launchSolidStageFrac().
    IF solidStageFrac > 0 {
        LOCAL solidFuel IS STAGE:SOLIDFUEL.
        IF solidFuel > _solidStagePeak {
            SET _solidStagePeak TO solidFuel.
        }
        IF _solidStagePeak > 0 {
            SET _ascentStageSolidFrac TO solidFuel / _solidStagePeak.
            IF solidFuel <= _solidStagePeak * solidStageFrac {
                SET _ascentStageReason TO "solid-fuel-low".
                RETURN TRUE.
            }
        }
    }

    LOCAL engs IS LIST().
    LIST ENGINES IN engs.
    FOR eng IN engs {
        IF eng:FLAMEOUT {
            SET _ascentStageReason TO "flameout".
            RETURN TRUE.
        }
    }
    IF SHIP:MAXTHRUST = 0 {
        SET _ascentStageReason TO "no-max-thrust".
        RETURN TRUE.
    }
    RETURN FALSE.
}

GLOBAL FUNCTION armAscentStaging {
    IF _stagingArmed { RETURN. }
    SET _stagingArmed TO TRUE.

    WHEN ascentNeedsStage() THEN {
        LOCAL ph IS stateGet("phase","").
        IF ph = "DONE" OR ph = "ABORT" { RETURN. }
        // Null-safety order matters — flight-found: an
        // out-of-fuel final staging during PARK was followed by
        // 'object reference not set' (MJ suffixes can throw once
        // the unit's stage is gone) and, with no engines left,
        // needs-stage stays true forever and would machine-gun
        // STAGE through chute/decoupler stages.
        IF STAGE:NUMBER <= MAX(0,LAUNCH_STAGE_LIMIT) { RETURN. }
        // Allow staging during any ascent phase even if MJ2 dropped
        // out mid-circularization (e.g. methane booster may burn past
        // the gravity turn all the way to near-orbit; MJ2 disables
        // itself when it detects no thrust, but we still need to
        // separate the spent stage and ignite the upper stage).
        IF NOT bootLibAscentWatchPhase() { RETURN. }
        IF _noThrustStages >= 2 {
            mLogError("Two stagings without thrust — no engines"
                + " left; disarming ascent staging.").
            RETURN.
        }
        LOCAL reason IS _ascentStageReason.
        IF reason = "" { SET reason TO "needs-stage". }
        LOCAL solidDetail IS "".
        IF _ascentStageSolidFrac >= 0 {
            SET solidDetail TO " solid="
                + ROUND(_ascentStageSolidFrac * 100, 1) + "%".
        }
        mLog("Ascent auto-stage (" + reason + solidDetail + ") at alt="
            + ROUND(SHIP:ALTITUDE/1000,1) + "km.").
        HUDTEXT("Staging!", 2, 2, 14, YELLOW, FALSE).
        STAGE.
        SET _solidStageNumber TO -1.
        SET _solidStagePeak TO 0.
        SET _ascentStageReason TO "".
        SET _ascentStageSolidFrac TO -1.
        WAIT 0.5.
        IF SHIP:MAXTHRUST > 0 {
            SET _noThrustStages TO 0.
            // MJ2 may have disabled itself when the booster flamed
            // out — re-enable so it finishes the circularization with
            // the freshly-ignited upper stage.
            IF SHIP:BODY:ATM:EXISTS AND bootLibAscentWatchPhase() {
                IF ADDONS:MJ:AVAILABLE AND NOT ADDONS:MJ:ASCENT:ENABLED {
                    SET ADDONS:MJ:ASCENT:ENABLED TO TRUE.
                    mLog("MJ2 ascent re-enabled after mid-circ staging.").
                }
            }
        } ELSE {
            SET _noThrustStages TO _noThrustStages + 1.
        }
        PRESERVE.
    }

    IF SHIP:BODY:ATM:EXISTS AND RECOVERY_PE >= 0 {
        WHEN SHIP:PERIAPSIS >= RECOVERY_PE
                AND ADDONS:MJ:AVAILABLE AND ADDONS:MJ:ASCENT:ENABLED THEN {
            mLog("Recovery staging: Pe=" + ROUND(SHIP:PERIAPSIS/1000,1) + "km, ejecting stage.").
            HUDTEXT("Recovery staging!", 3, 2, 14, YELLOW, FALSE).
            SET ADDONS:MJ:ASCENT:ENABLED TO FALSE.
            LOCK THROTTLE TO 0.
            WAIT 0.3.
            STAGE.
            WAIT 0.5.
            mLog("Ascent complete post-staging, raising Pe now.").
            LOCK STEERING TO SHIP:PROGRADE.
            LOCK THROTTLE TO 1.
            WAIT UNTIL SHIP:PERIAPSIS >= PARKING_ALT * 0.95.
            _ascentStopThrottle().
            UNLOCK STEERING.
            SET SAS TO TRUE.
            orbitSummary().
            stateSet("phase", "PARK").
        }
    }

    mLog("Ascent staging armed.").
}

// ── Airless ascent guidance ─────────────────────────────────

LOCAL FUNCTION _vacuumTargetOrbitalVelocity {
    LOCAL targetRadius IS SHIP:BODY:RADIUS + PARKING_ALT.
    RETURN SQRT(SHIP:BODY:MU / targetRadius).
}

LOCAL FUNCTION _vacuumAscentPitch {
    PARAMETER targetVel.
    LOCAL speedFrac IS SHIP:VELOCITY:ORBIT:MAG / MAX(1, targetVel).
    SET speedFrac TO MAX(0, MIN(1, speedFrac)).

    // Pitch toward the horizon faster than a linear program (squared
    // falloff) so horizontal velocity — and periapsis — build during
    // the climb, instead of cutting off steep with a deep-negative Pe
    // and an expensive circularization. The floors below still
    // guarantee we keep gaining altitude over terrain.
    LOCAL pitch IS 90 * (1 - speedFrac)^2.
    IF SHIP:VERTICALSPEED < 10 AND SHIP:APOAPSIS < PARKING_ALT * 0.95 {
        SET pitch TO MAX(pitch, 20).
    }
    IF SHIP:VERTICALSPEED < 0 AND SHIP:APOAPSIS < PARKING_ALT {
        SET pitch TO MAX(pitch, 45).
    }
    RETURN MAX(0, MIN(90, pitch)).
}

LOCAL FUNCTION _logVacuumAscentTelemetry {
    PARAMETER pitchAngle.
    PARAMETER trace.
    LOCAL acceleration IS SHIP:AVAILABLETHRUST/MAX(0.01,SHIP:MASS).
    LOCAL localGravity IS SHIP:BODY:MU/MAX(1,(SHIP:BODY:RADIUS+SHIP:ALTITUDE)^2).
    LOCAL row IS "radar="
        + ROUND(ALT:RADAR, 0) + "m Ap="
        + ROUND(SHIP:APOAPSIS / 1000, 2) + "km pitch="
        + ROUND(pitchAngle, 1) + "deg vOrb="
        + ROUND(SHIP:VELOCITY:ORBIT:MAG, 1) + "m/s vs=" + ROUND(SHIP:VERTICALSPEED,1)
        + " stage=" + STAGE:NUMBER + " massT=" + ROUND(SHIP:MASS,3)
        + " acc=" + ROUND(acceleration,2) + " twr=" + ROUND(acceleration/MAX(0.01,localGravity),2)
        + " remainingVacDv=" + ROUND(SHIP:DELTAV:VACUUM,1).
    mLog("Vacuum ascent: " + row).
    // Buffer one observation per stage; persist only after physical cutoff.
    IF acceleration > 0 AND STAGE:NUMBER <> trace["STAGE"] {
        trace["ROWS"]:ADD("STATS ascent stage " + row).
        SET trace["STAGE"] TO STAGE:NUMBER.
    }
}

// Compass heading to reach LAUNCH_INCLINATION from the launch
// latitude (standard launch-azimuth identity sin(az)=cos(i)/cos(lat),
// az measured from north). Negative inclinations select the southbound
// crossing, as in the atmospheric ascent. Inclinations outside the launch
// latitude's reachable range use the nearest east/west plane and
// finish with an orbital plane change. Body rotation is ignored
// (negligible on Mun/Minmus).
LOCAL FUNCTION _ascentAzimuth {
    LOCAL phi IS ABS(SHIP:LATITUDE).
    LOCAL denom IS COS(phi).
    IF denom < 0.0001 { RETURN 90. }
    LOCAL ratio IS COS(ABS(LAUNCH_INCLINATION)) / denom.
    IF ratio >= 1 { RETURN 90. }
    IF ratio <= -1 { RETURN 270. }
    LOCAL azimuth_ IS ARCSIN(ratio).
    IF LAUNCH_INCLINATION < 0 { SET azimuth_ TO 180 - azimuth_. }
    RETURN MOD(azimuth_ + 360, 360).
}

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
    LOCAL alarmId IS maneuverEnsureBurnAlarm(igniteUt,dv,"Ascent circularize").
    mLog("STATS ascent circularize wait mode=direct ignitionUt=" + ROUND(igniteUt,1)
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
    UNTIL TIME:SECONDS >= igniteUt OR ABORT OR SHIP:PERIAPSIS >= targetPe {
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
    RETURN NOT ABORT.
}

// Circularize at apoapsis with a direct burn — no maneuver node, no
// executeManeuver. Steers the horizontal circularization vector (NOT
// live prograde) centered on apoapsis, and terminates when periapsis
// reaches PARKING_ALT, with an integrated-dV cap as a runaway guard.
// Auto-staging is handled by the armAscentStaging WHEN already armed.
LOCAL FUNCTION _ascentCircularize {
    LOCAL mu IS SHIP:BODY:MU.
    LOCAL bodyR IS SHIP:BODY:RADIUS.
    LOCAL targetPe IS PARKING_ALT * 0.99.

    LOCAL rAp IS bodyR + SHIP:APOAPSIS.
    LOCAL vApCirc IS SQRT(mu / rAp).
    LOCAL vApNow IS SQRT(MAX(0, mu * (2 / rAp - 1 / SHIP:ORBIT:SEMIMAJORAXIS))).
    LOCAL dv IS MAX(0, vApCirc - vApNow).
    LOCAL acc0 IS SHIP:AVAILABLETHRUST / MAX(0.01, SHIP:MASS).
    LOCAL burnTime IS 0.
    IF acc0 > 0 { SET burnTime TO dv / acc0. }
    LOCAL lead IS MIN(burnTime / 2, MAX(0, ETA:APOAPSIS)).
    LOCAL igniteUt IS TIME:SECONDS + MAX(0, ETA:APOAPSIS - lead).
    LOCAL dvCap IS dv * 1.5 + 20.

    mLog("Circularize: dv=" + ROUND(dv, 1) + "m/s burnT="
        + ROUND(burnTime, 1) + "s lead=" + ROUND(lead, 1)
        + "s etaAp=" + ROUND(ETA:APOAPSIS, 0) + "s.").
    mLog("STATS ascent circularize plan dv=" + ROUND(dv, 1)
        + " ApKm=" + ROUND(SHIP:APOAPSIS / 1000, 2)
        + " PeKm=" + ROUND(SHIP:PERIAPSIS / 1000, 2)
        + " targetPeKm=" + ROUND(targetPe / 1000, 2)
        + " mode=direct ignitionUt=" + ROUND(igniteUt,1)
        + " burnT=" + ROUND(burnTime,2) + " acc=" + ROUND(acc0,2)
        + " stage=" + STAGE:NUMBER + " remainingVacDv=" + ROUND(SHIP:DELTAV:VACUUM,1)).

    SAS OFF.
    LOCK STEERING TO _circBurnVec().
    IF NOT _ascentWaitForCircularize(igniteUt,dv,targetPe) {
        _ascentStopThrottle().
        UNLOCK STEERING.
        RETURN FALSE.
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
        SET appliedDv TO appliedDv
            + (SHIP:AVAILABLETHRUST / MAX(0.01, SHIP:MASS)) * throt * (nowT - lastT).
        SET control["APPLIED_DV"] TO appliedDv.
        SET lastT TO nowT.
        IF remDv <= 0.3 {
            SET control["REASON"] TO "velocity-captured".
            BREAK.
        }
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
    IF NOT _ascentStopThrottle() { RETURN FALSE. }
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
    RETURN NOT ABORT AND SHIP:PERIAPSIS >= PARKING_ALT * 0.9.
}

// Full airless ascent: liftoff (or resume), gravity-program climb to
// apoapsis = PARKING_ALT, then self-circularize. Returns TRUE only on
// a confirmed parking orbit. Caller (launch.ks) advances the phase.
GLOBAL FUNCTION ascentAirlessToOrbit {
    IF SHIP:BODY:ATM:EXISTS {
        mLogError("ascentAirlessToOrbit called on an atmospheric body; refusing.").
        RETURN FALSE.
    }

    SET SAS TO FALSE.
    LOCAL clearAlt IS 150.
    LOCAL targetVel IS _vacuumTargetOrbitalVelocity().
    LOCAL nextTelemetry IS TIME:SECONDS.
    LOCAL ascentTrace IS LEXICON("STAGE",-999,"ROWS",LIST()).
    LOCAL ascentAz IS _ascentAzimuth().
    LOCAL achInc IS MIN(180-ABS(SHIP:LATITUDE),
        MAX(ABS(LAUNCH_INCLINATION),ABS(SHIP:LATITUDE))).

    mLog("Vacuum ascent armed. Alt=" + ROUND(PARKING_ALT / 1000, 1)
        + "km targetInc=" + LAUNCH_INCLINATION
        + " lat=" + ROUND(SHIP:LATITUDE, 1)
        + " -> az=" + ROUND(ascentAz, 1)
        + " achInc=" + ROUND(achInc, 1)
        + " targetV=" + ROUND(targetVel, 1) + "m/s.").
    IF ABS(achInc-ABS(LAUNCH_INCLINATION)) > 0.5 {
        mLogWarn("Ascent: target inc " + ROUND(ABS(LAUNCH_INCLINATION), 1)
            + " unreachable from latitude " + ROUND(SHIP:LATITUDE, 1)
            + "; flying heading " + ROUND(ascentAz,1) + " for inc " + ROUND(achInc,1)
            + ". Orbital plane correction required.").
    }

    IF NOT _ascentOnSurface() {
        mLogWarn("Vacuum LAUNCH entered while already " + SHIP:STATUS
            + "; resuming ascent guidance.").
        IF stateGetNum("launch_time", 0) = 0 {
            stateSet("launch_time", TIME:SECONDS).
        }
        armAscentStaging().
    } ELSE {
        stateSet("launch_site_lat", SHIP:GEOPOSITION:LAT).
        stateSet("launch_site_lng", SHIP:GEOPOSITION:LNG).
        stateSet("launch_vs_nonpos_logged", "false").

        LOCK THROTTLE TO 0.
        LOCK STEERING TO SHIP:UP:VECTOR.
        IF NOT launchWaitForLiftoff() { RETURN FALSE. }
        SET ascentAz TO _ascentAzimuth().

        IF ASCENT_STAGED {
            STAGE.
            LOCK THROTTLE TO 1.0.
            stateSet("launch_time", TIME:SECONDS).
            mLog("Vacuum launch — STAGE fired.").
            WAIT 0.5.
            ascentRunPostStageHook().
        }
        IF NOT ASCENT_STAGED {
            LOCK THROTTLE TO 1.0.
            stateSet("launch_time", TIME:SECONDS).
        }
        mLog("STATS launch liftoff ut=" + stateGetNum("launch_time", 0)
            + " plannedUt=" + stateGetNum("prelaunch_plane_ut", 0)
            + " inc=" + LAUNCH_INCLINATION + " az=" + ascentAz).
        stateRemove("launch_window").
        HUDTEXT("Launch!", 3, 2, 18, YELLOW, FALSE).
        armAscentStaging().
    }

    LOCK STEERING TO SHIP:UP:VECTOR.
    LOCK THROTTLE TO 1.0.
    mLog("Vacuum ascent clearing terrain to " + clearAlt + "m AGL.").
    UNTIL ALT:RADAR > clearAlt OR SHIP:APOAPSIS >= PARKING_ALT OR ABORT {
        IF TIME:SECONDS >= nextTelemetry {
            _logVacuumAscentTelemetry(90,ascentTrace).
            SET nextTelemetry TO TIME:SECONDS + 5.
        }
        WAIT 0.1.
    }

    LOCAL currentPitch IS 90.
    UNTIL SHIP:APOAPSIS >= PARKING_ALT OR ABORT {
        SET currentPitch TO _vacuumAscentPitch(targetVel).
        LOCK STEERING TO HEADING(ascentAz, currentPitch).
        IF TIME:SECONDS >= nextTelemetry {
            _logVacuumAscentTelemetry(currentPitch,ascentTrace).
            SET nextTelemetry TO TIME:SECONDS + 5.
        }
        WAIT 0.1.
    }

    IF NOT _ascentStopThrottle(FALSE) { RETURN FALSE. }
    FOR row IN ascentTrace["ROWS"] { mLog(row). }
    IF ABORT {
        mLogWarn("Vacuum ascent aborted; holding launch phase.").
        UNLOCK THROTTLE.
        RETURN FALSE.
    }

    mLog("Vacuum ascent cutoff: Ap="
        + ROUND(SHIP:APOAPSIS / 1000, 2) + "km, circularizing.").
    HUDTEXT("Vacuum ascent cutoff", 3, 2, 15, GREEN, FALSE).

    RETURN _ascentCircularize().
}
