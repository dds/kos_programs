// ============================================================
// solar.ks  —  Solar attitude + power readouts  (0:/lib/solar.ks)
//
// orientForSolar measures the best panel attitude and can hold it.
// solar_readout.ks and power.ks also serve phases without solar steering.
// ============================================================

@CLOBBERBUILTINS ON.
@LAZYGLOBAL OFF.

// In-memory only. A manual aim or urgent power recovery can still run.
LOCAL _solarRetryAfter IS 0.

// --- Config defaults owned by this file ---
GLOBAL SOLAR_HOLD_RATIO IS 0.92.
GLOBAL SOLAR_REUSE_RATIO IS 0.90.
GLOBAL SOLAR_HOLD_EC IS 0.75.
GLOBAL SOLAR_AIM_TIMEOUT IS 90.
GLOBAL SOLAR_SEARCH_TIMEOUT IS 300.
GLOBAL SOLAR_AIM_TOLERANCE IS 5.
GLOBAL SOLAR_HOLD_TOLERANCE IS 10.
// Angular velocity is radians/s; configure the settle ceiling in degrees/s.
GLOBAL SOLAR_SETTLE_RATE_DEG IS 0.1.
GLOBAL SOLAR_SETTLE_SECONDS IS 1.
GLOBAL SOLAR_MIN_IPU IS 2000.
GLOBAL SOLAR_REFINE_STEP IS 15.
GLOBAL SOLAR_REFINE_TOLERANCE IS 1.
GLOBAL SOLAR_REFINE_TIMEOUT IS 45.
GLOBAL SOLAR_REFINE_MIN_GAIN IS 0.002.
GLOBAL SOLAR_SEARCH_SKIP_FIRST_BOOT IS 1.
GLOBAL SOLAR_SEARCH_LAUNCH_GUARD IS 300.
GLOBAL SOLAR_SEARCH_KSC_RADIUS IS 10000.
GLOBAL SOLAR_CHARGE_CHECK_DT IS 5.
GLOBAL SOLAR_CHARGE_CHECK_MIN_DELTA IS 0.01.
GLOBAL SOLAR_CHARGE_FULL_EC IS 0.995.

IF DEFINED PHASES_HAS_SOLAR { SET PHASES_HAS_SOLAR TO TRUE. }

// Command-core hibernation is handled by the stock "Hibernate in
// Warp" part toggle (set in the VAB), so this lib no longer pokes it.

// Fix the full attitude for this turn, then follow only the Sun's motion.
// Reading SHIP:FACING inside the lock moves the goal as the craft turns.
LOCAL FUNCTION _solarAim {
    PARAMETER aShip.
    LOCAL facing IS SHIP:FACING.
    LOCAL toSun IS SUN:POSITION.
    LOCAL aim IS LEXICON("SUN", toSun,
        "FACING", ROTATEFROMTO(facing * aShip, toSun) * facing).
    LOCK STEERING TO _solarAimDirection(aim).
    RETURN aim.
}

LOCAL FUNCTION _solarAimDirection {
    PARAMETER aim.
    RETURN ROTATEFROMTO(aim["SUN"], SUN:POSITION) * aim["FACING"].
}

