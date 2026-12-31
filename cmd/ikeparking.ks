// Retarget the original, never-ignited high Duna capture in place.
// RUNPATH("0:/cmd/ikeparking.ks"). Inspect the new orbit, then REBOOT.
// RUNPATH("0:/cmd/ikeparking.ks","fly"). Authorize the timed capture directly.
@LAZYGLOBAL OFF.
PARAMETER action IS "plan".

LOCAL FUNCTION _ikeParkingOwned {
    PARAMETER nd, pro, lead.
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
        AND nd:ETA > lead AND ABS(nd:ETA-ETA:PERIAPSIS) < 1
        AND ABS(nd:TIME-stateGetNum("burn_node_time",-1)) < 0.01
        AND pro < 0 AND ABS(nd:PROGRADE-pro) < 0.001 AND nd:NORMAL = 0 AND nd:RADIALOUT = 0.
}

LOCAL FUNCTION _cmdIkeParking {
    LOCAL mode IS action.
    IF mode <> "plan" AND mode <> "fly" { PRINT "Use plan or fly.". RETURN. }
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
    LOCAL lead IS 600.
    IF mode = "fly" { SET lead TO 60. }
    IF NOT _ikeParkingOwned(nd,oldPro,lead) OR ABS(oldPro+stateGetNum("burn_dv",-1)) > 0.001 {
        PRINT "Need unchanged unflown CAPTURE at Pe, idle 1x, Abort clear and over "+lead+"s to node.". RETURN.
    }
    IF mode = "fly" {
        bootLibLoadList(LIST("capture","resume")).
        IF phaseShouldYield OR NOT BOOT_LIB_RAN:CONTAINS("capture") OR NOT BOOT_LIB_RAN:CONTAINS("resume")
                OR NOT _ikeParkingOwned(nd,oldPro,lead) {
            PRINT "Check capture libraries, controls and node time. No burn.". RETURN.
        }
    }
    LOCAL path_ IS bootArchivePath("missions/Espoir/"+mid).
    IF NOT EXISTS(path_) { PRINT "Missing mission profile.". RETURN. }
    RUNPATH(path_).
    applyMissionOverrides().
    IF NOT (TARGET_AP = 1600000 AND SHIP:PERIAPSIS >= CAPTURE_MIN_PE AND SHIP:PERIAPSIS <= CAPTURE_MAX_PE
            AND CAPTURE_RESERVE_DV >= 0 AND _ikeParkingOwned(nd,oldPro,lead)
            AND ABS(nd:ORBIT:APOAPSIS-2880000) < 3000) {
        PRINT "Check profile, incoming Pe and original 2880 km Ap. Node unchanged.". RETURN.
    }
    LOCAL planet IS SHIP:BODY.
    LOCAL rp IS planet:RADIUS+SHIP:PERIAPSIS.
    LOCAL pro IS SQRT(planet:MU*(2/rp-2/(rp+planet:RADIUS+TARGET_AP)))
        - SQRT(planet:MU*(2/rp-1/SHIP:ORBIT:SEMIMAJORAXIS)).
    IF NOT (pro < oldPro AND oldPro-pro < 50 AND SHIP:DELTAV:VACUUM >= CAPTURE_RESERVE_DV-pro
            AND SHIP:DELTAV:VACUUM < 1e30 AND _ikeParkingOwned(nd,oldPro,lead)) {
        PRINT "Check capture cost, reserve or controls. Node unchanged.". RETURN.
    }
    SET nd:PROGRADE TO pro.
    WAIT 0.3.
    IF NOT (_ikeParkingOwned(nd,pro,lead) AND nd:ORBIT:BODY = planet AND NOT nd:ORBIT:HASNEXTPATCH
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
    // CAPTURE validates the new vector and recomputes centered ignition and KAC on entry.
    stateSet("burn_dv",nd:DELTAV:MAG).
    IF mode = "fly" {
        IF NOT _ikeParkingOwned(nd,pro,lead) OR getTarget():TOUPPER <> "DUNA"
                OR NOT SEQUENCE:CONTAINS("IKE_SETUP") {
            PRINT "Check revised node, target and clock. No burn.". RETURN.
        }
        SET xferSeq TO SEQUENCE.
        SET COAST_AUTO_WARP TO 0.
        SET BURN_BRIEF TO 0.
        PRINT "Starting timed Duna CAPTURE, dV "+ROUND(-pro,2)+" m/s.".
        phaseCapture().
        IF stateGet("phase","") = "IKE_SETUP" { PRINT "Captured. REBOOT. for IKE_SETUP.". }
        ELSE { PRINT "Capture held. Check orbit and burn report.". }
        RETURN.
    }
    PRINT "Duna parking ready. Ap 1600 km, dV "+ROUND(-pro,2)+" m/s. Verify map, then REBOOT.".
}

_cmdIkeParking().
