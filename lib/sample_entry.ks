// Capture first. Lower Pe on the bound orbit while both radios and the
// return engines are still attached. Keep descent resident across release.
@LAZYGLOBAL OFF.

LOCAL FUNCTION _sampleEntryReady {
    RETURN sampleIdle() AND NOT phaseShouldYield AND SHIP:BODY:NAME = "Kerbin"
        AND NOT SHIP:ORBIT:HASNEXTPATCH AND SHIP:ORBIT:ECCENTRICITY < 1
        AND SHIP:PERIAPSIS >= REENTRY_PE-1000 AND SHIP:PERIAPSIS <= REENTRY_PE+1000
        AND SHIP:ALTITUDE > SHIP:BODY:ATM:HEIGHT AND sampleCapsuleOk().
}

GLOBAL FUNCTION phaseSampleEntry {
    LOCAL plan IS stateGet("sample_plan",LEXICON()).
    IF NOT plan:HASKEY("capsule") OR SHIP:BODY:NAME <> "Kerbin"
            OR plan["core"] <> CORE:PART:UID OR plan["mission"] <> stateGet("mission_id","")
            OR plan["launch"] <> stateGetNum("launch_time",0) OR ABORT {
        mLogError("Sample entry requires the original capsule in Kerbin orbit.").
        yieldToPrompt(). RETURN.
    }
    IF stateGet("sample_capsule_attempt",FALSE) AND SHIP:PARTSTAGGED("return_decoupler"):LENGTH = 0 {
        phaseAerobrake(). RETURN.
    }
    LOCAL dc IS sampleSeparator("return_decoupler").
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
