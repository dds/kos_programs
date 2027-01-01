// ============================================================
// hop.ks - Surface route selection, restoration and touchdown review.
// ============================================================

@LAZYGLOBAL OFF.

GLOBAL FUNCTION hopReviewPhase {
    IF stateGet("hop_route_automatic",FALSE) { RETURN "HOP_AUTO_REVIEW". }
    RETURN "HOP_REVIEW".
}

// Commit a selected next leg only after its HOP phase actually starts.
// Repeating either write after a reboot is idempotent; a partial review->HOP
// handoff cannot make review count an unflown site as already completed.
GLOBAL FUNCTION _hopApplyPending {
    LOCAL pending IS stateGetNum("hop_route_pending",-1).
    IF pending < 0 { RETURN TRUE. }
    LOCAL sites IS stateGet("hop_route_sites",LIST()).
    IF pending >= sites:LENGTH { RETURN FALSE. }
    stateSet("hop_route_index",pending).
    stateRemove("hop_route_pending").
    RETURN TRUE.
}

// Explicit operator review is the exception to resident scheduled waits.
// Prompt actions run through a local script: kOS user functions cannot safely
// be called directly from the interpreter after the program context ends.
LOCAL FUNCTION _hopSurfaceReady {
    IF ABORT OR HASNODE OR NOT stateGet("hop_route_active",FALSE)
            OR (stateGet("phase","") <> "HOP_REVIEW" AND stateGet("phase","") <> "HOP_AUTO_REVIEW")
            OR SHIP:STATUS <> "LANDED" OR SHIP:BODY:ATM:EXISTS
            OR SHIP:BODY:NAME <> stateGet("hop_route_body","")
            OR SHIP:VELOCITY:SURFACE:MAG > 0.5 {
        PRINT "Hop action requires settled surface review, the original body, no node and Abort clear.".
        RETURN FALSE.
    }
    SET WARP TO 0.
    WAIT UNTIL KUNIVERSE:TIMEWARP:ISSETTLED.
    IF NOT thrustCutoffOk() { RETURN FALSE. }
    SET BRAKES TO TRUE.
    RETURN TRUE.
}

LOCAL FUNCTION _hopScheduleSite {
    PARAMETER siteIndex.
    PARAMETER site.
    PARAMETER rebootNow IS TRUE.
    missionOverrideUpdate(LEXICON("HOP_TARGET_LAT",site[0],"HOP_TARGET_LNG",site[1])).
    stateSet("hop_route_pending",siteIndex).
    stateSaveReloadState("HOP_NEXT_SITE","HOP","HOP").
    IF rebootNow { REBOOT. }
}

GLOBAL FUNCTION hopSelectSite {
    PARAMETER siteNumber.
    PARAMETER rebootNow IS TRUE.
    IF NOT _hopSurfaceReady() { RETURN FALSE. }
    LOCAL sites IS stateGet("hop_route_sites",LIST()).
    LOCAL index IS siteNumber-1.
    IF index < 0 OR index >= sites:LENGTH OR index <> FLOOR(index) {
        PRINT "Choose a listed site number; no hop selected.". RETURN FALSE.
    }
    IF NOT hopDestinationAllowed(sites[index]) { RETURN FALSE. }
    _hopScheduleSite(index,sites[index],rebootNow).
    RETURN TRUE.
}

GLOBAL FUNCTION hopFinishRoute {
    PARAMETER rebootNow IS TRUE.
    IF NOT _hopSurfaceReady() { RETURN. }
    _hopFinishRoute(FALSE,rebootNow).
}