// Four nearby measurements estimate the two tilt components of the peak.
// The cosine estimate proposes a direction; only MEASURED gains can win.
// A completed coarse scan remains usable if this optional refinement stalls.
LOCAL FUNCTION _solarRefine {
    PARAMETER bestAxis.
    PARAMETER bestFlow.
    PARAMETER deadlineUt.
    LOCAL endUt IS MIN(TIME:SECONDS + SOLAR_REFINE_TIMEOUT,
        deadlineUt - SOLAR_AIM_TIMEOUT - 1.5).
    IF SOLAR_REFINE_TIMEOUT <= 0 OR endUt <= TIME:SECONDS + 3 OR ABORT {
        RETURN LIST(bestAxis,bestFlow,SOLAR_AIM_TOLERANCE).
    }
    LOCAL center IS bestAxis.
    LOCAL coarseFlow IS bestFlow.
    LOCAL step IS MAX(1,MIN(30,SOLAR_REFINE_STEP)).
    LOCAL tolerance IS MAX(0.1,MIN(SOLAR_AIM_TOLERANCE,SOLAR_REFINE_TOLERANCE)).
    LOCAL refVec IS V(1,0,0).
    IF ABS(center:X) > 0.9 { SET refVec TO V(0,1,0). }
    LOCAL side IS VCRS(center,refVec):NORMALIZED.
    LOCAL other IS VCRS(center,side):NORMALIZED.
    LOCAL tilts IS LIST(side,-side,other,-other).
    LOCAL labels IS LIST("refine-1+","refine-1-","refine-2+","refine-2-").
    LOCAL flows IS LIST().
    mLog("STATS solar refine status=begin coarseFlow=" + coarseFlow
        + " step=" + step + " tolerance=" + tolerance + " budget=" + (endUt-TIME:SECONDS)).
    // Re-measure the center at fine tolerance: a 5-degree coarse residual
    // must not masquerade as a gradient of the panel layout.
    IF NOT _solarAimSettle(center,MIN(endUt,TIME:SECONDS+15),TRUE,"refine-center",tolerance) {
        RETURN LIST(bestAxis,bestFlow,SOLAR_AIM_TOLERANCE).
    }
    LOCAL centerFlow IS shipSolarFlow().
    IF centerFlow <= 0 OR _solarSunOccluded() { RETURN LIST(bestAxis,bestFlow,SOLAR_AIM_TOLERANCE). }
    SET bestFlow TO MAX(bestFlow,centerFlow).
    LOCAL i IS 0.
    UNTIL i >= 4 OR ABORT {
        LOCAL trial IS (center * COS(step) + tilts[i] * SIN(step)):NORMALIZED.
        IF NOT _solarAimSettle(trial,MIN(endUt,TIME:SECONDS+15),TRUE,labels[i],tolerance) {
            BREAK.
        }
        LOCAL flow IS shipSolarFlow().
        IF flow < 0 OR _solarSunOccluded() { BREAK. }
        flows:ADD(flow).
        IF flow > bestFlow * (1 + SOLAR_REFINE_MIN_GAIN) {
            SET bestAxis TO trial.
            SET bestFlow TO flow.
        }
        SET i TO i + 1.
    }
    IF flows:LENGTH = 4 AND NOT ABORT AND TIME:SECONDS + 3 < endUt {
        LOCAL gradientSide IS (flows[0]-flows[1]) / (2*SIN(step)).
        LOCAL gradientOther IS (flows[2]-flows[3]) / (2*SIN(step)).
        LOCAL peak IS center*centerFlow + side*gradientSide + other*gradientOther.
        IF peak:MAG > bestFlow * (1 + SOLAR_REFINE_MIN_GAIN) {
            LOCAL trial IS peak:NORMALIZED.
            IF _solarAimSettle(trial,MIN(endUt,TIME:SECONDS+15),TRUE,"refine-peak",tolerance) {
                LOCAL flow IS shipSolarFlow().
                IF NOT _solarSunOccluded() AND flow > bestFlow * (1 + SOLAR_REFINE_MIN_GAIN) {
                    SET bestAxis TO trial.
                    SET bestFlow TO flow.
                }
            }
        }
    }
    mLog("STATS solar refine status=result probes=" + flows:LENGTH
        + " coarseFlow=" + coarseFlow + " bestFlow=" + bestFlow
        + " gainPct=" + (100*(bestFlow/coarseFlow-1))).
    RETURN LIST(bestAxis,bestFlow,tolerance).
}

LOCAL FUNCTION _solarRefinedHold {
    PARAMETER bestAxis.
    PARAMETER bestFlow.
    PARAMETER referenceFlow.
    PARAMETER lockSteering.
    PARAMETER deadlineUt.
    PARAMETER note.
    LOCAL refined IS _solarRefine(bestAxis,bestFlow,deadlineUt).
    IF ABORT {
        IF NOT lockSteering { UNLOCK STEERING. }
        RETURN FALSE.
    }
    IF NOT _solarAimSettle(refined[0],deadlineUt,lockSteering,"best-hold",refined[2]) { RETURN FALSE. }
    IF shipSolarFlow() <= 0 OR _solarSunOccluded() {
        IF NOT lockSteering { UNLOCK STEERING. }
        RETURN FALSE.
    }
    _solarFinish(refined[0],lockSteering,note,MAX(refined[1],referenceFlow),refined[2]).
    RETURN TRUE.
}

