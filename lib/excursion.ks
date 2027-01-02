// Command-selected local operations. Reuse flight phases; never burn here.
@LAZYGLOBAL OFF.

GLOBAL EXCURSION_RESERVE_DV IS 300.
GLOBAL EXCURSION_REBASE_SHAPE IS 0.

GLOBAL FUNCTION excursionBlockReason {
    IF NOT (MISSION_EXCURSIONS > 0) { RETURN "mission-disabled". }
    IF SHIP <> KUNIVERSE:ACTIVEVESSEL { RETURN "inactive-vessel". }
    IF ABORT { RETURN "abort-active". }
    IF WARP <> 0 { RETURN "warp-active". }
    IF HASNODE { RETURN "maneuver-node-present". }
    IF SHIP:BODY:NAME <> getTarget() { RETURN "wrong-target-body". }
    IF NOT (SHIP:THRUST <= 0.001) { RETURN "physical-thrust". }
    IF NOT (SHIP:CONTROL:MAINTHROTTLE <= 0) { RETURN "raw-throttle". }
    IF NOT (SHIP:CONTROL:PILOTMAINTHROTTLE <= 0) { RETURN "pilot-throttle". }
    IF stateGet("burn_pending","false") = "true" { RETURN "saved-burn-pending". }
    IF stateGet("burn_started","false") = "true" { RETURN "saved-burn-started". }
    IF stateGet("deorbit_burn_started","false") = "true" { RETURN "saved-deorbit-started". }
    IF stateGet("hop_route_active",FALSE) { RETURN "hop-route-active". }
    IF NOT LIST("DONE","SCIENCE_OPS","SCANSAT_OPS","LANDING_REVIEW","SURFACE_REVIEW"):CONTAINS(stateGet("phase","")) {
        RETURN "outside-review-phase".
    }
    RETURN "".
}

GLOBAL FUNCTION excursionIdle {
    RETURN excursionBlockReason() = "".
}

GLOBAL FUNCTION excursionOrbitSafe {
    RETURN SHIP:STATUS = "ORBITING" AND NOT SHIP:ORBIT:HASNEXTPATCH
        AND SHIP:PERIAPSIS > 0 AND SHIP:PERIAPSIS < 1e30
        AND SHIP:ORBIT:ECCENTRICITY >= 0 AND SHIP:ORBIT:ECCENTRICITY < 1.
}

