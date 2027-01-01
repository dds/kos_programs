// Deliberate operator stop in a safe orbit, before any target/deorbit choice.
@LAZYGLOBAL OFF.

GLOBAL FUNCTION landingReviewOrbitSafe {
    PARAMETER atmosphereMargin IS 5000.
    LOCAL floorAlt IS 0.
    IF SHIP:BODY:ATM:EXISTS { SET floorAlt TO SHIP:BODY:ATM:HEIGHT+atmosphereMargin. }
    RETURN SHIP = KUNIVERSE:ACTIVEVESSEL AND NOT ABORT AND WARP = 0
        AND SHIP:BODY:NAME = getTarget() AND SHIP:STATUS = "ORBITING"
        AND NOT SHIP:ORBIT:HASNEXTPATCH
        AND SHIP:PERIAPSIS > floorAlt AND SHIP:PERIAPSIS < 1e30
        AND SHIP:ORBIT:ECCENTRICITY >= 0 AND SHIP:ORBIT:ECCENTRICITY < 1
        AND SHIP:THRUST <= 0.001 AND SHIP:CONTROL:MAINTHROTTLE <= 0
        AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0
        AND NOT (stateGet("burn_pending","false") = "true" AND stateGet("burn_started","false") = "true")
        AND stateGet("deorbit_burn_started","false") <> "true".
}

GLOBAL FUNCTION phaseLandingReview {
    SET WARP TO 0.
    WAIT UNTIL KUNIVERSE:TIMEWARP:ISSETTLED OR ABORT.
    IF NOT landingReviewOrbitSafe() OR HASNODE {
        mLogError("Landing review requires a safe idle parking orbit. Existing nodes and mission retained.").
        yieldToPrompt(). RETURN.
    }
    IF NOT thrustCutoffOk() { RETURN. }
    orbitSummary().
    IF SHIP:BODY:NAME = "Duna" AND SEQUENCE:CONTAINS("ATMO_DEORBIT") {
        LOCAL ready IS entryLandingPreflight().
        mLogSummary("STATS duna-landing ready="+ready["OK"]+" reason="+ready["REASON"]
            +" activeDv="+STAGE:DELTAV:VACUUM+" terminalReserve="+ENTRY_LANDING_RESERVE_DV
            +" mass="+SHIP:MASS+" thrust="+SHIP:AVAILABLETHRUST).
        IF NOT ready["OK"] {
            PRINT "Check landing engine, fuel and parachutes before choosing a site. No automatic stage separation.".
        } ELSE {
            PRINT "Active-stage margin before deorbit burn "+ROUND(ready["AVAILABLE"]-ENTRY_LANDING_RESERVE_DV,1)
                +" m/s, Duna TWR "+ROUND(ready["TWR"],2)+", stock chutes "+ready["CHUTES"]+".".
        }
    }
    missionExcursionCommands().
    // No known operator deadline: no fictitious timer or periodic wake.
    orientForSolar(FALSE,TRUE,FALSE,TIME:SECONDS+60).
    PRINT "PARKED FOR SURVEY: choose a landing site when the maps are ready.".
    PRINT "No deorbit will start until you explicitly select the site.".
    IF SHIP:BODY:NAME = "Ike" AND LIST("ike_lander_ops","ike_lander"):CONTAINS(stateGet("mission_id","")) {
        PRINT "If the transfer separator is untagged, first run RUNPATH("+CHAR(34)+"0:/cmd/taglander.ks"+CHAR(34)+").".
        PRINT "Exact waypoint by default. For a nearby flat site use RUNPATH("+CHAR(34)+"0:/cmd/landsite.ks"+CHAR(34)+",500).".
        PRINT "Prefer high Sun for the roof panel. Direct Kerbin visibility required.".
    }
    PRINT "Select a waypoint on this body, then run:".
    PRINT "RUNPATH(" + CHAR(34) + "0:/cmd/landsite.ks" + CHAR(34) + ").".
    PRINT "Or pass LEXICON(lat,latitude,lng,longitude) with quoted keys and numeric degrees.".
    PRINT "Then REBOOT. The command preserves the mission and checks orbital reachability.".
    mLogSummary("STATS landing-review body=" + SHIP:BODY:NAME + " automaticResume=False"
        + " inc=" + SHIP:ORBIT:INCLINATION + " remainingDv=" + SHIP:DELTAV:VACUUM).
    yieldToPrompt().
}