// Aim the axis at the Sun and wait until the ship is BOTH pointed and
// has stopped rotating before returning — measuring flow mid-slew is
// what made the coarse search bleed one axis's reading into the next.
LOCAL FUNCTION _solarAimSettle {
    PARAMETER aShip.
    PARAMETER deadlineUt IS 0.
    PARAMETER keepOnFailure IS TRUE.
    PARAMETER label IS "axis".
    PARAMETER tolerance IS SOLAR_AIM_TOLERANCE.
    IF NOT (SOLAR_SETTLE_RATE_DEG > 0 AND SOLAR_SETTLE_RATE_DEG <= 0.5
            AND SOLAR_SETTLE_SECONDS >= 1 AND SOLAR_SETTLE_SECONDS <= 3) { RETURN FALSE. }
    LOCAL maxRate IS SOLAR_SETTLE_RATE_DEG*CONSTANT:PI/180.
    // Acquire a coarse axis tightly, then allow the existing hold tolerance
    // during the panel-readout wait. Fine gradient probes stay at their
    // requested precision; their pointing error must not invent a gradient.
    LOCAL readoutTolerance IS tolerance.
    IF tolerance >= SOLAR_AIM_TOLERANCE AND tolerance > SOLAR_REFINE_TOLERANCE {
        SET readoutTolerance TO MAX(tolerance,SOLAR_HOLD_TOLERANCE).
    }
    LOCAL began IS TIME:SECONDS.
    LOCAL deadline IS began + SOLAR_AIM_TIMEOUT.
    LOCAL timeoutReason IS "alignment-timeout".
    IF deadlineUt > 0 AND deadlineUt-1 <= deadline {
        SET deadline TO deadlineUt-1.
        SET timeoutReason TO "search-deadline".
    }
    IF TIME:SECONDS >= deadline {
        mLogWarn("STATS solar aim label=" + label + " status=deadline-before-aim").
        IF NOT keepOnFailure { UNLOCK STEERING. }
        RETURN FALSE.
    }
    LOCAL startError IS VANG(SHIP:FACING * aShip,SUN:POSITION).
    mLog("STATS solar aim label=" + label + " status=begin err=" + ROUND(startError,2)
        + " tolerance=" + tolerance + " readoutTolerance=" + readoutTolerance
        + " budget=" + ROUND(deadline-began,2) + " warp=" + WARP
        + " settleSeconds=" + SOLAR_SETTLE_SECONDS + " rateLimitDeg=" + SOLAR_SETTLE_RATE_DEG).
    LOCAL aim IS _solarAim(aShip).
    LOCAL nextSample IS TIME:SECONDS.
    LOCAL settled IS FALSE.
    LOCAL acquired IS FALSE.
    LOCAL quietSince IS -1.
    UNTIL TIME:SECONDS >= deadline OR ABORT {
        // A turn can go on rails after acquisition begins. Resume the
        // same lock at 1x, with a fresh settle interval and no extra time.
        IF WARP > 0 OR NOT KUNIVERSE:TIMEWARP:ISSETTLED {
            IF WARP > 0 {
                mLog("STATS solar aim label="+label+" status=warp-interrupted warp="+WARP).
                SET WARP TO 0.
            }
            SET quietSince TO -1.
            SET acquired TO FALSE.
            WAIT 0.05.
        } ELSE {
            IF TIME:SECONDS >= nextSample {
                solarDiagnosticSample(label,"turning",aShip,_solarAimDirection(aim)).
                SET nextSample TO TIME:SECONDS + 5.
            }
            LOCAL angleError IS VANG(SHIP:FACING*aShip,SUN:POSITION).
            IF angleError <= tolerance { SET acquired TO TRUE. }
            // Continuously check the readout window. A brief spin/drift inside
            // the interval must restart it, even if both endpoints look quiet.
            IF acquired AND angleError <= readoutTolerance
                    AND SHIP:ANGULARVEL:MAG <= maxRate {
                IF quietSince < 0 { SET quietSince TO TIME:SECONDS. }
                IF TIME:SECONDS-quietSince >= SOLAR_SETTLE_SECONDS {
                    SET settled TO TRUE.
                    BREAK.
                }
            } ELSE {
                IF quietSince >= 0 {
                    solarDiagnosticSample(label,"readout-reacquire",aShip,_solarAimDirection(aim)).
                }
                SET quietSince TO -1.
                IF angleError > readoutTolerance { SET acquired TO FALSE. }
            }
            WAIT MIN(0.1,MAX(0,deadline-TIME:SECONDS)).
        }
    }
    IF ABORT { SET timeoutReason TO "operator-abort". }
    IF ABORT OR NOT settled {
        solarDiagnosticSample(label,timeoutReason,aShip,_solarAimDirection(aim)).
        mLogWarn("STATS solar aim label=" + label + " status=" + timeoutReason
            + " elapsed=" + ROUND(TIME:SECONDS-began,2)
            + " err=" + ROUND(VANG(SHIP:FACING * aShip,SUN:POSITION),2)
            + " tolerance=" + tolerance + " readoutTolerance=" + readoutTolerance
            + " rate=" + ROUND(SHIP:ANGULARVEL:MAG,4)).
        IF NOT keepOnFailure { UNLOCK STEERING. }
        RETURN FALSE.
    }
    LOCAL success IS NOT ABORT AND WARP = 0 AND KUNIVERSE:TIMEWARP:ISSETTLED
        AND (deadlineUt <= 0 OR TIME:SECONDS <= deadlineUt)
        AND VANG(SHIP:FACING * aShip,SUN:POSITION) <= readoutTolerance AND SHIP:ANGULARVEL:MAG <= maxRate.
    LOCAL resultStatus IS "settled".
    IF NOT success { SET resultStatus TO "readout-drift-or-deadline". }
    IF ABORT { SET resultStatus TO "operator-abort". }
    solarDiagnosticSample(label,resultStatus,aShip,_solarAimDirection(aim)).
    mLog("STATS solar aim label=" + label + " status=" + resultStatus + " success=" + success
        + " elapsed=" + ROUND(TIME:SECONDS-began,2) + " startErr=" + ROUND(startError,2)
        + " err=" + ROUND(VANG(SHIP:FACING * aShip,SUN:POSITION),2)
        + " tolerance=" + tolerance + " readoutTolerance=" + readoutTolerance
        + " rate=" + ROUND(SHIP:ANGULARVEL:MAG,4)
        + " rateDeg=" + ROUND(SHIP:ANGULARVEL:MAG*180/CONSTANT:PI,3)
        + " stableSeconds=" + ROUND(TIME:SECONDS-quietSince,2)).
    IF NOT success AND NOT keepOnFailure { UNLOCK STEERING. }
    RETURN success.
}

