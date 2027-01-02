// ============================================================
// orbit_shape.ks  —  Closed-form orbit shaping  (0:/lib/orbit_shape.ks)
//
// Drive the current orbit to a fully (or partially) specified
// target orbit around the CURRENT body: AP, PE, INC, LAN, AOP.
// Closed-form seeds are checked/refined against native maneuver patches.
// The phase loop re-measures the real orbit after each burn so execution
// errors can be corrected without relaxing the requested orbit tolerances.
//
// Why this works as a sequence of independent 1D problems:
//   1. PLANE  — rotating the velocity vector about the radial
//      axis at the line where the current and target planes
//      intersect changes INC+LAN together in ONE burn and
//      preserves the orbit shape exactly (same speed, same
//      radial velocity => same SMA, ecc, true anomaly).
//   2. AOP    — a radial impulse at the bisector point rotates
//      the apsidal line in-plane, preserving SMA and ecc
//      (planAoPChange in maneuver.ks).
//   3. APSES  — prograde burns at Pe/Ap set the opposite apsis
//      and move neither the plane nor the apsidal line.
// Burn order depends on current errors; raise Ap before large plane changes.
//
// Phase: SHAPE  (bind via dependencies.ks: SHAPE -> orbit_shape)
//
// Global config keys (all optional; omitted elements are left alone):
//   SHAPE_AP   — target apoapsis altitude (m)
//   SHAPE_PE   — target periapsis altitude (m)
//   SHAPE_INC  — target inclination (deg)
//   SHAPE_LAN  — target longitude of ascending node (deg)
//   SHAPE_AOP  — target argument of periapsis (deg)
//   SHAPE_ALT_TOL — apsis tolerance in m (default 1000)
//   SHAPE_ANG_TOL — plane tolerance in deg (default 0.15)
//   SHAPE_AOP_TOL — AoP tolerance in deg (default 1.0)
//   SHAPE_MIN_PE — explicit airless Pe safety floor (default10000m)
//   SHAPE_BURN_TOLERANCE — opt-in executor residual; -1 keeps defaults
//
// Notes:
//   - INC+LAN are converged as a single PLANE error: the angle
//     between the current orbit normal and the target orbit
//     normal. This stays well-defined even for near-equatorial
//     orbits where LAN itself is numerically unstable.
//   - AoP is skipped when the target orbit is near-circular
//     (ecc < 0.004): the apsidal line is then physically
//     meaningless and KSP's reported AOP is noise.
//   - Handedness of the constructed target normal is calibrated
//     at runtime against a known orbit (the ship's, or any moon
//     of the same body) instead of trusting kOS/KSP coordinate
//     conventions. If no reference exists (everything perfectly
//     equatorial) the first plane burn may pick the mirror
//     plane; the next loop round detects and corrects it.
// ============================================================

@LAZYGLOBAL OFF.

// --- Config defaults owned by this file ---
GLOBAL SHAPE_PE IS -1.
GLOBAL SHAPE_AP IS -1.
GLOBAL SHAPE_INC IS -1.
GLOBAL SHAPE_LAN IS -1.
GLOBAL SHAPE_AOP IS -1.
GLOBAL DEPART_AP IS -1.
GLOBAL DEPART_PE IS -1.
GLOBAL SHAPE_ALT_TOL IS 5000.
// Opt-in for operational parking orbits. Explicit orbital contracts remain
// strict by default; LAND_PREP always uses this separate accuracy policy.
GLOBAL SHAPE_OPERATIONAL_TOLERANCE IS 0.
GLOBAL SHAPE_ANG_TOL IS 0.2.
GLOBAL SHAPE_AOP_TOL IS 0.5.
// An apsis a few km off (vs SHAPE_ALT_TOL) can need essentially no dV
// from the far apsis on an eccentric orbit. Apply this shared floor to ALL
// final shape nodes, including plane/AoP and optimizer-shrunk apsis trims.
// Skipping does not waive final orbit tolerances; other corrections go first.
GLOBAL SHAPE_MIN_BURN_DV IS 0.4.
// Explicit precision missions may lower the airless floor and request a
// tighter executor residual. Atmospheric clearance cannot be reduced here.
GLOBAL SHAPE_MIN_PE IS 10000.
GLOBAL SHAPE_BURN_TOLERANCE IS -1.
GLOBAL SHAPE_DV_CAP IS -1.
GLOBAL SHAPE_TOTAL_DV_CAP IS -1.
GLOBAL SHAPE_RESERVE_DV IS -1.
// Orbit-only retasks can require an uninterrupted conic around this body.
GLOBAL SHAPE_LOCAL_BODY IS "".


LOCAL MAX_RETRIES        IS 5.
LOCAL MAX_SHAPE_BURNS    IS 12.
LOCAL DEFAULT_ALT_TOL    IS 1000.
LOCAL DEFAULT_ANG_TOL    IS 0.15.
LOCAL DEFAULT_AOP_TOL    IS 1.0.
LOCAL NEAR_CIRC_ECC      IS 0.01.
LOCAL MIN_AOP_TARGET_ECC IS 0.004.
LOCAL _shapeMinimumSkipped IS FALSE.

// ============================================================
// Small helpers
// ============================================================

LOCAL FUNCTION _angDiff {
    PARAMETER a, b.
    LOCAL d IS a - b.
    UNTIL d <= 180  { SET d TO d - 360. }
    UNTIL d > -180  { SET d TO d + 360. }
    RETURN d.
}

// Body "north" axis used by KSP for inclination/LAN definitions.
LOCAL FUNCTION _bodyNorth {
    RETURN SHIP:BODY:ANGULARVEL:NORMALIZED.
}

// Current orbit normal (angular momentum direction) — same
// convention as lib_navigation's orbitBinormal.
LOCAL FUNCTION _shipNormal {
    RETURN VCRS(
        (SHIP:POSITION - SHIP:BODY:POSITION):NORMALIZED,
        SHIP:VELOCITY:ORBIT:NORMALIZED):NORMALIZED.
}

// Normal of any orbitable around its own parent, evaluated now.
LOCAL FUNCTION _orbitableNormal {
    PARAMETER obt_.
    LOCAL parent IS obt_:BODY.
    RETURN VCRS(
        (obt_:POSITION - parent:POSITION):NORMALIZED,
        obt_:ORBIT:VELOCITY:ORBIT:NORMALIZED):NORMALIZED.
}

// Speed at a true anomaly ON THE SHIP'S CURRENT ORBIT — pure
// conic math from the live elements. NO future-state prediction:
// flight-found (three times) that VELOCITYAT and POSITIONAT
// differences are contaminated by the parent body's own motion
// in this kOS build (~60-500 m/s at the Mun), poisoning every
// seed built from them. Elements cannot lie; Kepler does the
// timing; the nd:ORBIT refiners do the precision.
LOCAL FUNCTION _radiusAtTa {
    PARAMETER ta.
    LOCAL ecc IS SHIP:ORBIT:ECCENTRICITY.
    RETURN SHIP:ORBIT:SEMIMAJORAXIS * (1 - ecc ^ 2)
        / (1 + ecc * COS(ta)).
}

LOCAL FUNCTION _speedAtTa {
    PARAMETER ta.
    RETURN SQRT(SHIP:BODY:MU
        * (2 / _radiusAtTa(ta) - 1 / SHIP:ORBIT:SEMIMAJORAXIS)).
}

// ============================================================
// planeNormalFromIncLan — construct the orbit-normal unit vector
// for a target (inc, lan) around the current body.
//
// The ascending-node direction follows lib_navigation's orbitLAN
// convention. The normal is then one of two mirror candidates;
// the correct mirror is calibrated against a reference orbit
// whose elements AND normal vector we can both measure.
// ============================================================
GLOBAL FUNCTION planeNormalFromIncLan {
    PARAMETER inc, lan.
    LOCAL bodyUp IS _bodyNorth().
    LOCAL mirror IS _normalMirrorSign().
    RETURN _normalCandidate(inc, lan, bodyUp, mirror).
}

LOCAL FUNCTION _normalCandidate {
    PARAMETER inc, lan, bodyUp, mirror.
    LOCAL nodeVec IS (ANGLEAXIS(lan, bodyUp) * SOLARPRIMEVECTOR):NORMALIZED.
    LOCAL w IS VCRS(bodyUp, nodeVec):NORMALIZED.
    RETURN (COS(inc) * bodyUp + mirror * SIN(inc) * w):NORMALIZED.
}

// Determine which mirror candidate matches KSP's element
// conventions, using the ship's own orbit when it is inclined
// enough to disambiguate, otherwise any moon of the same body.
// Returns +1 or -1; +1 with a warning when no reference exists.
LOCAL _mirrorSignCache IS 0.
LOCAL FUNCTION _normalMirrorSign {
    IF _mirrorSignCache <> 0 { RETURN _mirrorSignCache. }
    LOCAL bodyUp IS _bodyNorth().

    LOCAL refInc IS SHIP:ORBIT:INCLINATION.
    LOCAL refLan IS SHIP:ORBIT:LAN.
    LOCAL refNormal IS _shipNormal().
    LOCAL found IS refInc > 0.3 AND refInc < 179.7.

    IF NOT found {
        LOCAL allBodies IS LIST().
        LIST BODIES IN allBodies.
        FOR bod IN allBodies {
            IF NOT found AND bod:HASBODY AND bod:BODY = SHIP:BODY
                    AND bod:ORBIT:INCLINATION > 0.3
                    AND bod:ORBIT:INCLINATION < 179.7 {
                SET refInc TO bod:ORBIT:INCLINATION.
                SET refLan TO bod:ORBIT:LAN.
                SET refNormal TO _orbitableNormal(bod).
                SET found TO TRUE.
            }
        }
    }

    IF NOT found {
        mLogWarn("SHAPE: no inclined reference orbit — normal mirror "
            + "sign unverified; first plane burn may need a second round.").
        SET _mirrorSignCache TO 1.
        RETURN _mirrorSignCache.
    }

    LOCAL plus IS _normalCandidate(refInc, refLan, bodyUp, 1).
    IF VANG(plus, refNormal) < 90 {
        SET _mirrorSignCache TO 1.
    } ELSE {
        SET _mirrorSignCache TO -1.
    }
    RETURN _mirrorSignCache.
}

// ============================================================
// Target lexicon and error measurement
// ============================================================

// shapeTargetsWithPrefix — read prefixed globals into a targets lexicon.
GLOBAL FUNCTION shapeTargetsWithPrefix {
    PARAMETER prefix.
    LOCAL t IS LEXICON().
    IF prefix = "SHAPE_" {
        IF SHAPE_AP >= 0 { t:ADD("AP", SHAPE_AP). }
        IF SHAPE_PE >= 0 { t:ADD("PE", SHAPE_PE). }
        IF SHAPE_INC >= 0 { t:ADD("INC", SHAPE_INC). }
        IF SHAPE_LAN >= 0 { t:ADD("LAN", SHAPE_LAN). }
        IF SHAPE_AOP >= 0 { t:ADD("AOP", SHAPE_AOP). }
    } ELSE IF prefix = "DEPART_" {
        IF DEPART_AP >= 0 { t:ADD("AP", DEPART_AP). }
        IF DEPART_PE >= 0 { t:ADD("PE", DEPART_PE). }
    }
    // AP below PE is always operator error — fix and warn.
    IF t:HASKEY("AP") AND t:HASKEY("PE") AND t["AP"] < t["PE"] {
        mLogWarn(prefix + " target AP < PE — swapping.").
        LOCAL tmp IS t["AP"].
        SET t["AP"] TO t["PE"].
        SET t["PE"] TO tmp.
    }
    RETURN t.
}

// shapeTargets — read SHAPE_* globals into a targets lexicon.
GLOBAL FUNCTION shapeTargets {
    RETURN shapeTargetsWithPrefix("SHAPE_").
}

