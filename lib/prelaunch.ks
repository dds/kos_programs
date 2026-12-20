// ============================================================
// prelaunch.ks  —  Launch-window timing  (0:/lib/prelaunch.ks)
//
// PRELAUNCH phase: select and persist a launch-plane window
// (CAPTURE_LAN) or a rendezvous window derived from a target
// vessel (explicit RDV mission only). Own lib so the
// LAUNCH band doesn't carry it for every rocket. The small shared
// launch_window library owns the final wait after ascent has loaded.
// ============================================================

// --- Config defaults owned by this file ---
GLOBAL LAUNCH_PLANE_TARGET IS "".
GLOBAL LAUNCH_PLANE_MODE IS "".
GLOBAL LAUNCH_RDV_ASCENT_TIME IS 300.
GLOBAL LAUNCH_RDV_LEAD IS 30.
GLOBAL LAUNCH_RDV_MAX_WINDOWS IS 16.
GLOBAL LAUNCH_RDV_EQUATORIAL_TOL IS 0.
GLOBAL PRELAUNCH_TRANSFER_LEAD IS 900.
GLOBAL PRELAUNCH_TRANSFER_PHASE_TOL IS 8.
GLOBAL PRELAUNCH_FLYBY_WINDOW IS 0.
GLOBAL RENDEZVOUS_TARGET IS "".
GLOBAL TARGET_INCLINATION IS -1.
GLOBAL CAPTURE_INC IS -1.
GLOBAL CAPTURE_LAN IS -1.

LOCAL FUNCTION _norm360 {
    PARAMETER angle.
    LOCAL result IS angle.
    UNTIL result >= 0 { SET result TO result + 360. }
    UNTIL result < 360 { SET result TO result - 360. }
    RETURN result.
}

LOCAL FUNCTION _targetLaunchPlaneInc {
    LOCAL inc IS ABS(LAUNCH_INCLINATION).
    IF TARGET_INCLINATION >= 0 {
        SET inc TO TARGET_INCLINATION.
    }
    IF CAPTURE_INC >= 0 {
        SET inc TO CAPTURE_INC.
    }
    RETURN inc.
}

LOCAL FUNCTION _bodyNamed {
    PARAMETER nm.
    LOCAL want IS nm:TOUPPER.
    LOCAL allBodies IS LIST().
    LIST BODIES IN allBodies.
    FOR bod_ IN allBodies {
        IF bod_:NAME:TOUPPER = want { RETURN bod_. }
    }
    RETURN 0.
}

LOCAL FUNCTION _launchPlaneTargetName {
    LOCAL nm IS "".
    IF LAUNCH_PLANE_TARGET <> "" {
        SET nm TO LAUNCH_PLANE_TARGET.
    } ELSE IF getTarget("") <> "" {
        SET nm TO getTarget("").
    } ELSE IF HASTARGET AND TARGET:ISTYPE("Body") {
        SET nm TO TARGET:NAME.
    }
    RETURN nm.
}

LOCAL FUNCTION _prelaunchNextPhaseIs {
    PARAMETER phaseName.

    LOCAL current IS stateGet("phase", "PRELAUNCH").
    LOCAL i IS 0.
    UNTIL i >= launchSeq:LENGTH {
        IF launchSeq[i] = current {
            IF i + 1 >= launchSeq:LENGTH { RETURN FALSE. }
            RETURN launchSeq[i + 1] = phaseName.
        }
        SET i TO i + 1.
    }
    RETURN FALSE.
}

LOCAL FUNCTION _prelaunchWriteOverrides {
    LOCAL changes IS LEXICON("LAUNCH_INCLINATION",LAUNCH_INCLINATION).
    IF launchSeq:CONTAINS("RDV") AND RENDEZVOUS_TARGET <> "" {
        SET changes["RENDEZVOUS_TARGET"] TO RENDEZVOUS_TARGET.
    }
    missionOverrideUpdate(changes).
}

LOCAL FUNCTION _prelaunchToSuborbital {
    mLog("PRELAUNCH: suborbital hop; launch-plane timing skipped.").
    nextPhase(launchSeq).
}