// opts: ap/pe/inc/lan/aop (metres/degrees), after=review|scan; visit uses lat/lng.
// Default scan orbit is70x90km polar; explicit apsides always take precedence.
GLOBAL FUNCTION excursionSelect {
    PARAMETER opts.
    PARAMETER visit.
    IF NOT opts:ISTYPE("Lexicon") { RETURN FALSE. }
    LOCAL blocked IS excursionBlockReason().
    IF blocked = "" AND SHIP:BODY:ATM:EXISTS { SET blocked TO "atmospheric-body". }
    IF blocked <> "" {
        mLogWarn("STATS excursion blocked reason=" + blocked
            + " phase=" + stateGet("phase","") + " body=" + SHIP:BODY:NAME
            + " target=" + getTarget() + " enabled=" + MISSION_EXCURSIONS
            + " abort=" + ABORT + " warp=" + WARP + " node=" + HASNODE
            + " thrust=" + SHIP:THRUST + " raw=" + SHIP:CONTROL:MAINTHROTTLE
            + " pilot=" + SHIP:CONTROL:PILOTMAINTHROTTLE
            + " pending=" + stateGet("burn_pending","false")
            + " started=" + stateGet("burn_started","false")
            + " burnPhase=" + stateGet("burn_phase","")
            + " burnStatus=" + stateGet("burn_status","")
            + " burnReason=" + stateGet("burn_abort_reason","")).
        PRINT "Local excursion blocked: " + blocked + ". Nothing changed.".
        IF blocked = "saved-burn-pending" OR blocked = "saved-burn-started" {
            PRINT "Removing a map node does not clear its saved maneuver attempt. Inspect with cmd/burnreport.ks.".
        }
        RETURN FALSE.
    }
    LOCAL surface IS SHIP:STATUS = "LANDED" AND SHIP:VELOCITY:SURFACE:MAG <= 0.5.
    IF NOT surface AND NOT excursionOrbitSafe() { PRINT "A settled landing or safe bound orbit is required.". RETURN FALSE. }
    LOCAL vehicle IS stateGet("vehicle","").
    LOCAL mid IS stateGet("mission_id","").
    IF vehicle = "" OR mid = "" { RETURN FALSE. }
    FOR key IN opts:KEYS {
        IF (visit AND key <> "lat" AND key <> "lng")
                OR (NOT visit AND NOT LIST("ap","pe","inc","lan","aop","after"):CONTAINS(key)) {
            PRINT "Unknown excursion option: " + key + ". Nothing changed.". RETURN FALSE.
        }
    }
    LOCAL ap IS 70000.
    LOCAL pe IS 70000.
    LOCAL inc IS 90.
    LOCAL lan IS -1.
    LOCAL aop IS -1.
    LOCAL after IS "review".
    LOCAL lat IS 999.
    LOCAL lng IS 999.
    IF visit {
        IF opts:HASKEY("lat") AND opts:HASKEY("lng") {
            SET lat TO opts["lat"]. SET lng TO opts["lng"].
        } ELSE IF opts:LENGTH = 0 {
            LOCAL wp IS selectedWaypoint().
            IF wp <> 0 { SET lat TO wp:GEOPOSITION:LAT. SET lng TO wp:GEOPOSITION:LNG. }
        }
        IF NOT lat:ISTYPE("Scalar") OR NOT lng:ISTYPE("Scalar") { RETURN FALSE. }
        IF NOT (ABS(lat) <= 90 AND ABS(lng) <= 180) {
            PRINT "Select a waypoint on this body, or supply both lat/lng in degrees.". RETURN FALSE.
        }
        SET ap TO 15000. SET pe TO 15000.
    } ELSE {
        FOR key IN opts:KEYS {
            IF key <> "after" AND NOT opts[key]:ISTYPE("Scalar") { PRINT "Orbit elements must be numbers.". RETURN FALSE. }
        }
        IF opts:HASKEY("ap") { SET ap TO opts["ap"]. }
        IF opts:HASKEY("pe") { SET pe TO opts["pe"]. }
        IF opts:HASKEY("inc") { SET inc TO opts["inc"]. }
        IF opts:HASKEY("lan") { SET lan TO opts["lan"]. }
        IF opts:HASKEY("aop") { SET aop TO opts["aop"]. }
        IF opts:HASKEY("after") { SET after TO opts["after"]. }
        IF after = "scan" AND NOT opts:HASKEY("ap") { SET ap TO MAX(90000,pe). }
    }
    IF NOT (pe >= 10000 AND ap >= pe AND ap < SHIP:BODY:SOIRADIUS-SHIP:BODY:RADIUS
            AND inc >= 0 AND inc <= 180 AND (lan = -1 OR (lan >= 0 AND lan < 360))
            AND (aop = -1 OR (aop >= 0 AND aop < 360))
            AND (after = "review" OR after = "scan")
            AND EXCURSION_RESERVE_DV >= 0 AND EXCURSION_RESERVE_DV < 1e30) {
        PRINT "Invalid bound orbit or reserve. Use Ap>=Pe>=10000m, inc0..180 and angles0..<360 (-1 unconstrained).". RETURN FALSE.
    }
    // No future engine/fuel credit. Ascent guidance and each later planner
    // still validate live authority, terrain, budgets and target reachability.
    IF surface {
        IF NOT (SHIP:MASS > 0 AND SHIP:MASS < 1e30 AND SHIP:ALTITUDE > -SHIP:BODY:RADIUS
                AND SHIP:ALTITUDE < 1e30 AND SHIP:BODY:MU > 0 AND SHIP:BODY:MU < 1e30) { RETURN FALSE. }
        LOCAL ascentNeed IS SQRT(SHIP:BODY:MU/(SHIP:BODY:RADIUS+15000))+200.
        LOCAL grav IS SHIP:BODY:MU/(SHIP:BODY:RADIUS+SHIP:ALTITUDE)^2.
        IF SHIP:AVAILABLETHRUST/SHIP:MASS <= 1.2*grav AND NOT surfaceLaunchLimits() {
            PRINT "Cannot verify active engine limits for relaunch.". RETURN FALSE.
        }
        IF NOT (SHIP:AVAILABLETHRUST/SHIP:MASS > 1.2*grav
                AND STAGE:DELTAV:VACUUM >= ascentNeed+EXCURSION_RESERVE_DV) {
            PRINT "Current propulsion cannot cover ascent plus the excursion reserve. No launch selected.". RETURN FALSE.
        }
    }
    IF NOT (SHIP:DELTAV:VACUUM > EXCURSION_RESERVE_DV) { RETURN FALSE. }
    LOCAL seq IS LIST("EXCURSION_READY","SHAPE","SCIENCE_OPS","DONE").
    IF after = "scan" { SET seq TO LIST("EXCURSION_READY","SHAPE","SCANSAT_OPS","DONE"). }
    IF visit { SET seq TO LIST("EXCURSION_READY","SHAPE","LAND_DEORBIT","LAND_ASSIST","SURFACE_SCIENCE","DONE"). }
    // A return-capable surface campaign keeps its original return policy.
    // Selecting another site must not silently replace that tail with DONE.
    LOCAL returnMission IS SEQUENCE:CONTAINS("SURFACE_RETURN_SETUP") OR SEQUENCE:CONTAINS("RETURN_SETUP").
    IF visit AND returnMission {
        SET seq TO LIST("EXCURSION_READY","SHAPE","LAND_DEORBIT","LAND_ASSIST",
            "SURFACE_SCIENCE","SURFACE_REVIEW","SURFACE_RETURN_SETUP").
    }
    IF NOT visit AND returnMission {
        SET seq TO LIST("EXCURSION_READY","SHAPE","SCIENCE_OPS","RETURN_SETUP").
        IF after = "scan" { SET seq TO LIST("EXCURSION_READY","SHAPE","SCANSAT_OPS","RETURN_SETUP"). }
    }
    IF surface {
        LOCAL ascentSeq IS LIST("PRELAUNCH","LAUNCH","PARK").
        FOR phaseName IN seq { ascentSeq:ADD(phaseName). }
        SET seq TO ascentSeq.
    }
    LOCAL values IS LEXICON("SEQUENCE",seq,"MISSION_CACHE_NEXT_BAND",1,
        "SHAPE_AP",ap,"SHAPE_PE",pe,"SHAPE_INC",inc,"SHAPE_LAN",lan,"SHAPE_AOP",aop,
        "SCIENCE_OPS_HOLD",1,"SCIENCE_OPS_RUN_ALL",0,
        "SCANSAT_DECOUPLER_TAG","","SCANSAT_DISPOSE_CARRIER",0,"SCANSAT_AUTO_DEORBIT",0,
        "SCANSAT_DISPOSE_BEFORE_RELEASE",0,"SCANSAT_STAGE_AFTER_RELEASE",0).
    IF after = "scan" {
        SET values["SCANSAT_POWER_GUARD"] TO 1.
        SET values["SCANSAT_POWER_LOW"] TO 0.3.
        SET values["SCANSAT_POWER_RESUME"] TO 0.6.
    }
    IF surface {
        SET values["PARKING_ALT"] TO 15000.
        SET values["LAUNCH_INCLINATION"] TO inc.
        SET values["LAUNCH_PLANE_MODE"] TO "".
        SET values["CAPTURE_LAN"] TO -1.
        SET values["ASCENT_STAGED"] TO FALSE.
        // The same relaunch can stop for observation before the next visit.
        // Persist its approach reserve across that stop and later commands.
        IF TARGET_DEORBIT_RESERVE_DV > 0 AND EXCURSION_RESERVE_DV > 0 {
            SET values["TARGET_DEORBIT_RESERVE_DV"] TO EXCURSION_RESERVE_DV.
            // Rebase only a shared first-landing reserve. Keep independent
            // SHAPE limits and the cumulative spending ledger intact.
            IF EXCURSION_REBASE_SHAPE = 1 AND SHAPE_RESERVE_DV = TARGET_DEORBIT_RESERVE_DV {
                SET values["SHAPE_RESERVE_DV"] TO EXCURSION_RESERVE_DV.
            }
        }
    }
    LOCAL visitId IS stateGetNum("surface_visit",0).
    IF visit {
        SET visitId TO visitId+1.
        SET values["TARGET_LAT"] TO lat. SET values["TARGET_LNG"] TO lng.
        SET values["TARGET_LOCK"] TO 1. SET values["TARGET_WAYPOINT"] TO "".
        SET values["LANDING_USE_WAYPOINTS"] TO 0. SET values["LANDING_AUTO_TARGET"] TO 0.
        SET values["LANDING_FLEXIBLE_SITE"] TO 0. SET values["LANDING_ECONOMY_TERMINAL_RETARGET"] TO 0.
    }
    // Recheck immediately before persistence. Existing mission identity,
    // science records, fuel ledgers and unrelated overrides are retained.
    IF NOT excursionIdle() OR stateGet("vehicle","") <> vehicle OR stateGet("mission_id","") <> mid
            OR (surface AND (SHIP:STATUS <> "LANDED" OR NOT (SHIP:VELOCITY:SURFACE:MAG <= 0.5)))
            OR (NOT surface AND NOT excursionOrbitSafe()) { RETURN FALSE. }
    LOCAL context IS LEXICON("BODY",SHIP:BODY:NAME,"MISSION",mid,"VEHICLE",vehicle,
        "LAUNCH_TIME",stateGetNum("launch_time",0),"VISIT",visit,"SITE",visitId,"READY",FALSE).
    missionOverrideUpdate(values).
    stateSet("excursion",context).
    stateSaveReloadState("LOCAL_EXCURSION_SELECTED",seq[0],phaseBandForPhase(seq[0])).
    PRINT "Excursion saved; REBOOT. to run existing flight phases. No node created or burn started.".
    RETURN TRUE.
}

