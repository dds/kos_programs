// ============================================================
// landing_roles.ks - Explicit carrier/lander/return hardware boundaries.
// (0:/lib/landing_roles.ks)
// Tags identify roles. This module never fires a separator or engine.
// ============================================================
@LAZYGLOBAL OFF.

GLOBAL LANDING_STAGE_LIMIT IS 0.
GLOBAL LANDING_RETURN_DECOUPLER_TAG IS "return_decoupler".
GLOBAL LANDING_RELEASE_DECOUPLER_TAG IS "lander_decoupler".
// Explicit opt-in: use the tagged transfer stage for main braking, then
// hand the flare to the retained lander. The forecast must include this.
GLOBAL LANDING_RELEASE_AFTER_BRAKE IS 0.
GLOBAL landingRolePolicy IS LEXICON("VALID",TRUE,"RETURN",0,"RELEASE",0,"REASON","legacy").

LOCAL FUNCTION _landingRoleSeparator {
    PARAMETER tagName.
    LOCAL result IS LEXICON("VALID",TRUE,"PART",0,"REASON","absent").
    IF tagName = "" OR tagName = "none" { RETURN result. }
    LOCAL matches IS SHIP:PARTSTAGGED(tagName).
    IF matches:LENGTH = 0 { RETURN result. }
    SET result["VALID"] TO FALSE.
    SET result["REASON"] TO "duplicate-tag:"+tagName.
    IF matches:LENGTH <> 1 { RETURN result. }
    LOCAL separator IS matches[0].
    SET result["REASON"] TO "not-a-decoupler:"+tagName.
    IF NOT separator:HASMODULE("ModuleDecouple")
            AND NOT separator:HASMODULE("ModuleAnchoredDecoupler") { RETURN result. }
    SET result["VALID"] TO TRUE.
    SET result["PART"] TO separator.
    SET result["REASON"] TO "tagged".
    RETURN result.
}

GLOBAL FUNCTION vesselLandingRoleInfo {
    LOCAL returning IS _landingRoleSeparator(LANDING_RETURN_DECOUPLER_TAG).
    LOCAL release IS _landingRoleSeparator(LANDING_RELEASE_DECOUPLER_TAG).
    LOCAL result IS LEXICON("VALID",FALSE,"RETURN",returning["PART"],
        "RELEASE",release["PART"],"REASON",returning["REASON"]).
    IF NOT returning["VALID"] { RETURN result. }
    SET result["REASON"] TO release["REASON"].
    IF NOT release["VALID"] { RETURN result. }
    LOCAL returnPart IS returning["PART"].
    LOCAL releasePart IS release["PART"].
    IF returnPart <> 0 {
        SET result["REASON"] TO "return-boundary-not-stageable".
        IF returnPart:ISDECOUPLED OR NOT returnPart:STAGED
                OR returnPart:STAGE < 0 OR STAGE:NUMBER <= returnPart:STAGE { RETURN result. }
        SET result["REASON"] TO "core-not-retained-with-return".
        IF CORE:PART:DECOUPLEDIN >= returnPart:STAGE { RETURN result. }
        IF releasePart <> 0 AND NOT releasePart:ISDECOUPLED {
            SET result["REASON"] TO "overlapping-or-reversed-boundaries".
            IF releasePart = returnPart OR releasePart:STAGE <= returnPart:STAGE { RETURN result. }
        }
        LOCAL landerFound IS FALSE.
        LOCAL returnFound IS FALSE.
        FOR eng IN SHIP:ENGINES {
            IF eng:POSSIBLETHRUST > 0 AND NOT eng:THROTTLELOCK AND NOT eng:FLAMEOUT {
                IF eng:DECOUPLEDIN = returnPart:STAGE
                        AND eng:STAGE >= MAX(LANDING_STAGE_LIMIT,returnPart:STAGE+1) {
                    SET landerFound TO TRUE.
                }
                IF eng:DECOUPLEDIN < returnPart:STAGE {
                    SET result["REASON"] TO "return-engine-enabled-or-misstaged".
                    IF eng:IGNITION OR eng:STAGE > returnPart:STAGE { RETURN result. }
                    SET returnFound TO TRUE.
                }
            }
        }
        SET result["REASON"] TO "no-lander-or-return-engine-at-boundary".
        IF NOT landerFound OR NOT returnFound { RETURN result. }
    }
    SET result["VALID"] TO TRUE.
    SET result["REASON"] TO "legacy".
    IF returnPart <> 0 OR releasePart <> 0 { SET result["REASON"] TO "tagged". }
    RETURN result.
}

