// ============================================================
// surface_review.ks - Operator-selected next site or surface return.
// (0:/lib/surface_review.ks)
// No ascent, invented wake deadline or automatic mission completion.
// ============================================================
@LAZYGLOBAL OFF.

LOCAL FUNCTION _surfaceReviewSettled {
    IF SHIP <> KUNIVERSE:ACTIVEVESSEL OR ABORT OR WARP <> 0 OR HASNODE
            OR NOT KUNIVERSE:TIMEWARP:ISSETTLED
            OR stateGet("phase","") <> "SURFACE_REVIEW" OR stateGet("hop_route_active",FALSE)
            OR SHIP:BODY:NAME <> getTarget() OR SHIP:STATUS <> "LANDED"
            OR NOT (SHIP:VELOCITY:SURFACE:MAG <= 0.5)
            OR SHIP:THRUST > 0.001 OR SHIP:CONTROL:MAINTHROTTLE > 0
            OR SHIP:CONTROL:PILOTMAINTHROTTLE > 0
            OR stateGet("burn_pending","false") = "true"
            OR stateGet("burn_started","false") = "true" {
        RETURN FALSE.
    }
    RETURN TRUE.
}

LOCAL FUNCTION _surfaceReviewReady {
    RETURN _surfaceReviewSettled() AND stateGet("deorbit_burn_started","false") <> "true".
}

// A manual LAND_ASSIST recovery can bypass deorbit cleanup. Only retire
// that marker at the touchdown recorded by this flight's landing controller.
LOCAL FUNCTION _surfaceReviewTouchdown {
    LOCAL landedAt IS stateGetNum("landing_time",0).
    LOCAL launchedAt IS stateGetNum("launch_time",0).
    LOCAL lat IS stateGetNum("landing_lat",999).
    LOCAL lng IS stateGetNum("landing_lng",999).
    RETURN stateGet("landing_state","") = "TOUCHDOWN"
        AND stateGet("landing_site_context","") = landingOrbitContext()
        AND launchedAt > 0 AND landedAt > launchedAt AND landedAt <= TIME:SECONDS
        AND ABS(lat) <= 90 AND ABS(lng) <= 360
        AND geoDistance(SHIP:LATITUDE,SHIP:LONGITUDE,lat,lng) <= 100.
}

LOCAL FUNCTION _surfaceReviewKey {
    UNTIL NOT _surfaceReviewReady() {
        IF TERMINAL:INPUT:HASCHAR { RETURN TERMINAL:INPUT:GETCHAR(). }
        WAIT 0.2.
    }
    RETURN "".
}

LOCAL FUNCTION _surfaceReviewHop {
    LOCAL wp IS selectedWaypoint().
    IF wp = 0 {
        PRINT "Select a navigation waypoint on this moon and press 2 again.".
        RETURN.
    }
    LOCAL site IS LIST(wp:GEOPOSITION:LAT,wp:GEOPOSITION:LNG).
    LOCAL distance IS geoDistance(SHIP:LATITUDE,SHIP:LONGITUDE,site[0],site[1]).
    IF SHIP:BODY:ATM:EXISTS OR distance <= HOP_TOLERANCE {
        PRINT "Select an airless site more than "+HOP_TOLERANCE+" m away.".
        RETURN.
    }
    SET HOP_MAX_AP_KM TO 6.5.
    SET HOP_RETURN_RESERVE_DV TO MAX(HOP_RETURN_RESERVE_DV,SURFACE_RETURN_MIN_DV).
    PRINT "Hop to "+wp:NAME+" ("+ROUND(site[0],4)+", "+ROUND(site[1],4)+")".
    PRINT "Range "+ROUND(distance,0)+" m. Reserve "+HOP_RETURN_RESERVE_DV+" m/s.".
    IF NOT hopDestinationAllowed(site) { RETURN. }
    UNTIL NOT TERMINAL:INPUT:HASCHAR { TERMINAL:INPUT:GETCHAR(). }
    PRINT "Y to reboot and fly this hop. Any other key cancels.".
    IF _surfaceReviewKey():TOUPPER <> "Y" OR NOT _surfaceReviewReady() { RETURN. }
    LOCAL currentWp IS selectedWaypoint().
    IF currentWp = 0 OR currentWp:GEOPOSITION:LAT <> site[0] OR currentWp:GEOPOSITION:LNG <> site[1] {
        PRINT "Waypoint changed. Select again.".
        RETURN.
    }
    IF NOT hopDestinationAllowed(site) OR NOT _surfaceReviewReady() { RETURN. }
    hopArmRoute(LIST(site),HOP_TOLERANCE,HOP_MAX_BURN_SECONDS,HOP_TWR,
        stateGetNum("surface_visit",0)+1,HOP_RETURN_RESERVE_DV).
    REBOOT.
}

