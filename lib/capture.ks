// ============================================================
// capture.ks  —  Coast + capture phases  (0:/lib/capture.ks)
//
// phaseCoast   — coast to target SOI
// phaseCapture — capture into elliptical orbit at target
// ============================================================

@LAZYGLOBAL OFF.

LOCAL MAX_RETRIES IS 5.

LOCAL FUNCTION _transferArrivalUt {
    PARAMETER targetBody.

    IF SHIP:BODY = targetBody { RETURN TIME:SECONDS. }
    LOCAL arrivalUt IS 0.
    LOCAL p IS SHIP:ORBIT.
    UNTIL NOT p:HASNEXTPATCH {
        LOCAL transitionEta IS p:NEXTPATCHETA.
        SET p TO p:NEXTPATCH.
        IF p:BODY = targetBody {
            SET arrivalUt TO TIME:SECONDS + transitionEta.
            stateSet("xing_arrival_ut", arrivalUt).
            stateSet("xing_arrival_target", targetBody:NAME).
            RETURN arrivalUt.
        }
    }
    // Prefer the live unburned patch above to an old departure estimate.
    SET arrivalUt TO stateGetNum("xing_arrival_ut", 0).
    IF arrivalUt > TIME:SECONDS AND stateGet("xing_arrival_target", "") = targetBody:NAME {
        RETURN arrivalUt.
    }
    RETURN 0.
}

GLOBAL FUNCTION phaseCoast {
    LOCAL target IS missionTargetBody().
    enterSolarCoast("COAST").
    mLog("Coasting to " + target:NAME + " SOI.").
    waitForSOI(target).
    orbitSummary().
    nextPhase(xferSeq).
}

GLOBAL FUNCTION phaseCoast1Half {
    LOCAL target IS missionTargetBody().
    midcourseClearReviewAlarm().
    LOCAL tArrival IS _transferArrivalUt(target).
    IF tArrival <= TIME:SECONDS {
        mLogWarn("COAST_1HALF: no future arrival timestamp; continuing to refinement.").
        nextPhase(xferSeq).
        RETURN.
    }

    ensureSoiAlarm(target,tArrival,"Auto-created before midcourse coast.").
    LOCAL tStart IS TIME:SECONDS.
    LOCAL tMidpoint IS midcourseRefineUt(tStart, tArrival).
    IF tMidpoint <= TIME:SECONDS {
        mLog("COAST_1HALF: refinement checkpoint due; handing forward now.").
        nextPhase(xferSeq).
        RETURN.
    }

    mLog("Coasting to mid-course refinement at T+"
        + ROUND(tMidpoint - TIME:SECONDS, 0) + "s.").
    LOCAL alarmId IS kacEnsureAlarm("Midcourse refine: " + target:NAME,
        tMidpoint,
        "Auto-created by COAST_1HALF").
    mLog("STATS midcourse wake refineUt=" + tMidpoint + " arrivalUt=" + tArrival
        + " alarm=" + alarmId + " automaticResume=True").
    LOCAL solarRef IS enterSolarCoast("COAST_1HALF", TRUE, TRUE, tMidpoint).
    waitUntilOrSOI(target, tMidpoint, 10, alarmId, solarRef).
    IF alarmId <> "" { DELETEALARM(alarmId). }
    IF ABORT { RETURN. }

    IF SHIP:BODY = target {
        mLog("COAST_1HALF: entered " + target:NAME
            + " SOI before midpoint; handing forward.").
    }
    nextPhase(xferSeq).
}

