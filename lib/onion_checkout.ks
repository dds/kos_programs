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

LOCAL FUNCTION _checkoutOrbitReady {
    RETURN _checkoutCrew() AND sampleOnionReady(FALSE) AND sampleControlsIdle()
        AND ADDONS:TR:AVAILABLE AND ADDONS:TR:ISVERTWOTWO
        AND SHIP:STATUS = "ORBITING" AND NOT SHIP:ORBIT:HASNEXTPATCH
        AND SHIP:PERIAPSIS > SHIP:BODY:ATM:HEIGHT AND SHIP:AVAILABLETHRUST > 0.
}

// The shape ledger was charged before the executor entered solar coast.
// Only reuse a single, never-started apsis burn for this exact flight.
LOCAL FUNCTION _checkoutScheduled {
    PARAMETER nd.
    IF NOT HASNODE OR ALLNODES:LENGTH <> 1 OR NEXTNODE <> nd OR phaseShouldYield
            OR stateGet("phase","") <> "DEPARTURE_SHAPE"
            OR stateGet("burn_phase","") <> "DEPARTURE_SHAPE"
            OR stateGet("burn_pending","") <> "true" OR stateGet("burn_started","") <> "false"
            OR stateGet("burn_status","") <> "" OR stateGet("burn_body","") <> "Kerbin"
            OR stateGet("burn_mission_id","") <> stateGet("mission_id","")
            OR stateGetNum("burn_launch_time",-1) <> stateGetNum("launch_time",0)
            OR stateGet("shape_budget_id","") <> "Kerbin:"+stateGetNum("launch_time",0) { RETURN FALSE. }
    LOCAL cost IS nd:DELTAV:MAG.
    LOCAL spent IS stateGetNum("shape_budget_spent",-1).
    LOCAL available IS STAGE:DELTAV:VACUUM.
    IF NOT (ABS(nd:TIME-stateGetNum("burn_node_time",-1)) < 0.5
            AND ABS(cost-stateGetNum("burn_dv",-1)) < 0.001
            AND cost > 0 AND cost >= SHAPE_MIN_BURN_DV AND cost < 1e30
            AND spent+0.001 >= cost AND spent < 1e30
            AND (SHAPE_DV_CAP < 0 OR cost <= SHAPE_DV_CAP)
            AND (SHAPE_TOTAL_DV_CAP < 0 OR spent <= SHAPE_TOTAL_DV_CAP)
            AND available >= cost+SHAPE_RESERVE_DV AND available < 1e30) { RETURN FALSE. }
    LOCAL stamp IS stateGet("burn_checkout_node",LIST()).
    IF stamp:LENGTH = 0 {
        // Older saves recorded time and magnitude only. Require a tangent burn.
        IF NOT (ABS(nd:NORMAL) < 0.001 AND ABS(nd:RADIALOUT) < 0.001) { RETURN FALSE. }
    } ELSE IF NOT (stamp:LENGTH = 4 AND ABS(nd:TIME-stamp[0]) < 0.001
            AND ABS(nd:RADIALOUT-stamp[1]) < 0.001 AND ABS(nd:NORMAL-stamp[2]) < 0.001
            AND ABS(nd:PROGRADE-stamp[3]) < 0.001) { RETURN FALSE. }
    LOCAL path_ IS nd:ORBIT.
    IF path_:BODY <> SHIP:BODY OR path_:HASNEXTPATCH
            OR NOT (path_:ECCENTRICITY >= 0 AND path_:ECCENTRICITY < 1
                AND path_:PERIAPSIS >= shapePeFloor() AND path_:APOAPSIS >= path_:PERIAPSIS
                AND path_:APOAPSIS+SHIP:BODY:RADIUS < SHIP:BODY:SOIRADIUS) { RETURN FALSE. }
    LOCAL apOk IS ABS(path_:APOAPSIS-DEPART_AP) <= SHAPE_ALT_TOL.
    LOCAL peOk IS ABS(path_:PERIAPSIS-DEPART_PE) <= SHAPE_ALT_TOL.
    RETURN (peOk AND ABS(SHIP:PERIAPSIS-DEPART_PE) > SHAPE_ALT_TOL
            AND nd:PROGRADE*(DEPART_PE-SHIP:PERIAPSIS) > 0
            AND (apOk OR ABS(path_:APOAPSIS-SHIP:APOAPSIS) <= SHAPE_ALT_TOL))
        OR (apOk AND ABS(SHIP:APOAPSIS-DEPART_AP) > SHAPE_ALT_TOL
            AND nd:PROGRADE*(DEPART_AP-SHIP:APOAPSIS) > 0
            AND (peOk OR ABS(path_:PERIAPSIS-SHIP:PERIAPSIS) <= SHAPE_ALT_TOL)).
}