// Save the contribution of each panel at the winning attitude. A tank
// with two shaded panels need not contribute half of a four-panel peak.
LOCAL FUNCTION _solarShares {
    LOCAL total IS 0.
    LOCAL shares IS LEXICON().
    FOR part IN SHIP:PARTS {
        IF part:HASMODULE("ModuleDeployableSolarPanel") {
            LOCAL panel IS part:GETMODULE("ModuleDeployableSolarPanel").
            IF NOT panel:HASFIELD("energy flow") { RETURN LEXICON(). }
            LOCAL output IS panel:GETFIELD("energy flow").
            IF output < 0 { RETURN LEXICON(). }
            SET shares[part:UID] TO output.
            SET total TO total + output.
        }
    }
    IF total <= 0 { RETURN LEXICON(). }
    FOR id_ IN shares:KEYS { SET shares[id_] TO shares[id_] / total. }
    RETURN shares.
}

// A removed panel invalidates the old total. Only an identified subset
// can try the old axis in coast. Landing still requires an unchanged set.
LOCAL FUNCTION _solarRetainedReference {
    PARAMETER panels.
    LOCAL count_ IS stateGetNum("solar_axis_panels",-1).
    LOCAL distance_ IS stateGetNum("solar_axis_distance",0).
    LOCAL peak IS stateGetNum("solar_axis_peak",-1).
    IF count_ <= panels:LENGTH OR peak <= 0 OR distance_ <= 0 OR SUN:POSITION:MAG <= 0
            OR stateGetNum("solar_axis_scaled",0) <> 1 { RETURN -1. }
    LOCAL shares IS stateGet("solar_axis_shares",LEXICON()).
    IF shares:LENGTH <> count_ { RETURN -1. }
    LOCAL fraction IS 0.
    FOR part IN panels {
        IF NOT shares:HASKEY(part:UID)
                OR NOT part:GETMODULE("ModuleDeployableSolarPanel"):HASFIELD("energy flow") { RETURN -1. }
        SET fraction TO fraction + shares[part:UID].
    }
    IF NOT (fraction > 0 AND fraction <= 1.001) { RETURN -1. }
    RETURN peak * fraction * (distance_ / SUN:POSITION:MAG)^2.
}

// Cache the winning axis, release/keep steering per the caller, and log.
LOCAL FUNCTION _solarFinish {
    PARAMETER aShip.
    PARAMETER lockSteering.
    PARAMETER note.
    PARAMETER referenceFlow IS -1.
    PARAMETER learnedTolerance IS SOLAR_AIM_TOLERANCE.
    LOCAL flow IS shipSolarFlow().
    stateSet("solar_axis", LIST(
        ROUND(aShip:X, 4), ROUND(aShip:Y, 4), ROUND(aShip:Z, 4))).
    IF flow > 0 {
        LOCAL info IS solarPanelInfo().
        stateSet("solar_axis_shares",_solarShares()).
        stateSet("solar_axis_peak", MAX(flow, referenceFlow)).
        stateSet("solar_axis_distance", SUN:POSITION:MAG).
        stateSet("solar_axis_panels", info["COUNT"]).
        stateSet("solar_axis_scaled", info["SCALED"]).
        stateSet("solar_axis_tolerance", learnedTolerance).
    }
    IF NOT lockSteering { UNLOCK STEERING. }
    mLog("Solar attitude set (" + note + "): flow="
        + ROUND(shipSolarFlow(), 2) + ".").
    mLog("STATS solar orient flow=" + ROUND(shipSolarFlow(), 2)
        + " charge=" + ROUND(shipPowerFraction() * 100, 1) + "pct"
        + " steeringHeld=" + lockSteering
        + " rateDeg=" + ROUND(SHIP:ANGULARVEL:MAG*180/CONSTANT:PI,3)).
}

