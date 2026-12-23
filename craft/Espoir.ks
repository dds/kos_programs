// ============================================================
// Espoir.ks — local and interplanetary probe computer (0:/craft/Espoir.ks)
// Hardware is a new build, not the RO9 staging/decoupler layout.
// ============================================================

// The launch library is absent from later flight bands.
IF DEFINED FAIRING_COAST_ALT {
    SET FAIRING_COAST_ALT TO 74000.
    SET EXTEND_ALT TO 76000.
}
applyKnownMissionState().
bootLibLoad("rocket_craft").

GLOBAL BOOT_CLEANUP IS LEXICON("vehicle", "Espoir").

GLOBAL FUNCTION bootVehicleLibs {
    RETURN rocketVehicleLibs().
}

GLOBAL FUNCTION main {
    // A generated return survives a profile update. Catch C1's old
    // whole-stack route while an idle operator can still run the retrofit.
    IF stateGet("mission_id","") = "kerbin_return" AND SEQUENCE:CONTAINS("AEROBRAKE")
            AND stateGet("landing_orbit_ready",stateGet("landing_site_context","")):STARTSWITH("Minmus:minmus_contract_lander_return:")
            AND LIST("COAST","MCC","AEROBRAKE"):CONTAINS(stateGet("phase",""))
            AND SHIP:PARTSTAGGED("return_decoupler"):LENGTH > 0 {
        mLogWarn("Legacy Minmus return has no capsule release. The heat shield will stay covered.").
        PRINT "Before entry with a link, run RUNPATH(" + CHAR(34) + "0:/cmd/capsulereturn.ks" + CHAR(34) + "). Then REBOOT.".
    }
    rocketMain(rocketBuildPhaseSequence@, rocketBuildPhaseMap@).
}
