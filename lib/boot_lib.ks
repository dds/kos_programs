// ============================================================
// boot_lib.ks - boot helpers and dependency expansion
// ============================================================

@CLOBBERBUILTINS ON.

GLOBAL BOOT_LIB_RAN IS LIST().
GLOBAL BOOT_CACHE_LIBS IS LIST().
GLOBAL BOOT_CACHE_PENDING IS FALSE.
GLOBAL BOOT_SYNC_SKIPPED IS LIST().
GLOBAL BOOT_HAS_SURFACE_CACHE_RECOVERY IS TRUE.
GLOBAL BOOT_HAS_MISSION_PROFILE_ALIAS IS TRUE.

// Safe before core/state initialization: read the durable checkpoint only.
// Never remove descent code while airborne or without its archive source.
GLOBAL FUNCTION bootPruneLandedHopCache {
    IF NOT HOMECONNECTION:ISCONNECTED OR ABORT OR HASNODE
            OR SHIP:STATUS <> "LANDED" OR SHIP:BODY:ATM:EXISTS
            OR SHIP:VELOCITY:SURFACE:MAG > 0.5 OR SHIP:THRUST > 0.001
            OR SHIP:CONTROL:MAINTHROTTLE > 0 OR SHIP:CONTROL:PILOTMAINTHROTTLE > 0
            OR NOT EXISTS("1:/run/state.json") { RETURN 0. }
    LOCAL saved IS READJSON("1:/run/state.json").
    LOCAL removed IS 0.
    IF saved:HASKEY("hop_route_active") AND saved["hop_route_active"]
            AND saved:HASKEY("hop_route_body") AND saved["hop_route_body"] = SHIP:BODY:NAME {
        FOR lib IN LIST("landing_main","landing_brake","landing_coast","landing_terminal") {
            IF EXISTS("0:/lib/"+lib+".ks") {
                FOR ext IN LIST(".ksm",".ks") {
                    LOCAL oldPath IS "1:/lib/"+lib+ext.
                    IF EXISTS(oldPath) { DELETEPATH(oldPath). SET removed TO removed+1. }
                }
            }
        }
    }
    RETURN removed.
}

// --- Config defaults owned by this file ---
GLOBAL MISSION_ID IS "".
GLOBAL MISSION_NAME IS "".
GLOBAL MISSION_TYPE IS "".
GLOBAL TARGET_ IS "".
GLOBAL PAYLOADS IS LIST().
GLOBAL SEQUENCE IS LIST().
GLOBAL LIBS IS LIST().
GLOBAL LIBS_EXTRA IS LIST().
GLOBAL PROGRESSIVE_RELOAD IS 0.
GLOBAL RENDEZVOUS_TARGET IS "".
GLOBAL ASTEROID_TARGET IS "".
GLOBAL SCANSAT_RELEASE_AFTER_CAPTURE IS 0.
GLOBAL REENTRY_PE IS 30000.
// Profile intent runs before the phase libraries load. Older generated
// surface_return profiles omit this marker on both profile reads.
GLOBAL RETURN_SITE_EXPLICIT IS FALSE.
GLOBAL SHAPE_DV_CAP IS -1.

GLOBAL FUNCTION main {
    mLogError("Default main() reached; vehicle program was not loaded. Mission held.").
    PRINT " ".
    PRINT "  DEFAULT MAIN".
    PRINT "  No vehicle main() was loaded.".
    SET BOOT_MANUAL_REQUESTED TO TRUE.
    yieldToPrompt().
}

GLOBAL FUNCTION bootEnsureDirs {
    FOR p IN LIST("1:/lib","1:/boot","1:/run","1:/craft","1:/roles","1:/missions","1:/configs") {
        IF NOT EXISTS(p) { CREATEDIR(p). }
    }
}

LOCAL FUNCTION _bltt {
    PARAMETER raw.
    RETURN BODYEXISTS(raw).
}

GLOBAL FUNCTION bootVehicleInfo {
    LOCAL isEVA IS SHIP:ROOTPART:NAME:CONTAINS("kerbalEVA").
    LOCAL vn IS "".
    LOCAL tn IS "".
    LOCAL pts IS LIST().
    LOCAL sn IS SHIP:NAME.
    IF isEVA {
        SET vn TO "EVA".
        SET tn TO SHIP:BODY:NAME.
        PRINT "  EVA KERBAL DETECTED".
    } ELSE IF stateGet("vehicle", "") <> ""
            AND NOT stateGet("vehicle", ""):CONTAINS(" ")
            AND SHIP:STATUS <> "PRELAUNCH" {
        SET vn TO stateGet("vehicle", "").
        SET tn TO getTarget().
        LOCAL rps IS stateGet("payloads", LIST()).
        IF rps:LENGTH > 0 {
            FOR p IN rps {
                LOCAL tp IS p:TRIM.
                IF tp <> "" { pts:ADD(tp). }
            }
        }
    } ELSE {
        IF stateGet("vessel_name", "") = "" OR SHIP:STATUS = "PRELAUNCH" {
            stateSet("vessel_name", SHIP:NAME).
        } ELSE {
            SET sn TO stateGet("vessel_name", SHIP:NAME).
        }
        LOCAL stn IS sn:CONTAINS("-").
        LOCAL rts IS sn:SPLIT("-").
        IF NOT stn { SET rts TO sn:SPLIT(" "). }
        LOCAL tks IS LIST().
        FOR t IN rts {
            LOCAL trimmed IS t:TRIM.
            IF trimmed <> "" { tks:ADD(trimmed). }
        }
        IF tks:LENGTH > 0 {
            SET vn TO tks[0].
        } ELSE {
            SET vn TO "UNKNOWN".
        }
        IF stn AND tks:LENGTH >= 2 {
            SET tn TO tks[1].
            FROM { LOCAL i IS 2. } UNTIL i >= tks:LENGTH STEP { SET i TO i + 1. } DO {
                pts:ADD(tks[i]:TOUPPER).
            }
        } ELSE IF tks:LENGTH >= 2 AND _bltt(tks[1]) {
            SET tn TO tks[1].
            FROM { LOCAL i IS 2. } UNTIL i >= tks:LENGTH STEP { SET i TO i + 1. } DO {
                pts:ADD(tks[i]:TOUPPER).
            }
        } ELSE {
            SET tn TO "KERBIN".
        }
    }
    IF stateGet("vessel_name", "") = "" OR SHIP:STATUS = "PRELAUNCH" {
        stateSet("vessel_name", SHIP:NAME).
    }
    RETURN LEXICON(
        "IS_EVA", isEVA,
        "VEHICLE", vn,
        "TARGET", tn,
        "PAYLOADS", pts
    ).
}

GLOBAL FUNCTION bootResolveScript {
    PARAMETER name.
    PARAMETER dirs.
    PARAMETER hl.
    IF hl {
        FOR d IN dirs {
            IF EXISTS("0:/" + d + "/" + name + ".ks") { RETURN d + "/" + name. }
        }
        IF EXISTS("0:/" + name + ".ks") { RETURN "./" + name. }
    }
    FOR d IN dirs {
        IF bootLocalScriptPath(d + "/" + name) <> "" {
            RETURN d + "/" + name.
        }
    }
    IF bootLocalScriptPath(name, "1:/" + name) <> "" { RETURN "./" + name. }
    RETURN "".
}

