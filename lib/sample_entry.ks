// Flyby capsules and releaseAlt=0 separate in space. First-pass capsules
// release on descent. Older powered plans can skip.
@LAZYGLOBAL OFF.

// Join boot logs across staging and reboots. Only take the unpowered
// reference on a clean approach with time left before the assist.
LOCAL FUNCTION _sampleReferenceLog {
    IF HASNODE { RETURN " reference=unavailable". }
    LOCAL ref IS capsuleEntryReference(aerobrakeApEntryEta(SHIP:BODY:ATM:HEIGHT)).
    IF NOT ref["ok"] { RETURN " reference=unavailable". }
    RETURN " reference=ballistic ut="+ROUND(ref["ut"],2)
        +" lat="+ROUND(ref["lat"],6)+" lng="+ROUND(ref["lng"],6)
        +" course="+ROUND(ref["course"],4)+" hs="+ROUND(ref["hs"],2)+" vs="+ROUND(ref["vs"],2)
        +" radius="+SHIP:BODY:RADIUS+" dv="+ROUND(STAGE:DELTAV:VACUUM,1)
        +" mass="+ROUND(SHIP:MASS,5)+" origin="+stateGet("landing_orbit_ready","unknown").
}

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

LOCAL FUNCTION _sampleEntryPath {
    PARAMETER plan.
    IF NOT (SHIP:ORBIT:ECCENTRICITY >= 0 AND SHIP:ORBIT:ECCENTRICITY < 1) { RETURN FALSE. }
    IF NOT SHIP:ORBIT:HASNEXTPATCH { RETURN TRUE. }
    // A distant Ap can be outside Kerbin's SOI. A first-pass capsule
    // enters the atmosphere before that exit and needs no second orbit.
    RETURN plan:HASKEY("firstPass") AND plan["firstPass"] AND SHIP:BODY:NAME = "Kerbin"
        AND SHIP:VERTICALSPEED < 0 AND SHIP:PERIAPSIS > 35000 AND SHIP:PERIAPSIS < SHIP:BODY:ATM:HEIGHT
        AND SHIP:ORBIT:NEXTPATCH:BODY = SHIP:BODY:BODY
        AND ETA:PERIAPSIS > 0 AND SHIP:ORBIT:NEXTPATCHETA > ETA:PERIAPSIS+600.
}

LOCAL FUNCTION _sampleEntryReady {
    PARAMETER plan, peLow, peHigh.
    RETURN _sampleIdentity(plan) AND sampleIdle() AND NOT phaseShouldYield
        AND _sampleEntryPath(plan)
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
    PARAMETER plan, gate.
    RETURN SHIP:ALTITUDE <= gate AND SHIP:ALTITUDE >= 35000
        AND _sampleIdentity(plan) AND NOT phaseShouldYield AND sampleIdle()
        AND _sampleReleaseAttitude().
}

// Latch the airspeed decision at the first descending crossing. A brief
// alignment delay or the attempt write must not move the gate mid-release.
LOCAL FUNCTION _sampleDecisionAltitude {
    PARAMETER nominal.
    IF nominal = 49500 { RETURN 55000. }
    // Preserve fixed 58 km plans and older passive entries.
    IF nominal = 58000 { RETURN 58000. }
    RETURN 56000.
}

