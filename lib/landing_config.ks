// --- Config defaults owned by this file ---
GLOBAL LANDING_SKIP_TARGET_SEARCH IS 0.
GLOBAL RELOAD_AFTER_LAND_ASSIST IS 1.
GLOBAL RELOAD_AFTER_LAND IS 1.
GLOBAL TARGET_LAT IS 0.
GLOBAL TARGET_LNG IS 0.
GLOBAL TARGET_LOCK IS 0.
GLOBAL TARGET_WAYPOINT IS "".
GLOBAL LANDING_TARGET_REVIEW_REQUIRED IS 0.
// Flexible-site missions can ignore selected/named contract waypoints.
GLOBAL LANDING_USE_WAYPOINTS IS 1.
GLOBAL LANDING_SITE_SCAN_RADIUS IS 1500.
GLOBAL LANDING_SITE_SCAN_STEP IS 250.
GLOBAL LANDING_SITE_MAX_SLOPE IS 12.
GLOBAL LANDING_ASSIST_IMPACT_LIMIT IS 20000.
// Opt-in coupled deorbit/ignition range model. Vertical safety stays reserved.
GLOBAL LANDING_POWERED_LEAD IS 0.
// Minimum usable dV at modeled approach entry after braking and any release.
GLOBAL TARGET_DEORBIT_RESERVE_DV IS 0.
GLOBAL LANDING_ASSIST_CROSSTRACK_LIMIT IS 100000.
GLOBAL LANDING_APPROACH_MAX_TIME IS 120.
// Operator accepts a small negative Kerbin elevation for burn dispersions.
// Default 5-degree planning margin minus 7 degrees gives a -2-degree floor.
// This tolerance applies only to diversions, not orbital site planning.
GLOBAL LANDING_DIVERT_KERBIN_TOLERANCE IS 7.
// Once committed to descent, keep flying without a Kerbin link. The original
// orbital site selection still uses LANDING_REQUIRE_KERBIN and its margin.
GLOBAL LANDING_DIVERT_REQUIRE_KERBIN IS 0.
// One local candidate per guidance tick, with bounded search work/time.
// Emergency slope allowance is opt-in and used only after normal failure.
GLOBAL LANDING_DIVERT_SEARCH_RADIUS IS 1000.
GLOBAL LANDING_DIVERT_SEARCH_STEP IS 100.
GLOBAL LANDING_DIVERT_SEARCH_TIME IS 15.
GLOBAL LANDING_DIVERT_SEARCH_DESCENT IS 5.
GLOBAL LANDING_DIVERT_EMERGENCY_SLOPE IS 0.
GLOBAL LANDING_MIN_IPU IS 2000.
// Brake toward a downward flare entry rather than zero vertical speed.
// Fixed-site profiles retain geographic stopping gates; only flexible sites
// suppress them. Zero keeps the legacy vertical-arrest controller.
GLOBAL LANDING_ECONOMY_BRAKE IS 0.
// Opt-in bounded serial-stage fuel credit. Unknown fuel plans the entire
// stop on the weaker lander. Thrust geometry follows ECONOMY_BRAKE separately.
GLOBAL LANDING_STAGE_BRAKE_CREDIT IS 0.
// Economy may accept a newly checked footprint after velocity capture,
// avoiding an expensive late translation back to an obsolete stopping point.
GLOBAL LANDING_ECONOMY_TERMINAL_RETARGET IS 1.
// Opt-in fueled transfer-stage disposal during braking. Zero keeps fuel-first
// staging. Eligible stacks have one separation/lander-ignition slot and no
// additional propulsion below the lander. Keep a post-landing dV allowance.
GLOBAL LANDING_STAGE_DISCARD_HSPEED IS 0.
GLOBAL LANDING_STAGE_DISCARD_RESERVE_DV IS 700.
GLOBAL TOUCHDOWN_SPEED IS 2.
GLOBAL HIGH_DESCENT_SPEED IS 30.
GLOBAL HOVER_ALT IS 10.
GLOBAL UPRIGHT_ALT IS 3.
// Legacy profile symbols; coupled braking no longer reads these controls.
GLOBAL LANDING_HARD_BRAKE_UP_BIAS IS 0.2.
GLOBAL LANDING_HKILL_THROTTLE_MIN IS 0.15.
GLOBAL LANDING_HKILL_THROTTLE_MAX IS 0.7.
GLOBAL LANDING_FINAL_HOVER_ALT IS 15.
GLOBAL LANDING_FINAL_HOVER_VSPEED IS 0.2.
GLOBAL LANDING_FINAL_HOVER_HSPEED IS 0.3.
GLOBAL LANDING_TARGET_REFINE_HSPEED IS 1.
GLOBAL LANDING_TARGET_REFINE_ACCEPT_TIME IS 10.
GLOBAL LANDING_TARGET_REFINE_ACCEPT_HSPEED IS 5.5.
GLOBAL LANDING_TARGET_REFINE_RETRO_RESPONSE IS 8.
GLOBAL LANDING_TARGET_REFINE_RETRO_WEIGHT IS 0.45.
GLOBAL LANDING_TARGET_REFINE_IMPACT_SCALE IS 1200.
GLOBAL LANDING_TARGET_REFINE_IMPACT_WEIGHT IS 0.65.
GLOBAL LANDING_TARGET_REFINE_THR_MIN IS 0.2.
GLOBAL LANDING_TARGET_REFINE_THR_MAX IS 0.35.
GLOBAL LANDING_TARGET_REFINE_MAX_TIME IS 20.
GLOBAL LANDING_TARGET_REFINE_CLIMB_LIMIT IS 5.
GLOBAL LANDING_TARGET_REFINE_CLIMB_ARM_TIME IS 3.
GLOBAL LANDING_TARGET_REFINE_CLIMB_TIME IS 1.
GLOBAL LANDING_COAST_MCC_TRIGGER_DIST IS 30.
GLOBAL LANDING_COAST_MCC_ACCEPT_DIST IS 10.
GLOBAL LANDING_COAST_MCC_LEAD_DIST IS 3000.
GLOBAL LANDING_BRAKE_GATE_LEAD_DIST IS 100.
GLOBAL LANDING_BRAKE_UNDERSHOOT_BIAS IS 500.
GLOBAL LANDING_BRAKE_ALIGN_LEAD IS 20.
// Conservative ignition/flare budget; precision actuation shares it too.
// Economy main braking uses a full vector while reserving this flare budget.
// Reaction time covers control latency/rotation and separation + ignition.
GLOBAL LANDING_BRAKE_ACCEL_FRACTION IS 0.8.
GLOBAL LANDING_BRAKE_REACTION_TIME IS 3.
GLOBAL LANDING_BRAKE_RESPONSE_TIME IS 1.
// Aim slightly above the horizon so small tracking error does not repeatedly
// trip the unchanged engine-below-horizon cutoff. Bounded to 0-2 degrees.
GLOBAL LANDING_BRAKE_MIN_PITCH IS 1.
GLOBAL LANDING_BRAKE_CLEARANCE IS 100.
GLOBAL LANDING_COAST_MCC_MIN_BRAKE_ETA IS 60.
GLOBAL LANDING_COAST_MCC_THROTTLE_MIN IS 0.02.
GLOBAL LANDING_COAST_MCC_THROTTLE_MAX IS 0.0.
GLOBAL LANDING_COAST_MCC_PULSE_TIME IS 10.0.
GLOBAL LANDING_COAST_MCC_SETTLE_TIME IS 3.
GLOBAL LANDING_COAST_MCC_ALIGN_DEG IS 5.
GLOBAL LANDING_COAST_MCC_MAX_UP_DOT IS 0.1.
GLOBAL LANDING_COAST_MCC_CLIMB_LIMIT IS 5.
GLOBAL LANDING_HOVER_REFINE_LEAD_TIME IS 30.
GLOBAL LANDING_HOVER_REFINE_MAX_SPEED IS 4.
GLOBAL LANDING_HOVER_REFINE_SPEED_GAIN IS 0.05.
GLOBAL LANDING_HOVER_REFINE_TARGET_WEIGHT IS 2.5.
GLOBAL LANDING_HOVER_REFINE_ACCEPT_RADIUS IS 30.
GLOBAL LANDING_HOVER_REFINE_ACCEPT_HSPEED IS 1.75.
GLOBAL LANDING_HOVER_REFINE_SETTLE_RADIUS IS 5.
GLOBAL LANDING_HOVER_REFINE_SETTLE_HSPEED IS 0.3.
GLOBAL LANDING_HOVER_REFINE_ALT_GAIN IS 0.25.
GLOBAL LANDING_HOVER_REFINE_ALT_VSPEED IS 2.
// Bound the final low-altitude pause; accept a small miss once stabilized.
GLOBAL LANDING_HOVER_REFINE_MAX_TIME IS 30.
GLOBAL LANDING_TERRAIN_MAX_SLOPE IS 5.
GLOBAL LANDING_APPROACH_RESPONSE_TIME IS 5.
GLOBAL BURN_MARGIN IS 1.03.
GLOBAL TR_BRAKE_WINDOW IS 250.
GLOBAL TR_BRAKE_BIAS IS 0.35.
// Legacy profile symbols; replaced by LANDING_BRAKE_ACCEL_FRACTION.
GLOBAL LANDING_HORIZONTAL_ACCEL_VERTICAL_BUFFER IS 0.1.
GLOBAL LANDING_HORIZONTAL_ACCEL_FALLBACK_FRACTION IS 0.1.
GLOBAL CROSS_PID_KP IS 0.01.
GLOBAL CROSS_PID_KI IS 0.001.
GLOBAL CROSS_PID_KD IS 0.005.
GLOBAL CROSS_PID_MIN IS -30.
GLOBAL CROSS_PID_MAX IS 30.
GLOBAL TERMINAL_HSPEED IS 1.
GLOBAL TERMINAL_ALT IS 1000.
GLOBAL BRAKE_MARGIN IS 15.
GLOBAL APPROACH_RADIUS IS 750.
GLOBAL VERTICAL_RADIUS IS 60.
GLOBAL APPROACH_HSPEED IS 18.
GLOBAL LANDING_LOW_ALT_HSPEED IS 2.
GLOBAL VERTICAL_HSPEED IS 1.
GLOBAL MAX_APPROACH_SPEED IS 55.
GLOBAL APPROACH_SPEED_ALTITUDE_WINDOW IS 3000.
GLOBAL TERRAIN_VALIDATE IS TRUE.
GLOBAL TERRAIN_SAFE_ALT IS 6500.
GLOBAL TERRAIN_MIN_CLEARANCE IS 100.
GLOBAL TERRAIN_MAX_CRASH_DIST IS 500.
GLOBAL TERRAIN_MIN_DESCENT_ANGLE IS 40.
GLOBAL TERRAIN_CHECK_RADIUS IS 100.
GLOBAL TERRAIN_CHECK_STEP IS 20.
GLOBAL MAX_TILT IS 30.
GLOBAL GUIDANCE_ALT IS 5000.
GLOBAL GUIDANCE_CORRECTION_THRESHOLD IS 500.

