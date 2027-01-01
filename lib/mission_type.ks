// ============================================================
// mission_type.ks — mission type detection and conditional roots
// (0:/lib/mission_type.ks)
//
// Shared logic for detecting mission type from state and
// returning conditional library roots per band. Used by craft
// scripts to avoid hardcoding body-name checks and payload
// logic in each vehicle.
// ============================================================

// --- Config defaults owned by this file ---
GLOBAL MISSION_TYPE IS "".
GLOBAL TARGET_ IS "".
GLOBAL RENDEZVOUS_TARGET IS "".
GLOBAL ASTEROID_TARGET IS "".
// Read before PRELAUNCH loads so a configured plane always gets a planner.
GLOBAL LAUNCH_PLANE_MODE IS "".
GLOBAL CAPTURE_LAN IS -1.
// Opt-in disk-only prefetch of the next two distinct phase bands.
GLOBAL MISSION_CACHE_NEXT_BAND IS 0.
// Initial phase bands of a profile rewrite, retained before that boot.
GLOBAL MISSION_CACHE_HANDOFF_PHASES IS LIST().
// Optional ordered native-assist route and its terminal mission continuation.
GLOBAL MISSION_ASSIST_ROUTE IS LIST().
GLOBAL MISSION_ASSIST_SEQUENCE IS LIST().
GLOBAL MISSION_ASSIST_SETTINGS IS LEXICON().
GLOBAL MISSION_ASSIST_SCIENCE IS 0.
// Manual field experiments. Scanner operations and verified returns are separate.
GLOBAL SCIENCE_MANUAL IS 0.
// Compare direct and Mun-assisted Minmus departures at fresh XING.
GLOBAL MUN_ASSIST_REVIEW IS 0.
GLOBAL RETURN_MUN_ASSIST IS 0.
GLOBAL CAPSULE_KSC_DV IS 0.
// Preview at midpoint. A mission can offer an operator-reviewed vacuum route.
GLOBAL ASSIST_MIDCOURSE_REVIEW IS 0.
GLOBAL ASSIST_MIDCOURSE_PREVIEW IS 0.
GLOBAL DUNA_PASS_PREVIEW IS LIST().
GLOBAL FLYBY_RETURN_SEARCH IS 0.
GLOBAL ENTRY_POWERED_LANDING IS 0.
GLOBAL LANDING_TARGET_REVIEW_REQUIRED IS 0.
// Loader decisions happen before optional landing libraries execute.
GLOBAL LANDING_AUTO_TARGET IS 0.
// Precision missions retain their site. Economy profiles may divert to a
// nearby ballistic landing site, subject to terrain and light/radio checks.
GLOBAL LANDING_FLEXIBLE_SITE IS 0.
GLOBAL LANDING_REQUIRE_SITE IS 0.
GLOBAL LANDING_SITE_SCAN_ENABLE IS 0.
// Local command-selected orbit/site excursions; no automatic relaunch.
GLOBAL MISSION_EXCURSIONS IS 0.
// Active-stage floor shared by hop planning and surface ascent.
GLOBAL SURFACE_RETURN_MIN_DV IS 0.

GLOBAL FUNCTION missionExcursionCommands {
    IF MISSION_EXCURSIONS <= 0 { RETURN. }
    PRINT "Local excursions (then REBOOT.):".
    PRINT "70 x 90 km polar mapping: RUNPATH(" + CHAR(34) + "0:/cmd/orbit.ks" + CHAR(34)
        + ",LEXICON(" + CHAR(34) + "after" + CHAR(34) + "," + CHAR(34) + "scan" + CHAR(34) + ")).".
    PRINT "15 km polar and hold: RUNPATH(" + CHAR(34) + "0:/cmd/orbit.ks" + CHAR(34)
        + "," + CHAR(34) + "low" + CHAR(34) + ").".
    PRINT "70 km polar and hold: RUNPATH(" + CHAR(34) + "0:/cmd/orbit.ks" + CHAR(34) + ").".
    PRINT "Land at selected waypoint via 15 km polar: RUNPATH(" + CHAR(34) + "0:/cmd/visit.ks" + CHAR(34) + ").".
    PRINT "Custom orbit: pass ap/pe/inc/lan/aop; custom site: pass lat/lng. Quoted keys; metres/degrees.".
    IF SHIP:STATUS = "LANDED" AND (BODY:NAME = "Minmus" OR BODY:NAME = "Mun")
            AND NOT stateGet("hop_route_active",FALSE) {
        PRINT "Start Kerbin return setup from the surface".
        PRINT "RUNPATH(" + CHAR(34) + "0:/cmd/home.ks" + CHAR(34) + ").".
    }
}

