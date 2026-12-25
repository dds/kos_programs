// 4A2-Minmus-Lander1, Pea capsule.
IF DEFINED FAIRING_COAST_ALT {
    SET FAIRING_COAST_ALT TO 74000.
    SET EXTEND_ALT TO 76000.
}
applyKnownMissionState().
bootLibLoad("rocket_craft").

GLOBAL BOOT_CLEANUP IS LEXICON("vehicle", "4A2").

GLOBAL FUNCTION bootVehicleLibs {
    RETURN rocketVehicleLibs().
}

GLOBAL FUNCTION main {
    LOCAL flightPhase IS stateGet("phase","").
    IF (SHIP:STATUS = "PRELAUNCH" OR SHIP:STATUS = "LANDED")
            AND LIST("PRELAUNCH","LAUNCH","HOP","SURFACE_RETURN_SETUP"):CONTAINS(flightPhase) {
        IF NOT BOOT_LIB_RAN:CONTAINS("crew_lander") {
            mLogError("Select the 4A2 mission profile and load crew_lander before launch.").
            RETURN.
        }
        LOCAL issue IS crewLanderCheck("kv2Pod",flightPhase).
        IF issue <> "" { mLogError("4A2 held. " + issue). RETURN. }
    }
    rocketMain(rocketBuildPhaseSequence@, rocketBuildPhaseMap@).
}