// Eccentricity the target orbit will have (used to decide if AoP
// is physically meaningful). Falls back to current values for
// unspecified apsides.
LOCAL FUNCTION _targetEcc {
    PARAMETER targets.
    LOCAL bodyR IS SHIP:BODY:RADIUS.
    LOCAL ap IS SHIP:APOAPSIS.
    LOCAL pe IS SHIP:PERIAPSIS.
    IF targets:HASKEY("AP") { SET ap TO targets["AP"]. }
    IF targets:HASKEY("PE") { SET pe TO targets["PE"]. }
    LOCAL rA IS bodyR + ap.
    LOCAL rP IS bodyR + pe.
    RETURN (rA - rP) / (rA + rP).
}

// shapeErrors — measure current errors against targets.
// PLANE is the single source of truth for INC+LAN convergence;
// INC/LAN are also reported individually for the log.
GLOBAL FUNCTION shapeErrors {
    PARAMETER targets.
    LOCAL e IS LEXICON().
    IF targets:HASKEY("AP") {
        e:ADD("AP", SHIP:APOAPSIS - targets["AP"]).
    }
    IF targets:HASKEY("PE") {
        e:ADD("PE", SHIP:PERIAPSIS - targets["PE"]).
    }
    IF targets:HASKEY("INC") OR targets:HASKEY("LAN") {
        LOCAL tInc IS SHIP:ORBIT:INCLINATION.
        LOCAL tLan IS SHIP:ORBIT:LAN.
        IF targets:HASKEY("INC") { SET tInc TO targets["INC"]. }
        IF targets:HASKEY("LAN") { SET tLan TO targets["LAN"]. }
        e:ADD("PLANE", VANG(_shipNormal(), planeNormalFromIncLan(tInc, tLan))).
        e:ADD("INC", _angDiff(SHIP:ORBIT:INCLINATION, tInc)).
        e:ADD("LAN", _angDiff(SHIP:ORBIT:LAN, tLan)).
    }
    IF targets:HASKEY("AOP") AND _targetEcc(targets) >= MIN_AOP_TARGET_ECC {
        e:ADD("AOP", _angDiff(SHIP:ORBIT:ARGUMENTOFPERIAPSIS, targets["AOP"])).
    }
    RETURN e.
}

LOCAL FUNCTION _errorSummary {
    PARAMETER errs.
    LOCAL s IS "".
    FOR key IN errs:KEYS {
        LOCAL val IS errs[key].
        IF key = "AP" OR key = "PE" {
            SET s TO s + " " + key + "Err=" + ROUND(val / 1000, 2) + "km".
        } ELSE {
            SET s TO s + " " + key + "Err=" + ROUND(val, 3).
        }
    }
    RETURN s.
}

// shapeConverged — TRUE when every requested element is in tolerance.
GLOBAL FUNCTION shapeConverged {
    PARAMETER targets.
    // A broad operational accuracy corridor must never count an orbit below
    // the independent terrain/atmosphere floor as complete.
    IF NOT (SHIP:PERIAPSIS >= _peFloor() AND SHIP:PERIAPSIS < 1e30) { RETURN FALSE. }
    LOCAL errs IS shapeErrors(targets).
    LOCAL altTol IS SHAPE_ALT_TOL.
    LOCAL angTol IS SHAPE_ANG_TOL.
    LOCAL aopTol IS SHAPE_AOP_TOL.
    IF errs:HASKEY("AP")    AND NOT (ABS(errs["AP"]) <= altTol)    { RETURN FALSE. }
    IF errs:HASKEY("PE")    AND NOT (ABS(errs["PE"]) <= altTol)    { RETURN FALSE. }
    IF errs:HASKEY("PLANE") AND NOT (ABS(errs["PLANE"]) <= angTol) { RETURN FALSE. }
    IF errs:HASKEY("AOP")   AND NOT (ABS(errs["AOP"]) <= aopTol)   { RETURN FALSE. }
    RETURN TRUE.
}

// Operational accuracy, not an execution authorization. Price a conservative
// 20ms full-thrust impulse, the configured useful-burn minimum and executor
// residual in target-orbit metres. The executor can limit thrust more finely;
// operational parking does not need to demand that precision. Cap the added
// allowance at10% of the lower target altitude, retaining any wider explicit
// tolerance. Use target geometry so the corridor does not chase the live orbit
// as the major burns change its size. No plane/floor/budget policy changes.
GLOBAL FUNCTION shapeOperationalAltitudeTolerance {
    PARAMETER targets.
    PARAMETER baseTolerance.
    PARAMETER minimumDv.
    IF NOT targets:HASKEY("AP") AND NOT targets:HASKEY("PE") { RETURN baseTolerance. }
    LOCAL apAlt IS SHIP:APOAPSIS.
    LOCAL peAlt IS SHIP:PERIAPSIS.
    IF targets:HASKEY("AP") { SET apAlt TO targets["AP"]. }
    IF targets:HASKEY("PE") { SET peAlt TO targets["PE"]. }
    LOCAL rp IS SHIP:BODY:RADIUS+peAlt.
    LOCAL ra IS SHIP:BODY:RADIUS+apAlt.
    LOCAL mu IS SHIP:BODY:MU.
    IF NOT (baseTolerance > 0 AND baseTolerance < 1e30
            AND minimumDv >= 0 AND minimumDv < 1e30
            AND peAlt > 0 AND ra >= rp AND ra < 1e30 AND rp > 0
            AND mu > 0 AND mu < 1e30 AND SHIP:MASS > 0 AND SHIP:MASS < 1e30
            AND SHIP:AVAILABLETHRUST >= 0 AND SHIP:AVAILABLETHRUST < 1e30
            AND BURN_TRIM_ABS_COMPLETE_DV >= 0 AND BURN_TRIM_ABS_COMPLETE_DV < 1e30) { RETURN baseTolerance. }
    LOCAL acc IS SHIP:AVAILABLETHRUST/SHIP:MASS.
    LOCAL impulseDv IS MAX(MAX(minimumDv,BURN_TRIM_ABS_COMPLETE_DV),acc*0.02).
    LOCAL span IS rp+ra.
    LOCAL peSpeed IS SQRT(2*mu*ra/(rp*span)).
    // d(opposite apsis radius)/d(tangential impulse)=v*(rp+ra)^2/mu.
    // Pe is the faster apsis, so it bounds both tangent sensitivities.
    LOCAL altitudeAllowance IS impulseDv*peSpeed*span^2/mu.
    LOCAL limit IS MAX(baseTolerance,0.1*MIN(apAlt,peAlt)).
    RETURN MAX(baseTolerance,MIN(limit,altitudeAllowance)).
}

// ============================================================
// planPlaneMatch — single combined INC+LAN burn.
//
// Burns at the intersection line of the current and target orbit
// planes (the relative node), rotating the velocity vector about
// the radial axis by the dihedral angle. Picks whichever of the
// two crossings sits at higher radius (slower => cheaper), and
// resolves the rotation sense empirically by testing both and
// keeping the one whose post-burn normal lands on target.
// ============================================================
GLOBAL FUNCTION planPlaneMatch {
    PARAMETER targetInc.
    PARAMETER targetLan.
    PARAMETER beforeUt IS -1.

    IF NOT _shapePlanningReady() { RETURN 0. }

    LOCAL b IS _shipNormal().
    LOCAL nTgt IS planeNormalFromIncLan(targetInc, targetLan).
    LOCAL theta IS VANG(b, nTgt).
    IF theta < 0.01 { RETURN 0. }

    // Relative-node crossings, as exact true-anomaly offsets.
    LOCAL angAN IS orbitNodeAngleToRelativeAscending(b, nTgt).
    LOCAL angDN IS orbitNodeAngleToRelativeDescending(b, nTgt).
    IF angAN < 0 { SET angAN TO angAN + 360. }
    IF angDN < 0 { SET angDN TO angDN + 360. }
    LOCAL taNow IS SHIP:ORBIT:TRUEANOMALY.
    LOCAL etaAN IS etaToTrueAnomaly(taNow + angAN).
    LOCAL etaDN IS etaToTrueAnomaly(taNow + angDN).

    // Radius at each crossing: r = p / (1 + e cos TA).
    LOCAL ecc IS SHIP:ORBIT:ECCENTRICITY.
    LOCAL p IS SHIP:ORBIT:SEMIMAJORAXIS * (1 - ecc ^ 2).
    LOCAL rAN IS p / (1 + ecc * COS(taNow + angAN)).
    LOCAL rDN IS p / (1 + ecc * COS(taNow + angDN)).

    LOCAL burnEta IS etaAN.
    LOCAL burnTa IS taNow + angAN.
    IF beforeUt > 0 {
        LOCAL beforeEta IS beforeUt - TIME:SECONDS - 60.
        LOCAL bestEta IS -1.
        LOCAL bestTa IS burnTa.
        LOCAL candEta IS etaAN.
        LOCAL candTa IS taNow + angAN.
        UNTIL candEta >= 60 {
            SET candEta TO candEta + SHIP:ORBIT:PERIOD.
            SET candTa TO candTa + 360.
        }
        UNTIL candEta + SHIP:ORBIT:PERIOD <= beforeEta {
            SET candEta TO candEta + SHIP:ORBIT:PERIOD.
            SET candTa TO candTa + 360.
        }
        IF candEta <= beforeEta {
            SET bestEta TO candEta.
            SET bestTa TO candTa.
        }

        SET candEta TO etaDN.
        SET candTa TO taNow + angDN.
        UNTIL candEta >= 60 {
            SET candEta TO candEta + SHIP:ORBIT:PERIOD.
            SET candTa TO candTa + 360.
        }
        UNTIL candEta + SHIP:ORBIT:PERIOD <= beforeEta {
            SET candEta TO candEta + SHIP:ORBIT:PERIOD.
            SET candTa TO candTa + 360.
        }
        IF candEta <= beforeEta AND (bestEta < 0 OR candEta > bestEta) {
            SET bestEta TO candEta.
            SET bestTa TO candTa.
        }

        IF bestEta >= 0 {
            SET burnEta TO bestEta.
            SET burnTa TO bestTa.
        } ELSE IF rDN > rAN {
            SET burnEta TO etaDN.
            SET burnTa TO taNow + angDN.
        }
    } ELSE IF rDN > rAN {
        SET burnEta TO etaDN.
        SET burnTa TO taNow + angDN.
    }

    // Never plan a burn we cannot align for.
    IF burnEta < 60 { SET burnEta TO burnEta + SHIP:ORBIT:PERIOD. }
    LOCAL burnUt IS TIME:SECONDS + burnEta.

    // Rotate the transverse velocity, preserving speed and radial motion.
    // The TOTAL plane-change dV is not a pure-normal impulse: it includes
    // retrograde thrust. All input velocities come from elements, never
    // a future VELOCITYAT frame. Native patches choose the axis signs.
    LOCAL nd IS NODE(burnUt, 0, 0, 0).
    ADD nd.
    WAIT 0.02.
    IF NOT _seedPlaneRotation(nd,burnTa,theta,nTgt) {
        mLogError("Plane match: no safe velocity-rotation seed; node discarded.").
        REMOVE nd. RETURN 0.
    }
    LOCAL dvSeed IS nd:DELTAV:MAG.
    LOCAL seedPro IS nd:PROGRADE.
    LOCAL seedNrm IS nd:NORMAL.
    LOCAL seedRad IS nd:RADIALOUT.

    // The analytic node is only a SEED. Refine it against the
    // game's own propagation (nd:ORBIT) in pure element space —
    // immune to every POSITIONAT/VELOCITYAT frame and timing
    // subtlety (flight-found: two analytic attempts left 27-29
    // deg residuals; the game knows where the ship will be).
    LOCAL seedErr IS _planeErrOf(nd:ORBIT, nTgt).
    LOCAL finalErr IS _refinePlaneNode(nd, nTgt).

    LOCAL peFloor IS _peFloor().
    IF nd:ORBIT:ECCENTRICITY >= 1 OR nd:ORBIT:PERIAPSIS < peFloor {
        mLogError("Plane match: planned node is unsafe (Pe "
            + ROUND(nd:ORBIT:PERIAPSIS / 1000, 1) + "km ecc "
            + ROUND(nd:ORBIT:ECCENTRICITY, 2)
            + ") — discarding node.").
        REMOVE nd.
        RETURN 0.
    }

    mLog("Plane match node: dV=" + ROUND(nd:DELTAV:MAG, 1)
        + " m/s  theta=" + ROUND(theta, 2)
        + "deg  planeErr=" + ROUND(finalErr, 2)
        + "deg  ETA=" + ROUND(nd:ETA, 0) + "s").
    mLog("STATS plane-match plan dv=" + ROUND(nd:DELTAV:MAG, 1)
        + " theta=" + ROUND(theta, 2)
        + " targetInc=" + ROUND(targetInc, 2)
        + " targetLan=" + ROUND(targetLan, 2)
        + " seedDv=" + ROUND(dvSeed, 1)
        + " seedModel=velocity-rotation seedPrograde=" + ROUND(seedPro,3)
        + " seedNormal=" + ROUND(seedNrm,3) + " seedRadial=" + ROUND(seedRad,3)
        + " seedErr=" + ROUND(seedErr, 2)
        + " finalErr=" + ROUND(finalErr, 2)
        + " eta=" + ROUND(nd:ETA, 0)).

    IF finalErr > 5 {
        mLogError("Plane match: refinement stuck at "
            + ROUND(finalErr, 1) + "deg — discarding node.").
        REMOVE nd.
        RETURN 0.
    }
    maneuverUiArchiveLog("plane-match").
    RETURN nd.
}