LOCAL FUNCTION _hopFinishRoute {
    PARAMETER economyReturn IS FALSE.
    PARAMETER rebootNow IS TRUE.
    LOCAL previous IS stateGet("hop_route_restore",LEXICON()).
    IF previous:LENGTH = 0 { PRINT "Original mission settings unavailable; no return configured.". RETURN. }
    IF economyReturn AND SHIP:BODY:NAME <> "Mun" AND SHIP:BODY:NAME <> "Minmus" {
        PRINT "Economy Kerbin return requires Mun or Minmus surface.". RETURN.
    }
    missionOverrideUpdate(previous).
    SET SEQUENCE TO previous["SEQUENCE"].
    LOCAL nextName IS "DONE".
    IF SEQUENCE:CONTAINS("SURFACE_RETURN_SETUP") { SET nextName TO "SURFACE_RETURN_SETUP". }
    ELSE IF SEQUENCE:CONTAINS("RETURN_SETUP") AND SEQUENCE:CONTAINS("LAUNCH") {
        SET nextName TO "PRELAUNCH".
    }
    LOCAL espoir IS stateGet("vehicle","") = "Espoir".
    LOCAL mid IS stateGet("mission_id","").
    IF economyReturn AND ((espoir AND (mid = "mun_lander_return" OR mid = "minmus_contract_lander_return"))
            OR (stateGet("vehicle","") = "4A1" AND (mid = "mun_lander_return" OR mid = "minmus_lander"))) {
        // Keep the original SAMPLE_ENTRY route, hardware checks and Pe.
        SET nextName TO "SURFACE_RETURN_SETUP".
    } ELSE IF economyReturn {
        // Keep the normal ascent and departure gates and vehicle-specific entry policy.
        LOCAL settings IS LEXICON("SEQUENCE",LIST("SURFACE_RETURN_SETUP"),
            "SURFACE_RETURN_SEQUENCE",LIST("PRELAUNCH","LAUNCH","PARK","RETURN_SETUP"),
            "SURFACE_RETURN_PARKING_ALT",10000,"SURFACE_RETURN_INCLINATION",0,
            "RETURN_SEQUENCE",LIST("ESCAPE","COAST","MCC","AEROBRAKE","DESCENT","DONE"),
            "RETURN_PE",52000,"RETURN_PE_TOLERANCE",1000,"RETURN_PE_MIN",52000,"RETURN_KSC_TARGET",0).
        IF espoir {
            SET settings["RETURN_KSC_TARGET"] TO 1.
            SET settings["RETURN_PE"] TO 58000.
            SET settings["RETURN_PE_MIN"] TO 57000.
            SET settings["AEROBRAKE_AP_BURN"] TO 1.
            SET settings["AEROBRAKE_AP_RESERVE_DV"] TO 10.
        }
        missionOverrideUpdate(settings).
        SET nextName TO "SURFACE_RETURN_SETUP".
    }
    LOCAL visitId IS stateGetNum("hop_science_visit",0).
    IF visitId > 0 AND NOT economyReturn {
        SET nextName TO "SURFACE_SCIENCE".
        stateSet("surface_visit",visitId).
    }
    stateRemove("hop_science_visit").
    stateSet("hop_route_active",FALSE).
    stateSet("hop_route_automatic",FALSE).
    stateRemove("hop_site_dwell").
    stateRemove("hop_route_pending").
    stateSaveReloadState("HOP_ROUTE_FINISHED",nextName,bootLibBandForPhase(nextName)).
    IF rebootNow { REBOOT. }
}

GLOBAL FUNCTION hopContinue {
    IF NOT _hopSurfaceReady() { RETURN. }
    LOCAL sites IS stateGet("hop_route_sites",LIST()).
    LOCAL nextIndex IS stateGetNum("hop_route_index",0)+1.
    IF nextIndex >= sites:LENGTH { _hopFinishRoute(). RETURN. }
    IF NOT hopDestinationAllowed(sites[nextIndex]) { RETURN. }
    _hopScheduleSite(nextIndex,sites[nextIndex]).
}

