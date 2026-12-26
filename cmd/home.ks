// RUNPATH("0:/cmd/home.ks"). Leave a settled moon landing for Kerbin entry.
// Preserve dedicated sample-return profiles and their hardware interlocks.
@LAZYGLOBAL OFF.

LOCAL FUNCTION _cmdHome {
    RUNPATH("1:/lib/boot_lib").
    bootPreamble().
    bootLibLoadList(LIST("return_setup","power")).
    IF NOT BOOT_LIB_RAN:CONTAINS("return_setup") OR NOT BOOT_LIB_RAN:CONTAINS("power") {
        PRINT "Return libraries unavailable. Restore the archive link and retry.".
        RETURN.
    }
    IF SHIP <> KUNIVERSE:ACTIVEVESSEL OR WARP <> 0 OR ABORT OR HASNODE
            OR SHIP:STATUS <> "LANDED" OR (BODY:NAME <> "Minmus" AND BODY:NAME <> "Mun")
            OR NOT (SHIP:VELOCITY:SURFACE:MAG <= 0.5 AND SHIP:THRUST <= 0.001
                AND SHIP:CONTROL:MAINTHROTTLE <= 0 AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0) {
        PRINT "Return requires a settled Mun or Minmus landing at 1x, idle throttle, no node and Abort clear.".
        RETURN.
    }
    IF stateGet("vehicle","") = "" OR stateGet("hop_route_active",FALSE)
            OR stateGet("burn_pending","false") = "true" OR stateGet("burn_started","false") = "true"
            OR stateGet("deorbit_burn_started","false") = "true" {
        PRINT "Check saved vehicle, active hop route and interrupted burns before return.".
        RETURN.
    }
    LOCAL mid IS stateGet("mission_id","").
    LOCAL onion IS stateGet("vehicle","") = "4A1".
    IF onion {
        IF NOT ((mid = "minmus_lander" AND BODY:NAME = "Minmus")
                OR (mid = "mun_lander_return" AND BODY:NAME = "Mun"))
                OR NOT LIST("DONE","SURFACE_SCIENCE","SURFACE_REVIEW","SURFACE_RETURN_SETUP"):CONTAINS(stateGet("phase","")) {
            PRINT "Check the 4A1 landing mission, moon and surface phase. No return selected.".
            RETURN.
        }
        // The original Minmus checkout ended at DONE without collecting anything.
        IF stateGet("phase","") = "DONE" {
            stateSaveReloadState("collect before return","SURFACE_SCIENCE","SURFACE_SCIENCE").
            PRINT "REBOOT. with a link for ScienceBox collection, then select 1 for Kerbin.".
            RETURN.
        }
    }
    // Ctrl+C during the science dwell bypasses its normal alarm cleanup.
    IF ADDONS:KAC:AVAILABLE {
        LOCAL reviewName IS kacShipAlarmName("Surface science review: " + BODY:NAME).
        FOR alarm IN LISTALARMS("All") {
            IF alarm:NAME = reviewName { DELETEALARM(alarm:ID). }
        }
    }
    IF onion OR (stateGet("vehicle","") = "Espoir" AND (mid = "minmus_contract_lander_return" OR mid = "mun_lander_return")) {
        stateSaveReloadState("shielded return","SURFACE_RETURN_SETUP",bootLibBandForPhase("SURFACE_RETURN_SETUP","SURFACE_RETURN_SETUP")).
        PRINT "Shielded sample return selected. REBOOT. with a link to load the mission profile.".
        RETURN.
    }
    SET SURFACE_RETURN_PARKING_ALT TO 15000.
    SET SURFACE_RETURN_INCLINATION TO 0.
    SET RETURN_PE TO 52000.
    SET RETURN_PE_MIN TO 52000.
    SET RETURN_KSC_TARGET TO 0.
    IF stateGet("vehicle","") = "Espoir" {
        SET RETURN_KSC_TARGET TO 1.
        SET RETURN_PE TO 58000.
        SET RETURN_PE_MIN TO 57000.
    }
    SET RETURN_PE_TOLERANCE TO 1000.
    SET RETURN_REENTRY_DIR TO "RETROGRADE".
    SET AEROBRAKE_AP_BURN TO 1.
    SET AEROBRAKE_AP_RESERVE_DV TO 10.
    SET RETURN_ARM_CHUTES TO 1.
    SET RETURN_DESCENT_FAIRING_TAG TO "none".
    SET RETURN_DESCENT_DECOUPLER_TAG TO "none".
    SET COAST_AUTO_WARP TO 0.
    PRINT "Kerbin entry at " + (RETURN_PE/1000) + " km. Whole stack retained. EC " + ROUND(100*shipPowerFraction()) + "%.".
    PRINT "PRELAUNCH auto-arms in 30s. Press H there to hold.".
    phaseSurfaceReturnSetup().
}

_cmdHome().