LOCAL FUNCTION _planeNodeCost {
    PARAMETER nd,nTgt,pe0,ap0,peFloor.
    LOCAL o IS nd:ORBIT.
    IF NOT (o:ECCENTRICITY >= 0 AND o:ECCENTRICITY < 1
            AND o:PERIAPSIS >= peFloor AND o:PERIAPSIS < 1e30
            AND o:APOAPSIS >= o:PERIAPSIS AND o:APOAPSIS < 1e30) { RETURN 9999. }
    RETURN _planeErrOf(o,nTgt)
        + 0.01*(ABS(o:PERIAPSIS-pe0)+ABS(o:APOAPSIS-ap0))/1000.
}

LOCAL FUNCTION _seedPlaneRotation {
    PARAMETER nd,burnTa,theta,nTgt.
    LOCAL p IS SHIP:ORBIT:SEMIMAJORAXIS*(1-SHIP:ORBIT:ECCENTRICITY^2).
    LOCAL speed IS _speedAtTa(burnTa).
    LOCAL radius IS _radiusAtTa(burnTa).
    IF NOT (p > 0 AND p < 1e30 AND speed > 0 AND speed < 1e30
            AND radius > 0 AND radius < 1e30) { RETURN FALSE. }
    LOCAL vt IS SQRT(SHIP:BODY:MU*p)/radius.
    LOCAL vr IS SQRT(SHIP:BODY:MU/p)*SHIP:ORBIT:ECCENTRICITY*SIN(burnTa).
    LOCAL deltaT IS vt*(COS(theta)-1).
    // Node prograde follows velocity, not the transverse direction on an
    // eccentric orbit. Project the in-plane change onto both node axes.
    SET nd:PROGRADE TO deltaT*vt/speed.
    LOCAL radial IS -deltaT*vr/speed.
    LOCAL normal IS vt*SIN(theta).
    LOCAL pe0 IS SHIP:PERIAPSIS.
    LOCAL ap0 IS SHIP:APOAPSIS.
    LOCAL peFloor IS _peFloor().
    LOCAL FUNCTION cost {
        RETURN _planeNodeCost(nd,nTgt,pe0,ap0,peFloor).
    }
    LOCAL signs IS LIST(1).
    IF ABS(radial) > 0.000001 { SET signs TO LIST(1,-1). }
    LOCAL best IS 9999.
    LOCAL bestNrm IS 0.
    LOCAL bestRad IS 0.
    FOR nSign IN LIST(1,-1) {
        SET nd:NORMAL TO normal*nSign.
        FOR rSign IN signs {
            SET nd:RADIALOUT TO radial*rSign.
            LOCAL score IS _stableEval(cost@).
            IF score < best {
                SET best TO score. SET bestNrm TO nd:NORMAL. SET bestRad TO nd:RADIALOUT.
            }
        }
    }
    IF NOT (best < 9999) { RETURN FALSE. }
    SET nd:NORMAL TO bestNrm. SET nd:RADIALOUT TO bestRad.
    RETURN _stableEval(cost@) < 9999.
}

// Plane error of an orbit (by its elements) against a target
// normal, both built by the same calibrated constructor — pure
// element space, no frames involved.
LOCAL FUNCTION _planeErrOf {
    PARAMETER o, nTgt.
    RETURN VANG(planeNormalFromIncLan(o:INCLINATION, o:LAN), nTgt).
}

// ============================================================
// _refinePlaneNode — coordinate descent on the node's TIME /
// NORMAL / PROGRADE / RADIALOUT against nd:ORBIT, minimizing
// plane error plus a light penalty for disturbing the apsides
// (those belong to later SHAPE steps). Bound orbit elements vary
// smoothly with node tweaks, so this converges fast from the
// analytic seed. Returns the final plane error in degrees.
// ============================================================
LOCAL FUNCTION _refinePlaneNode {
    PARAMETER nd, nTgt.

    LOCAL pe0 IS SHIP:PERIAPSIS.
    LOCAL ap0 IS SHIP:APOAPSIS.
    // Hard floor: the apsis penalty is light by design (later
    // SHAPE steps restore the apsides cheaply), but the refiner
    // must never trade periapsis into terrain or atmosphere.
    LOCAL peFloor IS _peFloor().

    LOCAL FUNCTION _cost {
        RETURN _planeNodeCost(nd,nTgt,pe0,ap0,peFloor).
    }

    LOCAL axes IS LIST("TIME", "NORMAL", "PROGRADE", "RADIALOUT").
    LOCAL steps IS LEXICON(
        "TIME", 120, "NORMAL", 16, "PROGRADE", 8, "RADIALOUT", 8).
    LOCAL minTime IS TIME:SECONDS + 60.

    LOCAL best IS _stableEval(_cost@).
    FROM { LOCAL i IS 0. } UNTIL i >= 60 STEP { SET i TO i + 1. } DO {
        IF _planeErrOf(nd:ORBIT, nTgt) < 0.15 { BREAK. }
        LOCAL improved IS FALSE.
        FOR axis IN axes {
            LOCAL oldVal IS _nodeAxis(nd, axis).
            FOR sgn IN LIST(1, -1) {
                LOCAL trial IS oldVal + sgn * steps[axis].
                IF axis <> "TIME" OR trial > minTime {
                    _setNodeAxis(nd, axis, trial).
                    LOCAL c IS _stableEval(_cost@).
                    IF c < best - 0.05 {
                        SET best TO c.
                        SET oldVal TO trial.
                        SET improved TO TRUE.
                    } ELSE {
                        _setNodeAxis(nd, axis, oldVal).
                        WAIT 0.02.
                    }
                }
            }
        }
        IF NOT improved {
            FOR axis IN axes { SET steps[axis] TO steps[axis] / 2. }
            IF steps["NORMAL"] < 0.1 AND steps["TIME"] < 1 { BREAK. }
        }
    }
    WAIT 0.05.
    RETURN _planeErrOf(nd:ORBIT, nTgt).
}

LOCAL FUNCTION _nodeAxis {
    PARAMETER nd, axis.
    IF axis = "TIME" { RETURN nd:TIME. }
    IF axis = "NORMAL" { RETURN nd:NORMAL. }
    IF axis = "PROGRADE" { RETURN nd:PROGRADE. }
    RETURN nd:RADIALOUT.
}

LOCAL FUNCTION _setNodeAxis {
    PARAMETER nd, axis, val.
    IF axis = "TIME" { SET nd:TIME TO val. }
    ELSE IF axis = "NORMAL" { SET nd:NORMAL TO val. }
    ELSE IF axis = "PROGRADE" { SET nd:PROGRADE TO val. }
    ELSE { SET nd:RADIALOUT TO val. }
}

// ============================================================
// _planTangentBurnAt — prograde/retrograde burn at burnEta that
// re-sizes the orbit so the FAR apsis radius becomes targetAlt.
// Exact at an apsis; used either at Pe/Ap or on a near-circular
// orbit (where every point is approximately an apsis).
// ============================================================
LOCAL FUNCTION _planTangentBurnAt {
    PARAMETER burnEta.
    PARAMETER burnTa.
    PARAMETER targetAlt.
    PARAMETER label.
    LOCAL mu IS SHIP:BODY:MU.
    // Radius and speed from the live elements at the burn's true
    // anomaly — no future-state prediction of any kind (both
    // VELOCITYAT and POSITIONAT differences proved contaminated
    // by the parent body's own motion in this kOS build).
    LOCAL rBurn IS _radiusAtTa(burnTa).
    LOCAL rTarget IS SHIP:BODY:RADIUS + targetAlt.
    LOCAL tSMA IS (rBurn + rTarget) / 2.
    LOCAL vNow IS _speedAtTa(burnTa).
    LOCAL vNew IS SQRT(mu * (2 / rBurn - 1 / tSMA)).
    LOCAL nd IS NODE(TIME:SECONDS + burnEta, 0, 0, vNew - vNow).
    ADD nd.
    mLog(label + " node: dV=" + ROUND(nd:DELTAV:MAG, 4)
        + " m/s  targetAlt=" + ROUND(targetAlt / 1000, 1)
        + "km  ETA=" + ROUND(burnEta, 0) + "s").
    maneuverUiArchiveLog(label).
    RETURN nd.
}

// ============================================================
// _placedApsisTa — TRUE ANOMALY of the point of the
// (near-circular) orbit where the target periapsis should sit:
// argument of latitude = target AoP, measured from the ascending
// node in the direction of motion. Sense resolved empirically.
// ============================================================
LOCAL FUNCTION _placedApsisTa {
    PARAMETER aop.
    LOCAL b IS _shipNormal().
    LOCAL nodeVec IS (ANGLEAXIS(SHIP:ORBIT:LAN, _bodyNorth()) * SOLARPRIMEVECTOR):NORMALIZED.

    // Which rotation sense about the normal moves "forward" along
    // the orbit? Test with the velocity direction at our position.
    LOCAL rHat IS (SHIP:POSITION - SHIP:BODY:POSITION):NORMALIZED.
    LOCAL fwd IS SHIP:VELOCITY:ORBIT:NORMALIZED.
    LOCAL sense IS 1.
    IF VDOT(ANGLEAXIS(90, b) * rHat, fwd) < 0 { SET sense TO -1. }

    LOCAL peDir IS (ANGLEAXIS(sense * aop, b) * nodeVec):NORMALIZED.

    // Central angle from current position to that direction,
    // signed along the direction of motion.
    LOCAL ang IS VANG(rHat, peDir).
    IF VDOT(ANGLEAXIS(sense * ang, b) * rHat, peDir) < 0.999 {
        SET ang TO 360 - ang.
    }
    RETURN SHIP:ORBIT:TRUEANOMALY + ang.
}

LOCAL FUNCTION _peFloor {
    LOCAL floorAlt IS MAX(0, SHAPE_MIN_PE).
    IF SHIP:BODY:ATM:EXISTS {
        RETURN MAX(floorAlt, SHIP:BODY:ATM:HEIGHT + 10000).
    }
    RETURN floorAlt.
}