// Explicit paths avoid a legacy extensionless source shadowing fresh KSM.
// Keep source/bare fallbacks so already deployed probes can recover offline.
GLOBAL FUNCTION bootLocalScriptPath {
    PARAMETER sp_.
    PARAMETER basePath IS "".
    IF basePath = "" { SET basePath TO bootCorePath(sp_). }
    FOR suffix IN LIST(".ksm", ".ks", "") {
        IF EXISTS(basePath + suffix) { RETURN basePath + suffix. }
    }
    RETURN "".
}

GLOBAL FUNCTION bootArchivePath {
    PARAMETER sp_.
    IF sp_:CONTAINS("/") {
        RETURN "0:/" + sp_ + ".ks".
    }
    RETURN "0:/lib/" + sp_ + ".ks".
}

GLOBAL FUNCTION bootCorePath {
    PARAMETER sp_.
    IF sp_:CONTAINS("/") {
        RETURN "1:/" + sp_.
    }
    RETURN "1:/lib/" + sp_.
}

GLOBAL FUNCTION bootEnsureScriptDir {
    PARAMETER sp_.
    IF NOT sp_:CONTAINS("/") { RETURN. }
    LOCAL parts IS sp_:SPLIT("/").
    LOCAL dp IS "1:".
    LOCAL i IS 0.
    UNTIL i >= parts:LENGTH - 1 {
        SET dp TO dp + "/" + parts[i].
        IF NOT EXISTS(dp) { CREATEDIR(dp). }
        SET i TO i + 1.
    }
}

GLOBAL FUNCTION bootCompiledPath {
    PARAMETER sp_.
    RETURN bootCorePath(sp_) + ".ksm".
}

GLOBAL FUNCTION bootBaseName {
    PARAMETER fn.
    LOCAL upFn IS fn:TOUPPER.
    IF fn:LENGTH >= 4 AND upFn:SUBSTRING(fn:LENGTH-4,4) = ".KSM" {
        RETURN fn:SUBSTRING(0, fn:LENGTH - 4).
    }
    IF fn:LENGTH >= 3 AND upFn:SUBSTRING(fn:LENGTH-3,3) = ".KS" {
        RETURN fn:SUBSTRING(0, fn:LENGTH - 3).
    }
    RETURN fn.
}

GLOBAL FUNCTION bootArchiveOnlyLibs {
    LOCAL out IS LIST().
    FOR ln IN LIST(
        "xfer_plan",
        "maneuver_transfer",
        "maneuver_targeting",
        "maneuver_intersystem",
        "lambert"
    ) {
        IF NOT out:CONTAINS(ln) { out:ADD(ln). }
    }
    IF DEFINED BOOT_ARCHIVE_ONLY {
        FOR ln IN BOOT_ARCHIVE_ONLY {
            IF ln <> "" AND NOT out:CONTAINS(ln) {
                out:ADD(ln).
            }
        }
    }
    RETURN out.
}

GLOBAL FUNCTION bootLibArchiveOnly {
    PARAMETER ln.
    // An approved Mun flyby stays in XING across both SOI transitions.
    // These three normally archive-only providers are needed on a dark reboot.
    IF DEFINED MUN_ASSIST_REVIEW {
        IF MUN_ASSIST_REVIEW > 0 AND TARGET_ = "MINMUS"
                AND (ln = "xfer_plan" OR ln = "maneuver_transfer" OR ln = "lambert") { RETURN FALSE. }
    }
    // A local intercept can reach PARK out of contact. Cache its solver
    // with the RDV band without expanding the usual XING installation.
    IF ln = "lambert" AND (SEQUENCE:CONTAINS("RDV")
            OR SEQUENCE:CONTAINS("SOLAR_RETURN")
            OR MISSION_CACHE_HANDOFF_PHASES:CONTAINS("SOLAR_RETURN")) { RETURN FALSE. }
    // The return correction executes in flight, including offline reboots.
    // XING can still leave the bulky legacy solver on the archive.
    IF ln = "maneuver_targeting" AND stateGet("lib_band", "") = "MCC" {
        RETURN FALSE.
    }
    LOCAL ao IS bootArchiveOnlyLibs().
    RETURN ao:CONTAINS(ln).
}

GLOBAL FUNCTION bootMissionConfigIds {
    PARAMETER cn.
    PARAMETER hl.
    LOCAL ids IS LIST().
    LOCAL ad IS "0:/missions/" + cn.
    IF NOT hl OR NOT EXISTS(ad) { RETURN ids. }
    LOCAL sp IS PATH().
    LOCAL items IS LIST().
    CD(ad).
    LIST FILES IN items.
    CD(sp).
    FOR item IN items {
        IF item:ISFILE {
            LOCAL nm IS item:NAME.
            LOCAL id IS bootBaseName(nm).
            IF id + ".ks" = nm AND NOT ids:CONTAINS(id) {
                ids:ADD(id).
            }
        }
    }
    RETURN ids.
}

GLOBAL FUNCTION bootCachedMissionConfigIds {
    PARAMETER cn.
    LOCAL ids IS LIST().
    LOCAL cd_ IS "1:/missions/" + cn.
    IF NOT EXISTS(cd_) { RETURN ids. }
    LOCAL sp IS PATH().
    LOCAL items IS LIST().
    CD(cd_).
    LIST FILES IN items.
    CD(sp).
    FOR item IN items {
        IF item:ISFILE {
            LOCAL nm IS item:NAME.
            LOCAL id IS bootBaseName(nm).
            IF id <> nm AND NOT ids:CONTAINS(id) {
                ids:ADD(id).
            }
        }
    }
    RETURN ids.
}

// Retired launch-profile names may still own durable in-flight records.
GLOBAL FUNCTION bootMissionProfileId {
    PARAMETER cn.
    PARAMETER mid.
    IF cn = "Espoir" AND (mid = "duna_science_impact" OR mid = "duna_impactor") { RETURN "duna_lander". }
    RETURN mid.
}