// Shared landing config and target helpers.

// Both the orbital deorbit and a surface hop reboot into LANDING.
// Inspect actual local files after prefetch while still safe to wait.
GLOBAL FUNCTION ikeDescentCached {
    PARAMETER mid.
    LOCAL roots IS bootLibBandRoots("LANDING").
    missionAppendUnique(roots,missionTypeConditionalRoots("LANDING")).
    missionAppendUnique(roots,missionExtraLibs()).
    missionAppendUnique(roots,LIST("boot_lib","resume","rocket_craft","craft/Espoir","missions/Espoir/"+mid)).
    LOCAL libs IS LIST().
    LOCAL deps IS dependencyLibs().
    FOR ln IN roots { bootLibAppendResolved(libs,ln,deps). }
    FOR ln IN libs {
        LOCAL path_ IS bootLocalScriptPath(ln).
        IF path_ = "" OR bootLibArchiveOnly(ln) OR BOOT_SYNC_SKIPPED:CONTAINS(ln) OR OPEN(path_):SIZE <= 0 {
            mLogError("Ike descent cache incomplete ("+ln+"). Check free space and reboot with a link before launch or deorbit.").
            RETURN FALSE.
        }
    }
    mLogSummary("STATS ike descent cache="+libs:LENGTH+" free="+CORE:VOLUME:FREESPACE).
    RETURN TRUE.
}

