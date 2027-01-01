// Shared admission and route persistence for the surface menu and hop commands.
// Flight control and post-hop review run in the HOP band.
@LAZYGLOBAL OFF.

// --- Config defaults owned by this file ---
GLOBAL HOP_TARGET_LAT IS 0.
GLOBAL HOP_TARGET_LNG IS 0.
GLOBAL HOP_TOLERANCE IS 750.
GLOBAL HOP_PITCH IS 45.
GLOBAL HOP_MAX_BURN_SECONDS IS 90.
GLOBAL HOP_MAX_AP_KM IS 5.
GLOBAL HOP_TWR IS 2.5.
GLOBAL HOP_MIN_THRUST_LIMIT IS 1.

GLOBAL HOP_RETURN_RESERVE_DV IS 700.
GLOBAL HOP_LANDING_RESERVE_DV IS 180.
// A positive floor opts in to the mission's light and radio checks as well.
GLOBAL HOP_MIN_EC IS 0.

GLOBAL FUNCTION hopConditionsOk {
    PARAMETER site.
    IF HOP_MIN_EC = 0 { RETURN TRUE. }
    LOCAL charge IS shipPowerFraction(0).
    IF NOT (charge >= HOP_MIN_EC AND HOP_MIN_EC > 0 AND charge <= 1) {
        mLogError("HOP held: battery "+ROUND(100*charge,1)+"% needs "+ROUND(100*HOP_MIN_EC,1)+"%.").
        RETURN FALSE.
    }
    LOCAL place IS "departure".
    LOCAL nowUt IS TIME:SECONDS.
    LOCAL view IS landingLightAt(SHIP:LATITUDE,SHIP:LONGITUDE,nowUt).
    IF view["OK"] {
        // Sample forward from launch, including the expected landing window.
        SET place TO "destination".
        SET view TO landingLightWindow(site[0],site[1],nowUt+MAX(60,LANDING_LIGHT_TIME_MARGIN)).
    }
    IF NOT view["OK"] {
        mLogError("HOP held: "+place+" "+view["REASON"]+" Sun="+ROUND(view["SUN"],1)
            +" Kerbin="+ROUND(view["KERBIN"],1)+" deg.").
        RETURN FALSE.
    }
    RETURN TRUE.
}

GLOBAL FUNCTION hopRouteRestoreSettings {
    RETURN LEXICON("SEQUENCE",SEQUENCE,"TARGET_LAT",TARGET_LAT,"TARGET_LNG",TARGET_LNG,
        "TARGET_LOCK",TARGET_LOCK,"TARGET_WAYPOINT",TARGET_WAYPOINT,"HOP_TOLERANCE",HOP_TOLERANCE,
        "LANDING_USE_WAYPOINTS",LANDING_USE_WAYPOINTS,"LANDING_FLEXIBLE_SITE",LANDING_FLEXIBLE_SITE,
        "LANDING_ECONOMY_BRAKE",LANDING_ECONOMY_BRAKE,"LANDING_STAGE_BRAKE_CREDIT",LANDING_STAGE_BRAKE_CREDIT,
        "LANDING_POWERED_LEAD",LANDING_POWERED_LEAD,"LANDING_STAGE_DISCARD_HSPEED",LANDING_STAGE_DISCARD_HSPEED,
        "RELOAD_AFTER_LAND_ASSIST",RELOAD_AFTER_LAND_ASSIST).
}

GLOBAL FUNCTION hopCeilingM {
    IF HOP_MAX_AP_KM > 1000 { RETURN HOP_MAX_AP_KM. }
    RETURN HOP_MAX_AP_KM*1000.
}

// Older manual routes saved this default pair. Extend only new long legs,
// without rewriting the saved settings used by the shorter legs.
GLOBAL FUNCTION hopLongDefaults {
    RETURN SHIP:BODY:NAME = "Minmus" AND HOP_MAX_AP_KM = 6.5
        AND HOP_MAX_BURN_SECONDS = 90 AND NOT stateGet("hop_route_automatic",FALSE).
}

// Keep the flat model inside 0.4 radians. Beyond that, Minmus gets a
// separate rotating-body solve with its own peak and duration checks.
GLOBAL FUNCTION hopRangeLimitM {
    LOCAL radiusM IS SHIP:BODY:RADIUS.
    LOCAL maxRange IS 0.4*radiusM.
    IF hopLongDefaults() { RETURN 50000. }
    IF SHIP:BODY:NAME = "Minmus" AND hopCeilingM() > 6500 { SET maxRange TO 50000. }
    RETURN MAX(radiusM/4,MIN(maxRange,4*0.95*hopCeilingM())).
}

GLOBAL FUNCTION hopRouteRangeOk {
    PARAMETER distance.
    LOCAL limitM IS hopRangeLimitM().
    IF distance >= 0 AND distance <= limitM { RETURN TRUE. }
    mLogError("STATS hop held reason=range distanceM="+ROUND(distance,1)
        +" limitM="+ROUND(limitM,1)+" ceilingM="+hopCeilingM()).
    RETURN FALSE.
}