GLOBAL FUNCTION shapePeFloor {
    RETURN _peFloor().
}

// Evaluate a cost delegate until two consecutive reads agree.
// Flight-found: nd:ORBIT readouts immediately after a node tweak
// can be stale/noisy — a descent steering on phantom values
// "accepted" its way to Pe -106km when every such state priced
// at 9999. Double-reading makes acceptance decisions honest.
LOCAL FUNCTION _stableEval {
    PARAMETER costFn.
    WAIT 0.02.
    LOCAL c1 IS costFn:CALL().
    WAIT 0.02.
    LOCAL c2 IS costFn:CALL().
    LOCAL tries IS 0.
    UNTIL ABS(c1 - c2) < 0.02 OR tries >= 5 {
        SET c1 TO c2.
        WAIT 0.02.
        SET c2 TO costFn:CALL().
        SET tries TO tries + 1.
    }
    RETURN c2.
}

// Trust-region cost for refining ONE burn: the burn's own
// objective plus HEAVY penalties for touching anything else.
// Flight-found: a composite all-contract cost let a 64deg AoP
// error bully a clean 49 m/s Pe-raise into an orbit-wrecking AoP
// chase. Each burn now minds its own business:
//   aop      — |AoP err| + 0.1/km drift of the apsides from NOW
//   apsis    — 0.5/km errors of BOTH apsides vs their targets
// All burns: 5/deg plane drift from NOW, dV capped at 2x the
// analytic seed + 15, unsafe orbits priced out.
LOCAL FUNCTION _burnCostOf {
    PARAMETER o, label, targets, dvMag, seedDv, peNow, apNow, nNow.
    IF o:ECCENTRICITY >= 1 OR o:PERIAPSIS < _peFloor() { RETURN 9999. }
    IF dvMag > seedDv * 2 + 15 { RETURN 9999. }

    LOCAL cost IS dvMag * 0.01
        + VANG(planeNormalFromIncLan(o:INCLINATION, o:LAN), nNow) * 5.

    IF label = "aop" {
        SET cost TO cost
            + ABS(_angDiff(o:ARGUMENTOFPERIAPSIS, targets["AOP"]))
            + (ABS(o:APOAPSIS - apNow) + ABS(o:PERIAPSIS - peNow)) * 0.0001.
    } ELSE {
        // Tangent apsis burns: the objective is THIS burn's apsis
        // ONLY — the other apsis is the next burn's job, preserved
        // (vs now) rather than chased (flight-found: a perfect
        // 1.8 m/s set-ap seed was discarded at cost 68.9 because
        // it was charged for a 137km Pe error it cannot touch).
        LOCAL apexObjective IS label = "set-ap" OR label = "placed-pe"
            OR label = "set-pe-for-ap".
        IF apexObjective {
            LOCAL apTgt IS apNow.
            IF targets:HASKEY("AP") { SET apTgt TO targets["AP"]. }
            SET cost TO cost + ABS(o:APOAPSIS - apTgt) * 0.0005
                + ABS(o:PERIAPSIS - peNow) * 0.0001.
        } ELSE {
            LOCAL peTgt IS peNow.
            IF targets:HASKEY("PE") { SET peTgt TO targets["PE"]. }
            SET cost TO cost + ABS(o:PERIAPSIS - peTgt) * 0.0005
                + ABS(o:APOAPSIS - apNow) * 0.0001.
        }
    }
    RETURN cost.
}

// Game-truth refinement of a single burn within its trust region.
// Axes: TIME (a misplaced seed can be a sizeable fraction of the
// period off), RADIALOUT, PROGRADE. NORMAL is excluded — plane
// work belongs to the plane burn, and the plane-drift penalty
// guards the rest.
LOCAL FUNCTION _refineBurnNode {
    PARAMETER nd, label, targets.
    LOCAL peNow IS SHIP:PERIAPSIS.
    LOCAL apNow IS SHIP:APOAPSIS.
    LOCAL nNow IS planeNormalFromIncLan(
        SHIP:ORBIT:INCLINATION, SHIP:ORBIT:LAN).
    WAIT 0.02.
    LOCAL seedDv IS MAX(5, nd:DELTAV:MAG).

    LOCAL axes IS LIST("TIME", "RADIALOUT", "PROGRADE").
    LOCAL steps IS LEXICON(
        "TIME", MAX(60, SHIP:ORBIT:PERIOD / 16),
        "RADIALOUT", MAX(4, seedDv / 8),
        "PROGRADE", MAX(2, seedDv / 16)).
    LOCAL minTime IS TIME:SECONDS + 60.

    LOCAL FUNCTION _cost {
        RETURN _burnCostOf(nd:ORBIT, label, targets,
            nd:DELTAV:MAG, seedDv, peNow, apNow, nNow).
    }

    LOCAL best IS _stableEval(_cost@).
    FROM { LOCAL i IS 0. } UNTIL i >= 60 STEP { SET i TO i + 1. } DO {
        LOCAL improved IS FALSE.
        FOR axis IN axes {
            LOCAL oldVal IS _nodeAxis(nd, axis).
            FOR sgn IN LIST(1, -1) {
                LOCAL trial IS oldVal + sgn * steps[axis].
                IF axis <> "TIME" OR trial > minTime {
                    _setNodeAxis(nd, axis, trial).
                    LOCAL c IS _stableEval(_cost@).
                    IF c < best - 0.05 {
                        SET best TO c.
                        SET oldVal TO trial.
                        SET improved TO TRUE.
                    } ELSE {
                        _setNodeAxis(nd, axis, oldVal).
                        WAIT 0.02.
                    }
                }
            }
        }
        IF NOT improved {
            FOR axis IN axes { SET steps[axis] TO steps[axis] / 2. }
            IF steps["RADIALOUT"] < 0.1 AND steps["TIME"] < 1 { BREAK. }
        }
    }
    RETURN _stableEval(_cost@).
}

LOCAL FUNCTION _nodeUnsafe {
    PARAMETER nd.
    RETURN nd:ORBIT:ECCENTRICITY >= 1 OR nd:ORBIT:PERIAPSIS < _peFloor().
}

// A non-plane burn must never trash the plane we already paid
// for (flight-found: a refined "set-pe" was accepted at inc 41
// from a 138.9 plane because it was merely SAFE).
LOCAL FUNCTION _nodeWrecksPlane {
    PARAMETER nd.
    RETURN VANG(
        planeNormalFromIncLan(nd:ORBIT:INCLINATION, nd:ORBIT:LAN),
        planeNormalFromIncLan(SHIP:ORBIT:INCLINATION, SHIP:ORBIT:LAN)) > 5.
}

// One-shot stable cost of a node as it stands (no refinement).
LOCAL FUNCTION _burnCostNow {
    PARAMETER nd, label, targets.
    LOCAL peNow IS SHIP:PERIAPSIS.
    LOCAL apNow IS SHIP:APOAPSIS.
    LOCAL nNow IS planeNormalFromIncLan(
        SHIP:ORBIT:INCLINATION, SHIP:ORBIT:LAN).
    LOCAL FUNCTION _c {
        RETURN _burnCostOf(nd:ORBIT, label, targets,
            nd:DELTAV:MAG, MAX(5, nd:DELTAV:MAG), peNow, apNow, nNow).
    }
    RETURN _stableEval(_c@).
}

// Refine a planned non-plane burn within its trust region.
// If refinement misbehaves, REVERT TO THE ANALYTIC SEED — the
// tangent/rotation seeds are exact math and deserve to fly even
// when the optimizer cannot be trusted. Only discard when the
// seed itself is unsafe, plane-wrecking, or simply does not
// accomplish its objective (cost gate — flight-found: a stuck
// refine delivered AoP 17 for a target of 269 at cost 117 and
// was accepted because it was merely SAFE). Returns LEX, "skip" for a
// sub-minimum final node, or 0 for a failed quality/safety check.
LOCAL FUNCTION _finishShapeNode {
    PARAMETER nd, label, targets.
    IF nd = 0 { RETURN 0. }

    // Snapshot the analytic seed, and log what the game thinks
    // of it (diagnostic for the nd:ORBIT staleness question).
    LOCAL seedTime IS nd:TIME.
    LOCAL seedRad IS nd:RADIALOUT.
    LOCAL seedNorm IS nd:NORMAL.
    LOCAL seedPro IS nd:PROGRADE.
    WAIT 0.1.
    mLog("STATS shape-seed label=" + label
        + " dv=" + ROUND(nd:DELTAV:MAG, 4)
        + " predictPeKm=" + ROUND(nd:ORBIT:PERIAPSIS / 1000, 1)
        + " predictApKm=" + ROUND(nd:ORBIT:APOAPSIS / 1000, 1)
        + " predictAoP=" + ROUND(nd:ORBIT:ARGUMENTOFPERIAPSIS, 1)).

    LOCAL cost IS _refineBurnNode(nd, label, targets).
    WAIT 0.05.
    IF _nodeUnsafe(nd) OR _nodeWrecksPlane(nd) {
        mLogWarn("SHAPE: " + label + " refine went bad (Pe "
            + ROUND(nd:ORBIT:PERIAPSIS / 1000, 1)
            + "km, inc " + ROUND(nd:ORBIT:INCLINATION, 1)
            + ") — reverting to the analytic seed.").
        SET nd:TIME TO seedTime.
        SET nd:RADIALOUT TO seedRad.
        SET nd:NORMAL TO seedNorm.
        SET nd:PROGRADE TO seedPro.
        WAIT 0.1.
        IF (_nodeUnsafe(nd) OR _nodeWrecksPlane(nd)) AND ABS(seedRad) > 1 {
            // Suspected radial sign error in the analytic seed
            // (the AoP impulse family) — try the mirror.
            SET nd:RADIALOUT TO -seedRad.
            WAIT 0.1.
            IF _nodeUnsafe(nd) OR _nodeWrecksPlane(nd) {
                SET nd:RADIALOUT TO seedRad.
                WAIT 0.05.
            } ELSE {
                mLogWarn("SHAPE: " + label
                    + " seed radial sign flipped — refining from mirror.").
                SET cost TO _refineBurnNode(nd, label, targets).
                WAIT 0.05.
            }
        }
        IF _nodeUnsafe(nd) OR _nodeWrecksPlane(nd) {
            mLogError("SHAPE: " + label + " seed itself bad (Pe "
                + ROUND(nd:ORBIT:PERIAPSIS / 1000, 1) + "km ecc "
                + ROUND(nd:ORBIT:ECCENTRICITY, 2)
                + " inc " + ROUND(nd:ORBIT:INCLINATION, 1)
                + ") — discarding.").
            REMOVE nd.
            RETURN 0.
        }
        SET cost TO _burnCostNow(nd, label, targets).
    }

    // Quality gate: safe is not enough — the burn must actually
    // accomplish its objective. A good burn costs single digits.
    IF cost > 30 {
        mLogError("SHAPE: " + label
            + " burn cannot reach its objective (cost "
            + ROUND(cost, 1) + ") — discarding.").
        REMOVE nd.
        RETURN 0.
    }

    IF NOT _shapeNodeAboveMinimum(nd,label) { RETURN "skip". }
    mLog("SHAPE " + label + ": dV=" + ROUND(nd:DELTAV:MAG, 4)
        + " m/s -> " + ROUND(nd:ORBIT:PERIAPSIS / 1000, 1) + " x "
        + ROUND(nd:ORBIT:APOAPSIS / 1000, 1) + " km  AoP "
        + ROUND(nd:ORBIT:ARGUMENTOFPERIAPSIS, 1)
        + "  cost=" + ROUND(cost, 2)).
    mLog("STATS shape-refine label=" + label
        + " dv=" + ROUND(nd:DELTAV:MAG, 4)
        + " cost=" + ROUND(cost, 2)).
    RETURN LEX("node", nd, "label", label).
}

