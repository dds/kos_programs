// Choose or replace a surveyed site before deorbit. No node or burn is created here.
// RUNPATH("0:/cmd/landsite.ks").  // selected waypoint
// RUNPATH("0:/cmd/landsite.ks",LEXICON("lat",12.3,"lng",45.6)).
// RUNPATH("0:/cmd/landsite.ks",1000).  // search within metres of the
// active waypoint, or the saved LAND_DEORBIT site if none is active here
@LAZYGLOBAL OFF.
PARAMETER opts IS LEXICON().

// Sample concentric rings on the sphere. Prefer the nearest qualifying
// ring, then the flattest sample on it. No dependency on SCANsat coverage.
LOCAL FUNCTION _landsiteNearby {
    PARAMETER lat.
    PARAMETER lng.
    PARAMETER radiusM.
    PARAMETER maxLat.
    LOCAL best IS LEXICON("FOUND",FALSE,"GRADE",1e30).
    LOCAL limit IS TAN(LANDING_TERRAIN_MAX_SLOPE).
    LOCAL distanceM IS 0.
    LOCAL samples IS 0.
    UNTIL ABORT OR HASNODE OR SHIP <> KUNIVERSE:ACTIVEVESSEL {
        LOCAL arc IS distanceM * 180 / (CONSTANT:PI * SHIP:BODY:RADIUS).
        LOCAL count IS MAX(8,CEILING(2*CONSTANT:PI*distanceM/MAX(30,radiusM/16))).
        IF distanceM = 0 { SET count TO 1. }
        LOCAL idx IS 0.
        UNTIL idx >= count OR ABORT OR HASNODE OR SHIP <> KUNIVERSE:ACTIVEVESSEL {
            LOCAL bearingDeg IS idx * 360 / count.
            LOCAL sampleLat IS lat.
            LOCAL sampleLng IS lng.
            IF distanceM > 0 {
                LOCAL northArc IS COS(bearingDeg)*SIN(arc).
                LOCAL eastArc IS SIN(bearingDeg)*SIN(arc).
                SET sampleLat TO ARCSIN(MAX(-1,MIN(1,SIN(lat)*COS(arc)+COS(lat)*northArc))).
                SET sampleLng TO lng+ARCTAN2(eastArc,COS(lat)*COS(arc)-SIN(lat)*northArc).
                IF sampleLng > 180 { SET sampleLng TO sampleLng-360. }
                IF sampleLng < -180 { SET sampleLng TO sampleLng+360. }
            }
            IF ABS(sampleLat) <= maxLat {
                LOCAL grade IS landingTerrainGrade(sampleLat,sampleLng,20).
                SET samples TO samples+1.
                IF grade >= 0 AND grade <= limit AND grade < best["GRADE"] {
                    SET best TO LEXICON("FOUND",TRUE,"LAT",sampleLat,"LNG",sampleLng,
                        "GRADE",grade,"DIST",distanceM).
                }
            }
            SET idx TO idx+1.
        }
        IF best["FOUND"] OR distanceM >= radiusM { BREAK. }
        // Start at 25 and 50 m even for a wide search. Bound work farther out.
        LOCAL stepM IS MIN(MAX(25,distanceM),MAX(50,radiusM/16)).
        SET distanceM TO MIN(radiusM,distanceM+stepM).
        WAIT 0.
    }
    SET best["SAMPLES"] TO samples.
    RETURN best.
}