GLOBAL FUNCTION phaseCoast2Half {
    midcourseClearReviewAlarm().
    LOCAL target IS missionTargetBody().

    IF SHIP:BODY = target {
        mLog("COAST_2HALF: already inside " + target:NAME + " SOI.").
        orbitSummary().
        nextPhase(xferSeq).
        RETURN.
    }

    LOCAL tArrival IS _transferArrivalUt(target).
    IF tArrival <= TIME:SECONDS {
        mLog("COAST_2HALF: arrival time is due; waiting for "
            + target:NAME + " SOI.").
        waitForSOI(target).
        orbitSummary().
        nextPhase(xferSeq).
        RETURN.
    }

    LOCAL soiBuffer IS SOI_BUFFER_TIME.
    LOCAL soiAlarmId IS ensureSoiAlarm(target, tArrival,
        "Auto-created by COAST_2HALF").
    LOCAL coastUntil IS MAX(TIME:SECONDS, tArrival - soiBuffer).
    LOCAL wake IS midcourseCruiseWake(target,tArrival,coastUntil).
    IF wake > 0 {
        IF HASNODE OR maneuverBurnInterrupted() OR ABORT {
            mLogError("Cruise refinement blocked by maneuver or Abort."). yieldToPrompt(). RETURN.
        }
        LOCAL schedule IS stateGet("midcourse_cruise",LEXICON()):COPY.
        IF wake > TIME:SECONDS {
            SET schedule["due"] TO wake.
            stateSet("midcourse_cruise",schedule).
            LOCAL checkAlarm IS kacEnsureAlarm("Arrival check: "+target:NAME,wake,
                "Recheck the live encounter before SOI entry.").
            mLogSummary("STATS midcourse cruise target="+target:NAME+" wakeUt="+wake+" arrivalUt="+tArrival).
            LOCAL aim IS enterSolarCoast("Arrival check",TRUE,TRUE,wake).
            waitUntilOrSOI(target,wake,10,checkAlarm,aim).
            IF checkAlarm <> "" AND ADDONS:KAC:AVAILABLE { DELETEALARM(checkAlarm). }
            SET WARP TO 0.
            WAIT UNTIL KUNIVERSE:TIMEWARP:ISSETTLED.
        }
        IF ABORT OR HASNODE OR maneuverBurnInterrupted() { yieldToPrompt(). RETURN. }
        IF SHIP:BODY <> target AND TIME:SECONDS >= wake {
            stateSet("phase","REFINE_BPLANE").
            SET schedule TO schedule:COPY.
            SET schedule["due"] TO 0.
            stateSet("midcourse_cruise",schedule).
            RETURN.
        }
    }
    mLog("Coasting toward " + target:NAME + " SOI boundary; buffer="
        + ROUND(soiBuffer, 0) + "s.").
    LOCAL solarRef IS enterSolarCoast("COAST_2HALF", FALSE, FALSE).
    waitUntilOrSOI(target, coastUntil, 10, soiAlarmId, solarRef, FALSE).
    IF ABORT { RETURN. }

    IF SHIP:BODY = target AND soiAlarmId <> "" {
        DELETEALARM(soiAlarmId).
        FOR key IN LIST("soi_alarm_id", "soi_alarm_target", "soi_alarm_ut") {
            stateRemove(key).
        }
    }
    IF SHIP:BODY <> target {
        mLog("COAST_2HALF: reached SOI buffer; waiting for "
            + target:NAME + " SOI.").
        waitForSOI(target).
    }

    orbitSummary().
    nextPhase(xferSeq).
}

LOCAL FUNCTION _captureContinueFlyby {
    PARAMETER target.
    IF CAPTURE_OPTIONAL_FLYBY <= 0 OR ABORT OR WARP <> 0 OR HASNODE
            OR maneuverBurnInterrupted() OR SHIP <> KUNIVERSE:ACTIVEVESSEL
            OR SHIP:BODY <> target OR target:ATM:EXISTS
            OR NOT (SHIP:THRUST <= 0.001 AND SHIP:CONTROL:MAINTHROTTLE <= 0
                AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0)
            OR NOT (SHIP:ORBIT:ECCENTRICITY >= 1 AND SHIP:ORBIT:ECCENTRICITY < 1e30
                AND SHIP:PERIAPSIS >= MAX(1,CAPTURE_MIN_PE)
                AND CAPTURE_MAX_PE >= SHIP:PERIAPSIS
                AND ETA:PERIAPSIS > 0 AND ETA:PERIAPSIS < 1e30) { RETURN FALSE. }
    IF SHIP:ORBIT:HASNEXTPATCH {
        IF NOT (ETA:PERIAPSIS < SHIP:ORBIT:NEXTPATCHETA) { RETURN FALSE. }
    }
    LOCAL i IS 0.
    UNTIL i+1 >= xferSeq:LENGTH {
        IF xferSeq[i] = stateGet("phase","") AND xferSeq[i+1] = "FLYBY" {
            mLogWarn("STATS capture decision=flyby reason=capture-budget noBurn=True").
            PRINT "Capture exceeds the fuel budget; continuing the planned science flyby.".
            nextPhase(xferSeq).
            RETURN TRUE.
        }
        SET i TO i+1.
    }
    RETURN FALSE.
}

