// Airless climb. Both launch paths share launch_circ and launch_core.
LOCAL FUNCTION _ascentOnSurface {
    RETURN SHIP:STATUS = "PRELAUNCH"
        OR SHIP:STATUS = "LANDED"
        OR SHIP:STATUS = "SPLASHED".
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

// Full airless ascent: liftoff (or resume), gravity-program climb to
// apoapsis = PARKING_ALT, then self-circularize. Returns TRUE only on
// a confirmed parking orbit. Caller (launch_core.ks) advances the phase.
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
            IF NOT thrustCutoffOk(FALSE) { UNLOCK STEERING. RETURN FALSE. }
            STAGE.
            WAIT 0.1.
        }
        IF NOT surfaceLaunchLimits() OR VANG(SHIP:FACING:FOREVECTOR,SHIP:UP:VECTOR) >= 12 {
            thrustCutoffOk(). UNLOCK STEERING.
            mLogError("Vacuum liftoff held. Check tilt, idle controls and active engine limits.").
            yieldToPrompt(). RETURN FALSE.
        }
        LOCAL watch IS surfaceLaunchWatch().
        LOCK THROTTLE TO surfaceLaunchThrottle(1,watch).
        stateSet("launch_time", TIME:SECONDS).
        IF ASCENT_STAGED {
            mLog("Vacuum launch — STAGE fired.").
            WAIT 0.5.
            ascentRunPostStageHook().
        }
        // Preserve the existing spent-stage handoff on the surface.
        armAscentStaging().
        UNTIL NOT _ascentOnSurface() OR surfaceLaunchFailed(watch) { WAIT 0.02. }
        IF watch["FAULT"] <> "" OR ABORT {
            disarmAscentStaging().
            thrustCutoffOk(). UNLOCK STEERING.
            mLogError("STATS ascent held reason="+watch["FAULT"]+" groundThrust="+watch["THRUST"]
                +" available="+SHIP:AVAILABLETHRUST).
            yieldToPrompt(). RETURN FALSE.
        }
        mLog("STATS launch liftoff ut=" + stateGetNum("launch_time", 0)
            + " plannedUt=" + stateGetNum("prelaunch_plane_ut", 0)
            + " inc=" + LAUNCH_INCLINATION + " az=" + ascentAz).
        stateRemove("launch_window").
        HUDTEXT("Launch!", 3, 2, 18, YELLOW, FALSE).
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

    IF NOT thrustCutoffOk(FALSE) { RETURN FALSE. }
    FOR row IN ascentTrace["ROWS"] { mLog(row). }
    IF ABORT {
        mLogWarn("Vacuum ascent aborted; holding launch phase.").
        UNLOCK THROTTLE.
        RETURN FALSE.
    }

    mLog("Vacuum ascent cutoff: Ap="
        + ROUND(SHIP:APOAPSIS / 1000, 2) + "km, circularizing.").
    HUDTEXT("Vacuum ascent cutoff", 3, 2, 15, GREEN, FALSE).

    RETURN ascentCircularize().
}