// _apsisBurn — plan a tangential apsis burn, but SKIP it when the
// correction is below SHAPE_MIN_BURN_DV. On an eccentric orbit an
// apsis can sit several km off target yet need ~0 m/s from the far
// apsis; executing that node just burns an iteration (and, done from
// a low periapsis, the trim is cheap — so skipping it lets the
// eccentricity-reducing set-pe run first WITHOUT the dV penalty of
// re-trimming AP later from a raised periapsis). Returns the finished
// burn LEX, the string "skip" (caller falls through to the next
// correction), or 0 when discarded.
LOCAL FUNCTION _apsisBurn {
    PARAMETER burnEta, burnTa, targetAlt, label, targets.
    LOCAL nd IS _planTangentBurnAt(burnEta, burnTa, targetAlt, label).
    // Cheap seed rejection avoids pointless refinement. The final node is
    // checked again after refinement by the same helper in _finishShapeNode.
    IF NOT _shapeNodeAboveMinimum(nd,label) { RETURN "skip". }
    RETURN _finishShapeNode(nd, label, targets).
}

LOCAL FUNCTION _shapeNodeAboveMinimum {
    PARAMETER nd.
    PARAMETER label.
    IF nd = 0 { RETURN FALSE. }
    LOCAL dv IS nd:DELTAV:MAG.
    LOCAL floorDv IS MAX(0,SHAPE_MIN_BURN_DV).
    IF dv > 0 AND dv >= floorDv { RETURN TRUE. }
    // Capture all node data before removal; no budget charge/alarm/wait.
    mLog("STATS shape decision=skip reason=below-execution-minimum label=" + label
        + " dv=" + dv + " minimumDv=" + floorDv + " eta=" + nd:ETA).
    SET _shapeMinimumSkipped TO TRUE.
    REMOVE nd.
    RETURN FALSE.
}

// ============================================================
// shapeNextBurn — plan the single most-needed correction burn.
// Returns LEX("node", nd, "label", text) or 0 when converged
// (or nothing useful can be planned).
//
// Priority: PLANE -> placed apsis -> major size changes -> AOP ->
// remaining apsis cleanup. Apsides come BEFORE the AoP rotation:
// tangential apsis
// burns never move the apsidal line, and rotating AoP at the
// (usually lower) target eccentricity is cheaper. Every non-plane
// burn is refined against nd:ORBIT before being returned. Each
// call re-reads the live orbit, so the sequence self-heals.
// ============================================================
// A safe ascent can finish slightly below SHAPE's stricter Pe floor.
// Raise Pe first, with a node which already passes that unchanged floor;
// never admit a below-floor apoapsis/plane node as a temporary exception.
LOCAL FUNCTION _shapeRepairPeriapsis {
    PARAMETER targets.
    LOCAL floorAlt IS _peFloor().
    IF SHIP:STATUS <> "ORBITING" OR NOT (SHIP:PERIAPSIS >= 0
            AND SHIP:ORBIT:ECCENTRICITY >= 0 AND SHIP:ORBIT:ECCENTRICITY < 1) {
        mLogError("SHAPE floor repair requires a bound orbit with positive periapsis.").
        RETURN 0.
    }
    IF SHIP:BODY:ATM:EXISTS AND SHIP:PERIAPSIS <= SHIP:BODY:ATM:HEIGHT {
        mLogError("SHAPE floor repair cannot coast through the atmosphere.").
        RETURN 0.
    }
    LOCAL precision IS BURN_TRIM_ABS_COMPLETE_DV.
    IF SHAPE_BURN_TOLERANCE > 0 {
        SET precision TO MIN(precision,MAX(0.001,SHAPE_BURN_TOLERANCE)).
    }
    // 4*r/v bounds far-apsis sensitivity for a raise toward circular.
    // Leave three residual budgets, and never aim exactly at the floor.
    LOCAL margin IS MAX(10,12*(SHIP:BODY:RADIUS+SHIP:APOAPSIS)
        *precision/MAX(0.01,_speedAtTa(180))).
    LOCAL headroom IS SHIP:APOAPSIS-floorAlt.
    IF NOT (headroom > 2*margin) {
        mLogError("SHAPE floor repair unavailable: Ap="+SHIP:APOAPSIS
            + " floor="+floorAlt+" requiredHeadroom="+(2*margin)).
        RETURN 0.
    }
    LOCAL repairPe IS floorAlt+MIN(MAX(margin,SHAPE_ALT_TOL),headroom/2).
    LOCAL eta IS ETA:APOAPSIS.
    IF eta < 60 { SET eta TO eta+SHIP:ORBIT:PERIOD. }
    // If a high Ap is wanted, a prograde burn at this legal, higher
    // apsis makes it the new Pe. Meet the floor AND raise Ap in one burn.
    IF targets:HASKEY("AP") AND targets["AP"] > SHIP:APOAPSIS+SHAPE_ALT_TOL {
        mLog("STATS shape floor-repair mode=raise-ap-from-ap currentPe="+SHIP:PERIAPSIS
            + " burnAltitude="+SHIP:APOAPSIS+" targetAp="+targets["AP"]+" floor="+floorAlt).
        LOCAL raised IS _apsisBurn(eta,180,targets["AP"],"set-pe-for-ap",targets).
        IF raised:ISTYPE("Lexicon") { RETURN raised. }
    }
    mLog("STATS shape floor-repair currentPe="+SHIP:PERIAPSIS+" targetPe="+repairPe
        + " floor="+floorAlt+" margin="+margin+" eta="+eta).
    LOCAL repair IS _apsisBurn(eta,180,repairPe,"floor-pe",LEXICON("PE",repairPe)).
    IF repair:ISTYPE("Lexicon") { RETURN repair. }
    RETURN 0.
}

// At current Ap, one velocity change can meet BOTH apsides when this
// radius lies inside the desired ellipse. A small radial component avoids
// waiting an extra revolution just to trim a nearly-correct Ap first.
// Only unconstrained AoP; price against the ordinary two tangent burns.
LOCAL FUNCTION _shapeCombinedOwned {
    PARAMETER nd.
    RETURN SHIP = KUNIVERSE:ACTIVEVESSEL AND HASNODE AND ALLNODES:LENGTH = 1 AND NEXTNODE = nd.
}

LOCAL FUNCTION _shapeCombinedApsides {
    PARAMETER targets.
    IF targets:HASKEY("AOP") OR ABORT OR HASNODE OR WARP <> 0
            OR SHIP <> KUNIVERSE:ACTIVEVESSEL { RETURN 0. }
    LOCAL mu IS SHIP:BODY:MU.
    LOCAL rb IS SHIP:BODY:RADIUS+SHIP:APOAPSIS.
    LOCAL rp IS SHIP:BODY:RADIUS+targets["PE"].
    LOCAL ra IS SHIP:BODY:RADIUS+targets["AP"].
    IF NOT (rp > 0 AND rp <= rb AND rb <= ra AND ra < SHIP:BODY:SOIRADIUS
            AND targets["PE"] >= _peFloor()) { RETURN 0. }
    LOCAL nowSpeed IS _speedAtTa(180).
    LOCAL desiredTangent IS SQRT(2*mu*rp*ra/(rp+ra))/rb.
    LOCAL radialSquared IS mu*(2/rb-2/(rp+ra))-desiredTangent^2.
    IF NOT (radialSquared >= -0.00001 AND radialSquared < 1e30) { RETURN 0. }
    LOCAL desiredRadial IS SQRT(MAX(0,radialSquared)).
    LOCAL progradeDv IS desiredTangent-nowSpeed.
    LOCAL cost IS SQRT(progradeDv^2+desiredRadial^2).
    LOCAL tangentFirst IS SQRT(mu*(2/rb-2/(rb+rp))).
    LOCAL tangentSecond IS SQRT(mu*(2/rp-2/(rp+ra))).
    LOCAL secondBefore IS SQRT(mu*(2/rp-2/(rp+rb))).
    LOCAL separateCost IS ABS(tangentFirst-nowSpeed)+ABS(tangentSecond-secondBefore).
    IF NOT (cost > 0 AND cost <= separateCost+0.05 AND cost < 1e30) { RETURN 0. }
    LOCAL burnEta IS ETA:APOAPSIS.
    IF burnEta < 60 { SET burnEta TO burnEta+SHIP:ORBIT:PERIOD. }
    LOCAL nd IS NODE(TIME:SECONDS+burnEta,desiredRadial,0,progradeDv).
    ADD nd. WAIT 0.1.
    IF NOT _shapeCombinedOwned(nd) { yieldToPrompt(). RETURN 0. }
    LOCAL currentNormal IS planeNormalFromIncLan(SHIP:ORBIT:INCLINATION,SHIP:ORBIT:LAN).
    LOCAL solved IS FALSE.
    FOR sign_ IN LIST(1,-1) {
        SET nd:RADIALOUT TO sign_*desiredRadial.
        WAIT 0.05.
        IF NOT _shapeCombinedOwned(nd) OR ABORT {
            IF _shapeCombinedOwned(nd) { REMOVE nd. WAIT 0.02. }
            yieldToPrompt(). RETURN 0.
        }
        IF NOT _nodeUnsafe(nd) AND NOT nd:ORBIT:HASNEXTPATCH
                AND ABS(nd:ORBIT:APOAPSIS-targets["AP"]) <= SHAPE_ALT_TOL
                AND ABS(nd:ORBIT:PERIAPSIS-targets["PE"]) <= SHAPE_ALT_TOL
                AND _planeErrOf(nd:ORBIT,currentNormal) <= SHAPE_ANG_TOL {
            SET solved TO TRUE. BREAK.
        }
    }
    IF NOT solved {
        REMOVE nd. WAIT 0.02.
        RETURN 0.
    }
    IF NOT _shapeNodeAboveMinimum(nd,"set-apsides") { RETURN 0. }
    mLog("STATS shape combined-apsides dv="+nd:DELTAV:MAG+" separateDv="+separateCost
        +" eta="+nd:ETA+" prograde="+nd:PROGRADE+" radial="+nd:RADIALOUT
        +" predictedAp="+nd:ORBIT:APOAPSIS+" predictedPe="+nd:ORBIT:PERIAPSIS
        +" tolerance="+SHAPE_ALT_TOL+" aopFree=True").
    RETURN LEX("node",nd,"label","set-apsides").
}

// Ordering estimate only: when resizing costs at most a tenth of the
// outstanding apsidal rotation, leave those trims until after the rotation.
// Metres outside the final tolerance are not a useful measure of which burn
// is major: a6km Ap error here can cost0.06m/s while AoP needs20m/s.
// Analytic impulses compare the operations without creating trial nodes;
// native refinement, minimum dV, safety and final convergence still govern.
LOCAL FUNCTION _shapeCheapApsisCleanup {
    PARAMETER targets, aopError.
    LOCAL rp IS SHIP:BODY:RADIUS + SHIP:PERIAPSIS.
    LOCAL ra IS SHIP:BODY:RADIUS + SHIP:APOAPSIS.
    LOCAL mu IS SHIP:BODY:MU.
    IF NOT (rp > 0 AND ra >= rp AND ra < 1e30 AND mu > 0 AND mu < 1e30) {
        RETURN FALSE.
    }
    LOCAL span IS rp + ra.
    LOCAL cleanupDv IS 0.
    IF targets:HASKEY("AP") {
        LOCAL wantRa IS SHIP:BODY:RADIUS + targets["AP"].
        IF NOT (wantRa >= rp AND wantRa < 1e30) { RETURN FALSE. }
        SET cleanupDv TO cleanupDv + ABS(SQRT(mu*(2/rp-2/(rp+wantRa)))
            - SQRT(mu*(2/rp-2/span))).
    }
    IF targets:HASKEY("PE") {
        LOCAL wantRp IS SHIP:BODY:RADIUS + targets["PE"].
        IF NOT (wantRp > 0 AND wantRp <= ra) { RETURN FALSE. }
        SET cleanupDv TO cleanupDv + ABS(SQRT(mu*(2/ra-2/(ra+wantRp)))
            - SQRT(mu*(2/ra-2/span))).
    }
    LOCAL ecc IS (ra-rp)/span.
    LOCAL rotationDv IS 2*SQRT(mu*span/(2*rp*ra))*ecc*ABS(SIN(aopError/2)).
    RETURN rotationDv > 0 AND cleanupDv <= 0.1*rotationDv.
}