LOCAL FUNCTION _captureRecoverResidual {
    PARAMETER target.
    IF SHIP:BODY <> target OR (CAPTURE_RESERVE_DV >= 0
            AND NOT (SHIP:DELTAV:VACUUM >= CAPTURE_RESERVE_DV)) { RETURN FALSE. }
    LOCAL floorAlt IS MAX(1,CAPTURE_MIN_PE).
    IF target:ATM:EXISTS { SET floorAlt TO MAX(floorAlt,target:ATM:HEIGHT+10000). }
    RETURN orbitBurnRecover("CAPTURE",floorAlt,CAPTURE_MAX_PE).
}

// A connected/offline reboot during the scheduled coast must reuse our
// never-ignited capture. A visible node alone is not authority to execute.
LOCAL FUNCTION _captureUnflownNode {
    PARAMETER target.
    IF NOT HASNODE OR stateGet("phase","") <> "CAPTURE"
            OR stateGet("burn_pending","false") <> "true"
            OR stateGet("burn_started","") <> "false"
            OR stateGet("burn_phase","") <> "CAPTURE"
            OR stateGet("burn_body","") <> target:NAME
            OR stateGet("mission_id","") = ""
            OR stateGet("burn_mission_id","") <> stateGet("mission_id","") { RETURN FALSE. }
    IF stateGetNum("burn_launch_time",-1) <> stateGetNum("launch_time",0)
            OR ABORT OR WARP <> 0 OR SHIP <> KUNIVERSE:ACTIVEVESSEL OR SHIP:BODY <> target
            OR ALLNODES:LENGTH <> 1
            OR NOT (SHIP:THRUST >= 0 AND SHIP:THRUST <= 0.001
                AND SHIP:CONTROL:MAINTHROTTLE <= 0 AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0)
            OR NOT (ETA:PERIAPSIS > 0 AND ETA:PERIAPSIS < 1e30) { RETURN FALSE. }
    IF NOT (SHIP:ORBIT:ECCENTRICITY >= 1 AND SHIP:ORBIT:ECCENTRICITY < 1e30)
            AND NOT _captureTemporaryInbound(target) { RETURN FALSE. }
    LOCAL nd IS NEXTNODE.
    LOCAL dv IS nd:DELTAV:MAG.
    LOCAL savedDv IS stateGetNum("burn_dv",-1).
    IF NOT (savedDv > 0 AND savedDv < 1e30 AND dv > 0 AND dv < 1e30
            AND nd:ETA >= 60 AND ABS(nd:TIME-stateGetNum("burn_node_time",-1)) < 0.5
            AND ABS(nd:TIME-TIME:SECONDS-ETA:PERIAPSIS) <= 60
            AND ABS(dv-savedDv) <= MAX(0.05,savedDv*0.001)
            AND nd:PROGRADE < 0 AND ABS(nd:NORMAL) <= MAX(0.01,dv*0.001)
            AND ABS(nd:RADIALOUT) <= MAX(0.01,dv*0.001)) { RETURN FALSE. }
    LOCAL floorAlt IS MAX(1,CAPTURE_MIN_PE).
    IF target:ATM:EXISTS { SET floorAlt TO MAX(floorAlt,target:ATM:HEIGHT+10000). }
    LOCAL wantAp IS MAX(35000,SHIP:PERIAPSIS).
    IF TARGET_AP >= 0 { SET wantAp TO MAX(TARGET_AP,SHIP:PERIAPSIS). }
    LOCAL obt_ IS nd:ORBIT.
    // Old surveyor coasts planned a 70 km capture while still at Duna.
    // Honor that one authenticated node. SHAPE still targets 70 x 90 km.
    IF target:NAME = "Ike" AND stateGet("mission_id","") = "ike_orbital_surveyor_ops"
            AND TARGET_AP = 90000 AND CAPTURE_MIN_PE = 68000 AND CAPTURE_MAX_PE = 72000
            AND ABS(obt_:APOAPSIS-MAX(70000,SHIP:PERIAPSIS)) <= 1000 {
        SET wantAp TO MAX(70000,SHIP:PERIAPSIS).
    }
    IF obt_:HASNEXTPATCH OR NOT (ABS(obt_:APOAPSIS-wantAp) <= MAX(1000,wantAp*0.01)) {
        mLogError("STATS capture resume rejected=parking-orbit onwardEncounter="+obt_:HASNEXTPATCH
            +" plannedApKm="+ROUND(obt_:APOAPSIS/1000,1)+" targetApKm="+ROUND(wantAp/1000,1)).
        IF target:NAME = "Duna" AND xferSeq:CONTAINS("IKE_SETUP") AND ABS(obt_:APOAPSIS-2880000) < 3000 {
            PRINT "Old Duna capture. Run RUNPATH("+CHAR(34)+"0:/cmd/ikeparking.ks"+CHAR(34)+").".
        }
        RETURN FALSE.
    }
    LOCAL cosPlane IS COS(SHIP:ORBIT:INCLINATION)*COS(obt_:INCLINATION)
        + SIN(SHIP:ORBIT:INCLINATION)*SIN(obt_:INCLINATION)*COS(SHIP:ORBIT:LAN-obt_:LAN).
    RETURN obt_:BODY = target
        AND obt_:ECCENTRICITY >= 0 AND obt_:ECCENTRICITY < 1
        AND SHIP:PERIAPSIS >= floorAlt AND obt_:PERIAPSIS >= floorAlt
        AND (CAPTURE_MAX_PE < 0 OR (SHIP:PERIAPSIS <= CAPTURE_MAX_PE AND obt_:PERIAPSIS <= CAPTURE_MAX_PE))
        AND obt_:APOAPSIS >= obt_:PERIAPSIS AND obt_:APOAPSIS+target:RADIUS < target:SOIRADIUS
        AND cosPlane >= COS(0.1)
        AND SHIP:DELTAV:VACUUM >= dv+MAX(0,CAPTURE_RESERVE_DV) AND SHIP:DELTAV:VACUUM < 1e30.
}