LOCAL FUNCTION _prelaunchToBodyOrbit {
    PARAMETER allowFallback.

    LOCAL tgtName IS _launchPlaneTargetName().
    IF tgtName = "" {
        mLogError("PRELAUNCH: LAUNCH_PLANE_MODE requested but no target found.").
        yieldToPrompt().
        RETURN.
    }

    LOCAL bod_ IS _bodyNamed(tgtName).
    IF NOT bod_:ISTYPE("Body") {
        mLogError("PRELAUNCH: launch-plane body '" + tgtName + "' not found.").
        yieldToPrompt().
        RETURN.
    }
    IF NOT bod_:HASBODY OR bod_:BODY:NAME <> SHIP:BODY:NAME {
        mLogError("PRELAUNCH: " + bod_:NAME + " does not orbit "
            + SHIP:BODY:NAME + "; cannot use its body-orbit plane from here.").
        yieldToPrompt().
        RETURN.
    }

    LOCAL targetInc IS bod_:ORBIT:INCLINATION.
    LOCAL targetLan IS bod_:ORBIT:LAN.
    LOCAL leadTime IS launchPlaneLead().

    IF targetInc <= 0 OR targetInc >= 180 {
        SET LAUNCH_INCLINATION TO targetInc.
        _prelaunchWriteOverrides().
        mLog("PRELAUNCH: " + bod_:NAME
            + " plane is equatorial; launching immediately.").
        nextPhase(launchSeq).
        RETURN.
    }

    IF NOT launchPlaneReachable(SHIP:LATITUDE, targetInc) {
        IF allowFallback {
            SET LAUNCH_INCLINATION TO ABS(SHIP:LATITUDE).
            _prelaunchWriteOverrides().
            mLogWarn("PRELAUNCH: " + bod_:NAME + " plane inc="
                + ROUND(targetInc, 2) + " cannot pass over lat "
                + ROUND(SHIP:LATITUDE, 3)
                + "; AUTO falling back to due-east launch.").
            mLog("STATS prelaunch body-plane fallback target=" + bod_:NAME
                + " inc=" + ROUND(targetInc, 2)
                + " lat=" + ROUND(SHIP:LATITUDE, 3)).
            nextPhase(launchSeq).
            RETURN.
        }
        mLogError("PRELAUNCH: target plane never passes over launch latitude.").
        PRINT " ".
        PRINT "  PRELAUNCH HOLD".
        PRINT "  " + bod_:NAME + " inc " + ROUND(targetInc, 2)
            + " deg cannot pass over lat " + ROUND(SHIP:LATITUDE, 3) + " deg.".
        yieldToPrompt().
        RETURN.
    }

    LOCAL win IS launchPlaneWindow(targetLan, targetInc, leadTime).
    IF win = 0 {
        mLogError("PRELAUNCH: could not calculate body-plane timing.").
        yieldToPrompt().
        RETURN.
    }

    SET LAUNCH_INCLINATION TO win["inc"].
    _prelaunchWriteOverrides().
    stateSet("prelaunch_plane_ut", win["ut"]).
    stateSet("prelaunch_plane_target", bod_:NAME).
    stateSet("prelaunch_plane_inc", targetInc).
    stateSet("prelaunch_plane_lan", targetLan).

    mLog("PRELAUNCH: " + bod_:NAME + " body plane "
        + win["node"] + " window in " + ROUND(win["wait"], 0)
        + "s  inc=" + ROUND(targetInc, 2)
        + " LAN=" + ROUND(targetLan, 1)
        + " launchInc=" + ROUND(win["inc"], 2)
        + " lead=" + ROUND(leadTime, 0) + "s.").
    mLog("STATS prelaunch body-plane setup target=" + bod_:NAME
        + " node=" + win["node"]
        + " inc=" + ROUND(targetInc, 2)
        + " lan=" + ROUND(targetLan, 2)
        + " launchInc=" + ROUND(win["inc"], 2)
        + " wait=" + ROUND(win["wait"], 0)
        + " lead=" + ROUND(leadTime, 0)).

    _prelaunchSavePlaneWindow(win, targetLan, targetInc, leadTime).
    IF NOT _prelaunchWindowGate(win["ut"], bod_:NAME + " body-plane window") {
        RETURN.
    }
    mLog("PRELAUNCH complete; body-plane launch scheduled.").
    nextPhase(launchSeq).
}

LOCAL FUNCTION _prelaunchSavePlaneWindow {
    PARAMETER win, targetLan, targetInc, leadTime.
    stateSet("launch_window", LEXICON("kind", "PLANE",
        "body", SHIP:BODY:NAME, "ut", win["ut"], "launchInc", win["inc"],
        "lan", targetLan, "inc", targetInc, "lead", leadTime)).
}

LOCAL FUNCTION _confirmPrelaunchWindow {
    PARAMETER targetUt.
    PARAMETER label IS "launch window".

    LOCAL waitSeconds IS MAX(0, targetUt - TIME:SECONDS).
    IF waitSeconds <= 1 {
        RETURN "WAIT".
    }

    PRINT " ".
    IF MISSION_TYPE = "surface_rdv" {
        uiPrompt("SPACE wait for target plane / H hold / 30s auto-wait").
    } ELSE {
        uiPrompt("SPACE wait / N launch east now / H hold / 30s auto-wait").
    }
    PRINT "  " + label + " in " + ROUND(waitSeconds, 0) + "s.".
    LOCAL deadline IS TIME:SECONDS + 30.
    LOCAL choice IS "".
    UNTIL TIME:SECONDS >= deadline OR choice <> "" {
        LOCAL remaining IS ROUND(deadline - TIME:SECONDS, 0).
        LOCAL bar IS "".
        LOCAL filled IS ROUND(30 - remaining, 0).
        LOCAL j IS 0.
        UNTIL j >= 30 {
            IF j < filled { SET bar TO bar + "=". }
            ELSE { SET bar TO bar + ".". }
            SET j TO j + 1.
        }
        LOCAL statusLine IS "  [" + bar + "] "
            + ("" + remaining):PADLEFT(2)
            + "s  window choice   ".
        PRINT statusLine AT (0, TERMINAL:HEIGHT - 1).
        IF TERMINAL:INPUT:HASCHAR {
            LOCAL ch IS UNCHAR(TERMINAL:INPUT:GETCHAR()).
            // 'H' is the reliable hold key; KSP eats Escape (27) for
            // its pause menu, but honor it too if it gets through.
            IF ch = 72 OR ch = 104 OR ch = 27 {
                SET choice TO "HOLD".
            } ELSE IF ch = 32 OR ch = 0 {
                SET choice TO "WAIT".
            } ELSE IF ch = 78 OR ch = 110 OR ch = 76 OR ch = 108 {
                SET choice TO "NOW".
                IF MISSION_TYPE = "surface_rdv" { SET choice TO "HOLD". }
            }
        }
        WAIT 0.2.
    }
    IF choice = "" { SET choice TO "WAIT". }

    IF choice = "HOLD" {
        PRINT "  [==============================] HOLD     " AT (0, TERMINAL:HEIGHT - 1).
    } ELSE IF choice = "NOW" {
        PRINT "  [==============================] LAUNCH   " AT (0, TERMINAL:HEIGHT - 1).
    } ELSE {
        PRINT "  [==============================] WAIT     " AT (0, TERMINAL:HEIGHT - 1).
    }
    RETURN choice.
}