GLOBAL FUNCTION bootMissionProfileIntent {
    PARAMETER cn.
    PARAMETER mid.
    // Older Mun sample ascents copied the old off default into their local
    // profile. Upgrade at departure only, before operator overrides run.
    IF cn = "Espoir" AND mid = "surface_return" AND stateGet("phase","") = "RETURN_SETUP"
            AND stateGet("landing_orbit_ready",""):STARTSWITH("Mun:mun_lander_return:")
            AND RETURN_SEQUENCE:CONTAINS("SAMPLE_ENTRY") AND NOT RETURN_SITE_EXPLICIT {
        SET RETURN_KSC_TARGET TO 1.
    }
    IF cn = "Espoir" AND (mid = "duna_science_impact" OR mid = "duna_impactor") {
        // Keep checkpoints, but only an explicit override may opt into Ike sampling.
        SET MISSION_ID TO mid.
        SET SCIENCE_MANUAL TO 1.
        SET MISSION_ASSIST_SCIENCE TO 0.
    }
    IF cn = "Espoir" AND mid = "ike_lander_ops" {
        SET SCIENCE_MANUAL TO 1.
        // Generated profiles stay aboard. Restore the menu even on a landed
        // reboot. Active route overrides are applied after profile intent.
        SET SEQUENCE TO LIST("XING","BPLANE","COAST_1HALF","REFINE_BPLANE","COAST_2HALF",
            "CAPTURE","SHAPE","LANDING_REVIEW","LAND_DEORBIT","LAND_ASSIST","SURFACE_SCIENCE","SURFACE_REVIEW","DONE").
        // Older onboard profiles have no post-capture polar turn.
        SET SHAPE_PE TO 25000. SET SHAPE_AP TO 25000. SET SHAPE_INC TO 90.
        SET SHAPE_LAN TO -1. SET SHAPE_AOP TO -1. SET SHAPE_MIN_PE TO 20000.
        SET SHAPE_ALT_TOL TO 2000. SET SHAPE_ANG_TOL TO 0.5.
        SET SHAPE_DV_CAP TO 500. SET SHAPE_TOTAL_DV_CAP TO 550. SET SHAPE_RESERVE_DV TO 700.
        SET HOP_TOLERANCE TO 100. SET HOP_RETURN_RESERVE_DV TO 100.
        SET HOP_LANDING_RESERVE_DV TO 180. SET HOP_MIN_EC TO 0.75.
        IF SHIP:STATUS = "LANDED" {
            SET LANDING_SUN_MIN_ELEV TO 30. SET LANDING_SUN_MAX_ELEV TO 90.
            SET LANDING_SUN_PREFERRED_ELEV TO 90.
            SET LANDING_LIGHT_MODE TO "SUNLIT". SET LANDING_RADIO_MODE TO "DIRECT".
            SET LANDING_KERBIN_MIN_ELEV TO 15.
        }
        // Carry the validated release through the LAND_ASSIST reboot. Do
        // not introduce it on an older descent already in progress.
        IF stateGet("ike_landing_ready","") = "Ike:ike_lander_ops:"+stateGet("launch_time","") {
            SET LANDING_RELEASE_DECOUPLER_TAG TO "lander_decoupler".
            SET LANDING_RELEASE_AFTER_BRAKE TO 1.
        }
    }
    // Older generated Ike operations profiles have no archive replacement.
    // Upgrade goals while safely uncommitted; never change airborne guidance.
    IF cn = "Espoir" AND (mid = "ike_orbital_surveyor_ops" OR mid = "ike_lander_ops")
            AND (SHIP:STATUS = "ORBITING" OR (mid = "ike_orbital_surveyor_ops"
                AND SHIP:STATUS = "ESCAPING" AND stateGet("phase","") = "CAPTURE"))
            AND stateGet("deorbit_burn_started","false") <> "true" AND stateGet("phase","") <> "LAND_ASSIST" {
        IF mid = "ike_orbital_surveyor_ops" {
            // Upgrade the original generated profile before operator overrides.
            IF SHAPE_DV_CAP = 300 { SET SHAPE_DV_CAP TO 450. }
            SET CAPTURE_PE TO 70000. SET CAPTURE_MIN_PE TO 68000. SET CAPTURE_MAX_PE TO 72000.
            SET TARGET_AP TO 90000. SET SHAPE_PE TO 70000. SET SHAPE_AP TO 90000.
            SET CAPTURE_INC TO 90. SET CAPTURE_DIR TO "POLAR". SET SHAPE_INC TO 90.
            SET BPLANE_PE_TOL TO 2000. SET SHAPE_ALT_TOL TO 1000.
            // Keep precision targeting. A sub-minimum trim can hand off
            // inside the mapping plane tolerance, including on older legs.
            SET BPLANE_MINIMUM_ANG_TOL TO SHAPE_ANG_TOL.
        }
        IF mid = "ike_lander_ops" {
            SET CAPTURE_INC TO 90. SET CAPTURE_DIR TO "POLAR".
            SET BPLANE_PE_ONLY TO 0. SET BPLANE_REQUIRE_PLANE TO 1. SET BPLANE_ANG_TOL TO 0.5.
            SET LANDING_TARGET_REVIEW_REQUIRED TO 1. SET LANDING_AUTO_TARGET TO 0.
            SET LANDING_FLEXIBLE_SITE TO 0. SET LANDING_ECONOMY_TERMINAL_RETARGET TO 0.
            SET LANDING_USE_WAYPOINTS TO 1.
            SET LANDING_STAGE_BRAKE_CREDIT TO 1.
            SET LANDING_RELEASE_DECOUPLER_TAG TO "lander_decoupler".
            SET LANDING_RELEASE_AFTER_BRAKE TO 1.
            SET LANDING_SITE_SCAN_ENABLE TO 0.
            SET LANDING_SUN_MIN_ELEV TO 30. SET LANDING_SUN_MAX_ELEV TO 90.
            SET LANDING_SUN_PREFERRED_ELEV TO 90. SET LANDING_LIGHT_SUN_WEIGHT TO 0.2.
            SET TARGET_DEORBIT_PASS_LOOKAHEAD_ROTATIONS TO 2. SET TARGET_DEORBIT_SCAN_ORBITS TO 8.
            SET TARGET_DEORBIT_NORMAL_DV_CAP TO 110. SET TARGET_DEORBIT_RESERVE_DV TO 700.
            SET DEORBIT_CROSSTRACK_AUTHORITY_KM TO 2.
        }
    }
}

GLOBAL FUNCTION bootApplyMissionConfig {
    PARAMETER cn.
    PARAMETER mid.
    PARAMETER hl.
    IF mid = "" { RETURN FALSE. }
    // Persist the selected profile before any bulky copy/profile work.
    // If storage runs out later, the next boot can still recover intent.
    stateSet("mission_id", mid).
    LOCAL script IS "missions/" + cn + "/" + bootMissionProfileId(cn,mid).
    LOCAL ap IS bootArchivePath(script).
    IF hl AND EXISTS(ap) {
        bootLibSync(script).
    }
    LOCAL path_ IS bootLocalScriptPath(script).
    IF path_ = "" {
        // An offline craft may only have its pre-consolidation profile.
        SET path_ TO bootLocalScriptPath("missions/" + cn + "/" + mid).
    }
    IF path_ = "" {
        mLogError("Mission config unavailable locally: " + script).
        RETURN FALSE.
    }
    RUNPATH(path_).
    bootMissionProfileIntent(cn,mid).
    applyKnownMissionState().
    IF MISSION_ID <> "" { stateSet("mission_id", MISSION_ID). }
    IF stateGet("mission_id", "") = "" { stateSet("mission_id", mid). }
    IF MISSION_NAME <> "" { stateRemove("mission_name"). }
    IF TARGET_ <> "" {
        stateRemove("target").
        getTarget().
    }
    // A profile owns payload intent, including an explicitly empty list.
    // Retaining parsed name hints here would resurrect disabled payload ops.
    stateRemove("payloads").
    IF MISSION_TYPE <> "" { stateRemove("mission_type"). }
    IF MISSION_NAME <> "" {
        PRINT "  Mission: " + MISSION_NAME.
    } ELSE {
        PRINT "  Mission: " + stateGet("mission_id", mid).
    }
    IF getTarget("") <> "" { PRINT "  Target:  " + getTarget(""). }
    IF PAYLOADS:LENGTH > 0 { PRINT "  Payload: " + PAYLOADS. }
    IF DEFINED printStorageStatus { printStorageStatus(). }
    RETURN TRUE.
}