GLOBAL FUNCTION landingApplyMissionConfig {
    // Mission config is already applied directly to the globals above.
    RETURN TRUE.
}

// Preparation completion is scoped to this flight, mission and body, not
// to a particular landing target. Waypoint selection belongs to deorbit.
GLOBAL FUNCTION landingOrbitContext {
    RETURN SHIP:BODY:NAME+":"+stateGet("mission_id","")+":"+stateGet("launch_time","").
}

GLOBAL FUNCTION landingResolveTarget {
    LOCAL result IS LEXICON("FOUND", FALSE, "LAT", 0, "LNG", 0, "SOURCE", "none").

    IF LANDING_USE_WAYPOINTS > 0 AND TARGET_WAYPOINT <> "" {
        LOCAL namedWp IS waypointNamed(TARGET_WAYPOINT).
        IF namedWp <> 0 {
            SET result["FOUND"] TO TRUE.
            SET result["LAT"] TO namedWp:GEOPOSITION:LAT.
            SET result["LNG"] TO namedWp:GEOPOSITION:LNG.
            SET result["SOURCE"] TO "waypoint:" + namedWp:NAME.
            RETURN result.
        }
        mLogWarn("Landing waypoint '" + TARGET_WAYPOINT
            + "' not found on " + SHIP:BODY:NAME + ".").
    }

    // An explicit lock makes 0 latitude / 0 longitude a valid site too.
    IF TARGET_LOCK {
        SET result["FOUND"] TO TRUE.
        SET result["LAT"] TO TARGET_LAT.
        SET result["LNG"] TO TARGET_LNG.
        SET result["SOURCE"] TO "locked config".
        RETURN result.
    }

    LOCAL selectedWp IS 0.
    IF LANDING_USE_WAYPOINTS > 0 { SET selectedWp TO selectedWaypoint(). }
    IF selectedWp <> 0 {
        SET result["FOUND"] TO TRUE.
        SET result["LAT"] TO selectedWp:GEOPOSITION:LAT.
        SET result["LNG"] TO selectedWp:GEOPOSITION:LNG.
        SET result["SOURCE"] TO "selected waypoint:" + selectedWp:NAME.
        RETURN result.
    }

    IF TARGET_LAT <> 0 OR TARGET_LNG <> 0 {
        SET result["FOUND"] TO TRUE.
        SET result["LAT"] TO TARGET_LAT.
        SET result["LNG"] TO TARGET_LNG.
        SET result["SOURCE"] TO "config".
        RETURN result.
    }

    RETURN result.
}