GLOBAL FUNCTION phaseExcursionReady {
    LOCAL context IS stateGet("excursion",LEXICON()).
    FOR key IN LIST("BODY","MISSION","VEHICLE","LAUNCH_TIME","VISIT","SITE","READY") {
        IF NOT context:HASKEY(key) { mLogError("Missing excursion checkpoint; mission retained."). yieldToPrompt(). RETURN. }
    }
    IF MISSION_EXCURSIONS <= 0 OR context["BODY"] <> SHIP:BODY:NAME OR SHIP:BODY:ATM:EXISTS
            OR context["MISSION"] <> stateGet("mission_id","")
            OR context["VEHICLE"] <> stateGet("vehicle","") OR NOT excursionOrbitSafe()
            OR ABORT OR HASNODE OR WARP <> 0 OR SHIP <> KUNIVERSE:ACTIVEVESSEL
            OR SHIP:THRUST > 0.001 OR SHIP:CONTROL:MAINTHROTTLE > 0
            OR SHIP:CONTROL:PILOTMAINTHROTTLE > 0
            OR stateGet("burn_pending","false") = "true" OR stateGet("burn_started","false") = "true"
            OR stateGet("deorbit_burn_started","false") = "true" {
        mLogError("Excursion checkpoint requires the saved mission and safe idle orbit; intent retained.").
        yieldToPrompt(). RETURN.
    }
    IF NOT thrustCutoffOk() { RETURN. }
    IF NOT context["READY"] {
        stateSet("excursion_liftoff",stateGetNum("launch_time",0)).
        // Ascent uses its own actual liftoff clock. Restore the mission epoch
        // before SHAPE so a local relaunch cannot reset its fuel ledger.
        stateSet("launch_time",context["LAUNCH_TIME"]).
        IF context["VISIT"] { stateSet("surface_visit",context["SITE"]). }
        SET context TO context:COPY.
        SET context["READY"] TO TRUE.
        stateSet("excursion",context).
    }
    IF context["VISIT"] { stateSet("landing_site_context",landingOrbitContext()). }
    mLogSummary("STATS excursion ready visit=" + context["VISIT"] + " site=" + context["SITE"]
        + " remainingDv=" + SHIP:DELTAV:VACUUM + " missionEpoch=" + stateGetNum("launch_time",0)).
    nextPhase(launchSeq).
}
