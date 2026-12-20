// Flyby capsules and releaseAlt=0 separate in space. Positive releaseAlt
// keeps propulsion through shallow passes for older powered returns.
@LAZYGLOBAL OFF.

LOCAL FUNCTION _samplePassiveEntry {
    SET AEROBRAKE_AP_BURN TO 0.
    SET AEROBRAKE_PE_TARGETING TO 0.
    SET AEROBRAKE_TARGETING TO 0.
    SET AEROBRAKE_DECOUPLE_TAG TO "".
}

LOCAL FUNCTION _sampleIdentity {
    PARAMETER plan.
    RETURN plan:HASKEY("capsule") AND plan:HASKEY("core") AND plan:HASKEY("mission")
        AND plan:HASKEY("launch") AND SHIP:BODY:NAME = "Kerbin"
        AND plan["core"] = CORE:PART:UID AND plan["mission"] = stateGet("mission_id","")
        AND plan["launch"] = stateGetNum("launch_time",0) AND NOT ABORT.
}

LOCAL FUNCTION _sampleEntryReady {
    PARAMETER plan, peLow, peHigh.
    RETURN _sampleIdentity(plan) AND sampleIdle() AND NOT phaseShouldYield
        AND NOT SHIP:ORBIT:HASNEXTPATCH AND SHIP:ORBIT:ECCENTRICITY < 1
        AND SHIP:PERIAPSIS >= peLow AND SHIP:PERIAPSIS <= peHigh
        AND SHIP:ALTITUDE > SHIP:BODY:ATM:HEIGHT AND sampleCapsuleOk().
}

LOCAL FUNCTION _sampleReleaseAttitude {
    RETURN NOT aerobrakeEntryOnly() AND NOT stateGet("aerobrake_ap_active",FALSE)
        AND NOT stateGet("aerobrake_capture_active",FALSE)
        AND SHIP:VERTICALSPEED < 0 AND SHIP:Q >= 0 AND SHIP:Q <= AEROBRAKE_AP_MAX_Q
        AND VANG(SHIP:FACING:FOREVECTOR,SHIP:SRFRETROGRADE:FOREVECTOR) <= 5.
}

LOCAL FUNCTION _sampleVacuumReleaseSafe {
    PARAMETER plan, dc, peLow, peHigh.
    IF dc = 0 OR NOT _sampleEntryReady(plan,peLow,peHigh) OR sampleSeparator("return_decoupler") <> dc
            OR dc:UID <> plan["capsule"] { RETURN FALSE. }
    LOCAL remaining IS aerobrakeApEntryEta(SHIP:BODY:ATM:HEIGHT).
    RETURN remaining > 0 AND remaining <= 335
        AND (NOT plan:HASKEY("releaseAlt") OR _sampleReleaseAttitude()).
}

LOCAL FUNCTION _sampleDescentReleaseSafe {
    PARAMETER plan.
    RETURN SHIP:ALTITUDE <= plan["releaseAlt"] AND SHIP:ALTITUDE >= 35000
        AND _sampleIdentity(plan) AND NOT phaseShouldYield AND sampleIdle()
        AND _sampleReleaseAttitude().
}