GLOBAL FUNCTION shapeNextBurn {
    PARAMETER targets.

    IF SHIP:PERIAPSIS < _peFloor() { RETURN _shapeRepairPeriapsis(targets). }
    LOCAL errs IS shapeErrors(targets).
    LOCAL altTol IS SHAPE_ALT_TOL.
    LOCAL angTol IS SHAPE_ANG_TOL.
    LOCAL aopTol IS SHAPE_AOP_TOL.
    LOCAL needAp2 IS errs:HASKEY("AP") AND ABS(errs["AP"]) > altTol.
    LOCAL needPe2 IS errs:HASKEY("PE") AND ABS(errs["PE"]) > altTol.
    // Ordering only: final convergence still uses the exact configured
    // tolerances. Do not wait a revolution for a barely-outside Ap trim
    // before a major Pe raise, or before the remaining apsidal rotation.
    LOCAL nearAp IS NOT needAp2 OR ABS(errs["AP"]) <= 2*altTol.
    LOCAL nearPe IS NOT needPe2 OR ABS(errs["PE"]) <= 2*altTol.
    LOCAL peFirst IS needAp2 AND needPe2 AND nearAp AND NOT nearPe
        AND targets["PE"] > SHIP:PERIAPSIS.
    LOCAL aopFirst IS FALSE.
    IF errs:HASKEY("AOP") AND ABS(errs["AOP"]) > aopTol
            AND SHIP:ORBIT:ECCENTRICITY >= NEAR_CIRC_ECC {
        SET aopFirst TO (nearAp AND nearPe) OR _shapeCheapApsisCleanup(targets,errs["AOP"]).
    }

    // --- 1. If a high AP target is requested, get to the slow
    // side before paying for a big plane/LAN correction. A low
    // capture orbit can make a 90deg plane burn look like an
    // escape burn; raising AP first makes the later plane match
    // cheaper and safer.
    IF errs:HASKEY("PLANE") AND errs["PLANE"] > angTol
            AND needAp2
            AND targets["AP"] > SHIP:APOAPSIS + altTol
            AND targets["AP"] >= SHIP:PERIAPSIS {
        // Polar planes intersect at the poles, so a LAN turn there keeps
        // the apsidal direction. If the old Ap already points near the
        // desired Pe, make it Pe instead of rotating the ellipse ~180 deg.
        IF SHAPE_LOCAL_BODY <> "" AND needPe2 AND targets["PE"] > SHIP:APOAPSIS AND errs:HASKEY("AOP")
                AND ABS(errs["AOP"]) > 165 AND targets:HASKEY("INC")
                AND ABS(targets["INC"]-90) < 0.1 AND ABS(SHIP:ORBIT:INCLINATION-90) < 0.1
                AND SHIP:ORBIT:ECCENTRICITY < 0.05 {
            LOCAL etaFlip IS ETA:APOAPSIS.
            IF etaFlip < 60 { SET etaFlip TO etaFlip + SHIP:ORBIT:PERIOD. }
            LOCAL flip IS _apsisBurn(etaFlip,180,targets["AP"],"set-pe-for-ap",targets).
            IF flip:ISTYPE("Lexicon") { RETURN flip. }
        }
        LOCAL etaPe0 IS ETA:PERIAPSIS.
        IF etaPe0 < 60 { SET etaPe0 TO etaPe0 + SHIP:ORBIT:PERIOD. }
        LOCAL r0 IS _apsisBurn(etaPe0, 0, targets["AP"], "set-ap", targets).
        IF r0:ISTYPE("Lexicon") { RETURN r0. }
    }

    // --- 2. Orbit plane (INC + LAN in one burn) ---
    IF errs:HASKEY("PLANE") AND errs["PLANE"] > angTol {
        LOCAL tInc IS SHIP:ORBIT:INCLINATION.
        LOCAL tLan IS SHIP:ORBIT:LAN.
        IF targets:HASKEY("INC") { SET tInc TO targets["INC"]. }
        IF targets:HASKEY("LAN") { SET tLan TO targets["LAN"]. }
        LOCAL nd IS planPlaneMatch(tInc, tLan).
        IF nd <> 0 {
            IF _shapeNodeAboveMinimum(nd,"plane") { RETURN LEX("node", nd, "label", "plane"). }
        }
    }

    // --- 3. Near-circular start with a requested AoP: establish
    // eccentricity at the right place instead of fighting an
    // undefined apsidal line. Burn where the periapsis belongs. ---
    IF SHIP:ORBIT:ECCENTRICITY < NEAR_CIRC_ECC
            AND targets:HASKEY("AOP")
            AND _targetEcc(targets) >= MIN_AOP_TARGET_ECC
            AND (targets:HASKEY("AP") OR targets:HASKEY("PE")) {
        LOCAL needAp IS errs:HASKEY("AP") AND ABS(errs["AP"]) > altTol.
        LOCAL needPe IS errs:HASKEY("PE") AND ABS(errs["PE"]) > altTol.
        IF needAp OR needPe {
            LOCAL rNowAlt IS SHIP:ALTITUDE.
            IF targets:HASKEY("AP") AND targets["AP"] > rNowAlt {
                // Burn prograde at the desired Pe location, raising
                // the opposite side to AP — the burn point becomes Pe.
                LOCAL ta1 IS _placedApsisTa(targets["AOP"]).
                LOCAL eta1 IS etaToTrueAnomaly(ta1).
                IF eta1 < 60 { SET eta1 TO eta1 + SHIP:ORBIT:PERIOD. }
                LOCAL rp IS _apsisBurn(eta1, ta1, targets["AP"], "placed-pe", targets).
                IF rp:ISTYPE("Lexicon") { RETURN rp. }
            } ELSE IF targets:HASKEY("PE") {
                // Shrinking orbit: burn retrograde at the desired AP
                // location (AoP+180), lowering the opposite side to PE.
                LOCAL ta2 IS _placedApsisTa(targets["AOP"] + 180).
                LOCAL eta2 IS etaToTrueAnomaly(ta2).
                IF eta2 < 60 { SET eta2 TO eta2 + SHIP:ORBIT:PERIOD. }
                LOCAL rp IS _apsisBurn(eta2, ta2, targets["PE"], "placed-ap", targets).
                IF rp:ISTYPE("Lexicon") { RETURN rp. }
            }
        }
    }

    // --- 4 & 5. Major apsis changes before AoP rotation, which is
    // cheaper at the (usually lower) target eccentricity. Leave small
    // apsis cleanup until after the rotation. An Ap target below the
    // current Pe cannot be set from Pe, so fix Pe first then. ---
    IF needAp2 AND needPe2 AND NOT targets:HASKEY("AOP") {
        LOCAL combined IS _shapeCombinedApsides(targets).
        IF combined:ISTYPE("Lexicon") { RETURN combined. }
        IF ABORT OR phaseShouldYield { RETURN 0. }
    }
    IF needAp2 AND NOT peFirst AND NOT aopFirst
            AND targets["AP"] + altTol >= SHIP:PERIAPSIS {
        LOCAL etaPe IS ETA:PERIAPSIS.
        IF etaPe < 60 { SET etaPe TO etaPe + SHIP:ORBIT:PERIOD. }
        // A tangent burn cannot put Ap below its own burn altitude. If
        // current Pe already lies inside the requested Ap corridor, a
        // circular orbit there is acceptable; do not require an otherwise
        // unexecutable far-Ap Pe trim before this major size reduction.
        LOCAL reachableAp IS MAX(targets["AP"],SHIP:PERIAPSIS).
        IF reachableAp > targets["AP"] {
            mLog("STATS shape apsis-within-tolerance label=set-ap requestedAp="+targets["AP"]
                + " reachableAp="+reachableAp+" tolerance="+altTol).
        }
        LOCAL r4 IS _apsisBurn(etaPe, 0, reachableAp, "set-ap", targets).
        IF r4:ISTYPE("Lexicon") { RETURN r4. }
    }
    IF needPe2 AND NOT aopFirst {
        IF peFirst { mLog("STATS shape order=pe-before-ap reason=major-pe-raise apError="+errs["AP"]+" peError="+errs["PE"]). }
        LOCAL etaAp IS ETA:APOAPSIS.
        IF etaAp < 60 { SET etaAp TO etaAp + SHIP:ORBIT:PERIOD. }
        LOCAL r5 IS _apsisBurn(etaAp, 180, targets["PE"], "set-pe", targets).
        IF r5:ISTYPE("Lexicon") { RETURN r5. }
    }

    // --- 5. Argument of periapsis (in-plane apsidal rotation) ---
    IF errs:HASKEY("AOP") AND ABS(errs["AOP"]) > aopTol
            AND SHIP:ORBIT:ECCENTRICITY >= NEAR_CIRC_ECC {
        IF aopFirst {
            mLog("STATS shape order=aop-before-cleanup tolerance="+altTol
                + _errorSummary(errs)).
        }
        LOCAL aopBurn IS _finishShapeNode(
            planAoPChange(targets["AOP"],aopTol), "aop", targets).
        IF aopBurn:ISTYPE("Lexicon") { RETURN aopBurn. }
    }
    IF needAp2 AND targets["AP"] + altTol < SHIP:PERIAPSIS {
        // AP target below current Pe and PE already in tolerance:
        // dip via the Ap burn anyway; next round restores PE.
        LOCAL etaAp2 IS ETA:APOAPSIS.
        IF etaAp2 < 60 { SET etaAp2 TO etaAp2 + SHIP:ORBIT:PERIOD. }
        LOCAL r6 IS _apsisBurn(etaAp2, 180, targets["AP"], "set-pe-for-ap", targets).
        IF r6:ISTYPE("Lexicon") { RETURN r6. }
    }

    RETURN 0.
}

// Conic refinement can take many instructions. At high warp its candidate
// epoch can pass before planning finishes; never plan or retry on rails.
LOCAL FUNCTION _shapePlanningReady {
    SET WARP TO 0.
    UNTIL KUNIVERSE:TIMEWARP:ISSETTLED OR ABORT { WAIT 0.05. }
    RETURN NOT ABORT.
}

LOCAL FUNCTION _shapeNodeTimingReady {
    PARAMETER nd.
    IF ABORT { RETURN FALSE. }
    IF WARP = 0 AND KUNIVERSE:TIMEWARP:ISSETTLED
            AND nd:ETA >= 60 AND nd:ETA < 1e30 { RETURN TRUE. }
    mLogWarn("STATS shape timing reason=insufficient-node-lead eta=" + nd:ETA
        + " warp=" + WARP + " budgetCharged=False").
    REMOVE nd.
    RETURN FALSE.
}