GLOBAL FUNCTION vesselLandingStageFloor {
    // Invalid role metadata blocks additional staging, not useful thrust
    // from an already running engine during a committed descent.
    IF NOT landingRolePolicy["VALID"] { RETURN STAGE:NUMBER+1. }
    LOCAL floorStage IS MAX(0,LANDING_STAGE_LIMIT).
    LOCAL returnPart IS landingRolePolicy["RETURN"].
    IF returnPart <> 0 {
        IF returnPart:ISDECOUPLED { RETURN STAGE:NUMBER+1. }
        // Read the current staging number from the tagged part, not saved
        // integers. A manual floor can tighten, never weaken, this boundary.
        SET floorStage TO MAX(floorStage,returnPart:STAGE+1).
    }
    RETURN floorStage.
}

GLOBAL FUNCTION vesselLandingPrepareRoles {
    LOCAL info IS vesselLandingRoleInfo().
    SET landingRolePolicy["VALID"] TO info["VALID"].
    SET landingRolePolicy["RETURN"] TO info["RETURN"].
    SET landingRolePolicy["RELEASE"] TO info["RELEASE"].
    SET landingRolePolicy["REASON"] TO info["REASON"].
    LOCAL returnStage IS -1.
    LOCAL releaseStage IS -1.
    IF info["RETURN"] <> 0 { SET returnStage TO info["RETURN"]:STAGE. }
    IF info["RELEASE"] <> 0 { SET releaseStage TO info["RELEASE"]:STAGE. }
    mLog("STATS landing roles valid=" + info["VALID"] + " reason=" + info["REASON"]
        + " floor=" + vesselLandingStageFloor()
        + " returnStage=" + returnStage + " releaseStage=" + releaseStage
        + " returnTag=" + LANDING_RETURN_DECOUPLER_TAG
        + " expectedReleaseTag=" + LANDING_RELEASE_DECOUPLER_TAG).
    RETURN info["VALID"].
}

// Pure hardware audit for an elective, tagged serial handoff. STAGE fires
// a whole slot: only the named separator and selected engine group may act.
GLOBAL FUNCTION vesselLandingReleaseInfo {
    LOCAL result IS LEXICON("OK",FALSE,"REASON","release-tag-unavailable","STAGE",-1).
    IF NOT landingRolePolicy["VALID"] { RETURN result. }
    LOCAL tagged IS _landingRoleSeparator(LANDING_RELEASE_DECOUPLER_TAG).
    IF NOT tagged["VALID"] OR tagged["PART"] = 0 { RETURN result. }
    RETURN vesselLandingReleaseAudit(tagged["PART"]).
}

// Engine plates fire their bottom node and stay attached to the engine.
// kOS STAGED reads module.staged, not the saved stagingEnabled switch.
// Require a spent plate on this exact departing branch, with no live events.
LOCAL FUNCTION _landingSpentPlate {
    PARAMETER plate.
    PARAMETER separator.
    IF NOT plate:HASMODULE("ModuleDecouple")
            OR NOT plate:ISTYPE("Separator") OR NOT plate:ISDECOUPLED
            OR plate:DECOUPLEDIN <> separator:STAGE OR plate:DECOUPLER:UID <> separator:UID {
        RETURN FALSE.
    }
    RETURN NOT plate:GETMODULE("ModuleDecouple"):HASEVENT("Decouple")
        AND (NOT plate:HASMODULE("ModuleJettison") OR NOT plate:GETMODULE("ModuleJettison"):HASEVENT("Jettison")).
}