LOCAL FUNCTION _solarSunOccluded {
    LOCAL toSun IS SUN:POSITION.
    IF toSun:MAG < 1 { RETURN TRUE. }
    LOCAL bodies IS LIST().
    LIST BODIES IN bodies.
    FOR blocker IN bodies {
        LOCAL along_ IS VDOT(blocker:POSITION, toSun:NORMALIZED).
        IF blocker:NAME <> SUN:NAME AND along_ > 0 AND along_ < toSun:MAG {
            LOCAL miss IS (blocker:POSITION - along_ * toSun:NORMALIZED):MAG.
            LOCAL disc IS SUN:RADIUS * along_ / toSun:MAG.
            // Keep the existing penumbra margin for our primary and its
            // ancestors. An intervening moon must cover the whole Sun.
            IF miss <= blocker:RADIUS - disc { RETURN TRUE. }
            IF miss <= blocker:RADIUS + disc {
                LOCAL ancestor IS SHIP:BODY.
                UNTIL ancestor:NAME = SUN:NAME {
                    IF ancestor = blocker { RETURN TRUE. }
                    IF NOT ancestor:HASBODY { BREAK. }
                    SET ancestor TO ancestor:BODY.
                }
            }
        }
    }
    RETURN FALSE.
}

LOCAL FUNCTION _solarSearchGuardReason {
    PARAMETER overrideGuard IS FALSE.
    IF overrideGuard { RETURN "". }

    IF SOLAR_SEARCH_SKIP_FIRST_BOOT > 0
            AND stateGetNum("boot_count", 0) <= 1 {
        RETURN "first boot".
    }

    IF SHIP:BODY:NAME:TOUPPER <> "KERBIN" { RETURN "". }

    LOCAL launchTime IS stateGetNum("launch_time", 0).
    LOCAL launchAge IS TIME:SECONDS - launchTime.
    IF launchTime > 0 AND launchAge >= 0
            AND launchAge < SOLAR_SEARCH_LAUNCH_GUARD {
        RETURN "Kerbin launch T+"
            + ROUND(launchAge, 0) + "s".
    }

    IF SHIP:STATUS = "PRELAUNCH" OR SHIP:STATUS = "LANDED" {
        LOCAL ksc IS LATLNG(-0.0972, -74.5577).
        IF ksc:DISTANCE <= SOLAR_SEARCH_KSC_RADIUS {
            RETURN "near KSC pad".
        }
    }

    RETURN "".
}

LOCAL FUNCTION _logSolarSearchGuard {
    PARAMETER reason.
    LOCAL key IS "solar_search_guard_reason".
    IF stateGet(key, "") <> reason {
        stateSet(key, reason).
        mLog("Solar search skipped: " + reason + ".").
    }
}

// ============================================================
// orientForSolar — find and hold the attitude that maximizes
// MEASURED solar energy flow, then cache it (solar_axis) so later
// calls validate/reuse it before searching. Every decision is by measured
// flow, so no panel-layout assumption is needed:
//   1. Validate the saved axis against its measured peak, when available.
//   2. Otherwise try the preferred panel axes, saving 6 for last.
//   3. Fine-tune the winner with measured tilts, then cache and hold it.
// ============================================================
GLOBAL FUNCTION orientForSolar {
    PARAMETER forceSearch IS FALSE.
    PARAMETER lockSteering IS FALSE.
    PARAMETER overrideLaunchGuard IS FALSE.
    PARAMETER deadlineUt IS 0.

    // Surface/pad states have no useful attitude search — bail here
    // so callers don't each repeat a status guard (this replaces the
    // status check the old trySolarOrient wrapper carried).
    IF SHIP:STATUS = "LANDED" OR SHIP:STATUS = "SPLASHED"
            OR SHIP:STATUS = "PRELAUNCH" {
        RETURN FALSE.
    }

    LOCAL guardReason IS _solarSearchGuardReason(overrideLaunchGuard).
    IF guardReason <> "" {
        _logSolarSearchGuard(guardReason).
        RETURN FALSE.
    }
    stateRemove("solar_search_guard_reason").

    LOCAL searchDeadline IS TIME:SECONDS + SOLAR_SEARCH_TIMEOUT.
    IF deadlineUt > 0 { SET searchDeadline TO MIN(searchDeadline,deadlineUt). }
    LOCAL priorIpu IS CONFIG:IPU.
    IF priorIpu < MIN(2000,SOLAR_MIN_IPU) {
        stateSet("solar_prior_ipu",priorIpu).
        SET CONFIG:IPU TO MIN(2000,SOLAR_MIN_IPU).
    }
    // Avoid re-copying the entire boot log to the archive at every aim/sample.
    LOCAL priorLogDefer IS LOG_ARCHIVE_DEFERRED.
    SET LOG_ARCHIVE_DEFERRED TO 1.
    solarDiagnosticBegin(forceSearch,searchDeadline,priorIpu).
    LOCAL success IS _solarOrient(forceSearch,lockSteering,searchDeadline).
    solarDiagnosticFinish(success,deadlineUt).
    SET LOG_ARCHIVE_DEFERRED TO priorLogDefer.
    SET CONFIG:IPU TO priorIpu.
    stateRemove("solar_prior_ipu").
    RETURN success.
}

