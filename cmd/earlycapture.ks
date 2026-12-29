// RUNPATH("0:/cmd/earlycapture.ks"). Executes a temporary Mun or Minmus capture.
// Stop the waiting program first. Keep the unflown Pe node in place.
@LAZYGLOBAL OFF.

LOCAL FUNCTION _cmdEarlyCapture {
    RUNPATH("1:/lib/boot_lib").
    bootPreamble().
    bootLibLoadList(LIST("orbit_burn_recovery")).
    IF NOT BOOT_LIB_RAN:CONTAINS("orbit_burn_recovery") { PRINT "Capture libraries unavailable.". RETURN. }

    LOCAL moon IS SHIP:BODY:NAME.
    LOCAL munFlight IS moon = "Mun" AND stateGet("vehicle","") = "4A1"
        AND stateGet("mission_id","") = "mun_lander_return".
    LOCAL goalAp IS 140000.
    LOCAL goalPe IS 15000.
    LOCAL latestLead IS 450.
    LOCAL maxCost IS 220.
    LOCAL reserve IS 900.
    LOCAL shapeCost IS 45.
    IF munFlight {
        SET goalAp TO 800000.
        SET goalPe TO 12000.
        SET latestLead TO 1200.
        SET maxCost TO 300.
        SET reserve TO 1900.
        // Include the later SHAPE burn down to the 4A1 parking orbit.
        SET shapeCost TO 180.
    } ELSE IF moon <> "Minmus" OR stateGet("mission_id","") <> "minmus_contract_lander_return" {
        PRINT "Requires the 4A1 Mun return or Minmus contract lander return.". RETURN.
    }
    LOCAL stageNum IS STAGE:NUMBER.
    LOCAL launch IS stateGetNum("launch_time",0).
    LOCAL mission IS stateGet("mission_id","").
    LOCAL FUNCTION idle {
        RETURN NOT ABORT AND WARP = 0 AND KUNIVERSE:TIMEWARP:ISSETTLED
            AND SHIP = KUNIVERSE:ACTIVEVESSEL AND SHIP:BODY:NAME = moon
            AND SHIP:THRUST >= 0 AND SHIP:THRUST <= 0.001
            AND SHIP:CONTROL:MAINTHROTTLE <= 0 AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0
            AND SHIP:VERTICALSPEED < 0 AND SHIP:ORBIT:ECCENTRICITY > 1
            AND HASNODE AND ALLNODES:LENGTH = 1 AND stateGet("phase","") = "CAPTURE"
            AND stateGet("mission_id","") = mission AND launch > 0 AND launch = stateGetNum("launch_time",0)
            AND STAGE:NUMBER = stageNum AND (NOT munFlight OR stageNum = 3)
            AND stateGet("burn_mission_id","") = stateGet("mission_id","")
            AND stateGetNum("burn_launch_time",-1) = stateGetNum("launch_time",0)
            AND stateGet("burn_phase","") = "CAPTURE" AND stateGet("burn_body","") = moon
            AND stateGet("burn_pending","") = "true" AND stateGet("burn_started","") = "false".
    }
    IF NOT idle() {
        PRINT "Need idle lander, inbound, 1x, Abort clear, single unflown CAPTURE node.". RETURN.
    }
    LOCAL nd IS NEXTNODE.
    LOCAL originalUt IS nd:TIME.
    LOCAL originalPro IS nd:PROGRADE.
    LOCAL oldRad IS nd:RADIALOUT.
    LOCAL peTime IS TIME:SECONDS+ETA:PERIAPSIS.
    LOCAL lead IS peTime-TIME:SECONDS.
    PRINT "Inbound "+moon+" Pe "+ROUND(SHIP:PERIAPSIS)+" m in "+ROUND(lead)+"s.".
    IF lead >= latestLead {
        PRINT "Too early. Original node retained. Retry at 1x near UT "+ROUND(peTime-MIN(480,latestLead-60))+".".
        RETURN.
    }
    IF NOT (lead > 140) {
        PRINT "Too late for early capture. Original node retained.". RETURN.
    }
    LOCAL floorPe IS goalPe-2000.
    IF NOT (SHIP:PERIAPSIS >= floorPe AND SHIP:PERIAPSIS <= 20000) {
        PRINT "Pe outside "+(floorPe/1000)+"-20 km. Original node retained.". RETURN.
    }
    LOCAL savedShift IS originalUt-stateGetNum("burn_node_time",-1).
    LOCAL dvShift IS nd:DELTAV:MAG-stateGetNum("burn_dv",-1).
    IF NOT (ABS(savedShift) < 0.5 AND ABS(originalUt-peTime) < 5
            AND ABS(dvShift) < 0.25 AND originalPro < 0 AND nd:NORMAL = 0 AND ABS(oldRad) < 0.01) {
        PRINT "Original capture mismatch. Node unchanged.".
        PRINT "UT drift "+ROUND(savedShift,3)+"s, Pe offset "+ROUND(originalUt-peTime,3)+"s, dV drift "+ROUND(dvShift,4).
        PRINT "Prograde "+originalPro+" normal "+nd:NORMAL+" radial "+oldRad.
        RETURN.
    }

    // Hyperbolic Kepler equation on the incoming branch. Future ship
    // vectors can include the parent's velocity. Use only live elements.
    LOCAL epoch IS TIME:SECONDS+65.
    LOCAL mu IS SHIP:BODY:MU.
    LOCAL scale IS -SHIP:ORBIT:SEMIMAJORAXIS.
    LOCAL ecc IS SHIP:ORBIT:ECCENTRICITY.
    LOCAL mean IS (peTime-epoch)*SQRT(mu/(scale^3)).
    LOCAL low IS 0.
    LOCAL high IS 6.
    UNTIL high-low < 0.0000001 {
        LOCAL mid IS (low+high)/2.
        LOCAL ex IS 2.718281828459045^mid.
        IF ecc*(ex-1/ex)/2-mid < mean { SET low TO mid. }
        ELSE { SET high TO mid. }
    }
    LOCAL expH IS 2.718281828459045^low.
    LOCAL radiusAtBurn IS scale*(ecc*(expH+1/expH)/2-1).
    LOCAL rp IS SHIP:BODY:RADIUS+goalPe.
    LOCAL ra IS SHIP:BODY:RADIUS+goalAp.
    LOCAL r IS radiusAtBurn.
    IF NOT (r > rp AND r < ra AND scale > 0) { PRINT "Outside temporary orbit. Node unchanged.". RETURN. }
    LOCAL speed IS SQRT(mu*(2/r+1/scale)).
    LOCAL tangent IS SQRT(mu*scale*(ecc^2-1))/r.
    LOCAL inward IS SQRT(MAX(0,speed^2-tangent^2)).
    LOCAL newT IS SQRT(2*mu*rp*ra/(rp+ra))/r.
    LOCAL newIn IS SQRT(MAX(0,mu*(2/r-2/(rp+ra))-newT^2)).
    // KSP radial-out is perpendicular to velocity, not local vertical.
    LOCAL pro IS (newIn*inward+newT*tangent)/speed-speed.
    LOCAL rad IS (newT*inward-newIn*tangent)/speed.
    LOCAL dv IS SQRT(pro^2+rad^2).
    LOCAL FUNCTION funded {
        RETURN dv > 0 AND dv < maxCost AND STAGE:DELTAV:VACUUM >= dv+5
            AND (NOT munFlight OR STAGE:DELTAV:VACUUM >= dv+shapeCost+5)
            AND SHIP:DELTAV:VACUUM >= dv+reserve+shapeCost+5 AND SHIP:DELTAV:VACUUM < 1e30
            AND SHIP:AVAILABLETHRUST*25 > dv*SHIP:MASS.
    }
    IF NOT idle() OR NEXTNODE <> nd OR NOT funded() OR ABS(nd:TIME-originalUt) >= 0.5
            OR nd:PROGRADE <> originalPro OR nd:RADIALOUT <> oldRad OR nd:NORMAL <> 0 {
        PRINT "Check active stage, thrust, reserve or node. Need "+ROUND(dv,1)+" m/s. No change.". RETURN.
    }
    SET nd:TIME TO epoch.
    SET nd:PROGRADE TO pro.
    SET nd:RADIALOUT TO rad.
    WAIT 0.3.
    LOCAL FUNCTION valid {
        PARAMETER candidate.
        IF NOT idle() OR NEXTNODE <> candidate OR NOT funded() { RETURN FALSE. }
        LOCAL patch IS candidate:ORBIT.
        RETURN ABS(candidate:TIME-epoch) < 0.5 AND ABS(candidate:DELTAV:MAG-dv) < 0.25
            AND ABS(candidate:PROGRADE-pro) < 0.1 AND ABS(candidate:RADIALOUT-rad) < 0.1
            AND ABS(candidate:NORMAL) < 0.01 AND patch:BODY = SHIP:BODY
            AND patch:ECCENTRICITY < 1 AND NOT patch:HASNEXTPATCH
            AND ABS(patch:PERIAPSIS-goalPe) < 500 AND ABS(patch:APOAPSIS-goalAp) < 3000.
    }
    IF NOT valid(nd) OR nd:ETA < 50 {
        IF HASNODE AND NEXTNODE = nd AND ALLNODES:LENGTH = 1 AND ABS(nd:TIME-epoch) < 0.5
                AND ABS(nd:PROGRADE-pro) < 0.01 AND ABS(nd:RADIALOUT-rad) < 0.01 AND nd:NORMAL = 0 {
            SET nd:TIME TO originalUt. SET nd:PROGRADE TO originalPro. SET nd:RADIALOUT TO oldRad.
        }
        PRINT "Early capture failed native validation. No burn. Inspect node.". RETURN.
    }
    LOCAL FUNCTION ignition {
        PARAMETER candidate.
        RETURN candidate = nd AND valid(candidate) AND candidate:ETA > 0
            AND VANG(SHIP:FACING:FOREVECTOR,candidate:BURNVECTOR) <= 2.
    }
    SET COAST_AUTO_WARP TO 0.
    SET BURN_STAGE_LIMIT TO STAGE:NUMBER.
    PRINT "Early capture "+ROUND(dv,1)+" m/s in "+ROUND(nd:ETA)+"s. Pe/Ap "
        +ROUND(nd:ORBIT:PERIAPSIS)+"/"+ROUND(nd:ORBIT:APOAPSIS)+" m.".
    LOCAL ok IS executeManeuver(0,ignition@).
    IF NOT thrustCutoffOk() { PRINT "Check throttle now!". RETURN. }
    IF NOT ok { SET ok TO orbitBurnRecover("CAPTURE",floorPe,20000). }
    PRINT "Actual "+moon+" Pe/Ap "+ROUND(SHIP:PERIAPSIS)+"/"+ROUND(SHIP:APOAPSIS)+" m.".
    IF NOT ok OR HASNODE OR ABORT OR SHIP:BODY:NAME <> moon
            OR NOT (SHIP:ORBIT:ECCENTRICITY < 1 AND NOT SHIP:ORBIT:HASNEXTPATCH
                AND SHIP:PERIAPSIS >= floorPe AND SHIP:PERIAPSIS <= 20000
                AND SHIP:APOAPSIS < goalAp+60000 AND SHIP:DELTAV:VACUUM >= reserve
                AND (NOT munFlight OR (SHIP:DELTAV:VACUUM >= reserve+shapeCost AND STAGE:NUMBER = stageNum))) {
        PRINT "Check actual orbit and burn report. No further burn scheduled.". RETURN.
    }
    stateSaveReloadState("early capture","SHAPE","SHAPE").
    PRINT "CAPTURE SAFE. Switch away now. REBOOT later for SHAPE.".
}

_cmdEarlyCapture().