GLOBAL FUNCTION bootMissionConfig {
    PARAMETER cn.
    PARAMETER hl.
    // Tagged passengers use the standard boot but never inherit the carrier
    // picker, even after separation or a lost archive connection. The installed
    // bootstrap falls back to the vehicle when a role cannot be resolved.
    IF CORE:TAG = "scansat_core1" OR CORE:TAG = "scansat_core2" {
        IF bootLocalScriptPath("roles/"+CORE:TAG) = "" {
            PRINT "Scanner role missing. Restore link and reboot this processor.".
            SHUTDOWN.
        }
        RETURN.
    }
    LOCAL mid IS stateGet("mission_id", "").
    IF mid = "" AND SHIP:STATUS <> "PRELAUNCH" {
        LOCAL cachedIds IS bootCachedMissionConfigIds(cn).
        IF cachedIds:LENGTH = 1 {
            SET mid TO cachedIds[0].
            stateSet("mission_id", mid).
            PRINT "  Mission recovered from cache: " + mid + ".".
        } ELSE IF cachedIds:LENGTH > 1 {
            PRINT "  WARN: mission state missing; multiple cached profiles.".
            PRINT "  Use cmd/setphase.ks to reattach manually.".
        }
    }
    IF mid = "" AND hl AND SHIP:STATUS = "PRELAUNCH" {
        LOCAL ids IS bootMissionConfigIds(cn, hl).
        IF ids:LENGTH > 0 {
            IF NOT bootCheckManualKey() {
                PRINT " ".
                PRINT "  >> Press any key for MANUAL mode (2s)".
                LOCAL ms IS TIME:SECONDS.
                WAIT UNTIL TIME:SECONDS > ms + 2
                    OR TERMINAL:INPUT:HASCHAR.
                bootCheckManualKey().
            }
            IF bootCheckManualKey() {
                PRINT "  Mission selection skipped (manual mode).".
            } ELSE {
                // The picker is its own lib — only fresh pad boots
                // pay for it (no link = no profiles to list anyway).
                bootLibSync("boot_picker").
                RUNONCEPATH("1:/lib/boot_picker").
                SET mid TO bootSelectMissionId(cn, hl).
                IF mid <> "" { stateSet("mission_id", mid). }
            }
        }
    }
    IF mid <> "" {
        IF NOT bootApplyMissionConfig(cn, mid, hl) {
            SET BOOT_MANUAL_REQUESTED TO TRUE.
            mLogError("Selected mission unavailable; automatic resume disabled.").
        }
    }
}

GLOBAL FUNCTION bootIsLaunchStartPhase {
    PARAMETER pn.
    LOCAL phase IS pn.
    RETURN phase = "" OR phase = "PRELAUNCH" OR phase = "LAUNCH"
        OR phase = "FAIR" OR phase = "ANTS".
}

GLOBAL FUNCTION bootEnsureInitialPhase {
    PARAMETER seq.
    LOCAL phase IS stateGet("phase", "").
    IF SHIP:STATUS = "LANDED"
            AND (seq:CONTAINS("HOP_ROUTE_SETUP")
                OR (seq:CONTAINS("HOP_AUTO_REVIEW") AND stateGet("hop_route_active",FALSE)))
            AND (phase = "" OR phase = "PRELAUNCH" OR phase = "LAUNCH")
            AND SHIP:BODY:NAME:TOUPPER = TARGET_:TOUPPER {
        // A lost/legacy surface checkpoint must not replay Kerbin departure.
        // Route setup still validates the site/body/hardware before any hop.
        SET phase TO "HOP_ROUTE_SETUP".
        IF stateGet("hop_route_active",FALSE) { SET phase TO "HOP_AUTO_REVIEW". }
        stateSet("phase",phase).
        mLogWarn("Recovered landed route at " + phase + "; original departure sequence suppressed.").
    }
    IF (phase = "" OR phase:CONTAINS("MAIN")) AND seq:LENGTH > 0 {
        LOCAL initialPhase IS seq[0].
        IF phase = "" AND SHIP:STATUS = "ORBITING"
                AND SHIP:BODY:NAME = "Kerbin" {
            FROM { LOCAL i IS 0. } UNTIL i >= seq:LENGTH STEP { SET i TO i + 1. } DO {
                IF seq[i] = "PARK" AND i + 1 < seq:LENGTH {
                    SET initialPhase TO seq[i + 1].
                    mLogWarn("Recovered blank phase in Kerbin orbit; starting at "
                        + initialPhase + " after PARK.").
                    BREAK.
                }
            }
        }
        stateSet("phase", initialPhase).
    }
    RETURN stateGet("phase", "").
}

GLOBAL FUNCTION bootShouldResetMissionOnBoot {
    PARAMETER isEVA.
    IF isEVA { RETURN FALSE. }
    IF stateGet("reload_required", "false") = "true" { RETURN FALSE. }
    IF SHIP:STATUS = "PRELAUNCH" {
        RETURN stateGetNum("boot_count", 0) = 0
            OR stateGet("mission_id", "") = "".
    }
    LOCAL phase IS stateGet("phase", "").
    IF SHIP:BODY:NAME = "Kerbin"
            AND SHIP:STATUS = "LANDED"
            AND stateGetNum("launch_time", 0) = 0
            AND bootIsLaunchStartPhase(phase) {
        RETURN TRUE.
    }
    RETURN FALSE.
}

GLOBAL FUNCTION bootResetMissionSelection {
    PARAMETER vn.
    PARAMETER tn.
    PARAMETER pts.
    missionOverrideClear().
    stateRemovePrefix("burn_").
    FOR key IN LIST(
        "mission_id", "mission_name", "phase", "fairing_deployed", "assist_flight",
        "lib_band", "lib_band_phase", "lib_band_libs",
        "reload_required", "reload_reason", "reload_next_phase",
        "reload_next_band", "secondary_active", "secondary_release_done",
        "zombie_scansat_active", "zombie_scansat_required_types",
        "launch_time", "launch_site_lat", "launch_site_lng", "launch_window",
        "launch_vs_nonpos_logged", "log_flight_stamp", "boot_log_count"
    ) {
        stateRemove(key).
    }
    IF EXISTS("1:/run") {
        bootDeleteLogFiles("1:/run").
    }
    stateSet("vehicle", vn).
    stateSet("target", tn).
    stateSet("payloads", pts).
    PRINT "  Mission selection reset for prelaunch.".
    mLog("Mission selection reset before launch.").
}

GLOBAL FUNCTION bootResumeOrManual {
    PARAMETER hl.
    LOCAL mm IS bootCheckManualKey().
    IF NOT mm {
        PRINT " ".
        PRINT "  >> Press any key for MANUAL mode (2s)".
        LOCAL os IS TIME:SECONDS.
        WAIT UNTIL TIME:SECONDS > os + 2 OR TERMINAL:INPUT:HASCHAR.
        IF TERMINAL:INPUT:HASCHAR {
            TERMINAL:INPUT:GETCHAR().
            SET mm TO TRUE.
            SET BOOT_MANUAL_REQUESTED TO TRUE.
        }
    }
    IF NOT mm {
        LOCAL phase IS stateGet("phase", "").
        IF phase = "DONE" {
            PRINT " ".
            PRINT "  MISSION COMPLETE. MANUAL MODE.".
            mLog("Reboot after DONE - manual mode.").
            // Returning to a parked ship from the tracking
            // station: re-acquire the solar attitude and hold
            // (cached axis — quick aim, no search).
            IF DONE_SOLAR_ALIGN <= 0 {
                SET BOOT_MANUAL_REQUESTED TO TRUE.
            } ELSE IF SHIP:STATUS = "ORBITING" AND PHASES_HAS_SOLAR {
                orientForSolar().
            }
        } ELSE IF phase = "ABORT" {
            IF SHIP:STATUS = "LANDED" OR SHIP:STATUS = "SPLASHED" {
                PRINT "  ABORT DETECTED - entering recovery mode.".
                mLog("Abort detected at reboot - loading recovery.").
                recoveryMode().
            } ELSE {
                // Still falling: resume the phase machine so the
                // ABORT phase re-verifies chutes and monitors the
                // descent (recoveryMode is the landed/idle half).
                PRINT "  ABORT IN PROGRESS - resuming abort descent.".
                mLog("Abort in progress at reboot - resuming ABORT phase.").
                resumeMission().
            }
        } ELSE {
            PRINT "  RESUMING >> " + phase.
            mLog("Resuming mission from phase: " + phase).
            resumeMission().
        }
    }
    // A deliberate mission hold must reach the prompt. The installed boot
    // already uses this flag to skip its indefinite tail solar command.
    IF phaseShouldYield {
        SET BOOT_MANUAL_REQUESTED TO TRUE.
        // A review can save the next phase without running its handler.
        IF DEFINED phaseYieldNotice AND phaseYieldNotice <> "" {
            PRINT phaseYieldNotice.
        } ELSE {
            PRINT "  MISSION HELD in " + stateGet("phase", "") + "; automatic progression stopped.".
        }
    }
    IF HOMECONNECTION:ISCONNECTED {
        archiveLog().
    }
}

