// Kerbin point returns go straight to the chute descent handler. Only
// this band accepts the older low parking orbits and wider target radius.
@LAZYGLOBAL OFF.
GLOBAL KSC_DEORBIT_LOADED IS TRUE.
GLOBAL ORBIT_STAY_TIME IS 0.
GLOBAL TARGET_TOLERANCE IS 15000.
GLOBAL TARGET_DEORBIT_SCAN_ORBITS IS 4.
GLOBAL TARGET_DEORBIT_SCAN_SAMPLES IS 128.
GLOBAL TARGET_DEORBIT_MIN_LEAD IS 300.
// Chute-led returns. Profiles may still require more reserve or power.
GLOBAL ENTRY_LANDING_REQUIRE_POWER IS 0.
GLOBAL ENTRY_LANDING_RESERVE_DV IS 1.

LOCAL FUNCTION _kscStay {
    IF ORBIT_STAY_TIME = 0 { RETURN TRUE. }
    LOCAL startUt IS stateGetNum("orbit_start_time",stateGetNum("launch_time",-1)).
    IF NOT (startUt >= 0 AND startUt <= TIME:SECONDS AND ORBIT_STAY_TIME > 0
            AND ORBIT_STAY_TIME < 1e30) { RETURN FALSE. }
    LOCAL endUt IS startUt+ORBIT_STAY_TIME.
    IF endUt <= TIME:SECONDS { RETURN TRUE. }
    IF HASNODE OR NOT landingReviewOrbitSafe(1000) { RETURN FALSE. }
    LOCAL home IS SHIP:BODY.
    LOCAL alarm IS kacEnsureAlarm("Kerbin orbit stay",endUt,"Resume point return planning").
    LOCAL refFlow IS enterSolarCoast("Kerbin orbit stay",TRUE,TRUE,endUt).
    IF EVA_BIOMES = "" OR NOT ADDONS:SCANSAT:AVAILABLE {
        waitUntilOrSOI(home,endUt,10,alarm,refFlow,TRUE,TRUE).
    } ELSE {
        // Keep crewed biome stops operator-paced. Warp is manual here.
        UNTIL TIME:SECONDS >= endUt OR ABORT OR HASNODE OR SHIP:BODY <> home
                OR SHIP <> KUNIVERSE:ACTIVEVESSEL OR SHIP:STATUS <> "ORBITING" {
            LOCAL biome IS ADDONS:SCANSAT:GETBIOME(home,SHIP:GEOPOSITION).
            LOCAL key IS "evaSci_Kerbin_"+biome:REPLACE(" ","_").
            IF biome <> "" AND stateGet(key,"") = "" {
                FOR token_ IN EVA_BIOMES:SPLIT(",") {
                    IF token_:TRIM <> "" AND biome:TOLOWER:CONTAINS(token_:TRIM:TOLOWER) {
                        stateSet(key,"announced").
                        IF NOT warpHoldEnabled() { SET WARP TO 0. }
                        HUDTEXT("Kerbin EVA opportunity over "+biome,12,2,18,GREEN,FALSE).
                        BREAK.
                    }
                }
            }
            SET refFlow TO trySolarHoldTick(refFlow,endUt).
            WAIT MIN(5,MAX(0,endUt-TIME:SECONDS)).
        }
        SET WARP TO 0.
        WAIT UNTIL KUNIVERSE:TIMEWARP:ISSETTLED OR ABORT.
    }
    IF alarm <> "" { DELETEALARM(alarm). }
    RETURN TIME:SECONDS >= endUt AND NOT HASNODE AND SHIP:BODY = home AND landingReviewOrbitSafe(1000).
}

GLOBAL FUNCTION phaseKscDeorbit {
    SET WARP TO 0.
    WAIT UNTIL KUNIVERSE:TIMEWARP:ISSETTLED OR ABORT.
    IF ABORT OR SHIP <> KUNIVERSE:ACTIVEVESSEL OR SHIP:BODY:NAME <> "Kerbin"
            OR stateGet("phase","") <> "KSC_DEORBIT" OR NOT launchSeq:CONTAINS("DESCENT")
            OR stateGet("burn_pending","false") = "true" {
        mLogError("KSC_DEORBIT requires the active Kerbin return and idle burn controls.").
        yieldToPrompt(). RETURN.
    }
    IF SHIP:PERIAPSIS >= SHIP:BODY:ATM:HEIGHT {
        IF launchSeq:CONTAINS("ALTITUDE_CHECK") AND NOT checkoutReturnReady() {
            mLogError("KSC return held. Check altitude record, crew, capsule and checkout ellipse.").
            yieldToPrompt(). RETURN.
        }
        LOCAL inc IS SHIP:ORBIT:INCLINATION.
        IF NOT (ABS(TARGET_LAT) <= MIN(90,MIN(inc,180-inc)+0.5) AND ABS(TARGET_LNG) <= 180
                AND TARGET_DEORBIT_SCAN_ORBITS >= 1 AND TARGET_DEORBIT_SCAN_ORBITS <= 64
                AND TARGET_DEORBIT_SCAN_SAMPLES >= 8 AND TARGET_DEORBIT_SCAN_SAMPLES <= 4096
                AND TARGET_DEORBIT_MIN_LEAD >= 0 AND TARGET_DEORBIT_MIN_LEAD < 1e30)
                OR NOT _kscStay() {
            mLogError("KSC_DEORBIT held. Check orbit stay, latitude reach and search limits.").
            yieldToPrompt(). RETURN.
        }
    }
    // Profile coordinates (including 0,0) are explicit. Never substitute a
    // selected map target or manufacture a LANDING_REVIEW approval.
    SET TARGET_LOCK TO 1.
    SET ATMO_DEORBIT_PE TO REENTRY_PE.
    SET ATMO_DEORBIT_TOLERANCE TO TARGET_TOLERANCE.
    runAtmosphericDeorbit("KSC_DEORBIT").
}