LOCAL FUNCTION _shapeReserveBurn {
    PARAMETER nd.
    IF SHAPE_LOCAL_BODY <> "" AND (nd:ORBIT:BODY <> SHIP:BODY OR nd:ORBIT:HASNEXTPATCH) {
        mLogError("SHAPE: proposed orbit leaves "+SHAPE_LOCAL_BODY+" or encounters another body. No burn.").
        REMOVE nd. yieldToPrompt(). RETURN FALSE.
    }
    LOCAL id IS SHIP:BODY:NAME + ":" + stateGetNum("launch_time", 0).
    IF stateGet("shape_budget_id", "") <> id {
        stateSet("shape_budget_id", id).
        stateSet("shape_budget_spent", 0).
    }
    LOCAL spent IS stateGetNum("shape_budget_spent", 0).
    LOCAL cost IS nd:DELTAV:MAG.
    LOCAL remaining IS SHIP:DELTAV:VACUUM.
    LOCAL burnOk IS SHAPE_DV_CAP < 0 OR cost <= SHAPE_DV_CAP.
    LOCAL totalOk IS SHAPE_TOTAL_DV_CAP < 0 OR spent + cost <= SHAPE_TOTAL_DV_CAP.
    LOCAL reserveOk IS SHAPE_RESERVE_DV < 0 OR remaining - cost >= SHAPE_RESERVE_DV.
    LOCAL allowed IS burnOk AND totalOk AND reserveOk.
    mLog("STATS shape budget dv=" + ROUND(cost, 2)
        + " spent=" + ROUND(spent, 2)
        + " remainingVacDv=" + ROUND(remaining, 1)
        + " burnCap=" + SHAPE_DV_CAP + " totalCap=" + SHAPE_TOTAL_DV_CAP
        + " reserveDv=" + SHAPE_RESERVE_DV
        + " burnOk=" + burnOk + " totalOk=" + totalOk + " reserveOk=" + reserveOk
        + " allowed=" + allowed).
    IF NOT allowed {
        REMOVE nd.
        IF NOT (remaining > 0 AND remaining < 1e30) {
            mLogWarn("SHAPE: stock fuel estimate is empty/unavailable; wake the probe core and check active-vessel/staging dV. Reserve not waived.").
            yieldToPrompt(). RETURN FALSE.
        }
        mLogWarn("SHAPE: correction exceeds mission budget; retaining current orbit. "
            + "Review landing feasibility before skipping this phase.").
        yieldToPrompt().
        RETURN FALSE.
    }
    stateSet("shape_budget_spent", spent + cost).
    RETURN TRUE.
}

// Explicit manual survey changes share the same cumulative allowance.
GLOBAL FUNCTION shapeReserveBurn {
    PARAMETER nd.
    RETURN _shapeReserveBurn(nd).
}

// The shape ledger was charged before the executor entered solar coast.
// Only reuse a single, never-started burn for this exact flight.
GLOBAL FUNCTION shapeScheduled {
    PARAMETER nd, phaseLabel, available, stamp.
    IF NOT HASNODE OR ALLNODES:LENGTH <> 1 OR NEXTNODE <> nd OR phaseShouldYield
            OR stateGet("phase","") <> phaseLabel
            OR stateGet("burn_phase","") <> phaseLabel
            OR stateGet("burn_pending","") <> "true" OR stateGet("burn_started","") <> "false"
            OR stateGet("burn_status","") <> "" OR stateGet("burn_body","") <> SHIP:BODY:NAME
            OR stateGet("burn_mission_id","") <> stateGet("mission_id","")
            OR stateGetNum("burn_launch_time",-1) <> stateGetNum("launch_time",0)
            OR stateGet("shape_budget_id","") <> SHIP:BODY:NAME+":"+stateGetNum("launch_time",0) {
        mLogError("STATS shape scheduled reject=ownership phase="+phaseLabel+" nodes="+ALLNODES:LENGTH
            +" savedPhase="+stateGet("burn_phase","")+" started="+stateGet("burn_started","")
            +" ledger="+stateGet("shape_budget_id","")).
        RETURN FALSE.
    }
    LOCAL cost IS nd:DELTAV:MAG.
    LOCAL spent IS stateGetNum("shape_budget_spent",-1).
    LOCAL savedDv IS stateGetNum("burn_dv",-1).
    LOCAL shift IS nd:TIME-stateGetNum("burn_node_time",-1).
    LOCAL axesDv IS SQRT(nd:RADIALOUT^2+nd:NORMAL^2+nd:PROGRADE^2).
    // Check the node settings separately from the live remaining vector.
    // The executor refreshes burn_dv on resume. Keep the original stamp
    // as the reference so repeated waits cannot accumulate small edits.
    LOCAL drift IS 0.001.
    LOCAL planned IS savedDv.
    IF phaseLabel = "SHAPE" AND stamp:LENGTH = 4 {
        SET planned TO SQRT(stamp[1]^2+stamp[2]^2+stamp[3]^2).
        SET drift TO MAX(drift,MIN(0.05,planned*0.0001)).
    }
    IF NOT (ABS(shift) < 0.5 AND ABS(axesDv-planned) < 0.001 AND ABS(cost-planned) < drift
            AND ABS(savedDv-planned) < drift) {
        mLogError("STATS shape scheduled reject=node dt="+shift+" axesDv="+axesDv+" liveDv="+cost+" savedDv="+savedDv).
        RETURN FALSE.
    }
    IF NOT (cost > 0 AND cost >= SHAPE_MIN_BURN_DV AND cost < 1e30
            AND spent+0.001 >= planned AND spent < 1e30
            AND (SHAPE_DV_CAP < 0 OR cost <= SHAPE_DV_CAP)
            AND (SHAPE_TOTAL_DV_CAP < 0 OR spent+MAX(0,cost-planned) <= SHAPE_TOTAL_DV_CAP)
            AND available >= cost+MAX(0,SHAPE_RESERVE_DV) AND available < 1e30) {
        mLogError("STATS shape scheduled reject=budget dv="+cost+" spent="+spent+" available="+available
            +" reserve="+SHAPE_RESERVE_DV).
        RETURN FALSE.
    }
    IF stamp:LENGTH = 0 {
        // Older saves recorded time and magnitude only. Require a tangent burn.
        IF NOT (ABS(nd:NORMAL) < 0.001 AND ABS(nd:RADIALOUT) < 0.001) {
            mLogError("STATS shape scheduled reject=legacy-nontangent"). RETURN FALSE.
        }
    } ELSE IF NOT (stamp:LENGTH = 4 AND ABS(nd:TIME-stamp[0]) < 0.001
            AND ABS(nd:RADIALOUT-stamp[1]) < 0.001 AND ABS(nd:NORMAL-stamp[2]) < 0.001
            AND ABS(nd:PROGRADE-stamp[3]) < 0.001) {
        mLogError("STATS shape scheduled reject=edited-vector"). RETURN FALSE.
    }
    LOCAL path_ IS nd:ORBIT.
    IF path_:BODY <> SHIP:BODY OR path_:HASNEXTPATCH
            OR NOT (path_:ECCENTRICITY >= 0 AND path_:ECCENTRICITY < 1
                AND path_:PERIAPSIS >= shapePeFloor() AND path_:APOAPSIS >= path_:PERIAPSIS
                AND path_:APOAPSIS+SHIP:BODY:RADIUS < SHIP:BODY:SOIRADIUS) {
        mLogError("STATS shape scheduled reject=orbit body="+path_:BODY:NAME+" nextPatch="+path_:HASNEXTPATCH
            +" pe="+path_:PERIAPSIS+" ap="+path_:APOAPSIS).
        RETURN FALSE.
    }
    RETURN TRUE.
}

LOCAL FUNCTION _retaskIgnition {
    PARAMETER nd.
    IF ABORT OR WARP <> 0 OR NOT KUNIVERSE:TIMEWARP:ISSETTLED OR SHIP <> KUNIVERSE:ACTIVEVESSEL
            OR SHIP:BODY:NAME <> SHAPE_LOCAL_BODY OR SHIP:STATUS <> "ORBITING" OR SHIP:ORBIT:HASNEXTPATCH
            OR NOT (SHIP:THRUST >= 0 AND SHIP:THRUST <= 0.001 AND SHIP:AVAILABLETHRUST > 0
                AND SHIP:CONTROL:MAINTHROTTLE <= 0 AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0)
            OR stateGet("mission_id","") = "" OR stateGetNum("launch_time",0) <= 0 {
        mLogError("STATS shape scheduled reject=context active="+(SHIP = KUNIVERSE:ACTIVEVESSEL)
            +" abort="+ABORT+" thrust="+SHIP:THRUST+" available="+SHIP:AVAILABLETHRUST
            +" throttle="+SHIP:CONTROL:MAINTHROTTLE+" pilot="+SHIP:CONTROL:PILOTMAINTHROTTLE).
        RETURN FALSE.
    }
    LOCAL stamp IS stateGet("burn_shape_node",LIST()).
    IF NOT shapeScheduled(nd,"SHAPE",SHIP:DELTAV:VACUUM,stamp) { RETURN FALSE. }
    IF stamp:LENGTH > 0 {
        IF stateGet("burn_shape_target","") = _retaskTarget() { RETURN TRUE. }
        mLogError("STATS shape scheduled reject=changed-target"). RETURN FALSE.
    }
    // Earlier versions saved only UT and magnitude. Admit only the
    // prograde raise that makes the old apoapsis the new periapsis.
    IF nd:PROGRADE > 0 AND SHAPE_PE > SHIP:APOAPSIS AND SHAPE_AP > SHAPE_PE
        AND ABS(nd:ORBIT:APOAPSIS-SHAPE_AP) <= SHAPE_ALT_TOL
        AND ABS(nd:ORBIT:PERIAPSIS-SHIP:APOAPSIS) < 100 { RETURN TRUE. }
    mLogError("STATS shape scheduled reject=legacy-raise apError="+(nd:ORBIT:APOAPSIS-SHAPE_AP)
        +" peError="+(nd:ORBIT:PERIAPSIS-SHIP:APOAPSIS)).
    RETURN FALSE.
}

LOCAL FUNCTION _retaskTarget {
    RETURN ""+SHAPE_AP+"/"+SHAPE_PE+"/"+SHAPE_INC+"/"+SHAPE_LAN+"/"+SHAPE_AOP.
}

LOCAL FUNCTION _resumeRetask {
    LOCAL startUt IS stateGetNum("burn_start_time",-1).
    IF NOT HASNODE OR NOT (startUt >= TIME:SECONDS+60 AND startUt <= NEXTNODE:TIME)
            OR NOT _retaskIgnition(NEXTNODE) {
        mLogError("SHAPE retask held. Ignition lead="+(startUt-TIME:SECONDS)+"s, minimum 60s. Node retained.").
        PRINT "To cancel a matching unflown plan, run RUNPATH("+CHAR(34)+"0:/cmd/shaperetry.ks"
            +CHAR(34)+","+CHAR(34)+"unflown"+CHAR(34)+"). then REBOOT.".
        RETURN FALSE.
    }
    mLogSummary("STATS shape resume status=scheduled-unflown dv="+NEXTNODE:DELTAV:MAG
        +" spent="+stateGetNum("shape_budget_spent",0)).
    RETURN _executeRetask().
}

LOCAL FUNCTION _executeRetask {
    RETURN executeManeuver(0,_retaskIgnition@,TRUE).
}

LOCAL FUNCTION _shapeRecoverResidual {
    PARAMETER phaseLabel.
    IF NOT (SHAPE_RESERVE_DV < 0 OR SHIP:DELTAV:VACUUM >= SHAPE_RESERVE_DV) { RETURN FALSE. }
    LOCAL achievedTrim IS 0.
    IF phaseLabel = "SHAPE" AND SHAPE_BURN_TOLERANCE > 0 AND maneuverBurnInterrupted() {
        LOCAL requested IS shapeTargets().
        IF requested:LENGTH > 0 AND shapeConverged(requested) {
            SET achievedTrim TO MIN(BURN_TRIM_ABS_COMPLETE_DV, MAX(0.001, SHAPE_BURN_TOLERANCE)).
        }
    }
    LOCAL parkingTrim IS achievedTrim > 0 AND SHAPE_OPERATIONAL_TOLERANCE > 0
        AND stateGet("engine_thrust_restore",LIST()):LENGTH = 0.
    RETURN orbitBurnRecover(phaseLabel,_peFloor(),-1,achievedTrim,parkingTrim).
}