LOCAL FUNCTION _captureTemporaryInbound {
    PARAMETER target.
    RETURN captureTemporaryEllipse(SHIP:ORBIT,target) AND SHIP:VERTICALSPEED < 0
        AND ETA:PERIAPSIS > 0 AND ETA:PERIAPSIS < SHIP:ORBIT:NEXTPATCHETA.
}

// IKE_SETUP needs a stable parking ellipse. The first patch alone can
// look bound even when the ensuing flyby ejects the probe from Duna.
LOCAL FUNCTION _ikeParkingClear {
    PARAMETER nd.
    IF NOT HASNODE OR ALLNODES:LENGTH <> 1 OR NEXTNODE <> nd OR ABORT
            OR SHIP <> KUNIVERSE:ACTIVEVESSEL OR SHIP:BODY:NAME <> "Duna" { RETURN FALSE. }
    LOCAL path_ IS nd:ORBIT.
    RETURN path_:BODY = SHIP:BODY AND NOT path_:HASNEXTPATCH
        AND path_:ECCENTRICITY >= 0 AND path_:ECCENTRICITY < 1
        AND capturePeriapsisOk(path_:PERIAPSIS) AND path_:PERIAPSIS > SHIP:BODY:ATM:HEIGHT
        AND ABS(path_:APOAPSIS-TARGET_AP) <= MAX(1000,TARGET_AP*0.01).
}

