// Local 4A1 returns. No science manifest or lunar return plan is required.
@LAZYGLOBAL OFF.
GLOBAL CHECKOUT_MIN_ALT IS 1500000.

LOCAL FUNCTION _checkoutCrew {
    LOCAL mid IS stateGet("mission_id","").
    IF stateGet("vehicle","") <> "4A1" OR (mid <> "kerbin_checkout" AND mid <> "kerbin_tundra_north")
            OR SHIP:BODY:NAME <> "Kerbin" OR stateGetNum("launch_time",0) <= 0
            OR SHIP:ROOTPART:UID <> stateGet("checkout_pod","") { RETURN FALSE. }
    IF SHIP:CREW():LENGTH = 0 {
        RETURN mid = "kerbin_tundra_north" AND stateGetNum("lander_launch_crew",-1) = 0
            AND stateGet("checkout_crew","missing") = "".
    }
    RETURN SHIP:CREW():LENGTH = 1 AND SHIP:CREW()[0]:NAME = stateGet("checkout_crew","").
}

LOCAL FUNCTION _checkoutReached {
    RETURN _checkoutCrew() AND stateGetNum("checkout_crossing",-1) = stateGetNum("launch_time",0).
}

// Price both remaining apsis changes from the live orbit, including a reboot
// between burns. Keep enough in the active stage for the no-staging KSC burn.
LOCAL FUNCTION _checkoutLowerOrbit {
    IF NOT _checkoutReached() OR DEPART_AP <> DEPART_PE OR DEPART_PE <= SHIP:BODY:ATM:HEIGHT {
        mLogError("Return held. Verify the Tundra visit and return parking orbit.").
        RETURN FALSE.
    }
    LOCAL ra IS SHIP:BODY:RADIUS+SHIP:APOAPSIS.
    LOCAL rp IS SHIP:BODY:RADIUS+DEPART_PE.
    LOCAL mu IS SHIP:BODY:MU.
    LOCAL first IS ABS(SQRT(mu*(2/ra-1/SHIP:ORBIT:SEMIMAJORAXIS))-SQRT(2*mu*rp/(ra*(ra+rp)))).
    LOCAL second IS ABS(SQRT(2*mu*ra/(rp*(ra+rp)))-SQRT(mu/rp)).
    SET SHAPE_RESERVE_DV TO ATMO_DEORBIT_DV_CAP+ENTRY_LANDING_RESERVE_DV.
    LOCAL need IS first+second+SHAPE_RESERVE_DV.
    LOCAL available IS STAGE:DELTAV:VACUUM.
    mLogSummary("STATS checkout return activeDv="+ROUND(available,1)+" required="+ROUND(need,1)).
    IF NOT (available >= need AND available < 1e30) {
        mLogError("KSC return held. Need "+ROUND(need,1)+" m/s on the active stage. Check staging before retrying.").
        RETURN FALSE.
    }
    RETURN TRUE.
}

GLOBAL FUNCTION checkoutShapeReady {
    IF NOT _checkoutCrew() OR NOT sampleOnionReady(FALSE) OR NOT sampleControlsIdle()
            OR NOT ADDONS:TR:AVAILABLE OR NOT ADDONS:TR:ISVERTWOTWO
            OR SHIP:STATUS <> "ORBITING" OR SHIP:ORBIT:HASNEXTPATCH
            OR SHIP:PERIAPSIS <= SHIP:BODY:ATM:HEIGHT OR SHIP:AVAILABLETHRUST <= 0
            OR (HASNODE AND NOT maneuverBurnInterrupted()) {
        mLogError("Checkout held. Check Trajectories 2.2+, crew, pod, orbit, maneuver and engine.").
        RETURN FALSE.
    }
    IF stateGet("mission_id","") = "kerbin_tundra_north" { RETURN _checkoutLowerOrbit(). }
    IF DEPART_AP-SHAPE_ALT_TOL < CHECKOUT_MIN_ALT { RETURN FALSE. }
    LOCAL rp IS SHIP:BODY:RADIUS+SHIP:PERIAPSIS.
    LOCAL mu IS SHIP:BODY:MU.
    LOCAL vNow IS SQRT(mu*(2/rp-1/SHIP:ORBIT:SEMIMAJORAXIS)).
    LOCAL vHigh IS SQRT(mu*(2/rp-2/(rp+SHIP:BODY:RADIUS+DEPART_AP))).
    LOCAL need IS ABS(vHigh-vNow)+SHAPE_RESERVE_DV.
    LOCAL available IS STAGE:DELTAV:VACUUM.
    mLogSummary("STATS checkout outbound activeDv="+ROUND(available,1)+" required="+ROUND(need,1)).
    IF NOT (available >= need AND available < 1e30) {
        mLogError("Checkout held. Insufficient active-stage fuel for orbit changes and KSC reserve.").
        RETURN FALSE.
    }
    RETURN TRUE.
}

LOCAL FUNCTION _checkoutCoastSafe {
    RETURN _checkoutCrew() AND sampleIdle() AND NOT phaseShouldYield
        AND SHIP:STATUS = "ORBITING" AND NOT SHIP:ORBIT:HASNEXTPATCH
        AND SHIP:PERIAPSIS > SHIP:BODY:ATM:HEIGHT AND SHIP:APOAPSIS >= CHECKOUT_MIN_ALT.
}