LOCAL FUNCTION _prelaunchWindowGate {
    PARAMETER targetUt.
    PARAMETER label IS "launch window".

    LOCAL choice IS _confirmPrelaunchWindow(targetUt, label).
    IF choice = "HOLD" {
        mLog("PRELAUNCH hold — operator held at window choice.").
        yieldToPrompt().
        RETURN FALSE.
    }
    IF choice = "NOW" {
        _prelaunchClearPlanState().
        SET LAUNCH_INCLINATION TO ABS(SHIP:LATITUDE).
        _prelaunchWriteOverrides().
        mLogWarn("PRELAUNCH: launching due east now; transfer planner owns corrections.").
        RETURN TRUE.
    }
    IF ABORT {
        yieldToPrompt().
        RETURN FALSE.
    }
    IF stateGet("launch_window", 0) = 0 {
        stateSet("launch_window", LEXICON("kind", "FIXED",
            "body", SHIP:BODY:NAME, "ut", targetUt,
            "launchInc", LAUNCH_INCLINATION)).
    }
    // Load LAUNCH now; its absolute countdown owns the wait and liftoff.
    mLog("PRELAUNCH: window saved; loading ascent before the countdown.").
    RETURN TRUE.
}

// ── Launch-to-rendezvous window ──────────────────────────────
// For rescue/rendezvous missions: derive the launch window from
// the target vessel itself — wait until the launch site rotates
// into the target's orbital plane AND the target's along-track
// position is right, so the ascent ends with the target slightly
// ahead. Knobs: LAUNCH_RDV_ASCENT_TIME (300s pad-to-orbit
// estimate), LAUNCH_RDV_LEAD (30 deg ahead of the launch-site
// direction at insertion), LAUNCH_RDV_MAX_WINDOWS (16 plane
// crossings ~ 2 Kerbin days).

LOCAL FUNCTION _norm180 {
    PARAMETER angle.
    RETURN _norm360(angle + 180) - 180.
}

LOCAL FUNCTION _signedPhaseAngle {
    PARAMETER fromVec.
    PARAMETER toVec.
    PARAMETER normalVec.
    LOCAL angle IS VANG(fromVec, toVec).
    IF VDOT(VCRS(fromVec, toVec), normalVec) < 0 {
        SET angle TO -angle.
    }
    RETURN _norm360(angle).
}

LOCAL FUNCTION _interplanetaryTargetSpec {
    LOCAL tgtName IS _launchPlaneTargetName().
    IF tgtName = "" { RETURN 0. }
    LOCAL bod_ IS _bodyNamed(tgtName).
    IF bod_:ISTYPE("Body") {
        RETURN LEXICON(
            "FOUND", TRUE,
            "KIND", "BODY",
            "NAME", bod_:NAME,
            "OBJECT", bod_,
            "XING_BODY", bod_
        ).
    }
    RETURN 0.
}

LOCAL FUNCTION _isInterplanetaryBodyTarget {
    PARAMETER bod_.
    IF NOT bod_:ISTYPE("Body") { RETURN FALSE. }
    IF NOT SHIP:BODY:HASBODY { RETURN FALSE. }
    IF bod_ = SHIP:BODY:BODY { RETURN TRUE. }
    IF NOT bod_:HASBODY { RETURN FALSE. }
    RETURN bod_:BODY = SHIP:BODY:BODY
        AND bod_ <> SHIP:BODY.
}

LOCAL FUNCTION _objectPhaseAt {
    PARAMETER targetObj.
    PARAMETER centralBody.
    PARAMETER ut.
    LOCAL originVec IS POSITIONAT(SHIP:BODY, ut)
        - POSITIONAT(centralBody, ut).
    LOCAL targetVec IS POSITIONAT(targetObj, ut)
        - POSITIONAT(centralBody, ut).
    LOCAL originNext IS POSITIONAT(SHIP:BODY, ut + 60)
        - POSITIONAT(centralBody, ut + 60).
    LOCAL normalVec IS VCRS(originVec, originNext - originVec):NORMALIZED.
    RETURN _signedPhaseAngle(originVec, targetVec, normalVec).
}

LOCAL FUNCTION _hohmannTimeForOrbit {
    PARAMETER targetOrbit.
    LOCAL centralBody IS SHIP:BODY:BODY.
    LOCAL originOrbit IS SHIP:BODY:ORBIT.
    LOCAL xferA IS (originOrbit:SEMIMAJORAXIS
        + targetOrbit:SEMIMAJORAXIS) / 2.
    RETURN CONSTANT:PI * SQRT(xferA ^ 3 / centralBody:MU).
}