LOCAL FUNCTION _shapeInterruptedHold {
    PARAMETER phaseLabel.
    IF NOT maneuverBurnInterrupted() {
        IF HASNODE {
            LOCAL receipt IS stateGet("orbit_burn_recovery",LEXICON()).
            IF receipt:HASKEY("PHASE") AND receipt["PHASE"] = phaseLabel {
                mLogError(phaseLabel + ": new node after reconciled burn; preserving it for review.").
                yieldToPrompt(). RETURN TRUE.
            }
        }
        RETURN FALSE.
    }
    IF _shapeRecoverResidual(phaseLabel) { RETURN FALSE. }
    mLogError(phaseLabel + ": interrupted burn retained; inspect node/orbit before replanning.").
    IF phaseLabel = "SHAPE" {
        PRINT "RUNPATH(" + CHAR(34) + "0:/cmd/shaperetry.ks" + CHAR(34) + "). then REBOOT. to replan from the achieved orbit.".
    }
    yieldToPrompt().
    RETURN TRUE.
}

LOCAL FUNCTION _runShapePhase {
    PARAMETER phaseLabel.
    PARAMETER prefix.
    SET _shapeMinimumSkipped TO FALSE.
    IF NOT _shapePlanningReady() { yieldToPrompt(). RETURN. }

    LOCAL targets IS shapeTargetsWithPrefix(prefix).
    IF targets:LENGTH = 0 {
        mLog(phaseLabel + ": no " + prefix + "* targets configured — skipping.").
        nextPhase(xferSeq).
        RETURN.
    }

    mLog(phaseLabel + " targets: " + _targetSummary(targets)).
    mLog("STATS " + phaseLabel:TOLOWER + " setup" + _targetSummary(targets)
        + _errorSummary(shapeErrors(targets))
        + " altTolerance=" + SHAPE_ALT_TOL + " planeTolerance=" + SHAPE_ANG_TOL
        + " aopTolerance=" + SHAPE_AOP_TOL + " minimumDv=" + SHAPE_MIN_BURN_DV
        + " burnTolerance=" + SHAPE_BURN_TOLERANCE + " peFloor=" + _peFloor()).
    IF targets:HASKEY("PE") AND targets["PE"] + SHAPE_ALT_TOL < _peFloor() {
        mLogError(phaseLabel + ": requested periapsis corridor is below the safety floor; review profile."
            + " targetPe=" + targets["PE"] + " tolerance=" + SHAPE_ALT_TOL
            + " peFloor=" + _peFloor()).
        yieldToPrompt(). RETURN.
    }
    IF _shapeInterruptedHold(phaseLabel) { RETURN. }

    LOCAL burns IS 0.
    LOCAL checkout IS phaseLabel = "DEPARTURE_SHAPE" AND xferSeq:CONTAINS("ALTITUDE_CHECK").
    LOCAL retask IS phaseLabel = "SHAPE" AND SHAPE_LOCAL_BODY <> "".
    IF HASNODE AND (checkout OR retask) {
        LOCAL flown IS FALSE.
        IF checkout { SET flown TO checkoutResumeShape(). }
        ELSE { SET flown TO _resumeRetask(). }
        IF NOT flown AND maneuverBurnInterrupted() { SET flown TO _shapeRecoverResidual(phaseLabel). }
        IF NOT flown OR phaseShouldYield OR ABORT OR HASNODE { yieldToPrompt(). RETURN. }
        SET burns TO 1.
        WAIT 2.
        IF HASNODE OR (checkout AND NOT checkoutShapeReady()) { yieldToPrompt(). RETURN. }
    }
    UNTIL shapeConverged(targets) OR burns >= MAX_SHAPE_BURNS {
        IF NOT _shapePlanningReady() { yieldToPrompt(). RETURN. }
        UNTIL NOT HASNODE {
            IF checkout OR retask { yieldToPrompt(). RETURN. }
            REMOVE NEXTNODE. WAIT 0.1.
        }
        LOCAL planned IS shapeNextBurn(targets).
        IF planned = 0 {
            mLogWarn(phaseLabel + ": no further burn plannable"
                + _errorSummary(shapeErrors(targets))).
            BREAK.
        }
        SET burns TO burns + 1.
        mLog(phaseLabel + " burn " + burns + ": " + planned["label"]).
        LOCAL success IS FALSE.
        LOCAL retries IS 0.
        UNTIL success {
            IF NOT _shapeNodeAboveMinimum(NEXTNODE,planned["label"]) {
                mLogWarn(phaseLabel + ": node fell below the execution minimum; phase retained"
                    + _errorSummary(shapeErrors(targets))).
                yieldToPrompt(). RETURN.
            }
            IF NOT _shapeNodeTimingReady(NEXTNODE) { yieldToPrompt(). RETURN. }
            IF NOT _shapeReserveBurn(NEXTNODE) { RETURN. }
            IF checkout OR retask {
                LOCAL stamp IS LIST(NEXTNODE:TIME,NEXTNODE:RADIALOUT,NEXTNODE:NORMAL,NEXTNODE:PROGRADE).
                IF checkout { stateSet("burn_checkout_node",stamp). }
                ELSE {
                    stateSet("burn_shape_node",stamp).
                    stateSet("burn_shape_target",_retaskTarget()).
                }
            }
            mLog("STATS shape execution label=" + planned["label"]
                + " dv=" + NEXTNODE:DELTAV:MAG + " minimumDv=" + SHAPE_MIN_BURN_DV
                + " eta=" + ROUND(NEXTNODE:ETA,1) + _errorSummary(shapeErrors(targets))).
            // Scope precision to this burn, including failed executor exits.
            // A small node must not be declared complete by the usual0.05m/s
            // residual. Never loosen an already stricter executor setting.
            LOCAL savedAbsTol IS BURN_TRIM_ABS_COMPLETE_DV.
            LOCAL savedMaxTol IS BURN_TRIM_COMPLETE_MAX_DV.
            IF SHAPE_BURN_TOLERANCE > 0 {
                SET BURN_TRIM_ABS_COMPLETE_DV TO MIN(savedAbsTol, MAX(0.001, SHAPE_BURN_TOLERANCE)).
                SET BURN_TRIM_COMPLETE_MAX_DV TO MIN(savedMaxTol, BURN_TRIM_ABS_COMPLETE_DV).
            }
            IF retask {
                SET success TO _executeRetask().
            } ELSE IF phaseLabel = "SHAPE" AND SHAPE_BURN_TOLERANCE > 0 AND SHAPE_BURN_TOLERANCE <= 0.05
                    AND SHAPE_OPERATIONAL_TOLERANCE > 0
                    AND (planned["label"] = "set-pe" OR planned["label"] = "set-ap")
                    AND NEXTNODE:DELTAV:MAG <= 1 {
                SET success TO executeManeuver(ORBIT_RESIDUAL_RECOVERY_DV).
            } ELSE {
                SET success TO executeManeuver().
            }
            SET BURN_TRIM_ABS_COMPLETE_DV TO savedAbsTol.
            SET BURN_TRIM_COMPLETE_MAX_DV TO savedMaxTol.
            IF NOT success { SET success TO _shapeRecoverResidual(phaseLabel). }
            IF phaseShouldYield OR ABORT { yieldToPrompt(). RETURN. }
            IF NOT success {
                IF _shapeInterruptedHold(phaseLabel) { RETURN. }
                SET retries TO retries + 1.
                IF (checkout OR retask) AND HASNODE { yieldToPrompt(). RETURN. }
                IF retries >= MAX_RETRIES {
                    mLogError(phaseLabel + ": burn " + planned["label"]
                        + " failed after " + retries + " attempts — halting.").
                    RETURN.
                }
                mLog(phaseLabel + ": burn missed (attempt " + retries + ") — replanning.").
                WAIT 10.
                UNTIL NOT HASNODE {
                    IF checkout OR retask { yieldToPrompt(). RETURN. }
                    REMOVE NEXTNODE. WAIT 0.1.
                }
                IF NOT _shapePlanningReady() { yieldToPrompt(). RETURN. }
                LOCAL replanned IS shapeNextBurn(targets).
                IF replanned = 0 { SET success TO TRUE. }
                ELSE { SET planned TO replanned. }
            }
        }
        WAIT 2.
    }

    LOCAL finalErrs IS shapeErrors(targets).
    LOCAL ok IS shapeConverged(targets).
    orbitSummary().
    mLog("STATS " + phaseLabel:TOLOWER + " result solved=" + ok
        + " burns=" + burns
        + _errorSummary(finalErrs)).
    IF ok {
        mLog(phaseLabel + " complete in " + burns + " burns" + _errorSummary(finalErrs)).
        nextPhase(xferSeq).
        RETURN.
    }
    // Unconverged is an OPERATOR decision, never a silent advance
    // (flight-found: a discarded burn marched the mission on to
    // RELAY_OPS with a 68km Pe error still on the books).
    mLogError(phaseLabel + " unconverged after " + burns + " burns"
        + _errorSummary(finalErrs)).
    PRINT " ".
    PRINT "  " + phaseLabel + " UNCONVERGED — holding this phase.".
    IF _shapeMinimumSkipped {
        PRINT "  Sub-minimum corrections were skipped; requested orbit tolerances still apply.".
        PRINT "  Review the remaining errors and minimum before changing phase or tolerances.".
    }
    PRINT "  Reboot to replan, or setphase to skip:".
    PRINT "  RUNPATH(" + CHAR(34) + "0:/cmd/setphase.ks" + CHAR(34)
        + ", " + CHAR(34) + "<NEXT_PHASE>" + CHAR(34) + ").".
    yieldToPrompt().
}

// ============================================================
// phaseShape — phase handler. Plans and executes one burn at a
// time, re-measuring the live orbit between burns, until every
// requested element is in tolerance or the burn budget runs out.
// ============================================================
GLOBAL FUNCTION phaseShape {
    IF SHAPE_LOCAL_BODY <> "" AND (SHIP:BODY:NAME <> SHAPE_LOCAL_BODY
            OR SHIP:STATUS <> "ORBITING" OR SHIP:ORBIT:HASNEXTPATCH
            OR (HASNODE AND NOT maneuverBurnInterrupted() AND stateGet("burn_pending","") <> "true")) {
        mLogError("SHAPE retask needs stable orbit at "+SHAPE_LOCAL_BODY+" with no unrelated node.").
        yieldToPrompt(). RETURN.
    }
    LOCAL priorAlt IS SHAPE_ALT_TOL.
    IF SHAPE_OPERATIONAL_TOLERANCE > 0 {
        SET SHAPE_ALT_TOL TO shapeOperationalAltitudeTolerance(shapeTargets(),priorAlt,SHAPE_MIN_BURN_DV).
        mLog("STATS shape accuracy policy=operational configuredAltTolerance="+priorAlt
            + " altTolerance="+SHAPE_ALT_TOL+" acceleration="+SHIP:AVAILABLETHRUST/MAX(0.01,SHIP:MASS)).
    }
    _runShapePhase("SHAPE", "SHAPE_").
    SET SHAPE_ALT_TOL TO priorAlt.
}

// DEPARTURE_SHAPE uses the same burn planner as SHAPE, but reads
// DEPART_* targets so departure-plane corrections cannot pollute
// final arrival-orbit shaping.
GLOBAL FUNCTION phaseDepartureShape {
    IF xferSeq:CONTAINS("ALTITUDE_CHECK") AND NOT checkoutShapeReady() {
        yieldToPrompt(). RETURN.
    }
    _runShapePhase("DEPARTURE_SHAPE", "DEPART_").
}

LOCAL FUNCTION _targetSummary {
    PARAMETER targets.
    LOCAL s IS "".
    FOR key IN targets:KEYS {
        IF key = "AP" OR key = "PE" {
            SET s TO s + " " + key + "=" + ROUND(targets[key] / 1000, 1) + "km".
        } ELSE {
            SET s TO s + " " + key + "=" + ROUND(targets[key], 2).
        }
    }
    RETURN s.
}
