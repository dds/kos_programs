// Loaded through LAUNCH and again on manual hop routes (no LAUNCH in that sequence).
@LAZYGLOBAL OFF.

GLOBAL FUNCTION crewLanderCheck {
    PARAMETER podName.
    PARAMETER flightPhase.
    // A launch/revert can expose a different live name from the saved part ID.
    // Count physical command parts once, including the root. Restrict the title
    // fallback to the matching KV model with its integrated capsule separator.
    LOCAL model IS "KV-1 ".
    IF podName = "kv2Pod" { SET model TO "KV-2 ". }
    LOCAL pods IS 0.
    LOCAL commands IS 0.
    FOR p IN SHIP:PARTS {
        IF p:HASMODULE("ModuleCommand") {
            SET commands TO commands+1.
            IF p:NAME = podName OR (p:TITLE:STARTSWITH(model) AND p:HASMODULE("ModuleAnchoredDecoupler")) {
                SET pods TO pods+1.
            }
        }
    }
    IF pods <> 1 {
        RETURN "Expected one " + podName + ", found " + pods + ". Root " + SHIP:ROOTPART:NAME
            + " (" + SHIP:ROOTPART:TITLE + "), command parts " + commands + ".".
    }
    LOCAL aboard IS SHIP:CREW():LENGTH.
    IF aboard = 0 AND commands < 2 {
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