// A flyby can trade a high arrival speed for a cheap departure. Sample
// actual future positions before waiting another synodic period. This is
// an ideal parking-orbit estimate only. XING still owns the real node.
LOCAL FUNCTION _prelaunchFlybyWindow {
    PARAMETER targetObj, departUt, referenceTof.
    LOCAL center IS SHIP:BODY:BODY.
    LOCAL rPark IS SHIP:BODY:RADIUS + PARKING_ALT.
    LOCAL gates IS lambertDepartureGates(targetObj,center,rPark).
    LOCAL r1 IS POSITIONAT(SHIP:BODY,departUt)-POSITIONAT(center,departUt).
    LOCAL originVel IS VELOCITYAT(SHIP:BODY,departUt):ORBIT.
    LOCAL axis IS VCRS(r1,originVel):NORMALIZED.
    LOCAL vCirc IS SQRT(SHIP:BODY:MU/rPark).
    LOCAL bestDv IS 1e30.
    LOCAL bestTof IS 0.
    LOCAL nTof IS MAX(3,TRANSFER_INTERPLANETARY_TOF_SAMPLES).
    FOR ti IN RANGE(0,nTof) {
        IF ABORT { RETURN FALSE. }
        LOCAL tof IS lambertTransferTime(referenceTof,ti,nTof).
        LOCAL r2 IS POSITIONAT(targetObj,departUt+tof)-POSITIONAT(center,departUt+tof).
        FOR flip_ IN LIST(FALSE,TRUE) {
            LOCAL sol IS lambertSolve(r1,r2,tof,center:MU,flip_).
            LOCAL excess IS sol["v1"]-originVel.
            IF excess:MAG > 1 AND excess:MAG < gates["VINF_GATE"] {
                // Account for out-of-plane velocity at escape periapsis
                // from an equatorial orbit, including hyperbolic bending.
                LOCAL ecc IS 1+rPark*excess:MAG^2/SHIP:BODY:MU.
                LOCAL tiltSin IS VDOT(axis,excess:NORMALIZED)/SQRT(1-1/ecc^2).
                IF ABS(tiltSin) < 1 {
                    LOCAL speed IS SQRT(excess:MAG^2+2*vCirc^2).
                    LOCAL dv IS SQRT(speed^2+vCirc^2-2*speed*vCirc*SQRT(1-tiltSin^2)).
                    IF dv < bestDv { SET bestDv TO dv. SET bestTof TO tof. }
                }
            }
        }
    }
    IF bestTof = 0 { SET bestDv TO -1. }
    LOCAL openNow IS bestTof > 0 AND bestDv <= gates["DV_EJECT"] AND NOT ABORT.
    mLog("STATS prelaunch flyby target="+targetObj:NAME+" departUt="+ROUND(departUt,1)
        +" tof="+ROUND(bestTof,0)+" estimatedDv="+ROUND(bestDv,1)
        +" referenceDv="+ROUND(gates["DV_EJECT"],1)+" open="+openNow).
    RETURN openNow.
}

LOCAL FUNCTION _interplanetaryLaunchIncFor {
    PARAMETER targetName.
    PARAMETER targetOrbit.
    LOCAL inc IS targetOrbit:INCLINATION.
    IF inc <= 0 OR inc >= 180 { RETURN 0. }
    IF launchPlaneReachable(SHIP:LATITUDE, inc) { RETURN inc. }
    mLogWarn("PRELAUNCH: " + targetName + " solar plane inc="
        + ROUND(inc, 2) + " cannot pass over lat "
        + ROUND(SHIP:LATITUDE, 3)
        + "; using equatorial parking orbit.").
    RETURN 0.
}

