// Flyby capsules release before entry. Powered surface returns keep their
// engines through shallow passes. Both keep descent resident across release.
@LAZYGLOBAL OFF.

LOCAL FUNCTION _sampleEntryReady {
    RETURN sampleIdle() AND NOT phaseShouldYield AND SHIP:BODY:NAME = "Kerbin"
        AND NOT SHIP:ORBIT:HASNEXTPATCH AND SHIP:ORBIT:ECCENTRICITY < 1
        AND SHIP:PERIAPSIS >= REENTRY_PE-1000 AND SHIP:PERIAPSIS <= REENTRY_PE+1000
        AND SHIP:ALTITUDE > SHIP:BODY:ATM:HEIGHT AND sampleCapsuleOk().
}

LOCAL FUNCTION _sampleIdentity {
    PARAMETER plan.
    RETURN plan:HASKEY("capsule") AND plan:HASKEY("core") AND plan:HASKEY("mission")
        AND plan:HASKEY("launch") AND SHIP:BODY:NAME = "Kerbin"
        AND plan["core"] = CORE:PART:UID AND plan["mission"] = stateGet("mission_id","")
        AND plan["launch"] = stateGetNum("launch_time",0) AND NOT ABORT.
}

LOCAL FUNCTION _sampleReleaseSafe {
    PARAMETER plan.
    RETURN _sampleIdentity(plan) AND NOT phaseShouldYield AND NOT aerobrakeEntryOnly()
        AND NOT stateGet("aerobrake_ap_active",FALSE) AND sampleIdle()
        AND SHIP:ALTITUDE <= plan["releaseAlt"] AND SHIP:ALTITUDE >= 35000
        AND SHIP:VERTICALSPEED < 0 AND SHIP:Q >= 0 AND SHIP:Q <= AEROBRAKE_AP_MAX_Q
        AND VANG(SHIP:FACING:FOREVECTOR,SHIP:SRFRETROGRADE:FOREVECTOR) <= 5.
}

// Called only during passive atmospheric flight. A skip above releaseAlt
// retains the engines for the next apoapsis repair and braking pass.
LOCAL FUNCTION _sampleReleaseOnDescent {
    LOCAL plan IS stateGet("sample_plan",LEXICON()).
    IF NOT plan:HASKEY("releaseAlt") OR SHIP:ALTITUDE > plan["releaseAlt"]
            OR SHIP:VERTICALSPEED >= 0 { RETURN FALSE. }
    IF stateGet("sample_capsule_attempt",FALSE) OR NOT _sampleReleaseSafe(plan) { RETURN FALSE. }
    LOCAL dc IS sampleSeparator("return_decoupler").
    IF dc = 0 OR dc:UID <> plan["capsule"] OR NOT sampleCapsuleOk()
            OR NOT thrustCutoffOk() { RETURN FALSE. }
    stateSet("sample_capsule_attempt",TRUE).
    IF NOT _sampleReleaseSafe(plan) OR sampleSeparator("return_decoupler") <> dc {
        mLogError("Capsule release interlock changed. No automatic retry.").
        RETURN FALSE.
    }
    dc:GETMODULE("ModuleDecouple"):DOEVENT("Decouple").
    WAIT 1.
    IF SHIP:PARTSTAGGED("return_decoupler"):LENGTH <> 0 OR CORE:PART:UID <> plan["core"] {
        mLogError("Capsule separation unconfirmed. Check shield exposure.").
        RETURN FALSE.
    }
    SET AEROBRAKE_AP_BURN TO 0.
    SET AEROBRAKE_PE_TARGETING TO 0.
    mLog("STATS sample-entry released altitude="+SHIP:ALTITUDE+" stored="+sampleStored()).
    RETURN TRUE.
}

GLOBAL FUNCTION phaseSampleEntry {
    LOCAL plan IS stateGet("sample_plan",LEXICON()).
    IF NOT _sampleIdentity(plan) {
        mLogError("Sample entry requires the original capsule in Kerbin orbit.").
        yieldToPrompt(). RETURN.
    }
    IF stateGet("sample_capsule_attempt",FALSE) AND SHIP:PARTSTAGGED("return_decoupler"):LENGTH = 0 {
        SET AEROBRAKE_AP_BURN TO 0.
        SET AEROBRAKE_PE_TARGETING TO 0.
        phaseAerobrake(). RETURN.
    }
    LOCAL dc IS sampleSeparator("return_decoupler").
    IF plan:HASKEY("releaseAlt") {
        IF dc = 0 OR dc:UID <> plan["capsule"] OR NOT sampleCapsuleOk()
                OR NOT (plan["releaseAlt"] > 35000 AND plan["releaseAlt"] < REENTRY_PE)
                OR SHIP:ORBIT:HASNEXTPATCH OR SHIP:ORBIT:ECCENTRICITY >= 1
                OR stateGet("sample_capsule_attempt",FALSE) {
            mLogError("Powered sample entry held. Check the bound orbit, stored data and capsule hardware.").
            yieldToPrompt(). RETURN.
        }
        phaseAerobrake(_sampleReleaseOnDescent@).
        RETURN.
    }
    IF dc = 0 OR dc:UID <> plan["capsule"] OR NOT sampleCapsuleOk() OR NOT sampleIdle()
            OR SHIP:ORBIT:HASNEXTPATCH OR SHIP:ORBIT:ECCENTRICITY >= 1
            OR stateGet("sample_capsule_attempt",FALSE) {
        mLogError("Sample entry held. Verify capture, capsule hardware and stored science.").
        yieldToPrompt(). RETURN.
    }
    IF SHIP:PERIAPSIS >= SHIP:BODY:ATM:HEIGHT {
        LOCAL trim IS restoreEntryPe(REENTRY_PE,REENTRY_PE-1000,REENTRY_PE+1000).
        IF NOT trim["OK"] {
            mLogError("STATS sample-entry trim held reason="+trim["REASON"]).
            yieldToPrompt(). RETURN.
        }
    }
    IF NOT _sampleEntryReady() {
        mLogError("Sample return outside entry corridor. Propulsion retained.").
        yieldToPrompt(). RETURN.
    }
    LOCAL wakeUt IS TIME:SECONDS+aerobrakeApEntryEta(SHIP:BODY:ATM:HEIGHT)-300.
    _aerobrakeSolarWait(wakeUt).
    SET dc TO sampleSeparator("return_decoupler").
    LOCAL remaining IS aerobrakeApEntryEta(SHIP:BODY:ATM:HEIGHT).
    IF dc = 0 OR dc:UID <> plan["capsule"] OR NOT _sampleEntryReady()
            OR NOT (remaining > 0 AND remaining <= 335) OR NOT thrustCutoffOk() {
        mLogError("Sample capsule separation refused. Check entry time, Pe and hardware.").
        yieldToPrompt(). RETURN.
    }
    stateSet("sample_capsule_attempt",TRUE).
    IF NOT _sampleEntryReady() OR sampleSeparator("return_decoupler") <> dc {
        yieldToPrompt(). RETURN.
    }
    dc:GETMODULE("ModuleDecouple"):DOEVENT("Decouple").
    WAIT 1.
    IF SHIP:PARTSTAGGED("return_decoupler"):LENGTH <> 0 OR CORE:PART:UID <> plan["core"] {
        mLogError("Sample capsule separation unconfirmed. Check shield exposure.").
        yieldToPrompt(). RETURN.
    }
    mLog("STATS sample-entry released Pe="+SHIP:PERIAPSIS+" stored="+sampleStored()).
    phaseAerobrake().
}
