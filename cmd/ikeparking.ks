// Retarget the original, never-ignited high Duna capture in place.
// RUNPATH("0:/cmd/ikeparking.ks"). Inspect the new orbit, then REBOOT.
@LAZYGLOBAL OFF.

LOCAL FUNCTION _ikeParkingOwned {
    PARAMETER nd, pro.
    RETURN HASNODE AND ALLNODES:LENGTH = 1 AND NEXTNODE = nd
        AND SHIP = KUNIVERSE:ACTIVEVESSEL AND SHIP:BODY:NAME = "Duna"
        AND NOT ABORT AND WARP = 0 AND KUNIVERSE:TIMEWARP:ISSETTLED
        AND SHIP:THRUST >= 0 AND SHIP:THRUST <= 0.001
        AND SHIP:CONTROL:MAINTHROTTLE <= 0 AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0
        AND SHIP:ORBIT:ECCENTRICITY > 1 AND SHIP:VERTICALSPEED < 0
        AND stateGet("phase","") = "CAPTURE" AND stateGet("burn_phase","") = "CAPTURE"
        AND stateGet("burn_body","") = "Duna" AND stateGet("burn_pending","") = "true"
        AND stateGet("burn_started","") = "false"
        AND stateGet("burn_mission_id","") = stateGet("mission_id","")
        AND stateGetNum("burn_launch_time",-1) = stateGetNum("launch_time",0)
        AND nd:ETA > 600 AND ABS(nd:ETA-ETA:PERIAPSIS) < 1
        AND ABS(nd:TIME-stateGetNum("burn_node_time",-1)) < 0.01
        AND pro < 0 AND ABS(nd:PROGRADE-pro) < 0.001 AND nd:NORMAL = 0 AND nd:RADIALOUT = 0.
}

LOCAL FUNCTION _cmdIkeParking {
    RUNPATH("1:/lib/boot_lib").
    bootPreamble().
    LOCAL mid IS stateGet("mission_id","").
    LOCAL preview IS stateGet("assist_mcc_preview",LEXICON()).
    IF NOT HOMECONNECTION:ISCONNECTED OR NOT HASNODE OR stateGet("vehicle","") <> "Espoir"
            OR (mid <> "ike_orbital_surveyor" AND mid <> "ike_lander")
            OR stateGet("duna_trial",LEXICON()):LENGTH > 0 OR stateGet("assist_flight",LEXICON()):LENGTH > 0
            OR (preview:HASKEY("status") AND preview["status"] <> "done") {
        PRINT "Need linked Espoir Ike mission with its original powered Duna capture node.". RETURN.
    }
    LOCAL nd IS NEXTNODE.
    LOCAL oldPro IS nd:PROGRADE.
    IF NOT _ikeParkingOwned(nd,oldPro) OR ABS(oldPro+stateGetNum("burn_dv",-1)) > 0.001 {
        PRINT "Need unchanged unflown CAPTURE at Pe, idle 1x, Abort clear and over 600s left.". RETURN.
    }
    LOCAL path_ IS bootArchivePath("missions/Espoir/"+mid).
    IF NOT EXISTS(path_) { PRINT "Missing mission profile.". RETURN. }
    RUNPATH(path_).
    applyMissionOverrides().
    IF NOT (TARGET_AP = 1600000 AND SHIP:PERIAPSIS >= CAPTURE_MIN_PE AND SHIP:PERIAPSIS <= CAPTURE_MAX_PE
            AND CAPTURE_RESERVE_DV >= 0 AND _ikeParkingOwned(nd,oldPro)
            AND ABS(nd:ORBIT:APOAPSIS-2880000) < 3000) {
        PRINT "Check profile, incoming Pe and original 2880 km Ap. Node unchanged.". RETURN.
    }
    LOCAL planet IS SHIP:BODY.
    LOCAL rp IS planet:RADIUS+SHIP:PERIAPSIS.
    LOCAL pro IS SQRT(planet:MU*(2/rp-2/(rp+planet:RADIUS+TARGET_AP)))
        - SQRT(planet:MU*(2/rp-1/SHIP:ORBIT:SEMIMAJORAXIS)).
    IF NOT (pro < oldPro AND oldPro-pro < 50 AND SHIP:DELTAV:VACUUM >= CAPTURE_RESERVE_DV-pro
            AND SHIP:DELTAV:VACUUM < 1e30 AND _ikeParkingOwned(nd,oldPro)) {
        PRINT "Check capture cost, reserve or controls. Node unchanged.". RETURN.
    }
    SET nd:PROGRADE TO pro.
    WAIT 0.3.
    IF NOT (_ikeParkingOwned(nd,pro) AND nd:ORBIT:BODY = planet AND NOT nd:ORBIT:HASNEXTPATCH
            AND nd:ORBIT:ECCENTRICITY >= 0 AND nd:ORBIT:ECCENTRICITY < 1
            AND nd:ORBIT:PERIAPSIS >= CAPTURE_MIN_PE AND nd:ORBIT:PERIAPSIS <= CAPTURE_MAX_PE
            AND ABS(nd:ORBIT:APOAPSIS-TARGET_AP) < 3000 AND ABS(nd:DELTAV:MAG+pro) < 0.01
            AND SHIP:DELTAV:VACUUM >= CAPTURE_RESERVE_DV-pro AND SHIP:DELTAV:VACUUM < 1e30) {
        IF HASNODE AND NEXTNODE = nd AND ABS(nd:PROGRADE-pro) < 0.001
                AND nd:NORMAL = 0 AND nd:RADIALOUT = 0 AND ABS(nd:TIME-stateGetNum("burn_node_time",-1)) < 0.01 {
            SET nd:PROGRADE TO oldPro.
        }
        PRINT "Parking validation failed. Inspect node. No burn.". RETURN.
    }
    // CAPTURE validates the new vector and recomputes centered ignition and KAC on reboot.
    stateSet("burn_dv",nd:DELTAV:MAG).
    PRINT "Duna parking ready. Ap 1600 km, dV "+ROUND(-pro,2)+" m/s. Verify map, then REBOOT.".
}

_cmdIkeParking().
