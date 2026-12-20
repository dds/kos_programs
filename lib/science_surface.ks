// ============================================================
// science_surface.ks — bounded landed science/transmission session
// (0:/lib/science_surface.ks). No attitude search, ascent or return.
// Uses the existing typed API; queue submission is not R&D confirmation.
// ============================================================
@LAZYGLOBAL OFF.

GLOBAL SCIENCE_SURFACE_DWELL IS 600.
GLOBAL SCIENCE_SURFACE_MIN_EC IS 0.05.
GLOBAL SCIENCE_SURFACE_STORE IS 0.

GLOBAL FUNCTION phaseSurfaceScience {
    SET WARP TO 0.
    WAIT UNTIL KUNIVERSE:TIMEWARP:ISSETTLED OR ABORT.
    IF ABORT { RETURN. }
    LOCAL groundBody IS SHIP:BODY.
    LOCAL groundStatus IS SHIP:STATUS.
    IF (groundStatus <> "LANDED" AND groundStatus <> "SPLASHED") OR groundBody <> missionTargetBody()
            OR NOT (ABS(SHIP:VERTICALSPEED) <= 0.5 AND SHIP:GROUNDSPEED <= 0.5)
            OR NOT (SHIP:THRUST <= 0.001 AND SHIP:CONTROL:MAINTHROTTLE <= 0
                AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0)
            OR NOT (SCIENCE_SURFACE_DWELL > 0 AND SCIENCE_SURFACE_DWELL <= 3600)
            OR NOT (SCIENCE_SURFACE_MIN_EC >= 0 AND SCIENCE_SURFACE_MIN_EC < 1) {
        mLogError("Surface science requires settled touchdown, idle controls and valid session settings.").
        yieldToPrompt(). RETURN.
    }
    IF NOT thrustCutoffOk() { RETURN. }
    UNLOCK STEERING.
    SAS OFF.
    BRAKES ON.
    LOCAL context IS stateGet("mission_id","")+":"+groundBody:NAME+":"+groundStatus.
    // A new explicitly selected visit gets fresh readings/dwell; rebooting
    // the same visit retains its science ledger and original deadline.
    IF stateGetNum("surface_visit",0) > 0 { SET context TO context+":visit"+stateGetNum("surface_visit",0). }
    LOCAL flightId IS context+":"+stateGetNum("launch_time",0).
    IF stateGet("surface_science_id","") <> flightId {
        stateRemove("surface_science_requests").
        stateSet("surface_science_deadline",TIME:SECONDS+SCIENCE_SURFACE_DWELL).
        stateSet("surface_science_id",flightId).
    }
    LOCAL deadline IS stateGetNum("surface_science_deadline",0).
    IF NOT (deadline > 0 AND deadline < 1e30) {
        mLogError("Saved surface science deadline is invalid; review before resuming.").
        yieldToPrompt(). RETURN.
    }
    LOCAL alarm IS "".
    LOCAL storeOnly IS SCIENCE_SURFACE_STORE > 0.
    IF storeOnly { PRINT "Sample return active. Keeping all readings aboard for ScienceBox collection.". }
    IF deadline > TIME:SECONDS {
        SET alarm TO kacEnsureAlarm("Surface science review: " + groundBody:NAME,deadline,
            "Landed science session; review stored/transmitted science. No automatic ascent.",1).
    }
    mLog("STATS surface-science setup body=" + groundBody:NAME
        + " deadline=" + deadline + " alarm=" + alarm + " resident=True storeOnly=" + storeOnly
        + " minTxEC=" + SCIENCE_SURFACE_MIN_EC).
    LOCAL txPaused IS FALSE.
    UNTIL ABORT OR TIME:SECONDS >= deadline OR SHIP:BODY <> groundBody OR SHIP:STATUS <> groundStatus {
        // Remain at1x so native data gathering and transmission can progress.
        // Never turn the landed probe to search for solar power.
        IF NOT storeOnly {
            LOCAL charge IS shipPowerFraction().
            LOCAL lowPower IS NOT (charge >= SCIENCE_SURFACE_MIN_EC).
            IF lowPower <> txPaused {
                SET txPaused TO lowPower.
                mLog("STATS surface-science txPowerHold=" + txPaused + " ec=" + ROUND(charge,3)).
            }
        }
        scienceFlightPulse(context,NOT storeOnly AND NOT txPaused).
        WAIT MIN(1,MAX(0.1,deadline-TIME:SECONDS)).
    }
    SET WARP TO 0.
    IF alarm <> "" { DELETEALARM(alarm). }
    IF ABORT { RETURN. }
    IF SHIP:BODY <> groundBody OR SHIP:STATUS <> groundStatus {
        mLogError("Surface science interrupted: craft left its settled surface state.").
        yieldToPrompt(). RETURN.
    }
    IF storeOnly {
        scienceFlightPulse(context,FALSE,"",TRUE).
        IF NOT sampleSurfaceStored(TRUE) {
            WAIT 1.
            IF ABORT OR NOT sampleSurfaceStored(FALSE) {
                mLogError("Surface samples unverified. Check the capsule ScienceBox and reboot to retry collection.").
                yieldToPrompt(). RETURN.
            }
        }
        PRINT "Capsule storage verified for each distinct science title.".
    } ELSE {
        PRINT "Surface science session ended. Review received science and retained data. No automatic ascent.".
    }
    mLog("STATS surface-science result=session-ended homeLink=" + HOMECONNECTION:ISCONNECTED
        + " storeOnly=" + storeOnly + " deliveryConfirmed=False").
    nextPhase(launchSeq).
}