LOCAL FUNCTION _checkoutIgnition {
    PARAMETER nd.
    RETURN _checkoutOrbitReady() AND _checkoutScheduled(nd)
        AND (stateGet("mission_id","") <> "kerbin_tundra_north" OR _checkoutReached()).
}

GLOBAL FUNCTION checkoutResumeShape {
    LOCAL startUt IS stateGetNum("burn_start_time",-1).
    IF NOT HASNODE OR NOT (startUt >= TIME:SECONDS+60 AND startUt <= NEXTNODE:TIME)
            OR NOT _checkoutIgnition(NEXTNODE) {
        mLogError("DEPARTURE_SHAPE: check saved node, budget and 60s ignition lead. Maneuver retained.").
        RETURN FALSE.
    }
    mLogSummary("STATS departure_shape resume status=scheduled-unflown dv="+NEXTNODE:DELTAV:MAG
        +" spent="+stateGetNum("shape_budget_spent",0)).
    RETURN executeManeuver(0,_checkoutIgnition@,TRUE).
}

GLOBAL FUNCTION checkoutShapeReady {
    IF NOT _checkoutOrbitReady() {
        mLogError("Checkout held. Check Trajectories 2.2+, crew, pod, orbit, controls and engine.").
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

// The same bound KSC plan owns preparation in space and release in air.
// Check the expensive part tree only on handoff, turn and actual release.
LOCAL FUNCTION _checkoutEntryOwned {
    LOCAL plan IS stateGet("atmo_deorbit_plan",LEXICON()).
    RETURN _checkoutReached() AND sampleIdle() AND NOT phaseShouldYield
        AND stateGet("phase","") = "DESCENT" AND plan:HASKEY("phase") AND plan["phase"] = "KSC_DEORBIT"
        AND plan:HASKEY("mission") AND plan["mission"] = stateGet("mission_id","")
        AND plan:HASKEY("launch") AND plan["launch"] = stateGetNum("launch_time",0)
        AND SHIP:PERIAPSIS < SHIP:BODY:ATM:HEIGHT AND SHIP:ALTITUDE >= 35000
        AND SHIP:ORBIT:ECCENTRICITY < 1 AND NOT SHIP:ORBIT:HASNEXTPATCH.
}

// The five-minute alarm starts stow and retrograde alignment only.
GLOBAL FUNCTION checkoutEntryCoast {
    IF NOT _checkoutEntryOwned() OR SHIP:ALTITUDE <= SHIP:BODY:ATM:HEIGHT
            OR NOT sampleOnionReady(FALSE) { RETURN. }
    LOCAL remaining IS aerobrakeApEntryEta(SHIP:BODY:ATM:HEIGHT).
    IF remaining > 330 {
        scienceEntryWait(TIME:SECONDS+remaining-300,"Checkout entry preparation").
    }
}

LOCAL FUNCTION _checkoutCanRelease {
    PARAMETER gate, turning.
    RETURN SHIP:ALTITUDE <= gate AND _checkoutEntryOwned()
        AND sampleOnionReady(FALSE) AND capsuleReleaseAttitude(turning).
}

LOCAL FUNCTION _checkoutSeparate {
    PARAMETER gate, turning.
    LOCAL flight IS stateGetNum("launch_time",0).
    // A late boot can arrive at the gate while still acquiring retrograde.
    // Keep the chosen altitude fixed and allow a short alignment recovery.
    IF NOT capsuleReleaseAttitude(turning) {
        LOCK STEERING TO SHIP:SRFRETROGRADE.
        SET turning TO FALSE.
        LOCAL untilUt IS TIME:SECONDS+3.
        UNTIL capsuleReleaseAttitude() OR TIME:SECONDS >= untilUt OR NOT _checkoutEntryOwned() {
            WAIT 0.1.
        }
    }
    IF stateGetNum("checkout_release",-1) = flight OR NOT _checkoutCanRelease(gate,turning)
            OR NOT thrustCutoffOk() { RETURN FALSE. }
    stateSet("checkout_release",flight).
    IF NOT _checkoutCanRelease(gate,turning) { RETURN FALSE. }
    LOCAL height IS SHIP:ALTITUDE.
    LOCAL speed IS SHIP:AIRSPEED.
    LOCAL offset IS VANG(SHIP:FACING:FOREVECTOR,SHIP:SRFRETROGRADE:FOREVECTOR).
    capsuleFire(SHIP:ROOTPART).
    LOCK STEERING TO SHIP:SRFRETROGRADE.
    LOCAL timeout IS TIME:SECONDS+3.
    UNTIL SHIP:ROOTPART:ISDECOUPLED OR TIME:SECONDS >= timeout { WAIT 0.1. }
    LOCAL released IS _checkoutCrew() AND SHIP:ROOTPART:ISDECOUPLED.
    mLogSummary("STATS checkout separated="+released+" altitude="+ROUND(height)
        +" gate="+gate+" airspeed="+ROUND(speed,1)+" offsetDeg="+ROUND(offset,1)).
    RETURN released.
}

LOCAL FUNCTION _checkoutAwaitRelease {
    LOCAL nominal IS 50500.
    LOCAL decisionAlt IS capsuleDecisionAltitude(nominal).
    LOCAL latched IS 0.
    LOCAL turning IS FALSE.
    UNTIL SHIP:ALTITUDE < 35000 OR SHIP:VERTICALSPEED >= 0 OR NOT sampleIdle() OR phaseShouldYield {
        IF SHIP:ALTITUDE <= decisionAlt+3500 {
            LOCAL gate IS capsuleReleaseGate(nominal,latched).
            IF latched = 0 AND SHIP:ALTITUDE <= decisionAlt { SET latched TO gate. }
            IF latched > 0 AND SHIP:ALTITUDE <= gate {
                RETURN _checkoutSeparate(gate,turning).
            }
            IF NOT capsuleTurnDue(gate) OR NOT capsuleReleaseAttitude(turning) {
                IF turning { LOCK STEERING TO SHIP:SRFRETROGRADE. SET turning TO FALSE. }
            } ELSE IF NOT turning {
                IF NOT _checkoutEntryOwned() OR NOT sampleOnionReady(FALSE) OR NOT thrustCutoffOk() {
                    RETURN FALSE.
                }
                LOCK STEERING TO _sampleSideAim().
                SET turning TO TRUE.
            }
        }
        WAIT 0.1.
    }
    RETURN FALSE.
}

GLOBAL FUNCTION checkoutRelease {
    IF NOT _checkoutCrew() OR NOT SHIP:ROOTPART:ISTYPE("Separator") { RETURN FALSE. }
    IF SHIP:ROOTPART:ISDECOUPLED { RETURN TRUE. }
    IF stateGetNum("checkout_release",-1) = stateGetNum("launch_time",0)
            OR NOT _checkoutEntryOwned() OR NOT sampleOnionReady(FALSE) { RETURN FALSE. }
    SET SAS TO FALSE.
    LOCK STEERING TO SHIP:SRFRETROGRADE.
    UNTIL SHIP:ALTITUDE <= SHIP:BODY:ATM:HEIGHT {
        IF NOT sampleIdle() OR phaseShouldYield OR SHIP:PERIAPSIS >= SHIP:BODY:ATM:HEIGHT {
            UNLOCK STEERING. RETURN FALSE.
        }
        WAIT 0.2.
    }
    mLogSummary("STATS checkout entry altitude="+ROUND(SHIP:ALTITUDE)
        +" orbital="+ROUND(SHIP:VELOCITY:ORBIT:MAG,1)+" surface="+ROUND(SHIP:VELOCITY:SURFACE:MAG,1)).
    IF _checkoutAwaitRelease() { RETURN TRUE. }
    UNLOCK STEERING.
    RETURN FALSE.
}
