// Stop an inbound SAMPLE_ENTRY coast at 1x, then RUNPATH("0:/cmd/parkentry.ks").
// After a missed pass on an outbound escape, use the "recapture" argument.
// Fly one burn. Leave the existing capsule return intact for
// an outbound REBOOT near the next apoapsis.
@LAZYGLOBAL OFF.
PARAMETER action IS "park".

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
    LOCAL recapture IS action = "recapture".
    IF NOT recapture AND action <> "park" { PRINT "Use park or recapture.". RETURN. }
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
    LOCAL FUNCTION coastOk {
        RETURN NOT ABORT AND SHIP = KUNIVERSE:ACTIVEVESSEL AND WARP = 0
            AND SHIP:BODY:NAME = "Kerbin" AND STAGE:NUMBER = 1
            AND SHIP:ALTITUDE > 500000 AND SHIP:THRUST <= 0.001
            AND SHIP:PERIAPSIS >= 45500 AND SHIP:PERIAPSIS <= 46500
            AND SHIP:ORBIT:ECCENTRICITY < 1
            AND ((recapture AND SHIP:VERTICALSPEED > 0)
                OR (NOT recapture AND SHIP:VERTICALSPEED < 0
                    AND NOT SHIP:ORBIT:HASNEXTPATCH AND ETA:PERIAPSIS > 1500)).
    }
    IF NOT coastOk() OR NOT ADDONS:KAC:AVAILABLE OR (NOT recapture AND ETA:PERIAPSIS < 1800) {
        PRINT "Need KAC, stage 1, 46 km Pe and correct direction. Inbound needs 30 min to Pe.". RETURN.
    }
    LOCAL epoch IS TIME:SECONDS+120.
    LOCAL low IS 0.
    LOCAL high IS 60.
    LOCAL radial IS high.
    LOCAL pro IS 0.
    LOCAL goalAp IS 0.
    LOCAL reserve IS 30.
    LOCAL maxSeconds IS 25.
    IF recapture {
        LOCAL world IS SHIP:BODY.
        IF NOT SHIP:ORBIT:HASNEXTPATCH OR SHIP:ORBIT:NEXTPATCH:BODY <> world:BODY
                OR SHIP:ORBIT:NEXTPATCHETA <= 600 OR SHIP:APOAPSIS+world:RADIUS <= world:SOIRADIUS {
            PRINT "Need an outbound Kerbin escape to the Sun after a missed pass.". RETURN.
        }
        // Use the unmodified patch at node time. Match energy and angular
        // momentum on the outbound leg, then rotate into the node frame.
        LOCAL r IS (POSITIONAT(SHIP,epoch)-world:POSITION):MAG.
        LOCAL rp IS world:RADIUS+100000.
        LOCAL ra IS MAX(35000000,1.25*r).
        IF NOT (r > rp AND ra < 0.95*world:SOIRADIUS) {
            PRINT "Outside recapture range. No burn.". RETURN.
        }
        LOCAL mu IS world:MU.
        LOCAL speed IS SQRT(mu*(2/r-1/SHIP:ORBIT:SEMIMAJORAXIS)).
        LOCAL tangent IS SQRT(mu*(world:RADIUS+SHIP:PERIAPSIS)*(1+SHIP:ORBIT:ECCENTRICITY))/r.
        LOCAL outward IS SQRT(MAX(0,speed^2-tangent^2)).
        LOCAL newT IS SQRT(2*mu*rp*ra/(rp+ra))/r.
        LOCAL newOut IS SQRT(2*mu*(ra-r)*(r-rp)/((ra+rp)*r^2)).
        SET pro TO (newOut*outward+newT*tangent)/speed-speed.
        SET radial TO (newOut*tangent-newT*outward)/speed.
        SET goalAp TO ra-world:RADIUS.
        SET reserve TO 100.
        SET maxSeconds TO 60.
    }
    LOCAL nd IS NODE(epoch,radial,0,pro).
    ADD nd.
    LOCAL FUNCTION owned {
        RETURN HASNODE AND ALLNODES:LENGTH = 1 AND NEXTNODE = nd AND ABS(nd:TIME-epoch) < 0.1
            AND ABS(nd:RADIALOUT-radial) < 0.001 AND nd:NORMAL = 0 AND ABS(nd:PROGRADE-pro) < 0.001.
    }
    LOCAL FUNCTION valid {
        LOCAL cost IS SQRT(radial^2+pro^2).
        RETURN coastOk() AND owned() AND cost > 0.5
            AND ((recapture AND pro < 0 AND cost <= 300 AND ABS(nd:ORBIT:APOAPSIS-goalAp) < 10000)
                OR (NOT recapture AND radial > 0 AND radial <= 60))
            AND ABS(nd:DELTAV:MAG-cost) <= 0.1 AND _parkEntryOrbit(nd:ORBIT)
            AND sampleSeparator("return_decoupler") = dc.
    }
    // Only the future native node supplies Pe. A prograde burn assuming
    // current altitude is apoapsis would be wrong on a steep approach.
    WAIT 0.2.
    UNTIL recapture OR high-low < 0.001 OR NOT owned() OR NOT coastOk() OR nd:ETA < 85 {
        IF nd:ORBIT:PERIAPSIS >= 100000 { SET high TO radial. }
        ELSE { SET low TO radial. }
        IF low >= high { BREAK. }
        SET radial TO (low+high)/2.
        SET nd:RADIALOUT TO radial.
        WAIT 0.1.
    }
    LOCAL dv IS SQRT(radial^2+pro^2).
    IF NOT valid() OR nd:ETA < 75 OR ABS(nd:ORBIT:PERIAPSIS-100000) > 250
            OR NOT (MIN(STAGE:DELTAV:VACUUM,SHIP:DELTAV:VACUUM) >= dv+reserve
                AND SHIP:MASS > 0 AND SHIP:AVAILABLETHRUST*maxSeconds > SHIP:MASS*dv) {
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
    PRINT "Parking at 100 km Pe. Burn "+ROUND(dv,2)+" m/s in "+ROUND(nd:ETA)+"s.".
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