LOCAL _sampleGate IS 0.
LOCAL FUNCTION _sampleReleaseOnDescent {
    LOCAL plan IS stateGet("sample_plan",LEXICON()).
    IF NOT plan:HASKEY("releaseAlt") OR stateGet("sample_capsule_attempt",FALSE) { RETURN FALSE. }
    LOCAL gate IS plan["releaseAlt"].
    IF plan:HASKEY("firstPass") AND plan["firstPass"] {
        LOCAL decisionAlt IS _sampleDecisionAltitude(gate).
        IF SHIP:ALTITUDE > decisionAlt OR SHIP:VERTICALSPEED >= 0 {
            SET _sampleGate TO 0. RETURN FALSE.
        }
        IF _sampleGate = 0 {
            SET _sampleGate TO gate.
            IF SHIP:AIRSPEED > 2700 { SET _sampleGate TO decisionAlt. }
            IF decisionAlt = 56000 {
                mLog("STATS sample-entry gate="+_sampleGate+" altitude="+SHIP:ALTITUDE+" airspeed="+SHIP:AIRSPEED).
            } ELSE {
                KUNIVERSE:DEBUGLOG("ENTRY "+SHIP:NAME+" ut="+TIME:SECONDS+" gate="+_sampleGate
                    +" nominalAlt="+gate+" altitude="+SHIP:ALTITUDE+" airspeed="+SHIP:AIRSPEED+" qAtm="+SHIP:Q
                    +" err="+VANG(SHIP:FACING:FOREVECTOR,SHIP:SRFRETROGRADE:FOREVECTOR)).
            }
        }
        SET gate TO _sampleGate.
    }
    IF NOT _sampleDescentReleaseSafe(plan,gate) { RETURN FALSE. }
    LOCAL dc IS sampleSeparator("return_decoupler").
    IF dc = 0 OR dc:UID <> plan["capsule"] OR NOT sampleCapsuleOk()
            OR NOT thrustCutoffOk() { RETURN FALSE. }
    LOCAL releaseHeight IS SHIP:ALTITUDE.
    LOCAL releaseSpeed IS SHIP:AIRSPEED.
    stateSet("sample_capsule_attempt",TRUE).
    IF NOT _sampleDescentReleaseSafe(plan,gate) OR sampleSeparator("return_decoupler") <> dc {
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
    mLogSummary("STATS sample-entry released altitude="+releaseHeight+" airspeed="+releaseSpeed
        +" gate="+gate+" stored="+sampleStored()+capsuleTrackLog()).
    RETURN TRUE.
}

// Optional, one-shot energy reduction for a high-apogee Minmus return.
// The intentional second burn is a deorbit, separate from the 20 m/s repair.
LOCAL FUNCTION _sampleBrakeLeg {
    PARAMETER plan, captureLeg.
    LOCAL dc IS sampleSeparator("return_decoupler").
    LOCAL marker IS "sample_deorbit_attempt".
    IF captureLeg { SET marker TO "sample_brake_attempt". }
    IF dc = 0 OR dc:UID <> plan["capsule"] OR dc:STAGE <> 0 OR STAGE:NUMBER <> 1
            OR BURN_STAGE_LIMIT <> 1 OR BURN_PROTECT_TAG <> "return_decoupler"
            OR stateGet(marker,FALSE) OR NOT sampleIdle() OR NOT thrustCutoffOk()
            OR NOT sampleSurfaceStored(FALSE) OR NOT _sampleIdentity(plan)
            OR NOT (SHIP:AVAILABLETHRUST > 0 AND SHIP:MASS > 0) { RETURN FALSE. }
    LOCAL nd IS 0.
    IF captureLeg {
        IF NOT _sampleEntryReady(plan,99500,100500) OR SHIP:APOAPSIS <= 1000000
                OR ETA:PERIAPSIS < 300 OR SHIP:VERTICALSPEED >= 0 { RETURN FALSE. }
        SET nd TO planCapture(SHIP:BODY,550000).
    } ELSE {
        IF NOT _sampleEntryReady(plan,80000,115000) OR SHIP:APOAPSIS < 400000
                OR SHIP:APOAPSIS > 750000 OR ETA:APOAPSIS < 180
                OR NOT stateGet("sample_brake_attempt",FALSE) { RETURN FALSE. }
        SET nd TO planLowerPe(REENTRY_PE).
    }
    WAIT 0.1.
    IF nd = 0 OR NOT HASNODE OR NEXTNODE <> nd { RETURN FALSE. }
    LOCAL dv IS nd:DELTAV:MAG.
    LOCAL predicted IS nd:ORBIT.
    LOCAL available IS MIN(SHIP:DELTAV:VACUUM,STAGE:DELTAV:VACUUM).
    LOCAL valid IS NOT predicted:HASNEXTPATCH AND predicted:BODY = SHIP:BODY
        AND predicted:ECCENTRICITY < 1 AND nd:PROGRADE < 0 AND dv > 0.05
        AND ABS(nd:NORMAL) < 0.000001 AND ABS(nd:RADIALOUT) < 0.000001
        AND ABS(predicted:INCLINATION-SHIP:ORBIT:INCLINATION) <= 0.01.
    IF captureLeg {
        SET valid TO valid AND available >= dv+100 AND dv*SHIP:MASS <= 180*SHIP:AVAILABLETHRUST
            AND ABS(predicted:APOAPSIS-550000) <= 5000
            AND ABS(predicted:PERIAPSIS-100000) <= 1000.
    } ELSE {
        SET valid TO valid AND available >= dv+10 AND dv <= 65
            AND ABS(predicted:APOAPSIS-SHIP:APOAPSIS) <= 100
            AND ABS(predicted:PERIAPSIS-REENTRY_PE) <= 250.
    }
    mLog("STATS capsule-brake capture="+captureLeg+" valid="+valid+" dv="+dv+" available="+available
        +" predictedPe="+predicted:PERIAPSIS+" predictedAp="+predicted:APOAPSIS).
    IF NOT valid OR phaseShouldYield OR NOT _sampleIdentity(plan) OR NOT HASNODE OR NEXTNODE <> nd {
        IF HASNODE AND NEXTNODE = nd { REMOVE nd. }
        RETURN FALSE.
    }
    stateSet(marker,TRUE).
    IF NOT _sampleIdentity(plan) OR NOT HASNODE OR NEXTNODE <> nd
            OR sampleSeparator("return_decoupler") <> dc { RETURN FALSE. }
    LOCAL ok IS executeManeuver().
    LOCAL stopped IS thrustCutoffOk().
    mLog("STATS capsule-brake flown="+ok+" stopped="+stopped+" Pe="+SHIP:PERIAPSIS+" Ap="+SHIP:APOAPSIS).
    RETURN stopped AND ok AND sampleIdle().
}

LOCAL FUNCTION _sampleVacuumBrake {
    PARAMETER plan.
    // Keep already committed two-leg plans resumable at their saved Pe.
    IF (REENTRY_PE <> 46000 AND REENTRY_PE <> 44000 AND REENTRY_PE <> 52500) OR plan["releaseAlt"] <> 0 { RETURN FALSE. }
    IF NOT stateGet("sample_brake_attempt",FALSE) {
        IF NOT _sampleEntryReady(plan,99500,100500) { RETURN FALSE. }
        _aerobrakeSolarWait(TIME:SECONDS+ETA:PERIAPSIS-600).
        IF NOT _sampleBrakeLeg(plan,TRUE) { RETURN FALSE. }
    }
    RETURN _sampleBrakeLeg(plan,FALSE).
}

// Only the Onion keeps the separator itself. An absent tag cannot
// confirm release on that vehicle, particularly after a reboot.
LOCAL FUNCTION _sampleSeparated {
    PARAMETER plan.
    IF CORE:PART:UID <> plan["core"] { RETURN FALSE. }
    IF stateGet("vehicle","") = "4A1" {
        LOCAL pod IS SHIP:ROOTPART.
        RETURN pod:UID = plan["capsule"] AND pod:ISTYPE("Separator") AND pod:ISDECOUPLED
            AND sampleStored().
    }
    RETURN SHIP:PARTSTAGGED("return_decoupler"):LENGTH = 0.
}

GLOBAL FUNCTION phaseSampleEntry {
    LOCAL plan IS stateGet("sample_plan",LEXICON()).
    IF NOT _sampleIdentity(plan) {
        mLogError("Sample entry requires the original capsule in Kerbin orbit.").
        yieldToPrompt(). RETURN.
    }
    IF stateGet("sample_capsule_attempt",FALSE) AND _sampleSeparated(plan) {
        _samplePassiveEntry().
        phaseAerobrake(). RETURN.
    }
    LOCAL dc IS sampleSeparator("return_decoupler").
    LOCAL firstPass IS plan:HASKEY("firstPass") AND plan["firstPass"].
    IF stateGet("vehicle","") = "4A1" AND (firstPass OR NOT plan:HASKEY("releaseAlt")
            OR plan["releaseAlt"] <> 0 OR AEROBRAKE_AP_BURN <> 0) {
        mLogError("4A1 requires passive entry with pod separation in vacuum.").
        yieldToPrompt(). RETURN.
    }
    // Both moon return profiles need a stopped engine by the earliest release.
    // A saved 58 km plan still separates there regardless of airspeed.
    LOCAL assistedGate IS firstPass AND plan:HASKEY("releaseAlt")
        AND (plan["releaseAlt"] = 58000 OR plan["releaseAlt"] = 49500).
    IF firstPass AND (NOT plan:HASKEY("releaseAlt") OR NOT (AEROBRAKE_CORRECTION_PE_MIN > 35000
            AND AEROBRAKE_CORRECTION_PE_MIN <= REENTRY_PE AND REENTRY_PE <= AEROBRAKE_CORRECTION_PE_MAX
            AND AEROBRAKE_CORRECTION_PE_MAX < plan["releaseAlt"] AND (plan["releaseAlt"] <= 56000 OR assistedGate))
            OR (AEROBRAKE_AP_BURN <> 0 AND NOT assistedGate) OR AEROBRAKE_REENTRY_DIR <> "RETROGRADE") {
        mLogError("Check first-pass capsule braking, retrograde attitude and release above the Pe corridor.").
        yieldToPrompt(). RETURN.
    }
    IF assistedGate AND NOT aerobrakeApRecover() { RETURN. }
    IF NOT firstPass AND plan:HASKEY("releaseAlt") AND plan["releaseAlt"] <> 0 {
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
    IF NOT _sampleEntryPath(plan) {
        mLogError("Sample entry held. No verified entry before SOI change. Pe="+SHIP:PERIAPSIS
            +" vs="+SHIP:VERTICALSPEED+" ecc="+SHIP:ORBIT:ECCENTRICITY).
        yieldToPrompt(). RETURN.
    }
    IF dc = 0 OR dc:UID <> plan["capsule"] OR NOT sampleCapsuleOk() OR NOT sampleIdle()
            OR stateGet("sample_capsule_attempt",FALSE) {
        mLogError("Sample entry held. Verify capture, capsule hardware and stored science.").
        yieldToPrompt(). RETURN.
    }
    // A reload during entry must not require the original vacuum Pe or
    // wait for another crossing. Drag may already have moved the apsides.
    IF firstPass AND SHIP:ALTITUDE <= SHIP:BODY:ATM:HEIGHT {
        _samplePassiveEntry().
        phaseAerobrake(_sampleReleaseOnDescent@). RETURN.
    }
    LOCAL peLow IS REENTRY_PE-1000.
    LOCAL peHigh IS REENTRY_PE+1000.
    IF plan:HASKEY("releaseAlt") {
        SET peLow TO MAX(peLow,AEROBRAKE_CORRECTION_PE_MIN).
        SET peHigh TO MIN(peHigh,AEROBRAKE_CORRECTION_PE_MAX).
        IF (AEROBRAKE_AP_BURN <> 0 AND NOT assistedGate) OR AEROBRAKE_REENTRY_DIR <> "RETROGRADE"
                OR AEROBRAKE_CORRECTION_PE_MIN <= 0 OR peLow > REENTRY_PE OR peHigh < REENTRY_PE {
            mLogError("Pre-entry separation held. Verify passive retrograde entry and Pe limits.").
            yieldToPrompt(). RETURN.
        }
    }
    IF plan:HASKEY("vacuumBrake") AND plan["vacuumBrake"] AND SHIP:PERIAPSIS >= SHIP:BODY:ATM:HEIGHT {
        IF NOT _sampleVacuumBrake(plan) {
            mLogError("Vacuum braking held. Inspect the orbit, node, available stage thrust and fuel.").
            yieldToPrompt(). RETURN.
        }
    } ELSE IF SHIP:PERIAPSIS >= SHIP:BODY:ATM:HEIGHT {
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
    mLog("STATS sample-entry prepare wakeUt="+wakeUt+" Pe="+SHIP:PERIAPSIS
        +" minPe="+peLow+" maxPe="+peHigh+" firstPass="+firstPass).
    _aerobrakeSolarWait(wakeUt).
    IF assistedGate AND NOT ABORT AND NOT phaseShouldYield AND wakeUt+300 > TIME:SECONDS+60 {
        mLogSummary("STATS sample-entry reference flight="+plan["launch"]+" core="+plan["core"]
            +" Pe="+ROUND(SHIP:PERIAPSIS,1)+" nominal="+plan["releaseAlt"]+" assist="+AEROBRAKE_AP_BURN
            +_sampleReferenceLog()).
    }
    IF assistedGate AND _sampleEntryReady(plan,peLow,peHigh) { aerobrakeStow(). }
    IF plan:HASKEY("releaseAlt") AND _sampleEntryReady(plan,peLow,peHigh) {
        // Turn while the propulsion stack can still contribute torque.
        _aerobrakeOrient().
    }
    IF plan:HASKEY("releaseAlt") AND NOT sampleSurfaceStored(FALSE) {
        mLogError("Sample inventory changed before release. Inspect the ScienceBox.").
        yieldToPrompt(). RETURN.
    }
    SET dc TO sampleSeparator("return_decoupler").
    IF NOT _sampleVacuumReleaseSafe(plan,dc,peLow,peHigh) OR NOT thrustCutoffOk() {
        mLogError("Sample capsule separation refused. Check entry time, Pe, alignment and hardware.").
        yieldToPrompt(). RETURN.
    }
    IF firstPass {
        // The ordinary assist centers on Pe, far below the release gate.
        IF assistedGate AND AEROBRAKE_AP_BURN > 0 AND NOT aerobrakeEntryOnly()
                AND STAGE:NUMBER = 1 AND dc:STAGE = 0 AND AEROBRAKE_AP_STAGE_TAGS:LENGTH = 0 {
            LOCAL priorDeferral IS LOG_ARCHIVE_DEFERRED.
            SET LOG_ARCHIVE_DEFERRED TO 1.
            LOCAL decisionAlt IS _sampleDecisionAltitude(plan["releaseAlt"]).
            LOCAL assist IS aerobrakeApAssist(SHIP:BODY:ATM:HEIGHT,peLow,peHigh,REENTRY_PE,decisionAlt).
            IF NOT thrustCutoffOk() { RETURN. }
            // A late cutoff can leave seconds before separation. Keep the
            // retrograde lock and check the gate before archive or alarm I/O.
            UNTIL SHIP:ALTITUDE > SHIP:BODY:ATM:HEIGHT OR SHIP:ALTITUDE <= decisionAlt
                    OR SHIP:VERTICALSPEED >= 0 OR ABORT OR phaseShouldYield {
                WAIT 0.1.
            }
            LOCAL released IS _sampleReleaseOnDescent().
            SET LOG_ARCHIVE_DEFERRED TO priorDeferral.
            IF ABORT OR phaseShouldYield { RETURN. }
            IF released { phaseAerobrake(). RETURN. }
            mLog("STATS sample-entry forecastOk="+assist["OK"]+" reason="+assist["REASON"]
                +" altitude="+SHIP:ALTITUDE+" Pe="+SHIP:PERIAPSIS+" Ap="+SHIP:APOAPSIS).
        }
        _samplePassiveEntry().
        mLog("STATS sample-entry armed nominalAlt="+plan["releaseAlt"]+" fixed="+(plan["releaseAlt"] = 58000)).
        phaseAerobrake(_sampleReleaseOnDescent@). RETURN.
    }
    stateSet("sample_capsule_attempt",TRUE).
    IF NOT _sampleVacuumReleaseSafe(plan,dc,peLow,peHigh) {
        mLogError("Pre-entry release interlock changed. No automatic retry.").
        yieldToPrompt(). RETURN.
    }
    IF stateGet("vehicle","") = "4A1" {
        dc:GETMODULE("ModuleAnchoredDecoupler"):DOEVENT("Decouple").
    } ELSE {
        dc:GETMODULE("ModuleDecouple"):DOEVENT("Decouple").
    }
    WAIT 1.
    IF NOT _sampleSeparated(plan) {
        mLogError("Sample capsule separation unconfirmed. Check shield exposure.").
        yieldToPrompt(). RETURN.
    }
    _samplePassiveEntry().
    mLog("STATS sample-entry released Pe="+SHIP:PERIAPSIS+" stored="+sampleStored()
        +" altitude="+SHIP:ALTITUDE+" entryEta="+aerobrakeApEntryEta(SHIP:BODY:ATM:HEIGHT)).
    phaseAerobrake().
}
