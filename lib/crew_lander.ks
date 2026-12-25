// Loaded through LAUNCH and again on manual hop routes (no LAUNCH in that sequence).
@LAZYGLOBAL OFF.

GLOBAL FUNCTION crewLanderCheck {
    PARAMETER podName.
    PARAMETER flightPhase.
    IF SHIP:PARTSNAMED(podName):LENGTH <> 1 {
        RETURN "Expected one " + podName + ". Check the vehicle prefix.".
    }
    LOCAL aboard IS SHIP:CREW():LENGTH.
    IF aboard = 0 AND SHIP:MODULESNAMED("ModuleCommand"):LENGTH < 2 {
        RETURN "Empty capsule needs a separate command module for the uncrewed test.".
    }
    IF flightPhase = "PRELAUNCH" OR flightPhase = "LAUNCH" {
        IF SHIP:BODY:NAME <> "Kerbin" { RETURN "Check the surface mission before launching.". }
        IF SEQUENCE:CONTAINS("LAND_DEORBIT") {
            LOCAL releases IS SHIP:PARTSTAGGED("lander_decoupler").
            IF releases:LENGTH <> 1 {
                RETURN "Tag the transfer separator lander_decoupler.".
            }
            IF releases[0]:STAGE <> 1 OR NOT releases[0]:STAGED OR NOT releases[0]:HASMODULE("ModuleDecouple") {
                RETURN "Check the stage 1 lander_decoupler and lander engines.".
            }
        }
        stateSet("lander_launch_crew",aboard).
    } ELSE {
        LOCAL expected IS stateGetNum("lander_launch_crew",-1).
        IF expected < 0 { RETURN "Launch crew count unavailable. Check mission state.". }
        IF aboard <> expected { RETURN "Check EVA crew before departure. Expected " + expected + ", aboard " + aboard + ".". }
    }
    RETURN "".
}