GLOBAL FUNCTION hopWaypoint {
    PARAMETER site IS 0.
    IF NOT _hopSurfaceReady() { RETURN. }
    // A nearby or numeric site supplied by the archive command is reviewed
    // before launch. Preserve immediate launch for the exact waypoint action.
    LOCAL rebootNow IS site = 0.
    IF rebootNow {
        LOCAL wp IS selectedWaypoint().
        IF wp = 0 { PRINT "Select a navigation waypoint on this body first.". RETURN. }
        SET site TO LIST(wp:GEOPOSITION:LAT,wp:GEOPOSITION:LNG).
        PRINT "Navigation waypoint: "+wp:NAME.
    }
    IF NOT hopDestinationAllowed(site) { RETURN. }
    IF NOT hopNewSiteOk(site,HOP_TOLERANCE) { RETURN. }
    // Only the outer list changes; existing coordinate pairs are read-only.
    LOCAL sites IS stateGet("hop_route_sites",LIST()):COPY.
    LOCAL nextIndex IS stateGetNum("hop_route_index",0)+1.
    IF nextIndex < sites:LENGTH { SET sites[nextIndex] TO site. }
    ELSE { sites:ADD(site). }
    stateSet("hop_route_sites",sites).
    _hopScheduleSite(nextIndex,site,rebootNow).
    PRINT "Hop saved to "+ROUND(site[0],6)+","+ROUND(site[1],6)+". REBOOT. when ready to fly.".
}

GLOBAL FUNCTION hopReturn {
    IF NOT _hopSurfaceReady() { RETURN. }
    _hopFinishRoute(TRUE).
}

GLOBAL FUNCTION _hopWritePromptCommand {
    LOCAL wrapperPath IS "1:/run/hop.ks".
    LOCAL quote IS CHAR(34).
    IF EXISTS(wrapperPath) { DELETEPATH(wrapperPath). }
    LOG "PARAMETER action IS " + quote + "continue" + quote + "." TO wrapperPath.
    LOG "LOCAL FUNCTION _hopPrompt {" TO wrapperPath.
    LOG "IF ABORT OR SHIP:STATUS <> " + quote + "LANDED" + quote + " OR SHIP:THRUST > 0.001 OR SHIP:CONTROL:MAINTHROTTLE > 0 OR SHIP:CONTROL:PILOTMAINTHROTTLE > 0 { RETURN. }" TO wrapperPath.
    LOG "SET WARP TO 0. WAIT UNTIL KUNIVERSE:TIMEWARP:ISSETTLED." TO wrapperPath.
    LOG "RUNPATH(" + quote + "1:/lib/boot_lib" + quote + ")." TO wrapperPath.
    LOG "bootPreamble(). bootLibLoad(" + quote + "hop" + quote + ")." TO wrapperPath.
    LOG "bootLibLoad(" + quote + "craft/" + quote + " + stateGet(" + quote + "vehicle" + quote + "," + quote + quote + "))." TO wrapperPath.
    LOG "IF NOT bootApplyMissionConfig(stateGet(" + quote + "vehicle" + quote + "," + quote + quote + "),stateGet(" + quote + "mission_id" + quote + "," + quote + quote + "),HOMECONNECTION:ISCONNECTED) { RETURN. }" TO wrapperPath.
    LOG "IF action = " + quote + "continue" + quote + " { hopContinue(). }" TO wrapperPath.
    LOG "ELSE IF action = " + quote + "waypoint" + quote + " { hopWaypoint(). }" TO wrapperPath.
    LOG "ELSE IF action = " + quote + "return" + quote + " { hopReturn(). }" TO wrapperPath.
    LOG "ELSE { PRINT " + quote + "Use continue, waypoint or return." + quote + ". }" TO wrapperPath.
    LOG "} _hopPrompt()." TO wrapperPath.
}