// The operator can audit an unlabelled candidate before assigning its tag.
// Flight callers must still go through the unique role lookup above.
GLOBAL FUNCTION vesselLandingReleaseAudit {
    PARAMETER separator.
    LOCAL nextStage IS separator:STAGE.
    LOCAL result IS LEXICON("OK",FALSE,"REASON","release-boundary","STAGE",nextStage).
    IF separator:ISDECOUPLED OR NOT separator:STAGED OR nextStage < vesselLandingStageFloor()
            OR STAGE:NUMBER <> nextStage+1 OR CORE:PART:DECOUPLEDIN >= nextStage
            OR vesselLandingNextEngineStage() <> nextStage { RETURN result. }
    LOCAL arrivals IS LIST().
    FOR eng IN SHIP:ENGINES {
        IF eng:IGNITION AND NOT eng:FLAMEOUT AND eng:AVAILABLETHRUST > 0
                AND eng:DECOUPLEDIN <> nextStage { RETURN result. }
        IF eng:STAGE = nextStage AND eng:DECOUPLEDIN < nextStage AND eng:POSSIBLETHRUST > 0 {
            IF eng:THROTTLELOCK OR eng:MULTIMODE OR eng:IGNITION { RETURN result. }
            arrivals:ADD(eng:UID).
        }
    }
    IF arrivals:LENGTH = 0 { RETURN result. }
    // Rocket Sound Enhancement observes collisions on any part. Its engine
    // and coupler audio modules belong only on the roles checked below.
    LOCAL passive IS LIST("ModulePartVariants","ModuleCargoPart","KOSNameTag",
        "KRnDModule","AYPart","GPWSGear","ModuleTestSubject","ModuleColorChanger",
        "FXModuleThrottleEffects","ModuleWheelBase","ModuleWheelSuspension",
        "ModuleWheelDeployment","ModuleWheelLock","ModuleWheelDamage",
        "ModuleCargoBay","ModuleStructuralNode","ModuleStructuralNodeToggle",
        "ModuleRestockModifyFairingMaterials","ShipEffectsCollisions").
    FOR part IN SHIP:PARTS {
        SET result["REASON"] TO "landing-legs-not-retained".
        IF (part:HASMODULE("ModuleWheelBase") OR part:HASMODULE("ModuleLandingLeg"))
                AND part:DECOUPLEDIN >= nextStage { RETURN result. }
        IF part:STAGE = nextStage {
            LOCAL spentPlate IS part:HASMODULE("ModuleDynamicNodes") AND _landingSpentPlate(part,separator).
            FOR moduleName IN part:MODULES {
                LOCAL allowed IS passive:CONTAINS(moduleName).
                IF arrivals:CONTAINS(part:UID) AND (moduleName = "ModuleEngines" OR moduleName = "ModuleEnginesFX"
                        OR moduleName = "ModuleJettison" OR moduleName = "ModuleGimbal"
                        OR moduleName = "FXModuleLookAtConstraint" OR moduleName = "RSE_Engines"
                        // Each ReStock Twitch carries two visual nozzle masks.
                        OR moduleName = "ModuleRestockDepthMask"
                        // The Pug uses thrust-driven surface dust effects.
                        OR moduleName = "ModuleSurfaceFX") {
                    SET allowed TO TRUE.
                }
                // Espoir retains the already deployed fairing base and spent
                // engine plate on the transfer side until this separation.
                IF NOT allowed AND part:DECOUPLEDIN = nextStage {
                    IF moduleName = "ModuleProceduralFairing" AND part:TAG = "main_fairing"
                            AND NOT part:GETMODULE(moduleName):HASEVENT("Deploy") {
                        SET allowed TO TRUE.
                    }
                    IF spentPlate AND (moduleName = "ModuleDynamicNodes" OR moduleName = "ModuleDecouple"
                            OR moduleName = "ModuleJettison" OR moduleName = "RSE_Coupler") {
                        SET allowed TO TRUE.
                    }
                }
                IF part:UID = separator:UID AND (moduleName = "ModuleDecouple" OR moduleName = "ModuleAnchoredDecoupler"
                        OR moduleName = "ModuleToggleCrossfeed" OR moduleName = "RSE_Coupler") {
                    SET allowed TO TRUE.
                }
                IF NOT allowed {
                    SET result["REASON"] TO "unexpected-release-slot-module:"+moduleName+" part="+part:NAME.
                    RETURN result.
                }
            }
        }
    }
    SET result["OK"] TO TRUE. SET result["REASON"] TO "tagged-serial-handoff".
    RETURN result.
}
