// Operator-only repair at a stopped prompt. A retained node is left alone.
// RUNPATH("0:/cmd/taglander.ks").
@LAZYGLOBAL OFF.

LOCAL FUNCTION _cmdTaglander {
    RUNPATH("1:/lib/boot_lib").
    bootPreamble().
    LOCAL phase IS stateGet("phase","").
    LOCAL vehicle IS stateGet("vehicle","").
    LOCAL mid IS stateGet("mission_id","").
    IF (phase <> "LAND_DEORBIT" AND phase <> "LANDING_REVIEW") OR vehicle = "" OR mid = "" {
        PRINT "Use from a stopped LANDING_REVIEW or LAND_DEORBIT mission.". RETURN.
    }
    bootLibLoadList(LIST("landing_review","landing_brake_fuel")).
    LOCAL profilePath IS bootLocalScriptPath("missions/"+vehicle+"/"+bootMissionProfileId(vehicle,mid)).
    IF profilePath = "" { PRINT "No cached mission profile. Nothing changed.". RETURN. }
    RUNPATH(profilePath).
    bootMissionProfileIntent(vehicle,mid).
    applyMissionOverrides().
    LOCAL tagName IS LANDING_RELEASE_DECOUPLER_TAG.
    IF LANDING_RELEASE_AFTER_BRAKE <= 0 OR tagName = "" OR tagName = "none"
            OR tagName = LANDING_RETURN_DECOUPLER_TAG OR SHIP:BODY:ATM:EXISTS {
        PRINT "Mission has no distinct airless post-brake release role.". RETURN.
    }
    IF NOT landingReviewOrbitSafe() {
        PRINT "Requires idle parking orbit at 1x, Abort clear and no interrupted burn.". RETURN.
    }
    IF NOT vesselLandingPrepareRoles() { PRINT "Resolve invalid role tags first.". RETURN. }
    LOCAL model IS landingBrakeStack().
    IF model["VALID"] OR model["REASON"] <> "release-tag-unavailable"
            OR SHIP:PARTSTAGGED(tagName):LENGTH <> 0 {
        PRINT "No missing tag to repair. Stack status " + model["REASON"] + ". Nothing changed.". RETURN.
    }
    LOCAL candidates IS LIST().
    FOR item IN SHIP:PARTS {
        IF item:STAGE = STAGE:NUMBER-1 AND item:ISTYPE("Separator")
                AND (item:HASMODULE("ModuleDecouple") OR item:HASMODULE("ModuleAnchoredDecoupler"))
                AND item:STAGED AND NOT item:ISDECOUPLED { candidates:ADD(item). }
    }
    IF candidates:LENGTH <> 1 {
        PRINT "Expected one live separator in the next stage. Found " + candidates:LENGTH + ".". RETURN.
    }
    LOCAL chosen IS candidates[0].
    LOCAL audit IS vesselLandingReleaseAudit(chosen).
    IF NOT audit["OK"] { PRINT "Release refused for " + chosen:NAME + " (" + audit["REASON"] + ").". RETURN. }
    IF chosen:TAG <> "" OR SHIP:PARTSTAGGED(tagName):LENGTH <> 0 OR NOT landingReviewOrbitSafe() {
        PRINT "Tag occupied or vehicle state changed. Nothing changed.". RETURN.
    }
    SET chosen:TAG TO tagName.
    LOCAL matches IS SHIP:PARTSTAGGED(tagName).
    IF matches:LENGTH <> 1 OR matches[0]:UID <> chosen:UID {
        PRINT "Could not verify tag. Inspect separator before reboot.". RETURN.
    }
    PRINT "Tagged " + chosen:NAME + " uid=" + chosen:UID + " stage=" + chosen:STAGE + " as " + tagName + ".".
    IF HASNODE { PRINT "Existing node preserved. Verify it before replanning or rebooting.". }
}

_cmdTaglander().