LOCAL FUNCTION _prelaunchToInterplanetary {
    PARAMETER targetSpec.

    IF targetSpec = 0 OR NOT targetSpec:HASKEY("FOUND") {
        mLogError("PRELAUNCH: interplanetary mode requested but no target found.").
        yieldToPrompt().
        RETURN.
    }

    LOCAL targetObj IS targetSpec["OBJECT"].
    LOCAL targetName IS targetSpec["NAME"].
    LOCAL xingBody IS targetSpec["XING_BODY"].

    IF NOT _isInterplanetaryBodyTarget(xingBody) {
        mLogError("PRELAUNCH: interplanetary mode needs a body around "
            + SHIP:BODY:BODY:NAME + "; target is not supported.").
        yieldToPrompt().
        RETURN.
    }

    LOCAL launchInc IS _interplanetaryLaunchIncFor(
        targetName, targetObj:ORBIT).
    SET LAUNCH_INCLINATION TO launchInc.
    _prelaunchWriteOverrides().

    IF xingBody = SHIP:BODY:BODY {
        mLog("PRELAUNCH: solar escape target; launching immediately"
            + " inc=" + ROUND(launchInc, 2) + ".").
        nextPhase(launchSeq).
        RETURN.
    }

    LOCAL originOrbit IS SHIP:BODY:ORBIT.
    LOCAL targetOrbit IS targetObj:ORBIT.
    LOCAL referenceTof IS _hohmannTimeForOrbit(targetOrbit).
    LOCAL desiredPhase IS _norm360(180-360*referenceTof/targetOrbit:PERIOD).
    LOCAL leadTime IS MAX(0, PRELAUNCH_TRANSFER_LEAD).
    LOCAL phaseTol IS MAX(0.1, PRELAUNCH_TRANSFER_PHASE_TOL).
    LOCAL immediateDepartUt IS TIME:SECONDS + leadTime.
    LOCAL phaseAtImmediate IS _objectPhaseAt(
        targetObj, SHIP:BODY:BODY, immediateDepartUt).
    LOCAL immediateErr IS ABS(_norm180(phaseAtImmediate - desiredPhase)).

    LOCAL flybyNow IS FALSE.
    IF immediateErr > phaseTol AND PRELAUNCH_FLYBY_WINDOW > 0
            AND launchSeq:CONTAINS("FLYBY") AND NOT launchSeq:CONTAINS("CAPTURE")
            AND ABS(SHIP:LATITUDE) <= 0.25 AND BOOT_LIB_RAN:CONTAINS("lambert") {
        SET flybyNow TO _prelaunchFlybyWindow(targetObj,immediateDepartUt,referenceTof).
        IF ABORT { yieldToPrompt(). RETURN. }
        IF flybyNow {
            SET launchInc TO ABS(SHIP:LATITUDE).
            SET LAUNCH_INCLINATION TO launchInc.
            _prelaunchWriteOverrides().
        }
    }
    IF immediateErr <= phaseTol OR flybyNow {
        mLog("PRELAUNCH: already in " + targetName
            + " transfer window; launch now. phase="
            + ROUND(phaseAtImmediate, 1)
            + "/" + ROUND(desiredPhase, 1)
            + " err=" + ROUND(immediateErr, 1)
            + " inc=" + ROUND(launchInc, 2) + ".").
        mLog("STATS prelaunch transfer target=" + targetName
            + " xingTarget=" + xingBody:NAME
            + " wait=0"
            + " flybyWindow=" + flybyNow
            + " phase=" + ROUND(phaseAtImmediate, 2)
            + " desired=" + ROUND(desiredPhase, 2)
            + " err=" + ROUND(immediateErr, 2)
            + " launchInc=" + ROUND(launchInc, 2)).
        nextPhase(launchSeq).
        RETURN.
    }

    LOCAL phaseNow IS _objectPhaseAt(targetObj, SHIP:BODY:BODY, TIME:SECONDS).
    LOCAL originRate IS 360 / originOrbit:PERIOD.
    LOCAL targetRate IS 360 / targetOrbit:PERIOD.
    LOCAL relRate IS targetRate - originRate.
    IF ABS(relRate) < 0.0000001 {
        mLogError("PRELAUNCH: cannot compute transfer window; relative"
            + " solar motion is too small.").
        yieldToPrompt().
        RETURN.
    }

    LOCAL phaseDelta IS 0.
    IF relRate > 0 {
        SET phaseDelta TO _norm360(desiredPhase - phaseNow).
    } ELSE {
        SET phaseDelta TO _norm360(phaseNow - desiredPhase).
    }
    LOCAL departWait IS phaseDelta / ABS(relRate).
    LOCAL synodic IS 360 / ABS(relRate).
    UNTIL TIME:SECONDS + departWait >= immediateDepartUt {
        SET departWait TO departWait + synodic.
    }

    LOCAL departUt IS TIME:SECONDS + departWait.
    LOCAL launchUt IS departUt - leadTime.
    IF launchUt < TIME:SECONDS { SET launchUt TO TIME:SECONDS. }

    stateSet("prelaunch_plane_ut", launchUt).

    mLog("PRELAUNCH: " + targetName + " transfer window in "
        + ROUND(launchUt - TIME:SECONDS, 0)
        + "s  depart in " + ROUND(departUt - TIME:SECONDS, 0)
        + "s phase=" + ROUND(phaseNow, 1)
        + "/" + ROUND(desiredPhase, 1)
        + " inc=" + ROUND(launchInc, 2)
        + " xingTarget=" + xingBody:NAME
        + " lead=" + ROUND(leadTime, 0) + "s.").
    mLog("STATS prelaunch transfer target=" + targetName
        + " xingTarget=" + xingBody:NAME
        + " wait=" + ROUND(launchUt - TIME:SECONDS, 0)
        + " departWait=" + ROUND(departUt - TIME:SECONDS, 0)
        + " phase=" + ROUND(phaseNow, 2)
        + " desired=" + ROUND(desiredPhase, 2)
        + " launchInc=" + ROUND(launchInc, 2)
        + " lead=" + ROUND(leadTime, 0)).

    IF NOT _prelaunchWindowGate(launchUt, targetName + " transfer window") {
        RETURN.
    }
    mLog("PRELAUNCH complete; interplanetary launch released.").
    nextPhase(launchSeq).
}

// Body-centered inertial direction of the launch site at a future
// time: the site then equals the CURRENT direction of the surface
// point rotated forward in longitude — uses the game's own LATLNG
// mapping, no spin-axis sign gymnastics.
LOCAL FUNCTION _siteDirAt {
    PARAMETER ut.
    LOCAL siteGeo IS SHIP:GEOPOSITION.
    LOCAL lngThen IS siteGeo:LNG
        + 360 * (ut - TIME:SECONDS) / SHIP:BODY:ROTATIONPERIOD.
    RETURN (LATLNG(siteGeo:LAT, lngThen):POSITION
        - SHIP:BODY:POSITION):NORMALIZED.
}

LOCAL FUNCTION _tgtDirAt {
    PARAMETER ves.
    PARAMETER ut.
    RETURN (POSITIONAT(ves, ut) - POSITIONAT(SHIP:BODY, ut)):NORMALIZED.
}

// Signed along-track lead of the target relative to the launch
// site direction at insertion time: positive = the target passed
// overhead BEFORE insertion (it is ahead of us). Found by scanning
// for the moment the target crosses the site direction —
// sign-robust, no cross products in a left-handed frame.
LOCAL FUNCTION _rdvLeadAngle {
    PARAMETER ves.
    PARAMETER tIns.
    LOCAL period IS ves:ORBIT:PERIOD.
    LOCAL siteDir IS _siteDirAt(tIns).

    LOCAL bestT IS tIns.
    LOCAL bestAng IS VANG(_tgtDirAt(ves, tIns), siteDir).
    LOCAL step IS period / 36.
    LOCAL scanT IS tIns - period / 2.
    UNTIL scanT > tIns + period / 2 {
        LOCAL ang IS VANG(_tgtDirAt(ves, scanT), siteDir).
        IF ang < bestAng { SET bestAng TO ang. SET bestT TO scanT. }
        SET scanT TO scanT + step.
    }
    LOCAL coarseT IS bestT.
    SET scanT TO coarseT - step.
    UNTIL scanT > coarseT + step {
        LOCAL ang IS VANG(_tgtDirAt(ves, scanT), siteDir).
        IF ang < bestAng { SET bestAng TO ang. SET bestT TO scanT. }
        SET scanT TO scanT + step / 12.
    }
    RETURN (tIns - bestT) * 360 / period.
}