// A newly requested site inside the skip radius would only reboot back to
// review. Reject it before writing an index, waypoint or mission override.
GLOBAL FUNCTION hopNewSiteOk {
    PARAMETER site.
    PARAMETER toleranceM.
    LOCAL distance IS geoDistance(SHIP:LATITUDE,SHIP:LONGITUDE,site[0],site[1]).
    IF distance > toleranceM { RETURN TRUE. }
    mLogWarn("HOP held: site "+ROUND(site[0],6)+","+ROUND(site[1],6)
        +" is "+ROUND(distance,1)+" m away (tolerance "+toleranceM+" m). Route unchanged.").
    PRINT "Activate navigation on a different waypoint or use cmd/hop.ks with latitude and longitude.".
    RETURN FALSE.
}

GLOBAL FUNCTION hopRouteBudget {
    PARAMETER distance.
    LOCAL gravAcc IS SHIP:BODY:MU/SHIP:BODY:RADIUS^2.
    LOCAL launchDv IS SQRT(MAX(0,gravAcc*distance)/MAX(0.1,SIN(2*HOP_PITCH))).
    RETURN HOP_RETURN_RESERVE_DV+HOP_LANDING_RESERVE_DV+3*launchDv.
}

GLOBAL FUNCTION hopRouteFuelOk {
    PARAMETER distance.
    PARAMETER modeledLaunchDv IS 0.
    LOCAL needed IS MAX(hopRouteBudget(distance),
        HOP_RETURN_RESERVE_DV+HOP_LANDING_RESERVE_DV+3*modeledLaunchDv).
    LOCAL stageNeeded IS needed-HOP_RETURN_RESERVE_DV+SURFACE_RETURN_MIN_DV.
    LOCAL available IS SHIP:DELTAV:VACUUM.
    LOCAL stageDv IS STAGE:DELTAV:VACUUM.
    IF available >= needed AND stageDv >= stageNeeded { RETURN TRUE. }
    LOCAL reason IS "vessel-fuel".
    IF available >= needed { SET reason TO "stage-fuel". }
    mLogError("STATS hop held reason="+reason+" distanceM="+ROUND(distance,1)
        +" vesselDv="+ROUND(available,1)+"/"+ROUND(needed,1)
        +" stageDv="+ROUND(stageDv,1)+"/"+ROUND(stageNeeded,1)
        +" returnReserve="+HOP_RETURN_RESERVE_DV).
    RETURN FALSE.
}

GLOBAL FUNCTION hopSiteSlopeOk {
    PARAMETER site.
    LOCAL grade IS landingTerrainGrade(site[0],site[1],20).
    IF grade >= 0 AND grade <= TAN(LANDING_TERRAIN_MAX_SLOPE) { RETURN TRUE. }
    IF grade >= 0 {
        PRINT "Hop slope "+ROUND(ARCTAN2(grade,1),2)+" deg exceeds "+LANDING_TERRAIN_MAX_SLOPE+" deg.".
    } ELSE { PRINT "Hop destination terrain unknown.". }
    PRINT "With a waypoint selected, search nearby with RUNPATH("+CHAR(34)+"0:/cmd/hop.ks"+CHAR(34)+",1000).".
    RETURN FALSE.
}

GLOBAL FUNCTION hopDestinationAllowed {
    PARAMETER site.
    IF ABS(site[0]) > 90 OR ABS(site[1]) > 180 { RETURN FALSE. }
    IF NOT vesselLandingPrepareRoles() {
        PRINT "Hop held. Check landing and return stage roles.".
        RETURN FALSE.
    }
    LOCAL distance IS geoDistance(SHIP:LATITUDE,SHIP:LONGITUDE,site[0],site[1]).
    IF NOT hopRouteRangeOk(distance) OR NOT hopRouteFuelOk(distance) { RETURN FALSE. }
    RETURN hopSiteSlopeOk(site) AND hopConditionsOk(site).
}

// The command and surface menu validate before committing the same route.
// A positive visit requests a fresh science session after settled touchdown.
GLOBAL FUNCTION hopArmRoute {
    PARAMETER sites.
    PARAMETER toleranceM.
    PARAMETER maxBurnSeconds.
    PARAMETER hopTwr.
    PARAMETER scienceVisit.
    PARAMETER previousReserve.
    LOCAL restore IS hopRouteRestoreSettings().
    SET restore["HOP_RETURN_RESERVE_DV"] TO previousReserve.
    stateSet("hop_science_visit",scienceVisit).
    stateSet("hop_route_restore",restore).
    stateSet("hop_route_sites",sites).
    stateSet("hop_route_index",0).
    stateRemove("hop_route_pending").
    stateSet("hop_route_body",SHIP:BODY:NAME).
    stateSet("hop_route_active",TRUE).
    stateSet("hop_route_automatic",FALSE).
    stateRemove("hop_site_dwell").
    stateSet("hop_inflight",FALSE).
    missionOverrideUpdate(LEXICON("SEQUENCE",LIST("HOP","LAND_ASSIST","HOP_REVIEW"),
        "HOP_TARGET_LAT",sites[0][0],"HOP_TARGET_LNG",sites[0][1],"HOP_TOLERANCE",toleranceM,
        "HOP_PITCH",HOP_PITCH,"HOP_MAX_BURN_SECONDS",maxBurnSeconds,"HOP_MAX_AP_KM",HOP_MAX_AP_KM,
        "HOP_TWR",hopTwr,"HOP_RETURN_RESERVE_DV",HOP_RETURN_RESERVE_DV)).
    stateSaveReloadState("HOP_ROUTE_ARMED","HOP","HOP").
}