// ── Generalized cleanup ──────────────────────────────────────
// These functions replace craft-specific cleanup (e.g. FR3's
// _fr3EmergencyCleanup) with reusable boot-level utilities.
// Called from boot.ks when a craft script sets BOOT_CLEANUP.

GLOBAL FUNCTION bootPruneDir {
    PARAMETER dp.
    PARAMETER kn.
    LOCAL rm IS 0.
    IF NOT EXISTS(dp) { RETURN rm. }
    LOCAL sp IS PATH().
    LOCAL items IS LIST().
    CD(dp).
    LIST FILES IN items.
    CD(sp).
    FOR item IN items {
        IF item:ISFILE {
            LOCAL base IS bootBaseName(item:NAME).
            IF NOT kn:CONTAINS(base) {
                DELETEPATH(dp + "/" + item:NAME).
                SET rm TO rm + 1.
            }
        }
    }
    RETURN rm.
}

LOCAL FUNCTION _bootIsMissionPlanFile {
    PARAMETER fn.
    LOCAL upFn IS fn:TOUPPER.
    RETURN upFn:CONTAINS(".KS").
}

GLOBAL FUNCTION bootPruneMissionPlans {
    PARAMETER cn.
    PARAMETER mid.

    LOCAL rm IS 0.
    IF mid = "" OR NOT EXISTS("1:/missions") { RETURN rm. }

    LOCAL profileId IS bootMissionProfileId(cn,mid).
    IF bootLocalScriptPath("missions/" + cn + "/" + profileId) <> "" {
        SET mid TO profileId.
    }

    LOCAL currentDir IS ("1:/missions/" + cn):TOUPPER.
    LOCAL sp IS PATH().
    LOCAL dirs IS LIST().
    CD("1:/missions").
    LIST FILES IN dirs.
    CD(sp).

    FOR dirItem IN dirs {
        LOCAL dirPath IS "1:/missions/" + dirItem:NAME.
        IF dirItem:ISFILE {
            IF _bootIsMissionPlanFile(dirItem:NAME) {
                DELETEPATH(dirPath).
                SET rm TO rm + 1.
            }
        } ELSE {
            LOCAL items IS LIST().
            CD(dirPath).
            LIST FILES IN items.
            CD(sp).

            FOR item IN items {
                IF item:ISFILE AND _bootIsMissionPlanFile(item:NAME) {
                    LOCAL itemPath IS dirPath + "/" + item:NAME.
                    LOCAL keep IS FALSE.
                    IF dirPath:TOUPPER = currentDir
                            AND bootBaseName(item:NAME) = mid {
                        SET keep TO TRUE.
                    }
                    IF NOT keep {
                        DELETEPATH(itemPath).
                        SET rm TO rm + 1.
                    }
                }
            }
        }
    }
    RETURN rm.
}

GLOBAL FUNCTION bootSweepLogs {
    PARAMETER dirPath.
    PARAMETER archiveDir.
    PARAMETER linked.
    LOCAL rm IS 0.
    LOCAL oldLogPath IS "".
    IF NOT EXISTS(dirPath) { RETURN rm. }

    IF linked AND archiveDir <> "" {
        LOCAL archiveParts IS archiveDir:SPLIT("/").
        LOCAL archiveBuildPath IS archiveParts[0].
        FROM { LOCAL archiveIndex IS 1. }
                UNTIL archiveIndex >= archiveParts:LENGTH
                STEP { SET archiveIndex TO archiveIndex + 1. } DO {
            IF archiveParts[archiveIndex] <> "" {
                SET archiveBuildPath TO archiveBuildPath + "/" + archiveParts[archiveIndex].
                IF NOT EXISTS(archiveBuildPath) {
                    CREATEDIR(archiveBuildPath).
                }
            }
        }
    }

    IF dirPath = "1:/run" AND EXISTS("1:/run/log_path.state") {
        SET oldLogPath TO OPEN("1:/run/log_path.state"):READALL:STRING:TRIM.
    }

    LOCAL sp IS PATH().
    LOCAL items IS LIST().
    CD(dirPath).
    LIST FILES IN items.
    CD(sp).
    FOR item IN items {
        LOCAL itemPath IS dirPath + "/" + item:NAME.
        IF item:ISFILE {
            IF item:NAME:CONTAINS(".LOG") OR item:NAME:CONTAINS(".log")
                    OR item:NAME = "log_path.state" {
                IF linked AND archiveDir <> "" {
                    LOCAL archivePath IS archiveDir + "/" + item:NAME.
                    IF EXISTS(archivePath) { DELETEPATH(archivePath). }
                    COPYPATH(itemPath, archivePath).
                }
                DELETEPATH(itemPath).
                SET rm TO rm + 1.
            }
        } ELSE {
            LOCAL childArchive IS archiveDir + "/" + item:NAME.
            IF linked AND archiveDir <> "" AND NOT EXISTS(childArchive) {
                CREATEDIR(childArchive).
            }
            SET rm TO rm + bootSweepLogs(itemPath, childArchive, linked).
        }
    }

    IF oldLogPath <> "" AND EXISTS(oldLogPath) {
        IF linked AND archiveDir <> "" {
            LOCAL oldParts IS oldLogPath:SPLIT("/").
            LOCAL oldName IS oldParts[oldParts:LENGTH - 1].
            LOCAL oldArchivePath IS archiveDir + "/" + oldName.
            IF EXISTS(oldArchivePath) { DELETEPATH(oldArchivePath). }
            COPYPATH(oldLogPath, oldArchivePath).
        }
        DELETEPATH(oldLogPath).
        SET rm TO rm + 1.
    }

    RETURN rm.
}

GLOBAL FUNCTION bootDeleteLogFiles {
    PARAMETER dp.
    RETURN bootSweepLogs(dp, "", FALSE).
}

GLOBAL FUNCTION bootPruneLogs {
    IF HOMECONNECTION:ISCONNECTED {
        archiveLog().
    }
    LOCAL rm IS 0.
    IF EXISTS("1:/run") {
        SET rm TO rm + bootDeleteLogFiles("1:/run").
    }
    RETURN rm.
}

