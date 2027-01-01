// Plan a local airless rocket-hop route, retaining the current return mission.
// Stops after EVERY touchdown for operator science/review. No ignition here.
// RUNPATH("0:/cmd/hoproute.ks", LIST(LIST(lat1,lng1),LIST(lat2,lng2)), 700).
@LAZYGLOBAL OFF.
PARAMETER sites.
PARAMETER returnReserveDv IS -1.
PARAMETER toleranceM IS -1.
PARAMETER pitchDeg IS 45.
PARAMETER maxBurnSeconds IS 90.
PARAMETER maxApKm IS 6.5.
PARAMETER hopTwr IS 2.5.

LOCAL FUNCTION _cmdHoproute {
    RUNPATH("1:/lib/boot_lib").
    bootPreamble().
    IF ABORT OR SHIP:STATUS <> "LANDED" OR SHIP:BODY:ATM:EXISTS OR HASNODE
            OR SHIP:THRUST > 0.001 OR SHIP:CONTROL:MAINTHROTTLE > 0
            OR SHIP:CONTROL:PILOTMAINTHROTTLE > 0 {
        PRINT "Hop route requires airless surface contact, no node, Abort clear and all throttles off.".
        RETURN.
    }
    IF sites:LENGTH = 0 OR sites:LENGTH > 16
            OR pitchDeg < 20 OR pitchDeg > 80
            OR maxBurnSeconds <= 0 OR maxApKm <= 0 OR hopTwr <= 1 {
        PRINT "Invalid route or limits; use 1-16 sites, positive limits, pitch 20-80 and vertical TWR >1.".
        RETURN.
    }
    FOR site IN sites {
        IF site:LENGTH <> 2 { PRINT "Each site must be LIST(latitude,longitude).". RETURN. }
        IF ABS(site[0]) > 90 OR ABS(site[1]) > 180 { PRINT "Invalid latitude/longitude.". RETURN. }
    }
    bootLibLoad("hop").
    // Load defaults before applying the selected mission so its floor,
    // return settings and unrelated overrides win. Do not replace its ID.
    IF NOT bootApplyMissionConfig(stateGet("vehicle",""),stateGet("mission_id",""),HOMECONNECTION:ISCONNECTED) {
        PRINT "Current mission unavailable; no hop route saved.". RETURN.
    }
    IF stateGet("hop_route_active",FALSE) {
        PRINT "Route active. Use cmd/hop.ks with a selected waypoint or coordinates at review.". RETURN.
    }
    // Resolve omitted arguments only after loading the mission.
    IF returnReserveDv = -1 { SET returnReserveDv TO HOP_RETURN_RESERVE_DV. }
    IF NOT (returnReserveDv >= 0) { PRINT "Invalid hop reserve.". RETURN. }
    IF toleranceM = -1 { SET toleranceM TO HOP_TOLERANCE. }
    IF NOT (toleranceM >= 50) { PRINT "Hop tolerance must be at least 50 m.". RETURN. }
    IF sites:LENGTH = 1 AND NOT hopNewSiteOk(sites[0],toleranceM) { RETURN. }
    IF SEQUENCE:LENGTH = 0 { PRINT "Current mission has no return/finish sequence to preserve.". RETURN. }
    IF NOT vesselLandingPrepareRoles() { PRINT "Invalid landing/return stage roles.". RETURN. }
    SET HOP_PITCH TO pitchDeg.
    SET HOP_MAX_AP_KM TO maxApKm.
    SET HOP_MAX_BURN_SECONDS TO maxBurnSeconds.
    LOCAL previousReserve IS HOP_RETURN_RESERVE_DV.
    SET HOP_RETURN_RESERVE_DV TO returnReserveDv.
    LOCAL previousLat IS SHIP:LATITUDE.
    LOCAL previousLng IS SHIP:LONGITUDE.
    LOCAL firstLeg IS TRUE.
    FOR site IN sites {
        LOCAL legRange IS geoDistance(previousLat,previousLng,site[0],site[1]).
        IF NOT hopRouteRangeOk(legRange) { RETURN. }
        IF firstLeg AND (NOT hopRouteFuelOk(legRange) OR NOT hopConditionsOk(site)) { RETURN. }
        SET firstLeg TO FALSE.
        IF NOT hopSiteSlopeOk(site) { RETURN. }
        SET previousLat TO site[0]. SET previousLng TO site[1].
    }
    LOCAL visitId IS 0.
    IF sites:LENGTH = 1 AND SEQUENCE:CONTAINS("SURFACE_REVIEW") AND NOT SEQUENCE:CONTAINS("SURFACE_RETURN_SETUP") {
        SET visitId TO stateGetNum("surface_visit",0)+1.
    }
    hopArmRoute(sites,toleranceM,maxBurnSeconds,hopTwr,visitId,previousReserve).
    PRINT "Route saved. Review sites/limits before REBOOT. to launch.".
    PRINT "Each settled landing stops for science and operator review.".
}

_cmdHoproute().