// Without a comparable peak, require useful net power before skipping
// further turns. A full battery cannot show a gain, but must not drain.
LOCAL FUNCTION _solarChargeProven {
    PARAMETER deadlineUt.
    IF ABORT OR deadlineUt-TIME:SECONDS <= SOLAR_SETTLE_SECONDS+2 { RETURN FALSE. }
    LOCAL before IS shipPowerFraction().
    LOCAL charging IS shipBatteriesCharging(1,SOLAR_CHARGE_CHECK_MIN_DELTA).
    RETURN (charging OR (before >= SOLAR_CHARGE_FULL_EC AND shipPowerFraction() >= before))
        AND NOT ABORT AND WARP = 0 AND KUNIVERSE:TIMEWARP:ISSETTLED
        AND NOT _solarSunOccluded() AND shipSolarFlow() > 0.
}

// Cache first; otherwise measure candidate axes, refine the winner and hold it.
// No tracking probe, inferred panel type, or mid-scan attitude-dependent axes.
LOCAL FUNCTION _solarOrient {
    PARAMETER forceSearch.
    PARAMETER lockSteering.
    PARAMETER deadlineUt.

    LOCAL panels IS LIST().
    FOR p IN SHIP:PARTS {
        IF p:HASMODULE("ModuleDeployableSolarPanel") { panels:ADD(p). }
    }
    IF panels:LENGTH = 0 {
        mLogWarn("orientForSolar: no solar panels found — skipping.").
        RETURN FALSE.
    }
    SAS OFF.
    IF deadlineUt <= 0 { SET deadlineUt TO TIME:SECONDS + SOLAR_SEARCH_TIMEOUT. }
    ELSE { SET deadlineUt TO MIN(deadlineUt,TIME:SECONDS + SOLAR_SEARCH_TIMEOUT). }
    SET WARP TO 0.
    UNTIL KUNIVERSE:TIMEWARP:ISSETTLED OR TIME:SECONDS >= deadlineUt OR ABORT { WAIT 0.05. }
    IF ABORT OR NOT KUNIVERSE:TIMEWARP:ISSETTLED OR TIME:SECONDS >= deadlineUt { RETURN FALSE. }
    mLog("STATS solar search status=begin force=" + forceSearch
        + " budget=" + ROUND(deadlineUt-TIME:SECONDS,2) + " turnTimeout=" + SOLAR_AIM_TIMEOUT).
    LOCAL referenceFlow IS solarCacheReference().
    LOCAL subset IS FALSE.
    IF NOT forceSearch AND referenceFlow <= 0 {
        SET referenceFlow TO _solarRetainedReference(panels).
        SET subset TO referenceFlow > 0.
    }

    LOCAL fallbackAxis IS V(0,0,0).
    LOCAL cached IS stateGet("solar_axis", LIST()).
    IF NOT forceSearch AND referenceFlow > 0 AND cached:ISTYPE("List") AND cached:LENGTH >= 3 {
        LOCAL aShip IS V(cached[0], cached[1], cached[2]).
        IF aShip:MAG > 0.5 {
            SET aShip TO aShip:NORMALIZED.
            IF NOT _solarAimSettle(aShip,deadlineUt,lockSteering,"cache",SOLAR_HOLD_TOLERANCE) { RETURN FALSE. }
            SET fallbackAxis TO aShip.
            LOCAL cachedFlow IS shipSolarFlow().
            IF cachedFlow < 0 OR _solarSunOccluded() {
                IF NOT lockSteering { UNLOCK STEERING. }
                mLog("Solar cached axis retained; flow cannot be validated in eclipse/unreadable telemetry.").
                RETURN TRUE.
            }
            LOCAL ratio IS cachedFlow / referenceFlow.
            LOCAL reuse IS SOLAR_REUSE_RATIO.
            IF reuse = 0.90 AND ratio < reuse AND shipPowerFraction() >= SOLAR_CHARGE_FULL_EC
                    AND stateGetNum("solar_axis_scaled",0) = 1 {
                SET reuse TO 0.89.
            }
            mLog("STATS solar cache panels="+panels:LENGTH+" subset="+subset+" flow="+cachedFlow
                +" reference="+referenceFlow+" ratio="+ratio+" required="+reuse).
            IF cachedFlow > 0 AND ratio >= reuse {
                LOCAL learnedTolerance IS stateGetNum("solar_axis_tolerance",SOLAR_AIM_TOLERANCE).
                // Only revisit a coarse axis if recovering the measured shortfall
                // would beat the same gain threshold used to accept a tilt.
                IF SOLAR_REFINE_TIMEOUT > 0 AND learnedTolerance > SOLAR_REFINE_TOLERANCE
                        AND referenceFlow > cachedFlow * (1 + SOLAR_REFINE_MIN_GAIN)
                        AND shipPowerFraction() < SOLAR_CHARGE_FULL_EC
                        AND deadlineUt-TIME:SECONDS > SOLAR_AIM_TIMEOUT+4.5 {
                    RETURN _solarRefinedHold(aShip,cachedFlow,referenceFlow,lockSteering,
                        deadlineUt,"cached axis refined").
                }
                _solarFinish(aShip, lockSteering, "cached axis validated", referenceFlow,learnedTolerance).
                RETURN TRUE.
            }
            mLog("STATS solar cache status=below-reference flow=" + ROUND(cachedFlow,2)
                + " reference=" + ROUND(referenceFlow,2) + " searching=true").
        }
    }
    // Zero flow alone can mean the panels are facing away from the Sun.
    IF NOT forceSearch AND _solarSunOccluded() AND shipSolarFlow() = 0 {
        mLog("STATS solar orient status=eclipse discovery=deferred").
        UNLOCK STEERING.
        RETURN FALSE.
    }
    // A failed subset estimate must not qualify another axis or set its peak.
    IF subset { SET referenceFlow TO -1. }

    // Snapshot the part's body-frame basis BEFORE moving the vessel.
    LOCAL pf IS panels[0]:FACING.
    LOCAL inv IS SHIP:FACING:INVERSE.
    LOCAL primary IS inv * pf:FOREVECTOR.
    LOCAL side IS inv * pf:TOPVECTOR.
    LOCAL other IS inv * pf:STARVECTOR.
    LOCAL cands IS LIST(primary,side,-1 * primary,other,-1 * side,-1 * other).
    // Keep the original panel-frame IDs in diagnostics, independent of order.
    mLog("Solar search order 5,2,3,4,1,6. Forced scans measure all six.").
    LOCAL bestFlow IS -1.
    LOCAL bestAxis IS primary.
    LOCAL note IS "best of 6".
    FOR axisId IN LIST(5,2,3,4,1,6) {
        LOCAL trial IS cands[axisId-1].
        IF NOT _solarAimSettle(trial,deadlineUt,lockSteering,"fixed-" + axisId) { RETURN FALSE. }
        LOCAL flow IS shipSolarFlow().
        IF flow < 0 {
            mLogWarn("Solar: no readable flow/exposure fields; search stopped.").
            UNLOCK STEERING.
            RETURN FALSE.
        }
        mLog("STATS solar sample axis=" + axisId + "/6 flow=" + ROUND(flow, 2)).
        LOCAL improved IS flow > bestFlow.
        IF improved {
            SET bestFlow TO flow.
            SET bestAxis TO trial.
        }
        IF NOT forceSearch AND referenceFlow > 0 AND flow >= referenceFlow * SOLAR_REUSE_RATIO {
            SET note TO "reference reached".
            BREAK.
        }
        IF NOT forceSearch AND referenceFlow <= 0 AND improved AND flow > 0 AND axisId <> 6 {
            IF _solarChargeProven(deadlineUt) {
                SET note TO "charge verified".
                BREAK.
            }
            IF ABORT { IF NOT lockSteering { UNLOCK STEERING. } RETURN FALSE. }
        }
    }

    IF bestFlow <= 0 {
        mLogWarn("Solar search: all axes zero flow — likely night.").
        SET _solarRetryAfter TO TIME:SECONDS+300.
        mLog("STATS solar orient status=night charge="
            + ROUND(shipPowerFraction() * 100, 1) + "pct retryUt="+_solarRetryAfter).
        IF lockSteering AND NOT ABORT AND fallbackAxis:MAG > 0.5 AND TIME:SECONDS < deadlineUt {
            _solarAim(fallbackAxis).
        } ELSE { UNLOCK STEERING. }
        RETURN FALSE.
    }

    RETURN _solarRefinedHold(bestAxis,bestFlow,referenceFlow,lockSteering,deadlineUt,note).
}