GLOBAL FUNCTION bootCleanup {
    PARAMETER vn.
    PARAMETER wl.
    PARAMETER missionVehicle IS "".
    IF missionVehicle = "" { SET missionVehicle TO vn. }
    LOCAL kl IS LIST(
        "state", "logs", "boot_lib", "resume",
        "phases", "config", "dependencies",
        // Rest of the preamble + the craft-loaded plumbing: keeping them
        // avoids pruning libs that immediately re-sync next boot, which
        // on a full volume fails the re-copy (flight-found: rocket_craft
        // pruned -> "Can't find file 1:/lib/rocket_craft").
        "files", "mission_type", "core", "countdown", "rocket_craft"
    ).
    FOR lib IN wl {
        IF NOT bootLibArchiveOnly(lib)
                AND NOT kl:CONTAINS(lib) { kl:ADD(lib). }
    }
    FOR lib IN BOOT_CACHE_LIBS {
        IF NOT bootLibArchiveOnly(lib) AND NOT kl:CONTAINS(lib) { kl:ADD(lib). }
    }

    LOCAL kr IS LIST().
    IF CORE:TAG <> "" { kr:ADD(CORE:TAG). }

    LOCAL bf IS CORE:VOLUME:FREESPACE.
    LOCAL rm IS 0.
    SET rm TO rm + bootPruneDir("1:/lib", kl).
    SET rm TO rm + bootPruneDir("1:/craft", LIST(vn)).
    SET rm TO rm + bootPruneDir("1:/roles", kr).
    LOCAL keepCommands IS LIST().
    IF BOOT_CACHE_LIBS:CONTAINS("cmd/scanpair") { keepCommands:ADD("scanpair"). }
    SET rm TO rm + bootPruneDir("1:/cmd", keepCommands).
    SET rm TO rm + bootPruneMissionPlans(missionVehicle, stateGet("mission_id", "")).
    IF EXISTS("1:/zombie") {
        DELETEPATH("1:/zombie").
        SET rm TO rm + 1.
    }
    SET rm TO rm + bootPruneLogs().

    IF rm > 0 {
        mLog("Cleanup removed " + rm + " files; free "
            + bf + " -> " + CORE:VOLUME:FREESPACE + ".").
    }
}

// ============================================================
// boot_lib.ks - boot-time library dependency expansion
// ============================================================

// Manual-mode request: boot/boot.ks drains stale terminal input before
// loading this library. Any keypress noticed after that flags manual
// mode — checked before the mission picker so the menu never draws,
// and again at the resume gate.
GLOBAL BOOT_MANUAL_REQUESTED IS FALSE.

GLOBAL FUNCTION bootCheckManualKey {
    IF NOT BOOT_MANUAL_REQUESTED AND TERMINAL:INPUT:HASCHAR {
        TERMINAL:INPUT:GETCHAR().
        SET BOOT_MANUAL_REQUESTED TO TRUE.
        PRINT "  MANUAL MODE queued (keypress).".
    }
    RETURN BOOT_MANUAL_REQUESTED.
}

GLOBAL FUNCTION bootLibAddUnique {
    PARAMETER libs.
    PARAMETER ln.
    IF ln <> "" AND NOT libs:CONTAINS(ln) {
        libs:ADD(ln).
    }
}

GLOBAL FUNCTION bootLibAppendResolved {
    PARAMETER libs.
    PARAMETER ln.
    PARAMETER deps.
    SET ln TO ln:TRIM.
    IF deps:HASKEY(ln) {
        FOR dep IN deps[ln] {
            bootLibAppendResolved(libs, dep, deps).
        }
    }
    bootLibAddUnique(libs, ln).
}

GLOBAL FUNCTION bootLibResolve {
    PARAMETER roots.
    LOCAL libs IS LIST().
    bootLibSync("dependencies").
    RUNONCEPATH("1:/lib/dependencies").
    LOCAL deps IS dependencyLibs().
    FOR ln IN roots {
        bootLibAppendResolved(libs, ln, deps).
    }
    RETURN libs.
}

GLOBAL FUNCTION bootLibSync {
    PARAMETER ln.
    PARAMETER reserveBytes IS 0.
    IF NOT HOMECONNECTION:ISCONNECTED { RETURN. }
    LOCAL src IS bootArchivePath(ln).
    IF NOT EXISTS(src) { RETURN. }
    bootEnsureScriptDir(ln).
    // Compile on the (spacious) archive, then copy the finished .ksm to
    // the probe. A nearly-full local volume can't hold the compiler's
    // working space, but it can hold the file — delete the old copy
    // first so the copy needs only the file's size, not double.
    LOCAL arKsm IS "0:/lib/" + ln + ".ksm".
    IF ln:CONTAINS("/") { SET arKsm TO "0:/" + ln + ".ksm". }
    COMPILE src TO arKsm.
    LOCAL dest IS bootCompiledPath(ln).
    LOCAL oldSize IS 0.
    IF EXISTS(dest) { SET oldSize TO OPEN(dest):SIZE. }
    IF CORE:VOLUME:FREESPACE+oldSize < OPEN(arKsm):SIZE+MAX(0,reserveBytes) {
        BOOT_SYNC_SKIPPED:ADD(ln).
        mLogWarn("STATS library cache skipped name=" + ln + " reason=storage free="
            + CORE:VOLUME:FREESPACE + " size=" + OPEN(arKsm):SIZE
            + " reserve=" + reserveBytes + "; existing copy retained.").
        RETURN FALSE.
    }
    IF EXISTS(dest) { DELETEPATH(dest). }
    COPYPATH(arKsm, dest).
    // Only remove redundant source after the compiled local copy exists.
    // Generated profiles without an archive source never enter this path.
    IF EXISTS(dest) AND EXISTS(bootCorePath(ln) + ".ks") {
        DELETEPATH(bootCorePath(ln) + ".ks").
    }
    RETURN EXISTS(dest).
}

GLOBAL FUNCTION bootLibLoadList {
    PARAMETER roots.
    FOR ln IN bootLibResolve(roots) {
        LOCAL ap IS bootArchivePath(ln).
        IF ln:CONTAINS("/") {
            bootLibSync(ln).
            LOCAL localPath IS bootLocalScriptPath(ln).
            IF localPath = "" { mLogError("Local script unavailable: " + ln). yieldToPrompt(). RETURN. }
            RUNPATH(localPath).
            bootLibAddUnique(BOOT_LIB_RAN, ln).
        } ELSE IF bootLibArchiveOnly(ln) {
            // Archive-only: run from 0:/ only when linked; never synced
            // to the probe (saves local space). Offline it's simply not
            // loaded this boot — callers must gate on a link or their own
            // flag. solar.ks self-sets PHASES_HAS_SOLAR when it loads, so
            // an unloaded solar leaves the flag FALSE and orient is skipped.
            IF HOMECONNECTION:ISCONNECTED AND EXISTS(ap) {
                RUNONCEPATH(ap).
                bootLibAddUnique(BOOT_LIB_RAN, ln).
            }
        } ELSE {
            bootLibSync(ln).
            LOCAL localPath IS bootLocalScriptPath(ln).
            IF localPath = "" { mLogError("Local library unavailable: " + ln). yieldToPrompt(). RETURN. }
            RUNONCEPATH(localPath).
            bootLibAddUnique(BOOT_LIB_RAN, ln).
        }
    }
    bootCacheNextBand().
}

