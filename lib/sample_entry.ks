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
    // A vacuum projection can encounter a moon on a later revolution.
    // Only a first-pass capsule can disregard a transition beyond entry.
    LOCAL nextBody IS SHIP:ORBIT:NEXTPATCH:BODY.
    LOCAL patchEta IS SHIP:ORBIT:NEXTPATCHETA.
    LOCAL peEta IS ETA:PERIAPSIS.
    RETURN plan:HASKEY("firstPass") AND plan["firstPass"] AND SHIP:BODY:NAME = "Kerbin"
        AND SHIP:VERTICALSPEED < 0 AND SHIP:PERIAPSIS > 35000 AND SHIP:PERIAPSIS < SHIP:BODY:ATM:HEIGHT
        AND peEta > 0 AND patchEta > peEta+600 AND patchEta < 1e30
        AND (nextBody = SHIP:BODY:BODY OR (nextBody:HASBODY AND nextBody:BODY = SHIP:BODY)).
}

LOCAL FUNCTION _sampleEntryReady {
    PARAMETER plan, peLow, peHigh.
    RETURN _sampleIdentity(plan) AND sampleIdle() AND NOT phaseShouldYield
        AND _sampleEntryPath(plan)
        AND SHIP:PERIAPSIS >= peLow AND SHIP:PERIAPSIS <= peHigh
        AND SHIP:ALTITUDE > SHIP:BODY:ATM:HEIGHT AND sampleCapsuleOk().
}

LOCAL _sampleTurning IS FALSE.
LOCAL FUNCTION _sampleEndTurn {
    IF _sampleTurning {
        LOCK STEERING TO SHIP:SRFRETROGRADE.
        SET _sampleTurning TO FALSE.
    }
}

LOCAL FUNCTION _sampleReleaseAttitude {
    PARAMETER turning IS FALSE.
    IF aerobrakeEntryOnly() OR stateGet("aerobrake_ap_active",FALSE)
            OR stateGet("aerobrake_capture_active",FALSE)
            OR NOT (SHIP:VERTICALSPEED < 0 AND SHIP:Q >= 0 AND SHIP:Q <= AEROBRAKE_AP_MAX_Q) {
        RETURN FALSE.
    }
    LOCAL aft IS SHIP:SRFRETROGRADE:FOREVECTOR.
    LOCAL noseVec IS SHIP:FACING:FOREVECTOR.
    IF NOT turning { RETURN VANG(noseVec,aft) <= 5. }
    // Take the achieved angle at the gate, even with weak wheels. Keep
    // the 5 degree alignment check along the commanded arc only.
    LOCAL arc IS _sampleSideAim()-aft.
    IF arc:MAG < 0.001 { RETURN VANG(noseVec,aft) <= 5. }
    LOCAL fraction IS MAX(0,MIN(1,VDOT(noseVec-aft,arc)/VDOT(arc,arc))).
    RETURN VANG(noseVec,aft+arc*fraction) <= 5 AND VANG(noseVec,aft) <= 33.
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
        AND _sampleReleaseAttitude(_sampleTurning).
}

// Latch the airspeed decision at the first descending crossing. A brief
// alignment delay or the attempt write must not move the gate mid-release.
LOCAL FUNCTION _sampleDecisionAltitude {
    PARAMETER nominal.
    IF nominal = 49500 OR nominal = 50500 { RETURN 53000. }
    // Preserve fixed 58 km plans and older passive entries.
    IF nominal = 58000 { RETURN 58000. }
    RETURN 56000.
}

LOCAL FUNCTION _sampleFire {
    PARAMETER dc.
    IF stateGet("vehicle","") = "4A1" {
        dc:GETMODULE("ModuleAnchoredDecoupler"):DOEVENT("Decouple").
    } ELSE {
        dc:GETMODULE("ModuleDecouple"):DOEVENT("Decouple").
    }
}