GLOBAL FUNCTION phaseAltitudeCheck {
    IF stateGet("mission_id","") = "kerbin_tundra_north" AND NOT shapeConverged(shapeTargets()) {
        mLogError("Tundra orbit not verified. Return to SHAPE before leaving orbit.").
        yieldToPrompt(). RETURN.
    }
    IF NOT _checkoutCoastSafe() {
        mLogError("Altitude check needs the crew in a safe Kerbin orbit reaching "+CHECKOUT_MIN_ALT+" m.").
        yieldToPrompt(). RETURN.
    }
    IF SHIP:ALTITUDE < CHECKOUT_MIN_ALT {
        LOCAL wake IS TIME:SECONDS+ETA:APOAPSIS.
        LOCAL alarm IS kacEnsureAlarm("Crewed checkout apoapsis",wake,"Verify altitude before direct KSC return").
        LOCAL flow IS enterSolarCoast("Crewed altitude checkout",TRUE,TRUE,wake).
        waitUntilOrSOI(SHIP:BODY,wake,5,alarm,flow,TRUE,TRUE).
        IF alarm <> "" { DELETEALARM(alarm). }
    }
    // A predicted apoapsis or an elapsed alarm is never proof of altitude.
    IF NOT _checkoutCoastSafe() OR NOT (SHIP:ALTITUDE >= CHECKOUT_MIN_ALT) {
        mLogError("Crewed altitude unconfirmed. Remain in orbit and reboot to retry.").
        yieldToPrompt(). RETURN.
    }
    stateSet("checkout_crossing",stateGetNum("launch_time",0)).
    mLogSummary("STATS checkout reached altitude="+ROUND(SHIP:ALTITUDE)+" crew="+stateGet("checkout_crew","")).
    nextPhase(xferSeq).
}

GLOBAL FUNCTION checkoutReturnReady {
    RETURN _checkoutReached() AND sampleOnionReady(FALSE)
        AND (stateGet("mission_id","") = "kerbin_tundra_north" OR SHIP:APOAPSIS >= CHECKOUT_MIN_ALT)
        AND ABS(SHIP:APOAPSIS-DEPART_AP) <= SHAPE_ALT_TOL AND ABS(SHIP:PERIAPSIS-DEPART_PE) <= SHAPE_ALT_TOL.
}

LOCAL FUNCTION _checkoutCanRelease {
    LOCAL plan IS stateGet("atmo_deorbit_plan",LEXICON()).
    RETURN _checkoutReached() AND sampleIdle() AND NOT phaseShouldYield AND sampleOnionReady(FALSE)
        AND stateGet("phase","") = "DESCENT" AND plan:HASKEY("phase") AND plan["phase"] = "KSC_DEORBIT"
        AND plan:HASKEY("mission") AND plan["mission"] = stateGet("mission_id","")
        AND plan:HASKEY("launch") AND plan["launch"] = stateGetNum("launch_time",0)
        AND SHIP:PERIAPSIS < SHIP:BODY:ATM:HEIGHT AND SHIP:ALTITUDE > SHIP:BODY:ATM:HEIGHT
        AND SHIP:ORBIT:ECCENTRICITY < 1 AND NOT SHIP:ORBIT:HASNEXTPATCH.
}

// Keep the power and communications hardware until five minutes before
// atmospheric interface. A late reboot must not wait through entry.
GLOBAL FUNCTION checkoutEntryCoast {
    IF NOT _checkoutCanRelease() { RETURN. }
    LOCAL remaining IS aerobrakeApEntryEta(SHIP:BODY:ATM:HEIGHT).
    IF remaining > 330 {
        scienceEntryWait(TIME:SECONDS+remaining-300,"Checkout separation").
    }
}

GLOBAL FUNCTION checkoutRelease {
    IF NOT _checkoutCrew() OR NOT SHIP:ROOTPART:ISTYPE("Separator") { RETURN FALSE. }
    IF SHIP:ROOTPART:ISDECOUPLED { RETURN TRUE. }
    LOCAL flight IS stateGetNum("launch_time",0).
    IF stateGetNum("checkout_release",-1) = flight OR NOT _checkoutCanRelease() { RETURN FALSE. }
    SET SAS TO FALSE.
    LOCAL aim IS _sampleSideAim().
    LOCK STEERING TO aim.
    LOCAL timeout IS TIME:SECONDS+30.
    UNTIL VANG(SHIP:FACING:FOREVECTOR,aim) < 5 OR TIME:SECONDS >= timeout OR ABORT {
        WAIT 0.1.
    }
    UNLOCK STEERING.
    IF NOT _checkoutCanRelease() OR VANG(SHIP:FACING:FOREVECTOR,aim) >= 5 {
        SET SAS TO TRUE.
        RETURN FALSE.
    }
    stateSet("checkout_release",flight).
    IF NOT _checkoutCanRelease() { RETURN FALSE. }
    SHIP:ROOTPART:GETMODULE("ModuleAnchoredDecoupler"):DOEVENT("Decouple").
    SET timeout TO TIME:SECONDS+3.
    UNTIL SHIP:ROOTPART:ISDECOUPLED OR TIME:SECONDS >= timeout { WAIT 0.1. }
    LOCAL released IS _checkoutCrew() AND SHIP:ROOTPART:ISDECOUPLED.
    mLogSummary("STATS checkout separated="+released+" altitude="+ROUND(SHIP:ALTITUDE)).
    RETURN released.
}