GLOBAL FUNCTION bootCacheNextBand {
    IF NOT BOOT_CACHE_PENDING { RETURN. }
    IF BOOT_CACHE_LIBS:LENGTH = 0 { SET BOOT_CACHE_PENDING TO FALSE. RETURN. }
    // Future science is not fetched while a short hop is falling. Landing
    // wrappers call again after verified touchdown, before the next reboot.
    IF NOT bootCacheSafe() { RETURN. }
    // No RUNPATH: these files belong to the next reboot, not this CPU
    // program. Preserve at least4KiB for state growth and local logging.
    FOR ln IN BOOT_CACHE_LIBS {
        IF NOT bootCacheSafe() { RETURN. }
        IF NOT BOOT_LIB_RAN:CONTAINS(ln) AND NOT bootLibArchiveOnly(ln) {
            bootLibSync(ln,4096).
        }
    }
    SET BOOT_CACHE_PENDING TO FALSE.
}

GLOBAL FUNCTION bootCacheSafe {
    IF SHIP:STATUS = "LANDED" { RETURN TRUE. }
    IF MISSION_CACHE_NEXT_BAND <= 0 OR NOT HOMECONNECTION:ISCONNECTED OR ABORT OR HASNODE
            OR NOT (SHIP:THRUST <= 0.001 AND SHIP:CONTROL:MAINTHROTTLE <= 0
                AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0)
            OR (stateGet("burn_pending","false") = "true"
                AND stateGet("burn_started","false") = "true") { RETURN FALSE. }
    IF SHIP:ORBIT:HASNEXTPATCH {
        IF NOT (SHIP:ORBIT:NEXTPATCHETA > 1800 AND SHIP:ORBIT:NEXTPATCHETA < 1e30) { RETURN FALSE. }
    }
    LOCAL atmosphere IS 0.
    IF SHIP:BODY:ATM:EXISTS { SET atmosphere TO SHIP:BODY:ATM:HEIGHT. }
    IF SHIP:STATUS = "ORBITING" AND SHIP:PERIAPSIS > atmosphere+10000 { RETURN TRUE. }
    RETURN (SHIP:STATUS = "ESCAPING" OR SHIP:STATUS = "SUB_ORBITAL")
        AND SHIP:ORBIT:HASNEXTPATCH AND SHIP:VERTICALSPEED >= 0
        AND SHIP:ALTITUDE > atmosphere+20000.
}

GLOBAL FUNCTION bootLibLoad {
    PARAMETER ln.
    bootLibLoadList(LIST(ln)).
}

GLOBAL FUNCTION bootPreamble {
    bootLibLoad("core").
    LOCAL limits IS stateGet("engine_thrust_restore",LIST()).
    IF limits:LENGTH > 0 {
        bootLibLoad("burn_limits").
        IF NOT burnThrustRestore() { mLogWarn("Pending maneuver thrust limits retained until controls are idle on the active vessel."). }
    }
    // An interrupted maneuver can leave its temporary CPU budget active.
    // Restore before any command (including transferretry) clears burn_*.
    LOCAL priorIpu IS stateGetNum("burn_prior_ipu", -1).
    IF priorIpu >= 0 {
        SET CONFIG:IPU TO priorIpu.
        stateRemove("burn_prior_ipu").
    }
    SET priorIpu TO stateGetNum("landing_prior_ipu", -1).
    IF priorIpu >= 0 {
        SET CONFIG:IPU TO priorIpu.
        stateRemove("landing_prior_ipu").
    }
    SET priorIpu TO stateGetNum("aerobrake_prior_ipu", -1).
    IF priorIpu >= 0 {
        SET CONFIG:IPU TO priorIpu.
        stateRemove("aerobrake_prior_ipu").
    }
    SET priorIpu TO stateGetNum("solar_prior_ipu", -1).
    IF priorIpu >= 0 {
        SET CONFIG:IPU TO priorIpu.
        stateRemove("solar_prior_ipu").
    }
}

GLOBAL FUNCTION bootLibBandRoots {
    PARAMETER band.
    IF band = "PRELAUNCH" AND MISSION_TYPE = "surface_return"
            AND NOT SEQUENCE:CONTAINS("RDV") AND CAPTURE_LAN < 0
            AND (LAUNCH_PLANE_MODE = "" OR LAUNCH_PLANE_MODE = "DIRECT") {
        RETURN surfaceReturnRoots(band).
    }
    IF band = "LAUNCH" AND NOT SHIP:BODY:ATM:EXISTS {
        LOCAL vacuum IS LIST("core","ascent").
        IF MISSION_TYPE = "surface_return" { SET vacuum TO surfaceReturnRoots(band). }
        IF SEQUENCE:LENGTH = 0 OR SEQUENCE:CONTAINS("FAIR") OR SEQUENCE:CONTAINS("ANTS") {
            vacuum:ADD("launch_payload").
        }
        RETURN vacuum.
    }
    LOCAL pr IS LIST("core").
    LOCAL bands IS dependencyBands().
    LOCAL roots IS LIST().
    FOR ln IN pr { bootLibAddUnique(roots, ln). }
    LOCAL bk IS band.
    IF bands:HASKEY(bk) {
        FOR pn IN bands[bk] {
            FOR ln IN bootLibPhaseRoots(pn) { bootLibAddUnique(roots, ln). }
        }
    } ELSE {
        FOR ln IN bootLibPhaseRoots(bk) { bootLibAddUnique(roots, ln). }
    }
    RETURN roots.
}

GLOBAL FUNCTION bootLibBandForPhase {
    PARAMETER pn.
    PARAMETER db IS "".
    LOCAL bands IS dependencyBands().
    LOCAL pk IS pn.
    IF pk = "" { RETURN db. }
    FOR bk IN bands:KEYS {
        FOR bp IN bands[bk] {
            IF bp = pk { RETURN bk. }
        }
    }
    IF db <> "" { RETURN db. }
    RETURN pk.
}

GLOBAL FUNCTION bootLibPhaseRoots {
    PARAMETER pn.
    PARAMETER ispec IS LEXICON().
    LOCAL pr IS LIST("core").
    LOCAL ps IS dependencyPhases().
    LOCAL roots IS LIST().
    FOR ln IN pr { bootLibAddUnique(roots, ln). }
    LOCAL pk IS pn.
    IF ps:HASKEY(pk) {
        FOR ln IN ps[pk] { bootLibAddUnique(roots, ln). }
    }
    RETURN roots.
}

// ============================================================
// Mission planning helpers
//
// Phase-band and legacy craft planning share this loader. The old
// preflight_planner file is no longer part of the boot path.
// ============================================================

GLOBAL FUNCTION getTarget {
    PARAMETER fb IS "KERBIN".
    LOCAL tn IS stateGet("target", "").
    IF tn <> "" { RETURN tn. }
    SET tn TO TARGET_.
    IF tn = "" { SET tn TO fb. }
    IF tn <> "" { stateSet("target", tn). }
    RETURN tn.
}

