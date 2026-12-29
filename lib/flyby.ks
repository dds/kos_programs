// Unpowered periapsis coast, with opt-in close-pass science. Kept separate
// from capture so ordinary capture/coast bands do not load science modules.
@LAZYGLOBAL OFF.
GLOBAL FLYBY_POST_PE_HOLD IS 0.
GLOBAL FLYBY_EXIT_SOI IS 1.
// Empty retargets to the body's parent for legacy moon-return missions.
GLOBAL FLYBY_NEXT_TARGET IS "".
GLOBAL FLYBY_SCIENCE IS 0.
GLOBAL FLYBY_SCIENCE_LOW_ALT IS 0.
GLOBAL FLYBY_SCIENCE_MIN_EC IS 0.3.
GLOBAL FLYBY_SCIENCE_LOW_TAG IS "".

GLOBAL FLYBY_RECOVERY_TAG IS "".

LOCAL FUNCTION _flybyRecovery {
    RETURN FLYBY_RECOVERY_TAG <> "" AND (SHIP:PARTSTAGGED(FLYBY_RECOVERY_TAG):LENGTH > 0
        OR SHIP:PARTSNAMED("ScienceBox"):LENGTH > 0 OR stateGet("sample_return",FALSE)).
}

// Missing or ambiguous hardware leaves experiments alone.
LOCAL FUNCTION _flybyManual {
    RETURN SCIENCE_MANUAL <> 0 AND (FLYBY_RECOVERY_TAG = ""
        OR SHIP:PARTSTAGGED(FLYBY_RECOVERY_TAG):LENGTH <> 1
        OR FLYBY_SCIENCE_LOW_TAG = "" OR SHIP:PARTSTAGGED(FLYBY_SCIENCE_LOW_TAG):LENGTH = 0
        OR sampleBox() = 0).
}

LOCAL FUNCTION _flybySample {
    PARAMETER target.
    IF FLYBY_SCIENCE <= 0 OR ABORT OR WARP <> 0 OR SHIP:BODY <> target
            OR SHIP <> KUNIVERSE:ACTIVEVESSEL { RETURN. }
    LOCAL situation IS "SPACE_HIGH".
    LOCAL deferTag IS FLYBY_SCIENCE_LOW_TAG.
    IF SHIP:ALTITUDE < FLYBY_SCIENCE_LOW_ALT {
        SET situation TO "SPACE_LOW".
        SET deferTag TO "".
    }
    LOCAL recover IS _flybyRecovery().
    IF SCIENCE_MANUAL <> 0 AND NOT recover { RETURN. }
    // Reusable experiments remember their most recent situation. Do not
    // redeploy in high space on exit and fill the box with duplicates.
    IF recover AND situation = "SPACE_HIGH" AND SHIP:VERTICALSPEED > 0 {
        IF stateGet("science_flight_pending",LEXICON()):LENGTH > 0 {
            scienceFlightPulse(stateGet("mission_id","")+":"+target:NAME+":SPACE_LOW",FALSE,"",TRUE).
        }
        sampleInventory(TRUE,FLYBY_SCIENCE_LOW_TAG).
        RETURN.
    }
    IF recover AND NOT stateGet("sample_return",FALSE) {
        stateSet("sample_return",TRUE).
        mLog("STATS flyby sample-return storage="+(sampleBox() <> 0)+" transmit=False").
    }
    scienceFlightPulse(stateGet("mission_id","")+":"+target:NAME+":"+situation,
        NOT recover AND shipPowerFraction() >= FLYBY_SCIENCE_MIN_EC,deferTag).
    IF recover { sampleInventory(TRUE,FLYBY_SCIENCE_LOW_TAG). }
}

// Stop solar searches before the inbound low-space science boundary. Use
// native elements and shared conic time, not future vessel/body vectors.
LOCAL FUNCTION _flybyLowEntryUt {
    PARAMETER target.
    PARAMETER peUt.
    IF FLYBY_SCIENCE <= 0 { RETURN peUt. }
    LOCAL rp IS target:RADIUS+SHIP:PERIAPSIS.
    LOCAL crossing IS target:RADIUS+FLYBY_SCIENCE_LOW_ALT.
    LOCAL ecc IS SHIP:ORBIT:ECCENTRICITY.
    IF NOT (rp > 0 AND rp < crossing AND ecc > 0.000001 AND ecc < 1e30) { RETURN peUt. }
    LOCAL latus IS rp*(1+ecc).
    LOCAL cosine IS (latus/crossing-1)/ecc.
    IF NOT (cosine > -1 AND cosine < 1) { RETURN peUt. }
    RETURN peUt-conicTimeFromPe(ecc,latus,target:MU,
        cosine,SQRT(MAX(0,1-cosine^2)))-30.
}

