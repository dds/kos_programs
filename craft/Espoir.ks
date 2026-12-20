// ============================================================
// Espoir.ks — local and interplanetary probe computer (0:/craft/Espoir.ks)
// Hardware is a new build, not the RO9 staging/decoupler layout.
// ============================================================

// The launch library is absent from later flight bands.
IF DEFINED FAIRING_COAST_ALT { SET FAIRING_COAST_ALT TO 65000. }
applyKnownMissionState().
bootLibLoad("rocket_craft").

GLOBAL BOOT_CLEANUP IS LEXICON("vehicle", "Espoir").

GLOBAL FUNCTION bootVehicleLibs {
    RETURN rocketVehicleLibs().
}

GLOBAL FUNCTION main {
    rocketMain(rocketBuildPhaseSequence@, rocketBuildPhaseMap@).
}