GLOBAL FUNCTION bootPlannedMissionLibs {
    PARAMETER db IS "LAUNCH".
    IF SEQUENCE:LENGTH = 0 {
        LOCAL vehicle IS stateGet("vehicle", "").
        LOCAL script IS bootResolveScript(vehicle, LIST("craft"), HOMECONNECTION:ISCONNECTED).
        // Profile-less aircraft/rovers and legacy name-driven rockets own
        // their defaults in bootVehicleLibs(). The installed boot calls this
        // planner before loading the craft, so make that hook available here.
        // X_SHOT is a standalone script with top-level launch side effects;
        // it must run only at the installed boot's normal vehicle entry.
        IF script <> "" AND vehicle <> "X_SHOT" {
            bootLibLoad("resume").
            bootLibLoad(script).
            IF DEFINED bootVehicleLibs {
                RETURN bootLibResolve(bootVehicleLibs()).
            }
        }
    }
    LOCAL sq IS phaseSequenceEnsurePrelaunch(SEQUENCE).
    IF sq:LENGTH > 0 {
        bootEnsureInitialPhase(sq).
    }

    LOCAL phase IS stateGet("phase", "").
    LOCAL fb IS db.
    IF phase = "" AND SHIP:STATUS = "PRELAUNCH" {
        SET fb TO "PRELAUNCH".
    }
    IF phase <> "" {
        SET fb TO "".
    }
    LOCAL band IS bootLibBandForPhase(phase, fb).
    SET BOOT_CACHE_LIBS TO bootLibResolve(missionTypeCacheRoots(band,phase)).
    SET BOOT_CACHE_PENDING TO TRUE.
    stateSet("lib_band", band).
    stateSet("lib_band_phase", phase).
    stateSet("reload_required", "false").

    LOCAL roots IS bootLibBandRoots(band).
    missionAppendUnique(roots, missionTypeConditionalRoots(band)).
    IF LIBS:LENGTH > 0 {
        SET roots TO LIBS.
    }
    LOCAL libs IS bootLibResolve(roots).
    missionAppendUnique(libs, bootLibResolve(missionExtraLibs())).
    RETURN libs.
}

GLOBAL FUNCTION missionAppendUnique {
    PARAMETER dest.
    PARAMETER src.
    FOR ir IN src {
        LOCAL item IS ir:TRIM.
        IF item <> "" AND NOT dest:CONTAINS(item) {
            dest:ADD(item).
        }
    }
}

GLOBAL FUNCTION missionPayloadsFromState {
    LOCAL raw IS PAYLOADS.
    IF raw:LENGTH = 0 { SET raw TO stateGet("payloads", LIST()). }
    RETURN raw.
}

GLOBAL FUNCTION missionNormalizePayloadType {
    PARAMETER pln.
    LOCAL rs IS pln.
    UNTIL rs:LENGTH = 0 {
        LOCAL last IS rs:SUBSTRING(rs:LENGTH - 1, 1).
        IF last:MATCHESPATTERN("[0-9]") OR last = "-" {
            SET rs TO rs:SUBSTRING(0, rs:LENGTH - 1).
        } ELSE {
            BREAK.
        }
    }
    RETURN rs.
}

GLOBAL FUNCTION missionHasPayload {
    PARAMETER pln.
    FOR raw IN missionPayloadsFromState() {
        IF missionNormalizePayloadType(raw) = pln { RETURN TRUE. }
    }
    RETURN FALSE.
}

// LIBS_EXTRA entries may be phase-scoped with lib@PHASE: the lib
// loads only while the mission has NOT yet passed PHASE in the
// sequence. A suborbital hop carries suborbit@SUBORBIT and sheds
// it (and its whole dependency chain) on any reboot after the
// arc — flight-found: unscoped extras made a DESCENT-phase boot
// load the union of every band at once, 433 bytes free, compile
// failed. Unknown phases keep the lib (safe).
GLOBAL FUNCTION missionExtraLibs {
    LOCAL out IS LIST().
    LOCAL seq IS phaseSequenceEnsurePrelaunch(SEQUENCE).
    LOCAL cur IS stateGet("phase", "").
    // The generated ascent profile replaces the original launch extras.
    IF stateGet("vehicle","") = "4A1" AND (cur = "SURFACE_RETURN_SETUP"
            OR (MISSION_TYPE = "surface_return" AND (cur = "PRELAUNCH" OR cur = "LAUNCH"))) {
        out:ADD("crew_lander").
    }
    FOR er IN LIBS_EXTRA {
        IF er:CONTAINS("@") {
            LOCAL parts IS er:SPLIT("@").
            LOCAL ln IS parts[0]:TRIM.
            LOCAL up IS parts[1]:TRIM.
            LOCAL ci IS -1.
            LOCAL pi IS -1.
            LOCAL i IS 0.
            UNTIL i >= seq:LENGTH {
                IF seq[i] = cur { SET ci TO i. }
                IF seq[i] = up { SET pi TO i. }
                SET i TO i + 1.
            }
            IF ci >= 0 AND pi >= 0 AND ci > pi {
                mLog("Extra lib " + ln + " dropped (past "
                    + up + ").").
            } ELSE {
                out:ADD(ln).
            }
        } ELSE {
            out:ADD(er).
        }
    }
    RETURN out.
}

GLOBAL FUNCTION missionLibs {
    PARAMETER fl IS LIST().
    PARAMETER bl IS LIST().
    LOCAL libs IS LIST().
    missionAppendUnique(libs, bl).

    IF LIBS:LENGTH > 0 {
        missionAppendUnique(libs, bootLibResolve(LIBS)).
    } ELSE {
        missionAppendUnique(libs, bootLibResolve(fl)).
    }

    missionAppendUnique(libs, bootLibResolve(missionExtraLibs())).
    RETURN libs.
}

GLOBAL FUNCTION missionSequenceLibs {
    PARAMETER fl IS LIST().
    PARAMETER bd IS LIST().
    LOCAL sl IS fl.
    LOCAL sq IS phaseSequenceEnsurePrelaunch(SEQUENCE).
    IF sq:LENGTH > 0 {
        SET sl TO missionLibsForPhases(sq, bd).
    }
    RETURN missionLibs(sl).
}

// ============================================================
// Aircraft boot helpers — shared by all airplane craft scripts.
// Kept for legacy role/manual paths that still ask scripts for explicit libs.
// ============================================================

GLOBAL FUNCTION airplaneSequenceFromState {
    PARAMETER ds.
    IF SEQUENCE:LENGTH > 0 { RETURN phaseList(SEQUENCE). }
    RETURN ds.
}

GLOBAL FUNCTION airplaneVehicleLibs {
    PARAMETER ds.
    PARAMETER bl IS LIST("orbit", "airplane").
    LOCAL seq IS airplaneSequenceFromState(ds).
    LOCAL libs IS missionLibsForPhases(seq, bl).
    IF missionHasPayload("SCIENCE") AND NOT libs:CONTAINS("science") {
        libs:ADD("science").
    }
    SET libs TO missionSequenceLibs(libs, bl).
    stateSet("lib_band", "AIR").
    stateSet("lib_band_phase", stateGet("phase", seq[0])).
    RETURN libs.
}

// ============================================================
// missionLibsForPhases — compute libraries from phase sequence.
//
// Mission profiles own phase order. Craft scripts map phase names
// to hardware-specific implementations. This function is the bridge
// boot uses to load only the code needed for the selected sequence.
// ============================================================
GLOBAL FUNCTION missionLibsForPhases {
    PARAMETER ps.
    PARAMETER bd IS LIST().
    LOCAL roots IS LIST("phases").
    LOCAL pl IS phaseSequenceEnsurePrelaunch(ps).
    FOR lib IN bd {
        missionAppendUnique(roots, LIST(lib)).
    }
    FOR phase IN pl {
        missionAppendUnique(roots, bootLibPhaseRoots(phase)).
    }
    RETURN bootLibResolve(roots).
}