// Called only for a rendezvous route. A map selection is a proposal.
LOCAL FUNCTION _prelaunchRdvTarget {
    // Rescue routes took their name from the map even on older saves.
    // Ask again on PRELAUNCH instead of trusting that legacy override.
    IF RENDEZVOUS_TARGET <> "" AND NOT launchSeq:CONTAINS("CREW_XFER") { RETURN RENDEZVOUS_TARGET. }
    // Rescue profiles may leave the name open. A generic Space/auto-arm
    // must never approve a vessel, and the selection can change mid-prompt.
    IF NOT HASTARGET OR NOT TARGET:ISTYPE("Vessel") { RETURN "". }
    LOCAL candidate IS TARGET.
    LOCAL nm IS candidate:NAME.
    IF nm = "" OR nm:CONTAINS(CHAR(34)) OR nm:CONTAINS(CHAR(10)) OR nm:CONTAINS(CHAR(13)) { RETURN "". }
    UNTIL NOT TERMINAL:INPUT:HASCHAR { TERMINAL:INPUT:GETCHAR(). }
    PRINT "Rendezvous with " + nm + "?".
    PRINT "Press R to approve. Any other key or 30s timeout holds.".
    LOCAL deadline IS TIME:SECONDS+30.
    UNTIL TERMINAL:INPUT:HASCHAR OR ABORT OR TIME:SECONDS >= deadline { WAIT 0.1. }
    IF ABORT OR TIME:SECONDS >= deadline OR NOT TERMINAL:INPUT:HASCHAR
            OR TERMINAL:INPUT:GETCHAR() <> "R" OR NOT HASTARGET
            OR TARGET <> candidate OR candidate:NAME <> nm { RETURN "". }
    RETURN nm.
}

LOCAL FUNCTION _prelaunchToVessel {
    PARAMETER rdvName.
    LOCAL ves IS _vesselNamed(rdvName).
    IF ves = 0 OR NOT ves:ISTYPE("Vessel") {
        mLogError("PRELAUNCH: rendezvous target '" + rdvName
            + "' missing or ambiguous — holding.").
        yieldToPrompt().
        RETURN.
    }
    IF ves:BODY:NAME <> SHIP:BODY:NAME {
        mLogError("PRELAUNCH: target orbits " + ves:BODY:NAME
            + ", not " + SHIP:BODY:NAME + " — holding.").
        yieldToPrompt().
        RETURN.
    }
    IF ves:STATUS <> "ORBITING" OR ves:ORBIT:HASNEXTPATCH OR NOT (ves:ORBIT:PERIOD > 0 AND ves:ORBIT:PERIOD < 1e30) {
        mLogError("PRELAUNCH: rendezvous requires a target in stable orbit.").
        yieldToPrompt().
        RETURN.
    }

    LOCAL tgtInc IS ves:ORBIT:INCLINATION.
    LOCAL tgtLan IS ves:ORBIT:LAN.
    LOCAL ascentTime IS LAUNCH_RDV_ASCENT_TIME.
    LOCAL desiredLead IS LAUNCH_RDV_LEAD.
    LOCAL maxWindows IS LAUNCH_RDV_MAX_WINDOWS.
    LOCAL leadTime IS launchPlaneLead().
    LOCAL rotPeriod IS SHIP:BODY:ROTATIONPERIOD.

    mLog("PRELAUNCH: rendezvous with " + ves:NAME
        + "  inc=" + ROUND(tgtInc, 2) + "  LAN=" + ROUND(tgtLan, 1)
        + "  alt=" + ROUND(ves:ORBIT:APOAPSIS / 1000, 0) + "km.").

    // Candidate launch times: each pass of the site through the
    // target plane (ascending and descending flavors — the DN
    // flavor launches with negative MJ inclination), or a plain
    // time grid for near-equatorial targets where the site is
    // always in plane.
    LOCAL candidates IS LIST().
    // A due-east launch from KSC has a small minimum inclination. For
    // opted-in near-equatorial tests, budget the residual plane error in RDV.
    LOCAL nearEquator IS LAUNCH_RDV_EQUATORIAL_TOL > 0
        AND MAX(ABS(SHIP:LATITUDE),tgtInc) <= LAUNCH_RDV_EQUATORIAL_TOL.
    IF NOT nearEquator AND NOT launchPlaneReachable(SHIP:LATITUDE, tgtInc) {
        mLogError("PRELAUNCH: rendezvous plane cannot pass over launch site.").
        yieldToPrompt().
        RETURN.
    }
    IF nearEquator OR tgtInc < 0.01 OR tgtInc > 179.99 {
        LOCAL gridInc IS tgtInc.
        IF nearEquator { SET gridInc TO ABS(SHIP:LATITUDE). }
        LOCAL j IS 1.
        UNTIL j > maxWindows {
            candidates:ADD(LEXICON(
                "ut", TIME:SECONDS + 120 + j * ves:ORBIT:PERIOD / 6,
                "inc", gridInc)).
            SET j TO j + 1.
        }
    } ELSE {
        LOCAL etaAn IS launchPlaneEta(TRUE, tgtLan, tgtInc).
        LOCAL etaDn IS launchPlaneEta(FALSE, tgtLan, tgtInc).
        FOR flavor IN LIST(LEXICON("eta", etaAn, "inc", tgtInc),
                           LEXICON("eta", etaDn, "inc", -tgtInc)) {
            IF flavor["eta"] >= 0 {
                LOCAL k IS 0.
                UNTIL k >= CEILING(maxWindows / 2) {
                    LOCAL windowUt IS TIME:SECONDS + flavor["eta"]
                        + k * rotPeriod - leadTime.
                    IF windowUt > TIME:SECONDS + 60 {
                        candidates:ADD(LEXICON(
                            "ut", windowUt, "inc", flavor["inc"])).
                    }
                    SET k TO k + 1.
                }
            }
        }
    }
    IF candidates:LENGTH = 0 {
        mLogError("PRELAUNCH: no launch windows — target plane never"
            + " passes over the launch site.").
        yieldToPrompt().
        RETURN.
    }

    // Score: along-track lead error at insertion, plus 2 deg/hour
    // so a marginally better window days away doesn't win.
    LOCAL best IS candidates[0].
    LOCAL bestScore IS 999999.
    FOR cand IN candidates {
        LOCAL lead IS _rdvLeadAngle(ves, cand["ut"] + ascentTime).
        LOCAL leadErr IS ABS(_norm180(lead - desiredLead)).
        LOCAL score IS leadErr + 2 * (cand["ut"] - TIME:SECONDS) / 3600.
        cand:ADD("lead", lead).
        IF score < bestScore { SET bestScore TO score. SET best TO cand. }
    }

    LOCAL launchUt IS best["ut"].
    // Persist only after validation and a usable window, never on selection.
    SET RENDEZVOUS_TARGET TO rdvName.
    SET LAUNCH_INCLINATION TO best["inc"].
    _prelaunchWriteOverrides().
    stateSet("prelaunch_plane_ut", launchUt).
    mLog("PRELAUNCH: window in " + ROUND(launchUt - TIME:SECONDS, 0)
        + "s  launch inc=" + ROUND(best["inc"], 2)
        + "  target lead at insertion=" + ROUND(best["lead"], 1)
        + " deg (want " + ROUND(desiredLead, 1) + ").").
    mLog("STATS prelaunch rdv setup target=" + ves:NAME
        + " inc=" + ROUND(best["inc"], 2)
        + " wait=" + ROUND(launchUt - TIME:SECONDS, 0)
        + " lead=" + ROUND(best["lead"], 1)).

    IF NOT _prelaunchWindowGate(launchUt, ves:NAME + " rendezvous window") {
        RETURN.
    }
    mLog("PRELAUNCH complete; rendezvous launch released.").
    nextPhase(launchSeq).
}