LOCAL _sampleGate IS 0.
LOCAL FUNCTION _sampleReleaseOnDescent {
    LOCAL plan IS stateGet("sample_plan",LEXICON()).
    IF NOT plan:HASKEY("releaseAlt") OR stateGet("sample_capsule_attempt",FALSE) {
        _sampleEndTurn(). RETURN FALSE.
    }
    LOCAL gate IS plan["releaseAlt"].
    IF plan:HASKEY("firstPass") AND plan["firstPass"] {
        LOCAL decisionAlt IS _sampleDecisionAltitude(gate).
        IF SHIP:VERTICALSPEED >= 0 {
            SET _sampleGate TO 0. _sampleEndTurn(). RETURN FALSE.
        }
        // Upgrade the old 49.5 km adaptive plan on linked reboot. Do not
        // change fixed release, vacuum or powered skip plans.
        IF decisionAlt = 53000 { SET gate TO 50500. }
        IF _sampleGate = 0 AND SHIP:ALTITUDE <= decisionAlt {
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
        IF _sampleGate > 0 { SET gate TO _sampleGate. }
        ELSE IF SHIP:AIRSPEED > 2700 { SET gate TO decisionAlt. }
        IF decisionAlt = 53000 AND SHIP:ALTITUDE > gate {
            // Allow 10 s at 3 deg/s plus a second to settle.
            LOCAL lead IS MIN(3500,-11*SHIP:VERTICALSPEED).
            IF SHIP:ALTITUDE > gate+lead OR NOT _sampleIdentity(plan) OR phaseShouldYield
                    OR NOT sampleIdle() OR NOT _sampleReleaseAttitude(_sampleTurning) {
                _sampleEndTurn().
            } ELSE IF NOT _sampleTurning {
                LOCAL sep IS sampleSeparator("return_decoupler").
                IF sep <> 0 AND sep:UID = plan["capsule"] AND sampleCapsuleOk() AND thrustCutoffOk() {
                    SET _sampleTurning TO TRUE.
                    LOCK STEERING TO _sampleSideAim().
                    KUNIVERSE:DEBUGLOG("ENTRY "+SHIP:NAME+" turn=30 ut="+TIME:SECONDS
                        +" altitude="+SHIP:ALTITUDE+" gate="+gate+" vs="+SHIP:VERTICALSPEED).
                }
            }
            RETURN FALSE.
        }
        IF _sampleGate = 0 { RETURN FALSE. }
    }
    IF NOT _sampleDescentReleaseSafe(plan,gate) { _sampleEndTurn(). RETURN FALSE. }
    LOCAL dc IS sampleSeparator("return_decoupler").
    IF dc = 0 OR dc:UID <> plan["capsule"] OR NOT sampleCapsuleOk()
            OR NOT thrustCutoffOk() { _sampleEndTurn(). RETURN FALSE. }
    stateSet("sample_capsule_attempt",TRUE).
    IF NOT _sampleDescentReleaseSafe(plan,gate) OR sampleSeparator("return_decoupler") <> dc {
        _sampleEndTurn().
        mLogError("Capsule release interlock changed. No automatic retry.").
        RETURN FALSE.
    }
    LOCAL releaseHeight IS SHIP:ALTITUDE.
    LOCAL releaseSpeed IS SHIP:AIRSPEED.
    LOCAL offset IS VANG(SHIP:FACING:FOREVECTOR,SHIP:SRFRETROGRADE:FOREVECTOR).
    _sampleFire(dc).
    _sampleEndTurn().
    WAIT 1.
    IF NOT _sampleSeparated(plan) {
        mLogError("Capsule separation unconfirmed. Check shield exposure.").
        RETURN FALSE.
    }
    _samplePassiveEntry().
    mLogSummary("STATS sample-entry released altitude="+releaseHeight+" airspeed="+releaseSpeed
        +" gate="+gate+" offsetDeg="+ROUND(offset,2)+" stored="+sampleStored()+capsuleTrackLog()).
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
    LOCAL onion IS stateGet("vehicle","") = "4A1".
    IF onion AND (NOT plan:HASKEY("releaseAlt") OR NOT ((firstPass AND plan["releaseAlt"] = 50500)
            OR (NOT firstPass AND plan["releaseAlt"] = 0 AND AEROBRAKE_AP_BURN = 0))) {
        mLogError("Check 4A1 capsule separation plan.").
        yieldToPrompt(). RETURN.
    }
    // Both moon return profiles need a stopped engine by the earliest release.
    // A saved 58 km plan still separates there regardless of airspeed.
    LOCAL assistedGate IS firstPass AND plan:HASKEY("releaseAlt")
        AND (plan["releaseAlt"] = 58000 OR plan["releaseAlt"] = 49500 OR plan["releaseAlt"] = 50500).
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
    LOCAL pathOk IS _sampleEntryPath(plan).
    IF SHIP:ORBIT:HASNEXTPATCH {
        mLog("STATS sample-entry path firstPass="+firstPass+" nextBody="+SHIP:ORBIT:NEXTPATCH:BODY:NAME
            +" patchEta="+SHIP:ORBIT:NEXTPATCHETA+" peEta="+ETA:PERIAPSIS+" accepted="+pathOk).
    }
    IF NOT pathOk {
        mLogError("Sample entry held. No verified entry before SOI change. Pe="+SHIP:PERIAPSIS
            +" vs="+SHIP:VERTICALSPEED+" ecc="+SHIP:ORBIT:ECCENTRICITY).
        yieldToPrompt(). RETURN.
    }
    IF dc = 0 OR dc:UID <> plan["capsule"] OR NOT sampleCapsuleOk()
            OR stateGet("sample_capsule_attempt",FALSE) {
        mLogError("Sample entry held. Verify the separator, capsule hardware and stored science.").
        yieldToPrompt(). RETURN.
    }
    // Only the outbound first-pass repair may own a node across a reboot.
    // restoreEntryPe verifies the saved intent and the live trajectory.
    LOCAL retained IS 0.
    IF NOT sampleIdle() {
        IF NOT firstPass OR NOT HASNODE OR NOT sampleControlsIdle() OR phaseShouldYield
                OR SHIP:ALTITUDE <= SHIP:BODY:ATM:HEIGHT OR SHIP:PERIAPSIS < SHIP:BODY:ATM:HEIGHT
                OR (plan:HASKEY("vacuumBrake") AND plan["vacuumBrake"]) {
            mLogError("Sample entry held. Check idle controls, pending node and saved burn.").
            yieldToPrompt(). RETURN.
        }
        SET retained TO NEXTNODE.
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
        LOCAL trim IS restoreEntryPe(REENTRY_PE,peLow,peHigh,retained).
        IF NOT trim["OK"] {
            mLogError("STATS sample-entry trim held reason="+trim["REASON"]).
            yieldToPrompt(). RETURN.
        }
    }
    IF NOT _sampleEntryReady(plan,peLow,peHigh) {
        mLogError("Sample return outside entry corridor. Propulsion retained.").
        yieldToPrompt(). RETURN.
    }
    // Leave time for normal solar wake, reference logging and braking.
    // Never run the generic intact-stack targeter after the assist.
    IF onion AND assistedGate AND CAPSULE_KSC_DV > 0 AND AEROBRAKE_TARGETING > 0
            AND AEROBRAKE_AP_BURN > 0 AND REENTRY_PE = 46000 AND NOT aerobrakeEntryOnly()
            AND stateGetNum("ksc_trim_SAMPLE_ENTRY",-1) <> plan["launch"]
            AND NOT stateGet("aerobrake_ap_pass_used",FALSE) AND capsuleTrimAvailable(TRUE)
            AND ADDONS:TR:AVAILABLE AND ADDONS:TR:ISVERTWOTWO
            AND aerobrakeApEntryEta(SHIP:BODY:ATM:HEIGHT) > 1100 {
        _aerobrakeSolarWait(TIME:SECONDS+aerobrakeApEntryEta(SHIP:BODY:ATM:HEIGHT)-1200).
        IF NOT _sampleEntryReady(plan,peLow,peHigh) OR NOT capsuleSiteTrim(TRUE)
                OR NOT _sampleEntryReady(plan,peLow,peHigh) {
            yieldToPrompt("Check site trim, controls, capsule and measured entry Pe."). RETURN.
        }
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
    IF plan:HASKEY("releaseAlt") AND ((onion AND NOT sampleOnionEntryStored())
            OR (NOT onion AND NOT sampleSurfaceStored(FALSE))) {
        mLogError("ScienceBox verification failed. Check prior records and loose experiments before release.").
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
                AND ((NOT onion AND STAGE:NUMBER = 1 AND dc:STAGE = 0)
                    OR (onion AND STAGE:NUMBER = 2 AND dc:STAGE = 1 AND BURN_STAGE_LIMIT = 2))
                AND AEROBRAKE_AP_STAGE_TAGS:LENGTH = 0 {
            LOCAL priorDeferral IS LOG_ARCHIVE_DEFERRED.
            SET LOG_ARCHIVE_DEFERRED TO 1.
            LOCAL decisionAlt IS _sampleDecisionAltitude(plan["releaseAlt"]).
            // Preserve the 55 km engine clearance budget for the lateral turn.
            LOCAL assist IS aerobrakeApAssist(SHIP:BODY:ATM:HEIGHT,peLow,peHigh,REENTRY_PE,MAX(55000,decisionAlt)).
            IF NOT thrustCutoffOk() { RETURN. }
            // Poll both crossings directly after an atmospheric cutoff.
            // Above the atmosphere the normal pass loop owns the wait.
            LOCAL released IS FALSE.
            UNTIL SHIP:ALTITUDE > SHIP:BODY:ATM:HEIGHT OR SHIP:VERTICALSPEED >= 0
                    OR ABORT OR phaseShouldYield OR released {
                IF SHIP:ALTITUDE <= decisionAlt+3500 {
                    SET released TO _sampleReleaseOnDescent().
                    IF SHIP:ALTITUDE <= decisionAlt AND (_sampleGate = 0 OR SHIP:ALTITUDE <= _sampleGate) { BREAK. }
                }
                WAIT 0.1.
            }
            _sampleEndTurn().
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
    _sampleFire(dc).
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