LOCAL FUNCTION _flybyPeriapsisUt {
    PARAMETER target.
    LOCAL id IS stateGet("mission_id","")+":"+stateGetNum("launch_time",0)+":"+target:NAME.
    IF stateGet("flyby_pass_id","") = id {
        RETURN stateGetNum("flyby_pe_ut",-1).
    }
    LOCAL peUt IS TIME:SECONDS+ETA:PERIAPSIS.
    // A capture centered on Pe can finish just AFTER Pe. Bound ETA then
    // names the next orbit: observe this pass rather than waiting a period.
    IF SHIP:ORBIT:ECCENTRICITY < 1 AND SHIP:VERTICALSPEED > 0 {
        SET peUt TO peUt-SHIP:ORBIT:PERIOD.
    }
    IF NOT (peUt >= 0 AND peUt < 1e30) { RETURN -1. }
    stateSet("flyby_pe_ut",peUt).
    stateSet("flyby_pass_id",id).
    RETURN peUt.
}

GLOBAL FUNCTION phaseFlyby {
    LOCAL target IS missionTargetBody().
    IF ABORT OR NOT thrustCutoffOk() { RETURN. }
    IF HASNODE {
        mLogError("FLYBY: existing maneuver retained; review before coasting.").
        yieldToPrompt(). RETURN.
    }
    IF _flybyRecovery() AND SHIP:BODY = SUN AND stateGet("sample_return",FALSE) {
        _flybyReturn().
        RETURN.
    }
    IF SHIP:BODY <> target {
        mLog("Flyby waiting for " + target:NAME + " SOI.").
        waitForSOI(target).
    }
    IF ABORT OR SHIP:BODY <> target { RETURN. }
    IF NOT (FLYBY_POST_PE_HOLD >= 0 AND FLYBY_POST_PE_HOLD < 1e30)
            OR (FLYBY_SCIENCE > 0 AND (target:ATM:EXISTS
                OR NOT (FLYBY_SCIENCE_LOW_ALT > 0 AND FLYBY_SCIENCE_LOW_ALT < target:SOIRADIUS
                    AND FLYBY_SCIENCE_MIN_EC >= 0 AND FLYBY_SCIENCE_MIN_EC < 1))) {
        mLogError("FLYBY: invalid coast/science configuration.").
        yieldToPrompt(). RETURN.
    }
    LOCAL peUt IS _flybyPeriapsisUt(target).
    IF peUt < 0 {
        mLogError("FLYBY: native periapsis time unavailable.").
        yieldToPrompt(). RETURN.
    }
    LOCAL endUt IS peUt+FLYBY_POST_PE_HOLD.
    LOCAL lowUt IS endUt.
    IF FLYBY_SCIENCE > 0 { SET lowUt TO _flybyLowEntryUt(target,peUt). }
    LOCAL manual IS _flybyManual().
    IF manual {
        PRINT "Manual flyby science. Use experiment part menus before and during low space.".
    }
    LOCAL alarms IS LIST().
    IF lowUt > TIME:SECONDS AND FLYBY_SCIENCE > 0 {
        alarms:ADD(kacEnsureAlarm("Flyby science: "+target:NAME,lowUt,
            "Low space soon. Check experiments and retained data.",1)).
    }
    IF peUt > TIME:SECONDS {
        alarms:ADD(kacEnsureAlarm("Flyby Pe: "+target:NAME,peUt,
            "Resident flyby phase continues after periapsis.",1)).
    }
    IF endUt > TIME:SECONDS AND FLYBY_POST_PE_HOLD > 0 {
        alarms:ADD(kacEnsureAlarm("Flyby review: "+target:NAME,endUt,
            "Close pass ended. Review capture and stored data.",1)).
    }
    mLog("STATS flyby setup target="+target:NAME+" peUt="+peUt
        +" lowWakeUt="+lowUt+" endUt="+endUt+" science="+FLYBY_SCIENCE
        +" manual="+manual+" bound="+(SHIP:ORBIT:ECCENTRICITY < 1)+" resident=True").
    LOCAL solarRef IS -1.
    IF NOT manual { _flybySample(target). }
    IF TIME:SECONDS < MIN(lowUt,endUt) {
        SET solarRef TO enterSolarCoast("FLYBY",TRUE,FALSE,MIN(lowUt,endUt)).
    }
    UNTIL ABORT OR HASNODE OR SHIP <> KUNIVERSE:ACTIVEVESSEL
            OR TIME:SECONDS >= endUt OR SHIP:BODY <> target {
        // The close-pass window never starts an attitude search or blind
        // minute-long wait. Preserve the existing attitude and sample at2Hz.
        LOCAL delay IS MIN(60,MAX(0.1,endUt-TIME:SECONDS)).
        IF FLYBY_SCIENCE > 0 AND TIME:SECONDS >= lowUt {
            SET delay TO MIN(delay,0.5).
            IF stateGet("sample_return",FALSE) AND TIME:SECONDS > peUt+60
                    AND SHIP:ALTITUDE > FLYBY_SCIENCE_LOW_ALT { SET delay TO MAX(0.1,MIN(10,endUt-TIME:SECONDS)). }
        }
        ELSE {
            SET solarRef TO trySolarHoldTick(solarRef,lowUt).
            SET delay TO MIN(delay,MAX(0.1,lowUt-TIME:SECONDS)).
        }
        IF NOT manual { _flybySample(target). }
        WAIT delay.
    }
    FOR alarm IN alarms { IF alarm <> "" { DELETEALARM(alarm). } }
    IF ABORT { RETURN. }
    IF HASNODE OR SHIP <> KUNIVERSE:ACTIVEVESSEL {
        mLogError("FLYBY: coast context changed; existing maneuver retained.").
        yieldToPrompt(). RETURN.
    }
    IF (FLYBY_EXIT_SOI > 0 OR _flybyRecovery()) AND SHIP:BODY = target {
        IF SHIP:ORBIT:ECCENTRICITY < 1 {
            mLogError("FLYBY: bound orbit cannot coast to SOI exit.").
            yieldToPrompt(). RETURN.
        }
        LOCAL exitAlarm IS "".
        IF SHIP:ORBIT:HASNEXTPATCH AND SHIP:ORBIT:NEXTPATCHETA > 0 {
            SET exitAlarm TO kacEnsureAlarm("Exit SOI: "+target:NAME,
                TIME:SECONDS+SHIP:ORBIT:NEXTPATCHETA,"Resident flyby coast.",1).
        }
        UNTIL ABORT OR HASNODE OR SHIP <> KUNIVERSE:ACTIVEVESSEL OR SHIP:BODY <> target {
            SET solarRef TO trySolarHoldTick(solarRef).
            LOCAL poll IS 60.
            IF SHIP:ORBIT:HASNEXTPATCH { SET poll TO MIN(poll,MAX(1,SHIP:ORBIT:NEXTPATCHETA)). }
            IF NOT manual AND NOT _flybyRecovery() { _flybySample(target). }
            WAIT poll.
        }
        IF exitAlarm <> "" { DELETEALARM(exitAlarm). }
    }
    IF ABORT { RETURN. }
    IF HASNODE OR SHIP <> KUNIVERSE:ACTIVEVESSEL {
        mLogError("FLYBY: coast context changed; existing maneuver retained.").
        yieldToPrompt(). RETURN.
    }
    orbitSummary().
    mLog("STATS flyby result target="+target:NAME+" body="+SHIP:BODY:NAME
        +" remainingDv="+SHIP:DELTAV:VACUUM+" deliveryConfirmed=False").
    IF _flybyRecovery() { _flybyReturn(). RETURN. }
    LOCAL nextTgt IS FLYBY_NEXT_TARGET.
    IF nextTgt = "" AND target:HASBODY { SET nextTgt TO target:BODY:NAME. }
    IF nextTgt <> "" { stateSet("target",nextTgt). }
    nextPhase(xferSeq).
}