LOCAL FUNCTION _cmdLandsite {
    LOCAL nearby IS opts:ISTYPE("Scalar").
    LOCAL coords IS LEXICON().
    IF nearby {
        IF NOT (opts > 0 AND opts <= 2000) { PRINT "Choose a search radius above zero and at most 2000 m.". RETURN. }
    } ELSE IF opts:ISTYPE("Lexicon") {
        SET coords TO opts.
        FOR key IN coords:KEYS {
            IF key <> "lat" AND key <> "lng" { PRINT "Use only lat/lng keys, or no arguments for a selected waypoint.". RETURN. }
        }
    } ELSE {
        PRINT "Use a radius in metres, a lat/lng lexicon, or no arguments for a selected waypoint.". RETURN.
    }
    RUNPATH("1:/lib/boot_lib").
    bootPreamble().
    bootLibLoad("landing_review").
    IF nearby {
        bootLibLoad("landing_math").
        IF NOT BOOT_LIB_RAN:CONTAINS("landing_math") { PRINT "Landing math unavailable.". RETURN. }
    }
    LOCAL vehicle IS stateGet("vehicle","").
    LOCAL mid IS stateGet("mission_id","").
    IF vehicle = "" OR mid = "" { PRINT "No selected mission; nothing changed.". RETURN. }
    IF NOT bootApplyMissionConfig(vehicle,mid,HOMECONNECTION:ISCONNECTED) { RETURN. }
    LOCAL startPhase IS stateGet("phase","").
    LOCAL next IS "LAND_DEORBIT".
    IF SHIP:BODY:ATM:EXISTS { SET next TO "ATMO_DEORBIT". }
    LOCAL replacing IS startPhase = next.
    IF NOT replacing AND startPhase <> "LANDING_REVIEW" {
        PRINT "Choose a site from LANDING_REVIEW or replace it before deorbit ignition.". RETURN.
    }
    IF NOT landingReviewOrbitSafe() {
        PRINT "Requires safe idle parking orbit, Abort clear and no interrupted burn. Target unchanged.". RETURN.
    }
    IF HASNODE {
        PRINT "Existing node preserved. Review it before changing the landing site.". RETURN.
    }
    LOCAL context IS landingOrbitContext().
    IF replacing AND (stateGet("landing_site_context","") <> context OR TARGET_LOCK <= 0 OR LANDING_FLEXIBLE_SITE > 0) {
        PRINT "No confirmed fixed site for this flight. Select a waypoint from LANDING_REVIEW.". RETURN.
    }
    IF stateGet("burn_pending","false") = "true" OR stateGet("burn_started","false") = "true" {
        PRINT "Saved burn still present. Check cmd/burnreport before changing the landing site.". RETURN.
    }
    IF nearby AND (SHIP:BODY:ATM:EXISTS OR LANDING_SITE_SCAN_ENABLE > 0 OR LANDING_REQUIRE_SITE > 0) {
        PRINT "Nearby search requires an airless landing with no separate site scan.". RETURN.
    }
    LOCAL lat IS 999.
    LOCAL lng IS 999.
    LOCAL fromWaypoint IS FALSE.
    IF coords:HASKEY("lat") AND coords:HASKEY("lng") {
        SET lat TO coords["lat"]. SET lng TO coords["lng"].
    } ELSE IF coords:LENGTH = 0 {
        LOCAL wp IS selectedWaypoint().
        IF wp <> 0 {
            SET fromWaypoint TO TRUE.
            SET lat TO wp:GEOPOSITION:LAT. SET lng TO wp:GEOPOSITION:LNG.
        } ELSE IF nearby AND replacing {
            SET lat TO TARGET_LAT. SET lng TO TARGET_LNG.
        }
    }
    IF NOT lat:ISTYPE("Scalar") OR NOT lng:ISTYPE("Scalar") {
        PRINT "Coordinates must be numeric degrees; nothing changed.". RETURN.
    }
    IF NOT (ABS(lat) <= 90 AND ABS(lng) <= 180) {
        PRINT "Supply both lat/lng in degrees, or select a waypoint on the current body. Nothing changed.". RETURN.
    }
    LOCAL maxLat IS MIN(SHIP:ORBIT:INCLINATION,180-SHIP:ORBIT:INCLINATION)+0.5.
    IF ABS(lat) > maxLat {
        PRINT "Target latitude is outside this orbit's reach. Adjust the plane or select another site.". RETURN.
    }
    IF SHIP:BODY:ATM:EXISTS {
        LOCAL ready IS entryLandingPreflight().
        IF NOT ready["OK"] { PRINT "Landing hardware/fuel check failed: " + ready["REASON"]. RETURN. }
    }
    IF NOT SEQUENCE:CONTAINS(next) { PRINT "This mission has no matching landing phase; nothing changed.". RETURN. }
    LOCAL site IS LEXICON("FOUND",FALSE).
    IF nearby {
        LOCAL centerName IS "saved site".
        IF fromWaypoint { SET centerName TO "active waypoint". }
        PRINT "Searching within " + opts + " m of " + centerName + " " + lat + "," + lng + ".".
        SET site TO _landsiteNearby(lat,lng,opts,maxLat).
    }
    IF NOT landingReviewOrbitSafe() OR HASNODE OR landingOrbitContext() <> context
            OR stateGet("phase","") <> startPhase
            OR (replacing AND stateGet("landing_site_context","") <> context)
            OR stateGet("burn_pending","false") = "true" OR stateGet("burn_started","false") = "true" {
        PRINT "Vehicle state changed. Target unchanged.". RETURN.
    }
    IF nearby {
        IF NOT site["FOUND"] {
            PRINT "No sample within " + LANDING_TERRAIN_MAX_SLOPE + " degrees in " + site["SAMPLES"]
                + " checks. Target unchanged.". RETURN.
        }
        // The ring search can span several frames while navigation changes.
        LOCAL currentWp IS selectedWaypoint().
        IF (currentWp <> 0) <> fromWaypoint OR (currentWp <> 0 AND
                (currentWp:GEOPOSITION:LAT <> lat OR currentWp:GEOPOSITION:LNG <> lng)) {
            PRINT "Waypoint changed during search. Target unchanged. Run landsite again.". RETURN.
        }
        SET lat TO site["LAT"]. SET lng TO site["LNG"].
        PRINT "Offset " + ROUND(site["DIST"],1) + " m, slope " + ROUND(ARCTAN2(site["GRADE"],1),2)
            + " degrees after " + site["SAMPLES"] + " checks.".
    }
    missionOverrideUpdate(LEXICON("TARGET_LAT",lat,"TARGET_LNG",lng,"TARGET_LOCK",1,
        "TARGET_WAYPOINT","","LANDING_USE_WAYPOINTS",0,"LANDING_AUTO_TARGET",0,
        "LANDING_FLEXIBLE_SITE",0,"LANDING_ECONOMY_TERMINAL_RETARGET",0)).
    IF replacing AND next = "ATMO_DEORBIT" { stateRemove("atmo_deorbit_plan"). }
    stateSet("landing_site_context",context).
    stateSet("phase",next).
    // Rebuild the complete offline cache as soon as the operator commits
    // to a site. Use exactly the deorbit boot's disk-only sync guards.
    IF next = "LAND_DEORBIT" AND MISSION_CACHE_NEXT_BAND > 0 {
        LOCAL roots IS bootLibBandRoots(next).
        missionAppendUnique(roots,missionTypeConditionalRoots(next)).
        missionAppendUnique(roots,missionTypeCacheRoots(next,next)).
        SET BOOT_CACHE_LIBS TO bootLibResolve(roots).
        SET BOOT_CACHE_PENDING TO TRUE.
        bootCacheNextBand().
    }
    PRINT "Landing site saved: " + lat + "," + lng + "; next=" + next + ". No burn started.".
    PRINT "REBOOT. to plan the targeted deorbit; light/radio/fuel checks remain in force.".
}

_cmdLandsite().