LOCAL FUNCTION _getImpactAimInfo {
    LOCAL landingTarget IS landingResolveTarget().
    IF NOT landingTarget["FOUND"] { RETURN LEXICON("FOUND", FALSE). }
    IF NOT ADDONS:TR:AVAILABLE { RETURN LEXICON("FOUND", FALSE). }
    ADDONS:TR:SETTARGET(LATLNG(landingTarget["LAT"], landingTarget["LNG"])).
    WAIT 0.5.
    IF NOT ADDONS:TR:HASIMPACT { RETURN LEXICON("FOUND", FALSE). }
    LOCAL impactPos IS ADDONS:TR:IMPACTPOS.
    LOCAL dist IS geoDistance(impactPos:LAT, impactPos:LNG,
        landingTarget["LAT"], landingTarget["LNG"]).
    LOCAL upVec IS SHIP:UP:VECTOR.
    LOCAL hVel IS SHIP:VELOCITY:SURFACE
        - VDOT(SHIP:VELOCITY:SURFACE, upVec) * upVec.
    IF hVel:MAG < 0.1 {
        RETURN LEXICON("FOUND", TRUE, "DIST", dist,
            "ALONG", 0, "CROSS", dist).
    }
    LOCAL travelDir IS VXCL(upVec, hVel):NORMALIZED.
    LOCAL targetVec IS LATLNG(landingTarget["LAT"], landingTarget["LNG"]):POSITION.
    LOCAL impactVec IS LATLNG(impactPos:LAT, impactPos:LNG):POSITION.
    LOCAL offset IS VXCL(upVec, impactVec - targetVec).
    LOCAL alongM IS VDOT(offset, travelDir).
    LOCAL crossVec IS offset - travelDir * alongM.
    RETURN LEXICON("FOUND", TRUE, "DIST", dist,
        "ALONG", alongM, "CROSS", crossVec:MAG).
}