GLOBAL FUNCTION phaseHopReview {
    IF NOT thrustCutoffOk() { yieldToPrompt(). RETURN. }
    SET WARP TO 0.
    WAIT UNTIL KUNIVERSE:TIMEWARP:ISSETTLED.
    _hopRestoreSavedLimits().
    UNLOCK STEERING.
    SET BRAKES TO TRUE.
    // A loaded surface save may be bouncing/sliding. Require two quiet
    // seconds, with a bounded timeout, before printing departure commands.
    LOCAL quietSince IS TIME:SECONDS.
    LOCAL settleDeadline IS TIME:SECONDS+10.
    UNTIL TIME:SECONDS-quietSince >= 2 OR TIME:SECONDS >= settleDeadline OR ABORT {
        IF SHIP:STATUS <> "LANDED" OR SHIP:VELOCITY:SURFACE:MAG > 0.5 { SET quietSince TO TIME:SECONDS. }
        WAIT 0.2.
    }
    IF TIME:SECONDS-quietSince < 2 OR NOT _hopSurfaceReady() {
        PRINT "Surface review held: settle the craft and REBOOT. when ready.".
        yieldToPrompt(). RETURN.
    }
    stateSet("hop_inflight",FALSE).
    IF stateGetNum("hop_science_visit",0) > 0 {
        _hopFinishRoute().
        yieldToPrompt(). RETURN.
    }
    LOCAL completed IS stateGetNum("hop_route_index",0)+1.
    LOCAL sites IS stateGet("hop_route_sites",LIST()).
    PRINT "Hop landed and settled; brakes set, throttle off. Science/review at the prompt.".
    PRINT "Finished leg "+completed+"/"+sites:LENGTH+"; remaining dV="+ROUND(SHIP:DELTAV:VACUUM,0)+"m/s.".
    PRINT "Miss to programmed site="+ROUND(geoDistance(SHIP:LATITUDE,SHIP:LONGITUDE,
        sites[completed-1][0],sites[completed-1][1]),0)+"m.".
    _hopWritePromptCommand().
    LOCAL quote IS CHAR(34).
    LOCAL runCommand IS "RUNPATH(" + quote + "1:/run/hop" + quote.
    PRINT "Continue to next site or finish route: " + runCommand + ").".
    PRINT "Hop to selected navigation waypoint: " + runCommand + "," + quote + "waypoint" + quote + ").".
    IF SHIP:BODY:NAME = "Mun" OR SHIP:BODY:NAME = "Minmus" {
        PRINT "End hops; economy return to Kerbin now: " + runCommand + "," + quote + "return" + quote + ").".
    }
    yieldToPrompt().
}

GLOBAL FUNCTION _hopPrepLandingAssist {
    LOCAL nextSequence IS LIST("HOP","LAND_ASSIST","DONE").
    IF stateGet("hop_route_active",FALSE) {
        SET nextSequence TO LIST("HOP","LAND_ASSIST",hopReviewPhase()).
    }
    missionOverrideUpdate(LEXICON("TARGET_LAT",HOP_TARGET_LAT,"TARGET_LNG",HOP_TARGET_LNG,
        "TARGET_LOCK",1,"TARGET_WAYPOINT","",
        "LANDING_USE_WAYPOINTS",0,"LANDING_FLEXIBLE_SITE",0,"LANDING_ECONOMY_BRAKE",1,
        "LANDING_STAGE_BRAKE_CREDIT",1,"LANDING_POWERED_LEAD",1,"LANDING_STAGE_DISCARD_HSPEED",0,
        "SEQUENCE",nextSequence,"RELOAD_AFTER_LAND_ASSIST",0)).
    stateSaveReloadState("HOP_COMPLETE", "LAND_ASSIST", "LANDING").
}

LOCAL FUNCTION _hopRestoreThrustLimits {
    PARAMETER limits.
    FOR item IN limits {
        FOR eng IN SHIP:ENGINES {
            IF eng:UID = item["UID"] { SET eng:THRUSTLIMIT TO item["LIMIT"]. }
        }
    }
}

GLOBAL FUNCTION _hopRestoreSavedLimits {
    _hopRestoreThrustLimits(stateGet("hop_thrust_limits",LIST())).
    stateRemove("hop_thrust_limits").
}
