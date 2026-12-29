// Loaded through LAUNCH and again on manual hop routes (no LAUNCH in that sequence).
@LAZYGLOBAL OFF.

GLOBAL FUNCTION crewLanderCheck {
    PARAMETER flightPhase.
    LOCAL aboard IS SHIP:CREW():LENGTH.
    IF SEQUENCE:CONTAINS("ALTITUDE_CHECK") AND aboard <> 1
            AND NOT (aboard = 0 AND stateGet("mission_id","") = "kerbin_tundra_north") {
        RETURN "Board exactly one Kerbal for the altitude checkout.".
    }
    IF aboard = 0 {
        LOCAL commands IS 0.
        FOR p IN SHIP:PARTS {
            IF p:HASMODULE("ModuleCommand") { SET commands TO commands+1. }
        }
        IF commands < 2 {
            RETURN "Empty capsule needs a separate command module for the uncrewed test.".
        }
    }
    LOCAL launchPhase IS flightPhase = "PRELAUNCH" OR flightPhase = "LAUNCH".
    IF launchPhase AND MISSION_TYPE <> "surface_return" {
        IF SHIP:BODY:NAME <> "Kerbin" { RETURN "Check the surface mission before launching.". }
        IF SEQUENCE:CONTAINS("LAND_DEORBIT") {
            LOCAL slot IS LANDING_STAGE_LIMIT.
            LOCAL releases IS SHIP:PARTSTAGGED(LANDING_RELEASE_DECOUPLER_TAG).
            IF releases:LENGTH <> 1 {
                RETURN "Tag exactly one transfer separator " + LANDING_RELEASE_DECOUPLER_TAG + ".".
            }
            LOCAL separator IS releases[0].
            IF separator:STAGE <> slot {
                RETURN LANDING_RELEASE_DECOUPLER_TAG + " expected stage " + slot + ", found " + separator:STAGE + ".".
            }
            IF slot < 1 OR LAUNCH_STAGE_LIMIT <= slot OR BURN_STAGE_LIMIT <= slot {
                RETURN "Launch and orbital staging must stop above the lander stage.".
            }
            IF NOT separator:HASMODULE("ModuleDecouple") OR NOT separator:STAGED {
                RETURN "Enable staging on the tagged transfer separator.".
            }
            LOCAL retained IS FALSE.
            FOR eng IN SHIP:ENGINES {
                IF eng:STAGE = slot AND eng:DECOUPLEDIN < slot AND NOT eng:THROTTLELOCK {
                    SET retained TO TRUE.
                }
            }
            IF NOT retained { RETURN "No retained throttleable lander engine in stage " + slot + ".". }
        }
        IF SEQUENCE:CONTAINS("ALTITUDE_CHECK") {
            IF NOT BOOT_LIB_RAN:CONTAINS("sample_storage") OR NOT sampleOnionReady(FALSE) {
                RETURN "Check Onion release, retained CPU, ablator and stage 0 chute.".
            }
            LOCAL crewName IS "".
            IF aboard = 1 { SET crewName TO SHIP:CREW()[0]:NAME. }
            stateSet("checkout_crew",crewName).
            stateSet("checkout_pod",SHIP:ROOTPART:UID).
        } ELSE IF SEQUENCE:CONTAINS("SURFACE_RETURN_SETUP") {
            IF NOT BOOT_LIB_RAN:CONTAINS("sample_storage") OR NOT sampleOnionReady() {
                RETURN "Check Onion stage 1, Science Jr below pod, retained CPU, ScienceBox, ablator and stage 0 chute.".
            }
        }
        stateSet("lander_launch_crew",aboard).
    } ELSE {
        IF launchPhase AND (SHIP:BODY:NAME:TOUPPER <> TARGET_ OR SHIP:BODY:ATM:EXISTS
                OR STAGE:NUMBER <> 2 OR LAUNCH_STAGE_LIMIT <> 2 OR BURN_STAGE_LIMIT <> 2) {
            RETURN "Check return body and protected stage 2 before liftoff.".
        }
        LOCAL expected IS stateGetNum("lander_launch_crew",-1).
        IF expected < 0 { RETURN "Launch crew count unavailable. Check mission state.". }
        IF aboard <> expected { RETURN "Check EVA crew before departure. Expected " + expected + ", aboard " + aboard + ".". }
    }
    RETURN "".
}