// ============================================================
// Warp-aware solar hold (for craft with no SAS source aboard).
//
// solarHoldTick: call every few seconds with the last reference
// flow. When the measured flow sags below SOLAR_HOLD_RATIO
// (0.92) of the reference, drop out of warp PROPERLY — wait for
// KUNIVERSE:TIMEWARP:ISSETTLED, the real release signal
// (flight-found at 125x: fixed waits returned while still on
// rails and the re-aim was a no-op) — re-aim the cached axis
// with the steering KEPT LOCKED, and restore the previous warp.
// Eclipse-aware: near-zero flow is shadow, not drift. Returns
// the updated reference flow.
// ============================================================
GLOBAL FUNCTION solarHoldTick {
    PARAMETER refFlow.
    PARAMETER deadlineUt IS 0.
    solarDiagnosticExport(deadlineUt).
    IF NOT shipHasSolarPanels() { RETURN refFlow. }
    LOCAL ratio IS 0.92.
    SET ratio TO SOLAR_HOLD_RATIO.
    LOCAL flow IS shipSolarFlow().
    IF flow < 0 { RETURN refFlow. }
    IF flow > 0 { SET _solarRetryAfter TO 0. }
    ELSE IF TIME:SECONDS < _solarRetryAfter AND shipPowerFraction() >= SOLAR_HOLD_EC {
        RETURN refFlow.
    }
    IF refFlow <= 0 {
        IF flow > 0 { RETURN flow. }
        IF _solarSunOccluded() { RETURN flow. }
    } ELSE {
        // A dark panel can also be pointing away from the Sun. Only actual
        // body occlusion authorizes waiting out a near-zero reading.
        IF flow < refFlow * 0.15 AND _solarSunOccluded() { RETURN refFlow. }
        IF flow > refFlow { RETURN flow. }              // ratchet the reference
        IF flow >= refFlow * ratio { RETURN refFlow. }

        // Defer cosmetic sag while batteries are comfortable. This is a
        // maintenance decision, not initialization of a steering hold.
        LOCAL ecTrigger IS SOLAR_HOLD_EC.
        IF shipPowerFraction() >= ecTrigger AND flow > refFlow * 0.25 {
            RETURN refFlow.
        }
    }
    IF deadlineUt > 0 AND TIME:SECONDS >= deadlineUt-3 { RETURN refFlow. }

    LOCAL began IS TIME:SECONDS.
    LOCAL savedWarp IS WARP.
    mLog("STATS solar hold status=reaim beforeFlow=" + flow + " reference=" + refFlow
        + " charge=" + ROUND(shipPowerFraction()*100,1) + "pct savedWarp=" + savedWarp).
    SET WARP TO 0.
    WAIT UNTIL KUNIVERSE:TIMEWARP:ISSETTLED.
    IF deadlineUt > 0 AND TIME:SECONDS >= deadlineUt-2 { RETURN refFlow. }
    WAIT 1.
    UNLOCK STEERING.
    LOCAL aimed IS orientForSolar(FALSE, TRUE, FALSE,deadlineUt).
    IF deadlineUt <= 0 OR TIME:SECONDS+1 <= deadlineUt { WAIT 1. }
    LOCAL newRef IS shipSolarFlow().
    mLog("STATS solar hold status=result aimed=" + aimed + " beforeFlow=" + flow
        + " reference=" + refFlow + " afterFlow=" + newRef + " savedWarp=" + savedWarp
        + " elapsed=" + ROUND(TIME:SECONDS-began,2)).
    IF NOT aimed { RETURN refFlow. }
    IF savedWarp > 0 AND (deadlineUt <= 0 OR TIME:SECONDS < deadlineUt-2) {
        setWarpWithKac(savedWarp, "Solar hold restore").
    }
    RETURN MAX(newRef, 0).
}

// Blocking hold: maintain the solar attitude until endUt. If endUt
// is 0, hold indefinitely. The steering lock lives as long as this runs —
// on SAS-less craft that IS the hold.
GLOBAL FUNCTION solarMaintainHold {
    PARAMETER endUt IS 0.
    LOCAL refFlow IS shipSolarFlow().
    mLog("Solar hold engaged"
        + (CHOOSE " for " + ROUND(endUt - TIME:SECONDS, 0) + "s"
           IF endUt > 0 ELSE " indefinitely")
        + ". Warp at will.").
    UNTIL ABORT OR (endUt > 0 AND TIME:SECONDS >= endUt) {
        SET refFlow TO solarHoldTick(refFlow,endUt).
        IF ABORT OR (endUt > 0 AND TIME:SECONDS >= endUt) { BREAK. }
        IF endUt > 0 { WAIT MIN(5,MAX(0,endUt-TIME:SECONDS)). }
        ELSE { WAIT 5. }
    }
    UNLOCK STEERING.
    mLog("Solar hold ended.").
}
