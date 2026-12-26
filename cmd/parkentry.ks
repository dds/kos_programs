// Stop an inbound SAMPLE_ENTRY coast at 1x, then RUNPATH("0:/cmd/parkentry.ks").
// Fly one radial-out burn. Leave the existing capsule return intact for
// an outbound REBOOT near the next apoapsis.
@LAZYGLOBAL OFF.

LOCAL FUNCTION _parkEntryOrbit {
    PARAMETER path_.
    IF path_:BODY <> SHIP:BODY OR path_:HASNEXTPATCH
            OR NOT (path_:ECCENTRICITY > 0 AND path_:ECCENTRICITY < 1
                AND path_:PERIAPSIS >= 95000 AND path_:PERIAPSIS <= 105000
                AND path_:APOAPSIS > path_:PERIAPSIS
                AND path_:APOAPSIS < SHIP:BODY:SOIRADIUS-SHIP:BODY:RADIUS) { RETURN FALSE. }
    // The next SAMPLE_ENTRY can lower Pe at Ap with its existing 20 m/s cap.
    LOCAL ra IS SHIP:BODY:RADIUS+path_:APOAPSIS.
    LOCAL rp IS SHIP:BODY:RADIUS+path_:PERIAPSIS.
    LOCAL goal IS SHIP:BODY:RADIUS+45500.
    LOCAL factor IS 2*SHIP:BODY:MU/ra.
    LOCAL repair IS SQRT(factor*rp/(ra+rp))-SQRT(factor*goal/(ra+goal)).
    RETURN repair > 0.05 AND repair <= 18.
}