LOCAL FUNCTION _prelaunchPrintConfig {
    flightPlanTitle("PRELAUNCH", SHIP:NAME).
    flightPlanIdentity().
    flightPlanSection("MISSION").
    flightPlanRow("BAND", phaseBand()).
    flightPlanRow("TARGET", getTarget()).
    IF PAYLOADS:LENGTH > 0 {
        flightPlanRow("PAYLOADS", PAYLOADS).
    }
    flightPlanConfig().
    flightPlanSection("SEQUENCE").
    flightPlanSequence(launchSeq).
}

LOCAL FUNCTION _prelaunchClearPlanState {
    FOR key IN LIST(
        "launch_window", "prelaunch_plane_ut", "prelaunch_plane_target",
        "prelaunch_plane_inc", "prelaunch_plane_lan"
    ) {
        stateRemove(key).
    }
}

GLOBAL FUNCTION confirmLaunch {
    IF stateGet("phase", "") <> "PRELAUNCH" {
        RETURN TRUE.
    }

    _prelaunchPrintConfig().
    uiPrompt("SPACE to arm / H to hold / 30s auto-arm").
    uiPrompt("Edit globals in terminal to override").
    PRINT " ".
    LOCAL deadline IS TIME:SECONDS + 30.
    LOCAL confirmed IS FALSE.
    LOCAL aborted IS FALSE.
    UNTIL TIME:SECONDS >= deadline OR confirmed OR aborted {
        LOCAL remaining IS ROUND(deadline - TIME:SECONDS, 0).
        LOCAL bar IS "".
        LOCAL filled IS ROUND(30 - remaining, 0).
        LOCAL j IS 0.
        UNTIL j >= 30 {
            IF j < filled { SET bar TO bar + "=". }
            ELSE { SET bar TO bar + ".". }
            SET j TO j + 1.
        }
        PRINT "  [" + bar + "] T-" + ("" + remaining):PADLEFT(2) + "s   " AT (0, TERMINAL:HEIGHT - 1).
        IF TERMINAL:INPUT:HASCHAR {
            LOCAL code IS UNCHAR(TERMINAL:INPUT:GETCHAR()).
            // 'H'/'h' is the reliable hold key — KSP eats Escape (27)
            // for its pause menu, so it rarely reaches the terminal;
            // we still honor 27 if a setup does deliver it.
            IF code = 72 OR code = 104 OR code = 27 {
                SET aborted TO TRUE.
            } ELSE IF code = 32 OR code = 0 {
                SET confirmed TO TRUE.
            }
        }
        WAIT 0.2.
    }
    IF aborted {
        PRINT "  [==============================] HOLD     " AT (0, TERMINAL:HEIGHT - 1).
        mLog("Prelaunch held by operator.").
        RETURN FALSE.
    }
    PRINT "  [==============================] ARMED    " AT (0, TERMINAL:HEIGHT - 1).
    RETURN TRUE.
}