GLOBAL FUNCTION landingFlyoverPe {
    LOCAL landingTarget IS landingResolveTarget().
    IF NOT landingTarget["FOUND"] { RETURN 0. }
    RETURN LATLNG(landingTarget["LAT"], landingTarget["LNG"]):TERRAINHEIGHT.
}

GLOBAL FUNCTION landingFlyoverDistance {
    LOCAL landingTarget IS landingResolveTarget().
    IF NOT landingTarget["FOUND"] { RETURN 999999. }
    LOCAL flyUt IS TIME:SECONDS + ETA:PERIAPSIS.
    LOCAL geo IS SHIP:BODY:GEOPOSITIONOF(POSITIONAT(SHIP, flyUt)).
    RETURN geoDistance(geo:LAT, geo:LNG,
        landingTarget["LAT"], landingTarget["LNG"]).
}

GLOBAL FUNCTION landingImpactWithinTolerance {
    IF SHIP:STATUS = "LANDED" OR SHIP:STATUS = "SPLASHED" { RETURN TRUE. }
    LOCAL impactInfo IS _getImpactAimInfo().
    RETURN impactInfo["FOUND"] AND impactInfo["DIST"] <= TARGET_TOLERANCE.
}

// A positive sea-level Pe can still intersect terrain. After a completed
// powered deorbit the ballistic footprint deliberately leads the site, so
// its distance is not the miss of the powered descent.
LOCAL FUNCTION _landingPoweredImpactCommitted {
    IF LANDING_POWERED_LEAD <= 0 OR SHIP:STATUS <> "ORBITING" OR SHIP:BODY:ATM:EXISTS
            OR stateGet("phase","") <> "LAND_ASSIST"
            OR stateGet("reload_reason","") <> "LAND_DEORBIT_COMPLETE"
            OR stateGet("reload_next_phase","") <> "LAND_ASSIST"
            OR stateGet("deorbit_burn_started","false") = "true"
            OR ABORT OR SHIP <> KUNIVERSE:ACTIVEVESSEL OR HASNODE { RETURN FALSE. }
    IF LANDING_TARGET_REVIEW_REQUIRED > 0 AND (TARGET_LOCK <= 0
            OR stateGet("landing_site_context","") <> landingOrbitContext()) { RETURN FALSE. }
    IF NOT ADDONS:TR:AVAILABLE OR NOT ADDONS:TR:ISVERTWOTWO OR NOT ADDONS:TR:HASIMPACT { RETURN FALSE. }
    LOCAL secondsLeft IS ADDONS:TR:TIMETILLIMPACT.
    IF NOT (secondsLeft > 0 AND secondsLeft < SHIP:ORBIT:PERIOD
            AND SHIP:PERIAPSIS <= landingFlyoverPe()+500) { RETURN FALSE. }
    mLogWarn("STATS land-assist-impact committed=powered-terrain Pe=" + ROUND(SHIP:PERIAPSIS,1)
        + " impactEta=" + ROUND(secondsLeft,1)).
    RETURN TRUE.
}

GLOBAL FUNCTION landingImpactAcceptableForAssist {
    LOCAL impactInfo IS _getImpactAimInfo().
    IF impactInfo["FOUND"] {
        mLog("STATS land-assist-impact dist="
            + ROUND(impactInfo["DIST"],0)
            + " along=" + ROUND(impactInfo["ALONG"],0)
            + " cross=" + ROUND(impactInfo["CROSS"],0)
            + " limit=" + ROUND(LANDING_ASSIST_IMPACT_LIMIT,0)
            + " crossLimit=" + ROUND(LANDING_ASSIST_CROSSTRACK_LIMIT,0)).
        IF impactInfo["DIST"] <= LANDING_ASSIST_IMPACT_LIMIT { RETURN TRUE. }
        IF _landingPoweredImpactCommitted() { RETURN TRUE. }
    }
    IF SHIP:PERIAPSIS > landingFlyoverPe() + 500 { RETURN FALSE. }
    IF impactInfo["FOUND"]
            AND impactInfo["ALONG"] > 0
            AND impactInfo["ALONG"] <= LANDING_ASSIST_IMPACT_LIMIT
            AND impactInfo["CROSS"] <= LANDING_ASSIST_CROSSTRACK_LIMIT {
        RETURN TRUE.
    }
    RETURN landingFlyoverDistance() <= LANDING_ASSIST_IMPACT_LIMIT.
}