LOCAL FUNCTION _cmdParkEntry {
    RUNPATH("1:/lib/boot_lib").
    bootPreamble().
    bootLibLoadList(LIST("sample_storage","maneuver")).
    IF NOT BOOT_LIB_RAN:CONTAINS("sample_storage") OR NOT BOOT_LIB_RAN:CONTAINS("maneuver") {
        PRINT "Parking libraries unavailable. Restore link and retry.". RETURN.
    }
    LOCAL plan IS stateGet("sample_plan",LEXICON()).
    LOCAL dc IS sampleSeparator("return_decoupler").
    IF NOT sampleIdle() OR SHIP:BODY:NAME <> "Kerbin" OR stateGet("phase","") <> "SAMPLE_ENTRY"
            OR stateGet("mission_id","") <> "kerbin_return" OR dc = 0 OR dc:STAGE <> 0
            OR NOT plan:HASKEY("firstPass") OR NOT plan["firstPass"]
            OR NOT plan:HASKEY("capsule") OR plan["capsule"] <> dc:UID
            OR NOT plan:HASKEY("core") OR plan["core"] <> CORE:PART:UID
            OR NOT plan:HASKEY("launch") OR plan["launch"] <> stateGetNum("launch_time",-1)
            OR stateGet("sample_capsule_attempt",FALSE) OR stateGet("aerobrake_ap_active",FALSE) {
        PRINT "Need idle first-pass SAMPLE_ENTRY at 1x, intact capsule, no node or burn, Abort clear.". RETURN.
    }
    LOCAL FUNCTION inbound {
        RETURN NOT ABORT AND SHIP = KUNIVERSE:ACTIVEVESSEL AND WARP = 0
            AND SHIP:BODY:NAME = "Kerbin" AND STAGE:NUMBER = 1
            AND SHIP:VERTICALSPEED < 0 AND SHIP:ALTITUDE > 500000
            AND SHIP:PERIAPSIS >= 45500 AND SHIP:PERIAPSIS <= 46500
            AND SHIP:ORBIT:ECCENTRICITY < 1 AND NOT SHIP:ORBIT:HASNEXTPATCH
            AND ETA:PERIAPSIS > 1500 AND SHIP:THRUST <= 0.001.
    }
    IF NOT inbound() OR ETA:PERIAPSIS < 1800 OR NOT ADDONS:KAC:AVAILABLE {
        PRINT "Need KAC, stage 1 and a bound inbound 46 km Pe at least 30 min away.". RETURN.
    }
    LOCAL epoch IS TIME:SECONDS+120.
    LOCAL low IS 0.
    LOCAL high IS 60.
    LOCAL radial IS high.
    LOCAL nd IS NODE(epoch,radial,0,0).
    ADD nd.
    LOCAL FUNCTION owned {
        RETURN HASNODE AND ALLNODES:LENGTH = 1 AND NEXTNODE = nd AND ABS(nd:TIME-epoch) < 0.1
            AND ABS(nd:RADIALOUT-radial) < 0.001 AND nd:NORMAL = 0 AND nd:PROGRADE = 0.
    }
    LOCAL FUNCTION valid {
        RETURN inbound() AND owned() AND radial > 0.5 AND radial <= 60
            AND ABS(nd:DELTAV:MAG-radial) <= 0.1 AND _parkEntryOrbit(nd:ORBIT)
            AND sampleSeparator("return_decoupler") = dc.
    }
    // Only the future native node supplies Pe. A prograde burn assuming
    // current altitude is apoapsis would be wrong on a steep approach.
    WAIT 0.2.
    UNTIL high-low < 0.001 OR NOT owned() OR NOT inbound() OR nd:ETA < 85 {
        IF nd:ORBIT:PERIAPSIS >= 100000 { SET high TO radial. }
        ELSE { SET low TO radial. }
        IF low >= high { BREAK. }
        SET radial TO (low+high)/2.
        SET nd:RADIALOUT TO radial.
        WAIT 0.1.
    }
    IF NOT valid() OR nd:ETA < 75 OR ABS(nd:ORBIT:PERIAPSIS-100000) > 250
            OR NOT (MIN(STAGE:DELTAV:VACUUM,SHIP:DELTAV:VACUUM) >= radial+30
                AND SHIP:MASS > 0 AND SHIP:AVAILABLETHRUST*25 > SHIP:MASS*radial) {
        IF owned() { REMOVE nd. }
        PRINT "Parking refused. Check trajectory, node, active stage and fuel. No burn.". RETURN.
    }
    LOCAL FUNCTION ignition {
        PARAMETER candidate.
        RETURN candidate = nd AND valid() AND nd:ETA > 0
            AND VANG(SHIP:FACING:FOREVECTOR,nd:BURNVECTOR) <= 2.
    }
    SET COAST_AUTO_WARP TO 0.
    SET BURN_STAGE_LIMIT TO STAGE:NUMBER.
    PRINT "Parking at 100 km Pe. Radial out "+ROUND(radial,2)+" m/s in "+ROUND(nd:ETA)+"s.".
    LOCAL ok IS executeManeuver(0,ignition@).
    IF NOT thrustCutoffOk() { PRINT "Check throttle now!". RETURN. }
    PRINT "Actual Pe/Ap km "+ROUND(SHIP:PERIAPSIS/1000,2)+"/"+ROUND(SHIP:APOAPSIS/1000,1).
    IF NOT ok OR NOT sampleIdle() OR SHIP:BODY:NAME <> "Kerbin"
            OR NOT _parkEntryOrbit(SHIP:ORBIT) OR NOT (ETA:APOAPSIS > 1200 AND ETA:APOAPSIS < 1e8) {
        PRINT "Parking unconfirmed. Inspect orbit and burn report before switching.". RETURN.
    }
    LOCAL wake IS TIME:SECONDS+ETA:APOAPSIS-900.
    LOCAL alarm IS kacEnsureAlarm("Aerobrake coast wake",wake,
        "Parked capsule. Switch here and REBOOT for entry Pe repair at apoapsis.",1).
    IF alarm = "" { PRINT "Set a manual reminder 15 min before Ap. KAC unavailable.". }
    PRINT "PARKED. Leave SAMPLE_ENTRY stopped. REBOOT outbound 15 min before Ap.".
    PRINT "Return wake UT "+ROUND(wake,1)+" KAC="+(alarm <> "").
}

_cmdParkEntry().