// Detect mission type from effective globals plus runtime state.
// Returns "kerbin_moon", "kerbin_return", or "interplanetary".
GLOBAL FUNCTION missionTypeDetect {
    LOCAL explicit IS MISSION_TYPE.
    IF explicit <> "" { RETURN explicit. }
    LOCAL target IS getTarget().
    IF target = "MUN" OR target = "MINMUS" { RETURN "kerbin_moon". }
    IF target = "KERBIN" { RETURN "kerbin_return". }
    RETURN "interplanetary".
}

// Return extra library roots needed for a given band key,
// based on mission type, sequence, and payload state.
// These are additive on top of the band roots from dependencies.ks.
GLOBAL FUNCTION missionTypeConditionalRoots {
    PARAMETER bandKey.
    LOCAL roots IS LIST().
    IF bandKey = "XFER_BPLANE" OR bandKey = "XFER_ARRIVE" OR bandKey = "ASSIST_COAST" {
        IF DUNA_PASS_PREVIEW:LENGTH > 0 AND TARGET_ = "DUNA" AND MISSION_TYPE = "interplanetary" {
            roots:ADD("duna_pass").
            IF bandKey = "XFER_ARRIVE" AND stateGet("duna_trial",LEXICON()):HASKEY("step") {
                roots:ADD("duna_trial").
            } ELSE IF bandKey = "XFER_ARRIVE" AND ASSIST_MIDCOURSE_PREVIEW > 0
                    AND ASSIST_MIDCOURSE_REVIEW > 0 AND MISSION_ASSIST_ROUTE:LENGTH = 2 {
                roots:ADD("duna_arrival").
            }
        }
    }
    IF bandKey = "XFER_BPLANE" AND missionTypeDetect() = "interplanetary" {
        IF FLYBY_RETURN_SEARCH > 0 { roots:ADD("flyby_aim"). }
        LOCAL preview IS stateGet("assist_mcc_preview",LEXICON()).
        LOCAL pending IS FALSE.
        IF preview:HASKEY("status") { SET pending TO preview["status"] <> "done". }
        IF ASSIST_MIDCOURSE_PREVIEW > 0 OR pending { roots:ADD("assist_midcourse"). }
    }
    IF bandKey = "ASSIST_COAST" AND MISSION_ASSIST_SCIENCE > 0 {
        roots:ADD("science_entry").
        roots:ADD("science_flight").
    }
    IF (bandKey = "KSC_DEORBIT" OR bandKey = "DESCENT")
            AND SEQUENCE:CONTAINS("ALTITUDE_CHECK") {
        roots:ADD("onion_checkout").
        roots:ADD("capsule_release").
        roots:ADD("entry_wait").
        roots:ADD("aerobrake_ap_math").
    }
    IF bandKey = "SCIENCE_ENTRY" {
        IF ENTRY_POWERED_LANDING > 0 { roots:ADD("entry_landing"). }
        IF SCIENCE_MANUAL = 0 OR MISSION_ASSIST_SCIENCE > 0 { roots:ADD("science_flight"). }
    }
    // Include the same providers for touchdown, a landed reboot and prefetch.
    IF bandKey = "SURFACE_SCIENCE" OR (bandKey = "LANDING" AND SEQUENCE:CONTAINS("SURFACE_SCIENCE")) {
        IF bandKey = "LANDING" { roots:ADD("science_surface"). }
        IF SCIENCE_MANUAL = 0 {
            roots:ADD("science_flight").
            roots:ADD("sample_storage").
        }
    }
    IF bandKey = "LAND_DEORBIT" {
        IF LANDING_AUTO_TARGET > 0 { roots:ADD("landing_light_wait"). }
        IF LANDING_SITE_SCAN_ENABLE > 0 OR LANDING_REQUIRE_SITE > 0 { roots:ADD("landing_site"). }
    }
    IF bandKey = "LANDING" {
        // Both dynamic tracks must survive connected cleanup and an offline
        // reboot; descent must never compile/fetch its next braking state.
        roots:ADD("landing_coast").
        roots:ADD("landing_brake").
        IF LANDING_FLEXIBLE_SITE > 0 { roots:ADD("landing_divert"). }
        IF SEQUENCE:CONTAINS("SURFACE_REVIEW") { roots:ADD("surface_review"). }
        IF SEQUENCE:CONTAINS("SURFACE_RETURN_SETUP")
                AND NOT SEQUENCE:CONTAINS("HOP_ROUTE_SETUP")
                AND NOT SEQUENCE:CONTAINS("HOP_AUTO_REVIEW") { roots:ADD("return_setup"). }
    }
    // The surface-ascent leg reboots into RETURN_SETUP after PARK, possibly
    // out of radio view. Keep its small provider through prelaunch, ascent
    // optional post-ascent shaping and orbital review. Surface science
    // review before relaunch needs the same provider. Other missions do not.
    IF bandKey = "LAUNCH" AND SEQUENCE:CONTAINS("RETURN_SETUP") {
        roots:ADD("solar").
    }
    IF ((bandKey = "PRELAUNCH" OR bandKey = "LAUNCH" OR bandKey = "SHAPE" OR bandKey = "PAYLOAD_OPS")
            AND SEQUENCE:CONTAINS("RETURN_SETUP"))
            OR (bandKey = "PAYLOAD_OPS" AND SEQUENCE:CONTAINS("SURFACE_RETURN_SETUP")) {
        roots:ADD("return_setup").
    }
    IF bandKey = "ESCAPE" AND (RETURN_MUN_ASSIST > 0 OR stateGet("mun_return_flight",LEXICON()):LENGTH > 0) {
        roots:ADD("mun_return").
    }
    IF (bandKey = "ESCAPE" OR bandKey = "MCC" OR bandKey = "SAMPLE_ENTRY") AND CAPSULE_KSC_DV > 0 {
        roots:ADD("capsule_target").
    }
    IF bandKey = "XFER_PLAN" {
        LOCAL mType IS missionTypeDetect().
        LOCAL seq IS "".
        SET seq TO SEQUENCE.
        IF mType = "kerbin_moon" AND MUN_ASSIST_REVIEW > 0 AND TARGET_ = "MINMUS" {
            roots:ADD("mun_xing").
        }
        IF mType = "interplanetary" AND seq:CONTAINS("XING") {
            roots:ADD("maneuver_intersystem").
        }
        LOCAL needsRdv IS FALSE.
        IF RENDEZVOUS_TARGET <> "" { SET needsRdv TO TRUE. }
        IF ASTEROID_TARGET <> "" { SET needsRdv TO TRUE. }
        IF needsRdv {
            roots:ADD("maneuver_rendezvous").
        }
    }
    IF bandKey = "PAYLOAD_OPS" {
        LOCAL seq IS "".
        SET seq TO SEQUENCE.
        IF seq:CONTAINS("TARGETED_DEORBIT") {
            roots:ADD("deorbit_targeting").
        }
        IF missionHasPayload("SCANSAT") OR missionHasPayload("SCISAT") {
            roots:ADD("science").
        }
    }
    RETURN roots.
}

