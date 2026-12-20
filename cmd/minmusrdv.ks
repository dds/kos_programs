// Retask a landed Espoir for a surface rendezvous. No launch until REBOOT.
@LAZYGLOBAL OFF.
PARAMETER targetName IS "Espoir-Minmus-Target".

LOCAL FUNCTION _cmdMinmusRdv {
    IF NOT HOMECONNECTION:ISCONNECTED OR NOT targetName:ISTYPE("String")
            OR targetName:TRIM = "" OR targetName:CONTAINS(CHAR(34))
            OR targetName:CONTAINS(CHAR(10)) OR targetName:CONTAINS(CHAR(13)) {
        PRINT "Use a unique vessel name with an archive link.". RETURN.
    }
    RUNPATH("1:/lib/boot_lib"). bootPreamble().
    LOCAL mid IS "minmus_rdv_chaser".
    LOCAL script IS "missions/Espoir/"+mid.
    IF stateGet("vehicle","") <> "Espoir" OR NOT EXISTS(bootArchivePath(script))
            OR NOT LIST("DONE","SURFACE_REVIEW","SCIENCE_OPS"):CONTAINS(stateGet("phase","")) {
        PRINT "Requires an Espoir at a completed surface review or DONE.". RETURN.
    }
    bootLibLoad("launch_window").
    RUNPATH(bootArchivePath(script)).
    IF NOT surfaceRdvReady(FALSE,targetName:TRIM) { RETURN. }
    IF NOT bootLibSync(script,4096) { PRINT "Cannot cache rendezvous mission. Check free space.". RETURN. }
    missionOverrideClear().
    missionOverrideUpdate(LEXICON("RENDEZVOUS_TARGET",targetName:TRIM)).
    stateSet("mission_id",mid).
    stateRemove("orbit_start_time").
    stateSaveReloadState("SURFACE_RDV","PRELAUNCH","PRELAUNCH").
    PRINT "Replaced surface mission with Minmus rendezvous to "+targetName:TRIM+".".
    PRINT "REBOOT. when ready. Automatic intercept and MATCH, then review before docking.".
}

_cmdMinmusRdv().