// Called only during passive atmospheric flight. A skip above releaseAlt
// retains the engines for the next apoapsis repair and braking pass.
LOCAL FUNCTION _sampleReleaseOnDescent {
    LOCAL plan IS stateGet("sample_plan",LEXICON()).
    IF NOT plan:HASKEY("releaseAlt") OR stateGet("sample_capsule_attempt",FALSE)
            OR NOT _sampleDescentReleaseSafe(plan) { RETURN FALSE. }
    LOCAL dc IS sampleSeparator("return_decoupler").
    IF dc = 0 OR dc:UID <> plan["capsule"] OR NOT sampleCapsuleOk()
            OR NOT thrustCutoffOk() { RETURN FALSE. }
    stateSet("sample_capsule_attempt",TRUE).
    IF NOT _sampleDescentReleaseSafe(plan) OR sampleSeparator("return_decoupler") <> dc {
        mLogError("Capsule release interlock changed. No automatic retry.").
        RETURN FALSE.
    }
    dc:GETMODULE("ModuleDecouple"):DOEVENT("Decouple").
    WAIT 1.
    IF SHIP:PARTSTAGGED("return_decoupler"):LENGTH <> 0 OR CORE:PART:UID <> plan["core"] {
        mLogError("Capsule separation unconfirmed. Check shield exposure.").
        RETURN FALSE.
    }
    _samplePassiveEntry().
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
        _samplePassiveEntry().
        phaseAerobrake(). RETURN.
    }
    LOCAL dc IS sampleSeparator("return_decoupler").
    IF plan:HASKEY("releaseAlt") AND plan["releaseAlt"] <> 0 {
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
    LOCAL peLow IS REENTRY_PE-1000.
    LOCAL peHigh IS REENTRY_PE+1000.
    IF plan:HASKEY("releaseAlt") {
        SET peLow TO MAX(peLow,AEROBRAKE_CORRECTION_PE_MIN).
        SET peHigh TO MIN(peHigh,AEROBRAKE_CORRECTION_PE_MAX).
        IF AEROBRAKE_AP_BURN <> 0 OR AEROBRAKE_REENTRY_DIR <> "RETROGRADE"
                OR AEROBRAKE_CORRECTION_PE_MIN <= 0 OR peLow > REENTRY_PE OR peHigh < REENTRY_PE {
            mLogError("Pre-entry separation held. Verify passive retrograde entry and Pe limits.").
            yieldToPrompt(). RETURN.
        }
    }
    IF SHIP:PERIAPSIS >= SHIP:BODY:ATM:HEIGHT {
        LOCAL trim IS restoreEntryPe(REENTRY_PE,peLow,peHigh).
        IF NOT trim["OK"] {
            mLogError("STATS sample-entry trim held reason="+trim["REASON"]).
            yieldToPrompt(). RETURN.
        }
    }
    IF NOT _sampleEntryReady(plan,peLow,peHigh) {
        mLogError("Sample return outside entry corridor. Propulsion retained.").
        yieldToPrompt(). RETURN.
    }
    LOCAL wakeUt IS TIME:SECONDS+aerobrakeApEntryEta(SHIP:BODY:ATM:HEIGHT)-300.
    mLog("STATS sample-entry pre-entry release wakeUt="+wakeUt+" Pe="+SHIP:PERIAPSIS
        +" minPe="+peLow+" maxPe="+peHigh).
    _aerobrakeSolarWait(wakeUt).
    IF plan:HASKEY("releaseAlt") AND _sampleEntryReady(plan,peLow,peHigh) {
        // Turn while the propulsion stack can still contribute torque.
        _aerobrakeOrient().
    }
    SET dc TO sampleSeparator("return_decoupler").
    IF NOT _sampleVacuumReleaseSafe(plan,dc,peLow,peHigh) OR NOT thrustCutoffOk() {
        mLogError("Sample capsule separation refused. Check entry time, Pe, alignment and hardware.").
        yieldToPrompt(). RETURN.
    }
    stateSet("sample_capsule_attempt",TRUE).
    IF NOT _sampleVacuumReleaseSafe(plan,dc,peLow,peHigh) {
        mLogError("Pre-entry release interlock changed. No automatic retry.").
        yieldToPrompt(). RETURN.
    }
    dc:GETMODULE("ModuleDecouple"):DOEVENT("Decouple").
    WAIT 1.
    IF SHIP:PARTSTAGGED("return_decoupler"):LENGTH <> 0 OR CORE:PART:UID <> plan["core"] {
        mLogError("Sample capsule separation unconfirmed. Check shield exposure.").
        yieldToPrompt(). RETURN.
    }
    _samplePassiveEntry().
    mLog("STATS sample-entry released Pe="+SHIP:PERIAPSIS+" stored="+sampleStored()
        +" altitude="+SHIP:ALTITUDE+" entryEta="+aerobrakeApEntryEta(SHIP:BODY:ATM:HEIGHT)).
    phaseAerobrake().
}