// The future profile runs on an airless moon, even when the parent
// mission is still on Kerbin. Its generated sequence includes RETURN_SETUP.
GLOBAL FUNCTION surfaceReturnRoots {
    PARAMETER bandKey.
    IF bandKey = "PRELAUNCH" { RETURN LIST("core","prelaunch","return_setup"). }
    RETURN LIST("core","ascent","return_setup","solar").
}

// Next-band files are cached without executing them in the current program.
// Retain two distinct bands so coast/refine loops do not hide capture, plus
// an explicit profile-rewrite handoff. Boot reserves progress/log space; failure is
// diagnostic, never a new blackout/deorbit admission gate.
GLOBAL FUNCTION missionTypeCacheRoots {
    PARAMETER bandKey.
    PARAMETER currentPhase IS "".
    LOCAL roots IS LIST().
    IF currentPhase <> "" {
        IF MISSION_CACHE_NEXT_BAND > 0 {
            // A parked review can last indefinitely. Cache its immediate
            // successor only. landsite stages the remaining files on selection.
            LOCAL parked IS currentPhase = "LANDING_REVIEW"
                AND SEQUENCE:CONTAINS("LAND_DEORBIT").
            LOCAL seen IS FALSE.
            LOCAL futureBands IS LIST().
            FOR phaseName IN SEQUENCE {
                IF seen {
                    LOCAL nextBand IS bootLibBandForPhase(phaseName,phaseName).
                    IF nextBand <> bandKey AND NOT futureBands:CONTAINS(nextBand) {
                        missionAppendUnique(roots,bootLibBandRoots(nextBand)).
                        missionAppendUnique(roots,missionTypeConditionalRoots(nextBand)).
                        futureBands:ADD(nextBand).
                        IF currentPhase = "LAND_PREP" AND nextBand = "LANDING_REVIEW"
                                AND SEQUENCE:CONTAINS("LAND_DEORBIT") { SET parked TO TRUE. }
                        IF parked { BREAK. }
                        IF futureBands:LENGTH >= 2 { BREAK. }
                    }
                }
                IF phaseName = currentPhase { SET seen TO TRUE. }
            }
            IF parked { RETURN roots. }
            // The carrier can lose its archive link when A leaves. Cache the
            // explicit release command as data only, never execute it at boot.
            IF SEQUENCE:CONTAINS("SCAN_PAIR") AND (currentPhase = "SHAPE" OR currentPhase = "SCAN_PAIR") {
                roots:ADD("cmd/scanpair").
            }
            // After release A the carrier returns to SHAPE. Keep that band
            // through the release review alongside the forward disposal leg.
            IF currentPhase = "SCAN_PAIR" AND SEQUENCE:CONTAINS("SHAPE") {
                missionAppendUnique(roots,bootLibBandRoots("SHAPE")).
            }
            // Successful long cruises can loop backwards for another fix.
            IF currentPhase = "COAST_2HALF" AND MISSION_TYPE = "interplanetary"
                    AND FLYBY_RETURN_SEARCH <= 0 AND SEQUENCE:CONTAINS("REFINE_BPLANE") {
                missionAppendUnique(roots,bootLibBandRoots("XFER_BPLANE")).
                missionAppendUnique(roots,missionTypeConditionalRoots("XFER_BPLANE")).
            }
            FOR handoffPhase IN MISSION_CACHE_HANDOFF_PHASES {
                LOCAL handoffBand IS bootLibBandForPhase(handoffPhase,handoffPhase).
                IF (handoffBand = "PRELAUNCH" OR handoffBand = "LAUNCH")
                        AND SEQUENCE:CONTAINS("SURFACE_RETURN_SETUP") {
                    missionAppendUnique(roots,surfaceReturnRoots(handoffBand)).
                } ELSE {
                    missionAppendUnique(roots,bootLibBandRoots(handoffBand)).
                    missionAppendUnique(roots,missionTypeConditionalRoots(handoffBand)).
                }
            }
            LOCAL assistAhead IS FALSE.
            FOR phaseName IN SEQUENCE {
                IF phaseName = currentPhase { SET assistAhead TO TRUE. }
                IF phaseName = "ASSIST_COAST" { BREAK. }
            }
            IF assistAhead AND MISSION_ASSIST_ROUTE:LENGTH > 0 {
                LOCAL afterAssist IS FALSE.
                FOR fallbackPhase IN SEQUENCE {
                    IF afterAssist {
                        LOCAL fallbackBand IS bootLibBandForPhase(fallbackPhase,fallbackPhase).
                        missionAppendUnique(roots,bootLibBandRoots(fallbackBand)).
                        missionAppendUnique(roots,missionTypeConditionalRoots(fallbackBand)).
                        BREAK.
                    }
                    IF fallbackPhase = "ASSIST_COAST" { SET afterAssist TO TRUE. }
                }
                // Either branch can be taken offline: keep the terminal
                // capture/science provider before committing to an assist.
                FOR terminalPhase IN MISSION_ASSIST_SEQUENCE {
                    IF terminalPhase = "CAPTURE" OR terminalPhase = "SCIENCE_ENTRY" {
                        LOCAL terminalBand IS bootLibBandForPhase(terminalPhase,terminalPhase).
                        missionAppendUnique(roots,bootLibBandRoots(terminalBand)).
                        missionAppendUnique(roots,missionTypeConditionalRoots(terminalBand)).
                        BREAK.
                    }
                }
            }
        }
    }
    // Disk-only entry code prefetch before Duna/SOI handoff. No executing
    // a second band here and no mandatory new blackout/cache admission gate.
    IF SEQUENCE:CONTAINS("SCIENCE_ENTRY")
            AND (bandKey = "XFER_BPLANE" OR bandKey = "XFER_ARRIVE") {
        roots:ADD("science_entry").
        missionAppendUnique(roots,missionTypeConditionalRoots("SCIENCE_ENTRY")).
    }
    LOCAL automatic IS SEQUENCE:CONTAINS("HOP_ROUTE_SETUP") OR SEQUENCE:CONTAINS("HOP_AUTO_REVIEW").
    LOCAL manualRoute IS SEQUENCE:CONTAINS("HOP_REVIEW").
    IF NOT automatic AND NOT manualRoute { RETURN roots. }
    // A confirmed one-site science hop restores its original mission after
    // HOP_REVIEW. Retain those files through launch and the airborne reboot.
    IF manualRoute AND stateGetNum("hop_science_visit",0) > 0 {
        LOCAL saved IS LIST("hop_control","science_surface","surface_review").
        IF SHIP:BODY:NAME <> "Ike" { saved:ADD("return_setup"). }
        missionAppendUnique(saved,missionTypeConditionalRoots("SURFACE_SCIENCE")).
        IF bandKey = "HOP" {
            missionAppendUnique(saved,LIST("landing_main","landing_coast","landing_brake")).
        }
        RETURN saved.
    }
    IF bandKey = "HOP_ROUTE" {
        RETURN LIST("hop_control","return_setup").
    }
    IF bandKey = "HOP" {
        RETURN LIST("landing_main","landing_coast","landing_brake").
    }
    IF bandKey = "LANDING" {
        IF automatic { RETURN LIST("hop_route"). }
        RETURN LIST("hop").
    }
    RETURN roots.
}
