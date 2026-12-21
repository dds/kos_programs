// Retrofit an already generated Espoir Minmus return. No burn or release here.
@LAZYGLOBAL OFF.
PARAMETER mode IS "direct".

LOCAL FUNCTION _cmdCapsulereturn {
    IF mode <> "brake" AND mode <> "direct" {
        PRINT "Choose direct or brake.". RETURN.
    }
    RUNPATH("1:/lib/boot_lib").
    bootPreamble().
    LOCAL origin IS stateGet("landing_orbit_ready",stateGet("landing_site_context","")).
    LOCAL step_ IS stateGet("phase","").
    LOCAL stamp IS stateGetNum("launch_time",0).
    IF NOT HOMECONNECTION:ISCONNECTED OR stateGet("vehicle","") <> "Espoir"
            OR stateGet("mission_id","") <> "kerbin_return" OR stamp <= 0
            OR NOT origin:STARTSWITH("Minmus:minmus_contract_lander_return:")
            OR NOT LIST("COAST","MCC","AEROBRAKE"):CONTAINS(step_)
            OR stateGet("sample_capsule_attempt",FALSE) OR stateGet("sample_brake_attempt",FALSE)
            OR stateGet("aerobrake_ap_active",FALSE) OR stateGet("aerobrake_capture_active",FALSE) {
        PRINT "Requires a linked Espoir Minmus Kerbin return before entry, in COAST, MCC or AEROBRAKE.". RETURN.
    }
    RUNONCEPATH("0:/lib/sample_storage.ks").
    LOCAL patch IS SHIP:ORBIT.
    IF SHIP:BODY:NAME = "Minmus" AND step_ = "COAST" AND patch:HASNEXTPATCH {
        SET patch TO patch:NEXTPATCH.
    } ELSE IF SHIP:BODY:NAME <> "Kerbin" OR SHIP:ALTITUDE <= SHIP:BODY:ATM:HEIGHT
            OR ETA:PERIAPSIS < 900 OR SHIP:VERTICALSPEED >= 0 {
        PRINT "Require a Minmus escape to Kerbin or inbound Kerbin orbit with at least 900s to Pe.". RETURN.
    }
    IF patch:BODY:NAME <> "Kerbin" OR patch:ECCENTRICITY >= 1 OR patch:HASNEXTPATCH OR NOT sampleIdle() {
        PRINT "Check active craft at 1x, idle throttle, Abort, node, saved burn and bound Kerbin trajectory.". RETURN.
    }
    LOCAL dc IS sampleSeparator("return_decoupler").
    IF dc = 0 OR dc:STAGE <> 0 OR STAGE:NUMBER <> 1 OR NOT sampleCapsuleEquipped() {
        PRINT "Require stage 1, stage-0 return_decoupler and retained chute and charged heat shield.". RETURN.
    }
    LOCAL aim IS 44000.
    LOCAL entryPe IS aim.
    LOCAL releaseAlt IS 49500.
    LOCAL reserve IS 50.
    IF mode = "brake" {
        IF patch:APOAPSIS <= 1000000 OR MIN(SHIP:DELTAV:VACUUM,STAGE:DELTAV:VACUUM) < 850 {
            PRINT "Vacuum brake requires Kerbin Ap above 1000 km and 850 m/s in this stage.". RETURN.
        }
        SET aim TO 100000.
        SET releaseAlt TO 0.
        SET reserve TO 820.
    }
    IF NOT sampleSurfaceStored(TRUE) { WAIT 1. }
    IF NOT sampleSurfaceStored(FALSE) OR NOT sampleCapsuleOk() OR NOT sampleIdle()
            OR sampleSeparator("return_decoupler") <> dc OR NOT HOMECONNECTION:ISCONNECTED {
        PRINT "Check ScienceBox contents, hardware and controls. Return route unchanged.". RETURN.
    }
    LOCAL assist IS 0.
    IF mode = "direct" { SET assist TO 1. }
    stateSet("sample_plan",LEXICON("mission","kerbin_return","core",CORE:PART:UID,
        "capsule",dc:UID,"launch",stamp,"releaseAlt",releaseAlt,
        "firstPass",mode = "direct","vacuumBrake",mode = "brake")).
    missionOverrideUpdate(LEXICON(
        "SEQUENCE",LIST("ESCAPE","COAST","MCC","SAMPLE_ENTRY","SAMPLE_DESCENT","DONE"),
        "MISSION_CACHE_NEXT_BAND",1,"BURN_STAGE_LIMIT",1,"BURN_PROTECT_TAG","return_decoupler",
        "CAPTURE_PE",aim,"MCC_RETURN_RESERVE_DV",reserve,
        "MCC_AEROBRAKE_SAFE_PE_MIN",aim-500,"MCC_AEROBRAKE_SAFE_PE_MAX",aim+500,
        "REENTRY_PE",entryPe,"AEROBRAKE_PE",entryPe,"AEROBRAKE_CORRECTION_PE_MIN",entryPe-500,
        "AEROBRAKE_CORRECTION_PE_MAX",entryPe+500,"AEROBRAKE_BRAKE_PE_FLOOR",entryPe-500,
        "AEROBRAKE_TARGETING",0,"AEROBRAKE_PE_TARGETING",0,"AEROBRAKE_AP_BURN",assist,
        "AEROBRAKE_REENTRY_DIR","RETROGRADE","AEROBRAKE_ARM_CHUTES",1,
        "AEROBRAKE_DECOUPLE_TAG","","DESCENT_FAIRING_TAG","none","DESCENT_DECOUPLER_TAG","none",
        "COAST_AUTO_WARP",0)).
    IF step_ = "AEROBRAKE" { stateSaveReloadState("capsule return","MCC",bootLibBandForPhase("MCC","MCC")). }
    PRINT "Capsule return armed, MCC Pe "+aim+"m, entry Pe "+entryPe+"m. No burn or separation yet. REBOOT.".
}
_cmdCapsulereturn().