LOCAL FUNCTION _surfaceReviewCommands {
    PRINT "REBOOT. to reopen the menu.".
    PRINT "Selected waypoint hop: RUNPATH("+CHAR(34)+"0:/cmd/hop.ks"+CHAR(34)+").".
    LOCAL quotes IS CHAR(34).
    IF MISSION_EXCURSIONS > 0 {
        PRINT "15 km polar and hold: RUNPATH(" + quotes + "0:/cmd/orbit.ks" + quotes
            + "," + quotes + "low" + quotes + "). then REBOOT.".
        PRINT "Next site: select a waypoint here, RUNPATH(" + quotes + "0:/cmd/visit.ks" + quotes + "). then REBOOT.".
        PRINT "Or RUNPATH(" + quotes + "0:/cmd/visit.ks" + quotes + ",LEXICON(" + quotes
            + "lat" + quotes + ",latitude," + quotes + "lng" + quotes + ",longitude)). then REBOOT.".
    }
    IF SEQUENCE:CONTAINS("SURFACE_RETURN_SETUP") {
        PRINT "Return to Kerbin: RUNPATH(" + quotes + "0:/cmd/setphase.ks" + quotes + "," + quotes
            + "SURFACE_RETURN_SETUP" + quotes + "). then REBOOT.".
    }
}

GLOBAL FUNCTION phaseSurfaceReview {
    LOCAL returning IS SEQUENCE:CONTAINS("SURFACE_RETURN_SETUP").
    IF NOT _surfaceReviewSettled() OR NOT SEQUENCE:CONTAINS("SURFACE_SCIENCE")
            OR (NOT returning AND NOT (SHIP:BODY:NAME = "Ike" AND SEQUENCE:LENGTH >= 2
                AND SEQUENCE[SEQUENCE:LENGTH-2] = "SURFACE_REVIEW" AND SEQUENCE[SEQUENCE:LENGTH-1] = "DONE")) {
        mLogError("Surface review requires a settled idle landing; mission and nodes retained.").
        yieldToPrompt(). RETURN.
    }
    IF NOT thrustCutoffOk() { yieldToPrompt(). RETURN. }
    IF stateGet("deorbit_burn_started","false") = "true" {
        IF NOT _surfaceReviewSettled() OR NOT _surfaceReviewTouchdown() {
            mLogError("Interrupted deorbit retained. Cannot verify this flight's touchdown.").
            yieldToPrompt(). RETURN.
        }
        stateRemove("deorbit_burn_started").
        mLogWarn("Surface review verified touchdown after interrupted deorbit cleanup.").
    }
    UNLOCK STEERING.
    SAS OFF.
    BRAKES ON.
    mLogSummary("STATS surface-review body=" + SHIP:BODY:NAME
        + " visit=" + stateGetNum("surface_visit",0) + " remainingDv=" + SHIP:DELTAV:VACUUM
        + " automaticResume=False").
    UNTIL NOT _surfaceReviewReady() {
        UNTIL NOT TERMINAL:INPUT:HASCHAR { TERMINAL:INPUT:GETCHAR(). }
        PRINT "SURFACE REVIEW   "+SHIP:BODY:NAME+"   "+ROUND(SHIP:DELTAV:VACUUM,0)+" m/s".
        IF returning {
            PRINT "1  Proceed to surface return setup".
        } ELSE {
            PRINT "1  Finish mission here (DONE)".
        }
        PRINT "2  Hop to the selected waypoint".
        PRINT "3  Manual science / kOS prompt".
        LOCAL choice IS _surfaceReviewKey().
        IF NOT _surfaceReviewReady() { BREAK. }
        IF choice = "1" {
            nextPhase(launchSeq).
            RETURN.
        } ELSE IF choice = "2" {
            _surfaceReviewHop().
        } ELSE IF choice = "3" {
            _surfaceReviewCommands().
            yieldToPrompt(). RETURN.
        }
    }
    PRINT "Surface review interrupted. Check the craft before rebooting.".
    yieldToPrompt().
}