GLOBAL FUNCTION phasePrelaunch {
    IF NOT launchSeq:CONTAINS("RDV") AND RENDEZVOUS_TARGET <> "" {
        // Older PRELAUNCH wrote the map selection before validating it.
        // Preserve the rest of the mission, including its return settings.
        IF stateGet("prelaunch_plane_ut",0) > 0 {
            // The old planner also replaced the launch inclination. Reload
            // the original profile before arming with a different plane.
            missionOverrideUpdate(LEXICON("RENDEZVOUS_TARGET",""),"LAUNCH_INCLINATION").
            _prelaunchClearPlanState().
            mLogWarn("Obsolete rendezvous window removed. REBOOT. to reload the mission launch inclination.").
            yieldToPrompt(). RETURN.
        }
        missionOverrideUpdate(LEXICON("RENDEZVOUS_TARGET","")).
        SET RENDEZVOUS_TARGET TO "".
        mLogWarn("PRELAUNCH cleared a saved vessel target outside a rendezvous mission.").
    }
    IF MISSION_TYPE = "surface_rdv" AND NOT surfaceRdvReady() {
        yieldToPrompt(). RETURN.
    }
    IF NOT confirmLaunch() {
        yieldToPrompt().
        RETURN.
    }
    _prelaunchClearPlanState().

    LOCAL planeMode IS "".
    IF LAUNCH_PLANE_MODE <> "" {
        SET planeMode TO LAUNCH_PLANE_MODE:TOUPPER.
    }
    IF planeMode = "SUBORBITAL" OR _prelaunchNextPhaseIs("HOP") {
        _prelaunchToSuborbital().
        RETURN.
    }
    // A map target must not redirect an explicit local ascent into a
    // rendezvous and overwrite its saved orbit, waypoint and return leg.
    IF planeMode = "DIRECT" OR (planeMode = "" AND launchSeq:CONTAINS("EXCURSION_READY")) {
        mLog("PRELAUNCH: direct ascent to the selected parking plane.").
        nextPhase(launchSeq).
        RETURN.
    }
    IF planeMode = "INTERPLANETARY" {
        _prelaunchToInterplanetary(_interplanetaryTargetSpec()).
        RETURN.
    }
    IF planeMode = "AUTO" {
        LOCAL autoSpec IS _interplanetaryTargetSpec().
        IF autoSpec <> 0
                AND _isInterplanetaryBodyTarget(autoSpec["XING_BODY"]) {
            _prelaunchToInterplanetary(autoSpec).
        } ELSE {
            _prelaunchToBodyOrbit(TRUE).
        }
        RETURN.
    }
    IF planeMode = "BODY_ORBIT" {
        _prelaunchToBodyOrbit(planeMode = "AUTO").
        RETURN.
    }

    // Rendezvous missions: the window comes from the target vessel.
    IF launchSeq:CONTAINS("RDV") AND ASTEROID_TARGET = "" {
        LOCAL rdvName IS _prelaunchRdvTarget().
        IF rdvName = "" {
            mLogWarn("Rendezvous held. Select the intended vessel, reboot and press R when asked.").
            yieldToPrompt(). RETURN.
        }
        _prelaunchToVessel(rdvName).
        RETURN.
    }

    IF CAPTURE_LAN < 0 {
        mLog("PRELAUNCH: no CAPTURE_LAN configured; launching immediately.").
        nextPhase(launchSeq).
        RETURN.
    }

    LOCAL targetLan IS CAPTURE_LAN.
    LOCAL targetInc IS _targetLaunchPlaneInc().
    LOCAL leadTime IS launchPlaneLead().
    IF leadTime < 0 { SET leadTime TO 0. }

    IF targetInc <= 0 OR targetInc >= 180 {
        mLog("PRELAUNCH: equatorial target; LAN is undefined, launching immediately.").
        nextPhase(launchSeq).
        RETURN.
    }

    IF NOT launchPlaneReachable(SHIP:LATITUDE, targetInc) {
        mLogError("PRELAUNCH: target plane never passes over launch latitude.").
        PRINT " ".
        PRINT "  PRELAUNCH HOLD".
        PRINT "  Target inc " + ROUND(targetInc, 2) + " deg cannot pass over lat "
            + ROUND(SHIP:LATITUDE, 3) + " deg.".
        yieldToPrompt().
        RETURN.
    }

    LOCAL win IS launchPlaneWindow(targetLan, targetInc, leadTime).
    IF win = 0 {
        mLogError("PRELAUNCH: could not calculate launch-plane timing.").
        yieldToPrompt().
        RETURN.
    }
    SET LAUNCH_INCLINATION TO win["inc"].
    _prelaunchWriteOverrides().
    _prelaunchSavePlaneWindow(win, targetLan, targetInc, leadTime).
    stateSet("prelaunch_plane_ut", win["ut"]).
    stateSet("prelaunch_plane_target", "configured orbit").
    stateSet("prelaunch_plane_inc", targetInc).
    stateSet("prelaunch_plane_lan", targetLan).
    IF NOT _prelaunchWindowGate(win["ut"], "launch-plane window") {
        RETURN.
    }

    mLog("PRELAUNCH complete; launch-plane launch released.").
    nextPhase(launchSeq).
}