// Replace the outbound sequence so repeated BPLANE/coast names cannot
// send the vehicle back to Moho. Retain the original mission identity.
LOCAL FUNCTION _flybyReturn {
    IF SHIP = KUNIVERSE:ACTIVEVESSEL AND SHIP:BODY = SUN AND NOT ABORT AND NOT HASNODE {
        SET WARP TO 0.
        LOCAL settleUt IS TIME:SECONDS+5.
        UNTIL KUNIVERSE:TIMEWARP:ISSETTLED OR ABORT OR TIME:SECONDS >= settleUt { WAIT 0.1. }
    }
    IF NOT sampleIdle() OR SHIP:BODY <> SUN {
        mLogError("Sample return needs active solar orbit at 1x with idle controls and no maneuver.").
        yieldToPrompt(). RETURN.
    }
    IF SHIP:PARTSTAGGED(FLYBY_RECOVERY_TAG):LENGTH <> 1 OR sampleBox() = 0 {
        mLogError("Sample return needs one "+FLYBY_RECOVERY_TAG+" and one retained ScienceBox.").
        yieldToPrompt(). RETURN.
    }
    LOCAL pending IS stateGet("science_flight_pending",LEXICON()):LENGTH.
    IF pending > 0 OR NOT sampleStored() {
        mLogError("Sample return held. Pending experiments="+pending+" manifest verified="+sampleStored()).
        yieldToPrompt(). RETURN.
    }
    // A reading taken during the outbound coast can still be on the rack.
    // Collect once without deploying experiments and verify the full ledger.
    IF NOT sampleInventory(TRUE,FLYBY_SCIENCE_LOW_TAG) { WAIT 1. }
    IF NOT sampleIdle() OR SHIP:BODY <> SUN OR SHIP:PARTSTAGGED(FLYBY_RECOVERY_TAG):LENGTH <> 1
            OR NOT sampleInventory(FALSE,FLYBY_SCIENCE_LOW_TAG) {
        mLogError("Sample return held. Check loose data and tagged experiments. Manifest verified="+sampleStored()).
        yieldToPrompt(). RETURN.
    }
    LOCAL settings IS LEXICON("TARGET_","KERBIN",
        "SEQUENCE",LIST("SOLAR_RETURN","BPLANE","COAST_1HALF","REFINE_BPLANE",
            "COAST_2HALF","CAPTURE","SAMPLE_ENTRY","SAMPLE_DESCENT","DONE"),
        "MISSION_CACHE_HANDOFF_PHASES",LIST(),"LIBS_EXTRA",LIST(),
        "FLYBY_RETURN_SEARCH",0,"BPLANE_TARGET","KERBIN","CAPTURE_PE",100000,"CAPTURE_MIN_PE",80000,"CAPTURE_MAX_PE",120000,
        "TARGET_AP",9500000,"CAPTURE_ACCEPT_BOUND",1,"CAPTURE_RESERVE_DV",25,
        "BPLANE_ARRIVAL_MODE","ORBIT","BPLANE_PE_ONLY",1,"BPLANE_PE_TOL",5000,
        "BPLANE_MINIMUM_PE_TOL",18000,"BPLANE_CAPTURE_MARGIN",30,"BPLANE_TRIM_RESERVE_DV",30,
        "REENTRY_PE",52000,"AEROBRAKE_TARGETING",0,"AEROBRAKE_PE_TARGETING",0,
        "AEROBRAKE_AP_BURN",0,"AEROBRAKE_DECOUPLE_TAG","","AEROBRAKE_REENTRY_DIR","RETROGRADE",
        "DESCENT_FAIRING_TAG","none","DESCENT_DECOUPLER_TAG","none",
        "BURN_PROTECT_TAG","return_decoupler").
    stateSet("sample_low_tag",FLYBY_SCIENCE_LOW_TAG).
    stateSet("sample_release_tag",FLYBY_RECOVERY_TAG).
    missionOverrideUpdate(settings).
    stateSet("target","KERBIN").
    stateSaveReloadState("SAMPLE_RETURN","SOLAR_RETURN","SOLAR_RETURN").
    REBOOT.
}