GLOBAL FUNCTION phaseCapture {
    midcourseClearReviewAlarm().
    LOCAL target IS missionTargetBody().
    IF SHIP:BODY <> target {
        mLogError("CAPTURE: vessel is not inside " + target:NAME + " SOI.").
        RETURN.
    }
    IF target:NAME = "Duna" {
        LOCAL proposal IS stateGet("assist_mcc_preview",LEXICON()).
        IF proposal:HASKEY("status") AND proposal["status"] <> "done" {
            LOCAL loaded IS FALSE.
            IF DEFINED DUNA_HAS_ARRIVAL_MENU { SET loaded TO TRUE. }
            IF NOT loaded OR HASNODE OR maneuverBurnInterrupted() OR stateGet("duna_trial",LEXICON()):LENGTH > 0 {
                yieldToPrompt("Pending assist review. Inspect the retained maneuver and approval before capture."). RETURN.
            }
        }
    }
    IF target:NAME = "Duna" AND stateGet("duna_trial",LEXICON()):HASKEY("step") {
        IF DEFINED DUNA_HAS_TRIAL { dunaTrialHandle(). }
        ELSE { mLogError("Duna pass pending but controller unavailable. Review before capture."). yieldToPrompt(). }
        RETURN.
    }
    LOCAL success IS _captureRecoverResidual(target).
    LOCAL scheduled IS FALSE.
    IF NOT success AND HASNODE { SET scheduled TO _captureUnflownNode(target). }
    IF NOT success AND NOT scheduled AND (HASNODE OR maneuverBurnInterrupted()) {
        mLogError("CAPTURE: maneuver retained. Check burnreport, orbit and controls before retrying at 1x.").
        yieldToPrompt(). RETURN.
    }
    IF NOT success AND NOT scheduled {
        IF DEFINED DUNA_HAS_PASS_PREVIEW { dunaPassReview("capture-soi",0). }
        IF DEFINED DUNA_HAS_ARRIVAL_MENU {
            IF NOT dunaArrivalReview(target) { RETURN. }
        }
        WAIT 2.
        mLog("Planning capture into elliptical orbit at " + target:NAME + ".").
    }
    mLog("STATS capture phase setup target=" + target:NAME
        + " PeKm=" + ROUND(SHIP:PERIAPSIS/1000,1)
        + " ApKm=" + ROUND(SHIP:APOAPSIS/1000,1)
        + " inc=" + ROUND(SHIP:ORBIT:INCLINATION,1)).

    LOCAL retries IS 0.

    UNTIL success {
        // Recheck after the entry/retry waits: a new node, Abort or SOI
        // transition must not authorize another planner/executor call.
        IF ABORT OR SHIP:BODY <> target OR (HASNODE AND NOT scheduled) OR maneuverBurnInterrupted()
                OR NOT (SHIP:THRUST <= 0.001 AND SHIP:CONTROL:MAINTHROTTLE <= 0
                    AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0) {
            mLogError("CAPTURE: context changed; existing maneuver retained, no replacement burn.").
            yieldToPrompt(). RETURN.
        }
        IF CAPTURE_ACCEPT_BOUND <> 0 AND SHIP:ORBIT:ECCENTRICITY < 1
                AND SHIP:PERIAPSIS > MAX(0, CAPTURE_MIN_PE)
                AND SHIP:APOAPSIS < target:SOIRADIUS {
            mLog("STATS capture result=already-bound; preserving recovered orbit").
            SET success TO TRUE. BREAK.
        }
        IF (CAPTURE_MIN_PE >= 0 AND SHIP:PERIAPSIS < CAPTURE_MIN_PE)
                OR (CAPTURE_MAX_PE >= 0 AND SHIP:PERIAPSIS > CAPTURE_MAX_PE) {
            mLogWarn("STATS capture decision=hold reason=periapsis-outside-recovery-corridor"
                +" peM="+SHIP:PERIAPSIS+" minM="+CAPTURE_MIN_PE+" maxM="+CAPTURE_MAX_PE).
            yieldToPrompt(). RETURN.
        }

        IF target:NAME = "Ike" AND SHIP:ORBIT:ECCENTRICITY < 1 AND NOT _captureTemporaryInbound(target) {
            mLogError("CAPTURE: verify Ike approach. No inbound temporary ellipse with Pe before exit.").
            yieldToPrompt(). RETURN.
        }
        // 1. Resolve target altitude from config
        LOCAL captureAlt IS MAX(35000, SHIP:PERIAPSIS).
        IF TARGET_AP >= 0 { SET captureAlt TO TARGET_AP. }

        // 2. Delegate math to your existing library function
        LOCAL nd IS 0.
        IF scheduled {
            IF NOT _captureUnflownNode(target) {
                mLogError("CAPTURE: saved node changed during validation; retained without execution.").
                yieldToPrompt(). RETURN.
            }
            SET nd TO NEXTNODE.
            mLog("STATS capture resume status=scheduled-unflown dv="+nd:DELTAV:MAG
                +" eta="+nd:ETA+" plannedPe="+nd:ORBIT:PERIAPSIS+" plannedAp="+nd:ORBIT:APOAPSIS).
        } ELSE {
            SET nd TO planCapture(target, captureAlt).
        }
        IF nd = 0 {
            mLogError("CAPTURE: no safe capture node; holding phase.").
            RETURN.
        }

        IF NOT (nd:DELTAV:MAG >= 0 AND nd:DELTAV:MAG < 1e30
                AND SHIP:DELTAV:VACUUM >= 0 AND SHIP:DELTAV:VACUUM < 1e30) {
            IF NOT scheduled { REMOVE nd. }
            mLogError("CAPTURE: native node exceeds finite available fuel; no burn authorized.").
            yieldToPrompt(). RETURN.
        }
        IF nd:DELTAV:MAG > SHIP:DELTAV:VACUUM {
            IF NOT scheduled {
                REMOVE nd.
                IF _captureContinueFlyby(target) { RETURN. }
            }
            mLogError("CAPTURE: native node exceeds available fuel; no burn authorized.").
            yieldToPrompt(). RETURN.
        }

        IF CAPTURE_RESERVE_DV >= 0 {
            mLog("STATS capture budget dv=" + ROUND(nd:DELTAV:MAG, 2)
                + " remainingDv=" + ROUND(SHIP:DELTAV:VACUUM, 2)
                + " reserveDv=" + CAPTURE_RESERVE_DV).
            IF nd:DELTAV:MAG + CAPTURE_RESERVE_DV > SHIP:DELTAV:VACUUM {
                IF NOT scheduled {
                    REMOVE nd.
                    IF _captureContinueFlyby(target) { RETURN. }
                }
                mLogWarn("STATS capture decision=hold reason=capture-budget").
                yieldToPrompt(). RETURN.
            }
        }

        // 3. Execute with standard retry logic
        IF scheduled AND (NOT _captureUnflownNode(target) OR NEXTNODE <> nd) {
            mLogError("CAPTURE: scheduled node or fuel/context changed; maneuver retained.").
            yieldToPrompt(). RETURN.
        }
        IF target:NAME = "Duna" AND xferSeq:CONTAINS("IKE_SETUP") AND stateGet("vehicle","") = "Espoir" {
            IF NOT _ikeParkingClear(nd) {
                mLogError("CAPTURE: unsafe Duna parking orbit or intervening encounter. Node retained.").
                yieldToPrompt(). RETURN.
            }
            SET success TO executeManeuver(0,_ikeParkingClear@,TRUE).
        } ELSE {
            SET success TO executeManeuver().
        }
        SET scheduled TO FALSE.
        IF NOT success { SET success TO _captureRecoverResidual(target). }
        IF phaseShouldYield OR ABORT { yieldToPrompt(). RETURN. }
        IF success AND (SHIP:ORBIT:ECCENTRICITY >= 1 OR SHIP:PERIAPSIS <= 0
                OR (target:NAME = "Ike" AND (SHIP:ORBIT:HASNEXTPATCH
                    OR SHIP:APOAPSIS+target:RADIUS >= target:SOIRADIUS))) {
            mLogError("CAPTURE: burn ended without a bound orbit above the surface; holding phase.").
            yieldToPrompt(). RETURN.
        }

        IF NOT success {
            IF maneuverBurnInterrupted() OR HASNODE {
                mLogError("CAPTURE: failed maneuver retained; explicit recovery required, no replacement burn.").
                yieldToPrompt(). RETURN.
            }
            SET retries TO retries + 1.
            mLog("Capture missed (attempt " + retries + ") — waiting 10s.").
            IF retries >= MAX_RETRIES {
                mLogError("Capture failed after " + retries + " attempts — halting.").
                RETURN.
            }
            WAIT 10.
        }
    }

    orbitSummary().
    mLog("STATS capture phase result PeKm=" + ROUND(SHIP:PERIAPSIS/1000,1)
        + " ApKm=" + ROUND(SHIP:APOAPSIS/1000,1)
        + " inc=" + ROUND(SHIP:ORBIT:INCLINATION,1)
        + " ecc=" + ROUND(SHIP:ORBIT:ECCENTRICITY,4)).
    mLog("Capture complete. Moving to finalization phase.").
    nextPhase(xferSeq).
}
