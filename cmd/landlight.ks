// ============================================================
// landlight.ks — Preview/apply a lit ground-track site from moon orbit.
// RUNPATH("0:/cmd/landlight.ks").
// RUNPATH("0:/cmd/landlight.ks", "apply", "MORNING", 1).
// RUNPATH("0:/cmd/landlight.ks", "preview", "AFTERNOON", 1).
// RUNPATH("0:/cmd/landlight.ks", "status"). // saved policy/site, live geometry
// RUNPATH("0:/cmd/landlight.ks", "policy", "ANY", 1). // keep the fixed site/node
// RUNPATH("0:/cmd/landlight.ks", "policy", "SUNLIT", 1, 4). // direct, 4 deg minimum
// RUNPATH("0:/cmd/landlight.ks","policy","SUNLIT",1,-1,4). // Sun >= 4, keep radio minimum
// Radio flag: 1 requires direct Kerbin view; 0 permits offline landing.
// Omit it to inherit the shared body/relay policy.
// Apply replaces the unflown deorbit node/target, preserving mission intent.
// ============================================================
@LAZYGLOBAL OFF.
PARAMETER action IS "preview", mode IS "", requireKerbin IS -1, minKerbinDeg IS -1, minSunDeg IS -1.

LOCAL FUNCTION _cmdLandlight {
    IF minSunDeg <> -1 {
        IF NOT minSunDeg:ISTYPE("Scalar") OR action <> "policy" OR mode <> "SUNLIT"
                OR NOT (minSunDeg > 0 AND minSunDeg <= 90) {
            PRINT "Set a positive Sun minimum only with policy and SUNLIT.". RETURN.
        }
    }
    IF minKerbinDeg <> -1 {
        IF NOT minKerbinDeg:ISTYPE("Scalar") OR action <> "policy" OR requireKerbin <> 1
                OR NOT (minKerbinDeg > 0 AND minKerbinDeg <= 90) {
            PRINT "An explicit Kerbin minimum requires policy, direct view (1) and a positive angle up to 90 degrees.". RETURN.
        }
    }
    IF action <> "preview" AND action <> "apply" AND action <> "status" AND action <> "policy" {
        PRINT "Use status/preview/apply/policy, mode ANY/SUNLIT/MORNING/AFTERNOON, Kerbin view 0/1.". RETURN.
    }
    IF (mode <> "" AND mode <> "ANY" AND mode <> "SUNLIT" AND mode <> "MORNING" AND mode <> "AFTERNOON")
            OR (requireKerbin <> -1 AND requireKerbin <> 0 AND requireKerbin <> 1) {
        PRINT "Invalid light mode or Kerbin-view flag.". RETURN.
    }
    RUNPATH("1:/lib/boot_lib").
    bootPreamble().
    bootLibLoad("landing_deorbit").
    // Current flights can still have an older dependency manifest until
    // reboot. Load explicitly after the existing landing config/math deps.
    bootLibLoad("landing_light_math").
    bootLibLoad("landing_light").
    IF action <> "policy" AND action <> "status" {
        bootLibLoad("landing_light_search").
        bootLibLoad("landing_light_wait").
    }
    LOCAL vehicle IS stateGet("vehicle", "").
    LOCAL mid IS stateGet("mission_id", "").
    IF vehicle = "" OR mid = "" { PRINT "No selected mission; nothing changed.". RETURN. }
    // Cached profiles are normally KSM, not source. Use the normal resolver
    // and restore the existing per-flight overrides before editing policy.
    IF NOT bootApplyMissionConfig(vehicle,mid,HOMECONNECTION:ISCONNECTED) { RETURN. }
    IF mode = "" { SET mode TO LANDING_LIGHT_MODE. }
    IF minSunDeg > 0 AND minSunDeg > LANDING_SUN_MAX_ELEV {
        PRINT "Sun minimum exceeds the configured maximum.". RETURN.
    }
    IF action = "status" {
        PRINT "Saved light policy=" + LANDING_LIGHT_MODE + "; require Kerbin=" + landingRequireKerbin()
            + "; radio mode=" + LANDING_RADIO_MODE
            + "; Sun minimum=" + LANDING_SUN_MIN_ELEV
            + "; minimum Kerbin elevation=" + LANDING_KERBIN_MIN_ELEV + " deg.".
        LOCAL targetInfo IS landingResolveTarget().
        IF NOT targetInfo["FOUND"] { PRINT "No saved landing target resolved.". RETURN. }
        LOCAL geo IS LATLNG(targetInfo["LAT"], targetInfo["LNG"]).
        LOCAL liveKerbin IS landingKerbinElevationNow(geo:LAT, geo:LNG).
        LOCAL predicted IS landingLightAt(geo:LAT, geo:LNG, TIME:SECONDS + 1800).
        PRINT "Saved target=" + ROUND(geo:LAT,4) + "," + ROUND(geo:LNG,4).
        PRINT "Kerbin elevation at target NOW (live positions)=" + ROUND(liveKerbin,2) + " deg.".
        IF landingRequireKerbin() > 0 AND liveKerbin < LANDING_KERBIN_MIN_ELEV {
            PRINT "Direct Kerbin elevation is below the configured minimum.".
        }
        PRINT "Target T+1800s: Kerbin=" + ROUND(predicted["KERBIN"],2)
            + " Sun=" + ROUND(predicted["SUN"],2) + " deg; reason=" + predicted["REASON"].
        PRINT "Current vessel home connection=" + HOMECONNECTION:ISCONNECTED + " (not a surface-site forecast).".
        RETURN.
    }
    IF stateGet("phase", "") <> "LAND_DEORBIT"
            OR stateGet("deorbit_burn_started", "false") = "true"
            OR (SHIP:BODY:NAME <> "Mun" AND SHIP:BODY:NAME <> "Minmus")
            OR SHIP:STATUS <> "ORBITING" OR SHIP:PERIAPSIS <= 0
            OR SHIP:ORBIT:ECCENTRICITY >= 1 {
        PRINT "Requires LAND_DEORBIT in a bound Mun/Minmus parking orbit. Do not use after deorbit ignition.". RETURN.
    }
    IF ABORT OR SHIP:THRUST > 0.001 OR SHIP:CONTROL:MAINTHROTTLE > 0
            OR SHIP:CONTROL:PILOTMAINTHROTTLE > 0 {
        PRINT "Requires abort clear, zero throttle and zero thrust.". RETURN.
    }
    LOCAL selectedBody IS SHIP:BODY.
    SET WARP TO 0.
    UNTIL KUNIVERSE:TIMEWARP:ISSETTLED { WAIT 0.1. }
    IF action = "policy" {
        IF SHIP <> KUNIVERSE:ACTIVEVESSEL OR SHIP:BODY <> selectedBody
                OR SHIP:STATUS <> "ORBITING" OR NOT (SHIP:PERIAPSIS > 0)
                OR NOT (SHIP:ORBIT:ECCENTRICITY >= 0 AND SHIP:ORBIT:ECCENTRICITY < 1)
                OR SHIP:ORBIT:HASNEXTPATCH OR ABORT
                OR NOT (SHIP:THRUST <= 0.001 AND SHIP:CONTROL:MAINTHROTTLE <= 0
                    AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0)
                OR stateGet("vehicle", "") <> vehicle OR stateGet("mission_id", "") <> mid
                OR stateGet("phase", "") <> "LAND_DEORBIT"
                OR stateGet("deorbit_burn_started", "false") = "true"
                OR (stateGet("burn_pending", "false") = "true"
                    AND stateGet("burn_started", "false") = "true") {
            PRINT "Policy change requires the same active, idle, unflown LAND_DEORBIT orbit. Nothing changed.".
            RETURN.
        }
        LOCAL values IS LEXICON("LANDING_LIGHT_MODE",mode).
        IF minSunDeg > 0 {
            SET values["LANDING_SUN_MIN_ELEV"] TO minSunDeg.
            PRINT "Sun minimum for this flight = "+minSunDeg+" deg. Check local shadows.".
        }
        IF minKerbinDeg > 0 {
            SET values["LANDING_KERBIN_MIN_ELEV"] TO minKerbinDeg.
            PRINT "Direct Kerbin minimum for this flight = " + minKerbinDeg + " deg. Terrain can still block the link.".
        }
        IF requireKerbin >= 0 {
            SET values["LANDING_REQUIRE_KERBIN"] TO requireKerbin.
            SET values["LANDING_RADIO_MODE"] TO "OFFLINE".
            IF requireKerbin > 0 { SET values["LANDING_RADIO_MODE"] TO "DIRECT". }
        }
        missionOverrideUpdate(values).
        PRINT "Landing policy saved; target, node, phase and return settings preserved.".
        PRINT "REBOOT. to revalidate/plan the same landing site under this policy. No burn started.".
        RETURN.
    }
    SET LANDING_LIGHT_MODE TO mode.
    IF requireKerbin >= 0 {
        SET LANDING_REQUIRE_KERBIN TO requireKerbin.
        SET LANDING_RADIO_MODE TO "OFFLINE".
        IF requireKerbin > 0 { SET LANDING_RADIO_MODE TO "DIRECT". }
    }
    PRINT "Searching ground track: " + mode + ", require Kerbin=" + landingRequireKerbin().
    PRINT "Economy planning region radius=" + landingPlanningRadius() + "m; final terrain/site checks still required.".
    LOCAL site IS landingLitGroundTrack().
    IF NOT site["FOUND"] {
        PRINT "No eligible site within " + LANDING_LIGHT_SCAN_ORBITS + " orbits; last rejection=" + site["REASON"].
        PRINT "Node, target overrides and phase preserved. Review orbit/policy or wait for another solar phase.". RETURN.
    }
    PRINT "Site " + ROUND(site["LAT"],4) + ", " + ROUND(site["LNG"],4)
        + "  pass T+" + ROUND(site["UT"] - TIME:SECONDS,0) + "s".
    PRINT "Sun elevation=" + ROUND(site["SUN"],1) + " deg; Kerbin=" + ROUND(site["KERBIN"],1) + " deg.".
    LOCAL kerbinNow IS landingKerbinElevationNow(site["LAT"], site["LNG"]).
    PRINT "Kerbin at this site NOW (independent live positions)=" + ROUND(kerbinNow,1) + " deg.".
    PRINT "Geometric screen only: terrain shadows, antenna range and relay routing are not verified.".
    IF action = "preview" {
        PRINT "Preview complete; node and saved mission unchanged. Use apply to select, then REBOOT.". RETURN.
    }
    // Recheck live conditions after the search, before changing saved intent.
    IF ABORT OR SHIP:STATUS <> "ORBITING" OR SHIP:THRUST > 0.001
            OR SHIP:CONTROL:MAINTHROTTLE > 0 OR SHIP:CONTROL:PILOTMAINTHROTTLE > 0 {
        PRINT "Vehicle state changed during search; nothing applied.". RETURN.
    }
    missionOverrideUpdate(LEXICON("TARGET_LAT", site["LAT"], "TARGET_LNG", site["LNG"],
        "TARGET_LOCK", 1, "TARGET_WAYPOINT", "", "LANDING_USE_WAYPOINTS", 0,
        "LANDING_SKIP_TARGET_SEARCH", 0, "LANDING_LIGHT_MODE", mode,
        "LANDING_REQUIRE_KERBIN", LANDING_REQUIRE_KERBIN,
        "LANDING_RADIO_MODE", LANDING_RADIO_MODE)).
    landingLightWaitClear().
    UNTIL NOT HASNODE { REMOVE NEXTNODE. WAIT 0. }
    PRINT "Applied site; old unflown deorbit node removed. Mission/return sequence preserved.".
    PRINT "REBOOT when ready to plan and execute the new deorbit. No burn was started by this command.".
}

_cmdLandlight().
