// ============================================================
// maneuver_transfer.ks — raw transfer planning
// ============================================================

@CLOBBERBUILTINS ON.
@LAZYGLOBAL OFF.

// --- Config defaults owned by this file ---
GLOBAL CAPTURE_PE IS -1.
GLOBAL CAPTURE_INC IS -1.
GLOBAL CAPTURE_LAN IS -1.
GLOBAL CAPTURE_AOP IS -1.
GLOBAL CAPTURE_DIR IS "".
GLOBAL ESCAPE_PE IS -1.
GLOBAL ESCAPE_LAN IS -1.
GLOBAL ESCAPE_AOP IS -1.
GLOBAL ESCAPE_KSC_TARGET IS 0.
GLOBAL TRANSFER_SCAN_SAMPLES_PER_ORBIT IS 24.
GLOBAL TRANSFER_SCAN_LOOKAHEAD_HOURS IS 6.
GLOBAL TRANSFER_SCAN_STEP_MINUTES IS 20.
GLOBAL TRANSFER_PREVIEW_SHORTLIST IS 6.
GLOBAL TRANSFER_DEFERRED_INC_ERR_TOL IS 45.
GLOBAL TRANSFER_TMI_HANDOFF_SOI_MULT IS 1.0.
GLOBAL TRANSFER_TMI_HANDOFF_MAX_STEPS IS 6.
GLOBAL TRANSFER_PE_TOL IS 2000.
GLOBAL TRANSFER_PE_REFINE_DV_CAP IS 100.
GLOBAL TRANSFER_FLYBY_ACQUIRE IS 0.
// Prefer a cheap airless impact only when BPLANE is the immediate next phase.
// CAPTURE_PE remains the later safe periapsis; positive departure is a fallback.
GLOBAL TRANSFER_IMPACT_TARGET IS 0.
GLOBAL TRANSFER_IMPACT_AIM_PE IS -5000.
GLOBAL TRANSFER_IMPACT_REFINE_DV_CAP IS 5.
GLOBAL TRANSFER_IMPACT_MIN_LEAD IS 1800.

GLOBAL FUNCTION transferCorrectionFollows {
    PARAMETER seq.
    LOCAL idx IS 0.
    UNTIL idx >= seq:LENGTH {
        IF seq[idx] = "XING" { RETURN idx+1 < seq:LENGTH AND seq[idx+1] = "BPLANE". }
        SET idx TO idx+1.
    }
    RETURN FALSE.
}

GLOBAL FUNCTION transferImpactTargetEnabled {
    PARAMETER targetBody.
    RETURN TRANSFER_IMPACT_TARGET > 0 AND targetBody:BODY = BODY
        AND NOT targetBody:ATM:EXISTS AND transferCorrectionFollows(SEQUENCE)
        AND TRANSFER_IMPACT_AIM_PE < 0 AND TRANSFER_IMPACT_AIM_PE > -targetBody:RADIUS
        AND TRANSFER_IMPACT_REFINE_DV_CAP >= 0 AND TRANSFER_IMPACT_REFINE_DV_CAP < 1e30
        AND TRANSFER_IMPACT_MIN_LEAD >= 600 AND TRANSFER_IMPACT_MIN_LEAD < 1e30.
}

GLOBAL FUNCTION transferDepartureAim {
    PARAMETER targetBody.
    PARAMETER capturePe.
    IF transferImpactTargetEnabled(targetBody) { RETURN TRANSFER_IMPACT_AIM_PE. }
    RETURN capturePe.
}


// ============================================================
// planTransfer — plan a transfer burn to targetBody.
//
// Pipeline:
//   1. Build raw node  (_planLocalTransfer or planInterplanetaryTransfer)
//      Local:  closest-approach optimization — Hohmann seed, then scan
//              departure time + prograde dV to minimize distance to target.
//              Smooth POSITIONAT objective, no binary encounter search.
//      Interplanetary:  Lambert grid scan, full 3-axis node, conic validation
//   2. Local arrival pretargeting — refine the requested periapsis and
//      reject a bad encounter before burning. Plane precision is downstream.
//
// Global config keys consumed:
//   CAPTURE_DIR  — "PROGRADE" / "POLAR" / "RETROPOLAR" / "RETROGRADE"
//   CAPTURE_INC  — explicit inclination (overrides CAPTURE_DIR)
// ============================================================
GLOBAL FUNCTION planTransfer {
    PARAMETER targetBody.
    PARAMETER targetPe.
    PARAMETER lanTarget IS -1.
    PARAMETER aopTarget IS -1.

    LOCAL centralBody IS BODY.
    LOCAL mu          IS centralBody:MU.

    // AoP is only meaningful when LAN is also specified — together
    // they fully orient the orbit. Without LAN the ascending node
    // is unconstrained, so AoP has no absolute meaning. The departure
    // planner no longer targets these angles, but preserving this setup
    // keeps the raw-node builders' existing inputs stable.
    IF aopTarget >= 0 AND lanTarget < 0 {
        mLog("Ignoring CAPTURE_AOP without CAPTURE_LAN (AoP alone is unconstrained).").
        SET aopTarget TO -1.
    }

    LOCAL isLocal IS (targetBody:BODY = BODY).
    LOCAL isEscape IS (targetBody = BODY:BODY).
    LOCAL departurePe IS targetPe.
    IF isLocal { SET departurePe TO transferDepartureAim(targetBody,targetPe). }
    mLog("STATS transfer setup target=" + targetBody:NAME
        + " local=" + isLocal + " escape=" + isEscape
        + " mode=arrival-pretarget"
        + " requestedCapturePeKm=" + ROUND(targetPe/1000,1)).
    IF departurePe <> targetPe {
        mLog("STATS transfer departure-aim mode=impact-preferred peKm="+(departurePe/1000)
            +" capturePeKm="+(targetPe/1000)+" refineCap="+TRANSFER_IMPACT_REFINE_DV_CAP).
    }

    // Resolve capture orbit direction before seeding the raw transfer
    // so the raw planners can keep their existing scoring inputs. Exact
    // capture geometry belongs to BPLANE/SHAPE, not this departure phase.
    LOCAL captureInc IS -1.
    IF CAPTURE_DIR <> "" {
        LOCAL dir IS CAPTURE_DIR.
        IF dir = "PROGRADE"   { SET captureInc TO 0. }
        IF dir = "POLAR"      { SET captureInc TO 90. }
        IF dir = "RETROPOLAR" { SET captureInc TO 90. }
        IF dir = "RETROGRADE" { SET captureInc TO 180. }
    }
    IF CAPTURE_INC >= 0 { SET captureInc TO CAPTURE_INC. }

    // --- 1. Build raw node ---
    LOCAL nd IS 0.
    IF isEscape {
        SET nd TO _planEscapeTransfer(targetBody, targetPe, captureInc, lanTarget, aopTarget, centralBody, mu).
    } ELSE IF isLocal {
        SET nd TO _planLocalTransfer(targetBody, departurePe, captureInc, lanTarget, aopTarget, centralBody, mu,targetPe).
    } ELSE {
        SET nd TO planInterplanetaryTransfer(targetBody, targetPe, captureInc, lanTarget, aopTarget, centralBody, mu).
    }

    IF nd = 0 OR NOT nd:ISTYPE("Node") { RETURN. }

    // --- 2. Arrival handoff ---
    // Local departure owns the planned low approach. Downstream correction
    // should repair execution error, not a knowingly bad departure plan.
    LOCAL firstPatch IS _firstPatchBodyName(nd).
    LOCAL firstPatchOk IS firstPatch = "none" OR firstPatch = targetBody:NAME.
    IF firstPatch <> "none" AND BODY:BODY <> 0 AND firstPatch = BODY:BODY:NAME {
        SET firstPatchOk TO TRUE.
    }
    IF firstPatch <> "none" AND targetBody:BODY <> 0 AND firstPatch = targetBody:BODY:NAME {
        SET firstPatchOk TO TRUE.
    }
    IF NOT firstPatchOk {
        mLogError("planTransfer: Node intercepts " + firstPatch
            + " instead of " + targetBody:NAME + ". Transfer blocked.").
        mLog("STATS transfer result target=" + targetBody:NAME
            + " status=blocked-by-obstacle"
            + " obstacle=" + firstPatch
            + " dv=" + ROUND(nd:DELTAV:MAG,1)).
        IF HASNODE { REMOVE nd. }
        RETURN.
    }
    LOCAL bplaneHandoffOk IS FALSE.
    IF isLocal {
        // Buy the low approach at departure, not as an expensive late MCC.
        // A requested plane remains downstream BPLANE/SHAPE's responsibility.
        // The local planner refines its selected seed and, if needed, the
        // alternate windows while it still has the scan shortlist available.
        SET bplaneHandoffOk TO transferDepartureReady(nd, targetBody, targetPe, FALSE).
    } ELSE IF captureInc >= 0 {
        SET bplaneHandoffOk TO _refineEjectionTarget(
            nd, targetBody, targetPe, captureInc, lanTarget).
    } ELSE IF NOT isEscape AND targetPe > 0 {
        // A free arrival plane still has a requested altitude. Keep a
        // positive Lambert encounter if the scalar polish overshoots.
        LOCAL seedPatch IS _getTargetPatch(nd,targetBody).
        LOCAL seedPe IS -1.
        IF seedPatch <> 0 { SET seedPe TO seedPatch:PERIAPSIS. }
        LOCAL seedPro IS nd:PROGRADE.
        newtonTarget(nd,targetBody,"PE",targetPe).
        LOCAL trial IS _getTargetPatch(nd,targetBody).
        IF seedPe > 0 AND (trial = 0 OR NOT (trial:PERIAPSIS > 0
                AND ABS(trial:PERIAPSIS-targetPe) <= ABS(seedPe-targetPe))) {
            SET nd:PROGRADE TO seedPro.
            WAIT 0.1.
        }
    } ELSE {
        newtonTarget(nd, targetBody, "PE", 0).
    }

    // --- Final report ---
    LOCAL finalPatch IS _getTargetPatch(nd, targetBody).
    IF NOT transferDepartureReady(nd, targetBody, targetPe) { RETURN 0. }
    IF finalPatch = 0 {
        mLogError("planTransfer: no direct encounter after arrival targeting.").
        mLog("STATS transfer result target=" + targetBody:NAME
            + " status=no-direct-encounter"
            + " dv=" + ROUND(nd:DELTAV:MAG,1)).
        RETURN.
    }

    LOCAL arrivalEta IS -1.
    LOCAL p IS nd:ORBIT.
    UNTIL NOT p:HASNEXTPATCH {
        LOCAL transitionEta IS p:NEXTPATCHETA.
        SET p TO p:NEXTPATCH.
        IF p:BODY:NAME = targetBody:NAME {
            SET arrivalEta TO transitionEta.
            BREAK.
        }
    }

    LOCAL transferMode IS "dumb-departure".
    IF NOT isLocal AND NOT isEscape AND captureInc < 0 AND targetPe > 0 {
        SET transferMode TO "pe-only".
    }
    IF captureInc >= 0 {
        SET transferMode TO "targeted-bplane".
        IF NOT bplaneHandoffOk { SET transferMode TO "coarse-bplane". }
    }
    IF isLocal { SET transferMode TO "local-pe-targeted". }
    IF isLocal AND finalPatch:PERIAPSIS <= 0 { SET transferMode TO "local-impact-correction-required". }
    LOCAL status IS "planned".
    IF transferMode = "coarse-bplane" { SET status TO "planned-coarse". }

    LOCAL coarseNote IS "".
    IF transferMode = "coarse-bplane" {
        SET coarseNote TO "  coarse B-plane; MCC required".
    }

    mLog("Transfer -> " + targetBody:NAME
        + ": dV=" + ROUND(nd:DELTAV:MAG,1)
        + " m/s  rawPe=" + ROUND(finalPatch:PERIAPSIS/1000,1) + "km"
        + "  arrivalETA=" + ROUND(arrivalEta,0) + "s"
        + coarseNote).

    mLog("STATS transfer result target=" + targetBody:NAME
        + " status=" + status
        + " mode=" + transferMode
        + " bplaneHandoffOk=" + bplaneHandoffOk
        + " dv=" + ROUND(nd:DELTAV:MAG,1)
        + " PeKm=" + ROUND(finalPatch:PERIAPSIS/1000,1)
        + " arrivalEta=" + ROUND(arrivalEta,0)).

    maneuverUiArchiveLog("transfer").
    RETURN nd.
}

// The node's patch starts AFTER the burn. Check the unpowered coast first.
// A long wait can extend past the game's currently visible conic patches.
// Only sample moons whose SOIs overlap our radial span. Until the first
// crossing, the two periapsis speeds bound how fast separation can close.
LOCAL FUNCTION _moonCoastEnd {
    PARAMETER moon.
    PARAMETER endUt.
    LOCAL center IS SHIP:BODY.
    LOCAL path IS moon:ORBIT.
    LOCAL a IS path:SEMIMAJORAXIS.
    LOCAL rp IS a*(1-path:ECCENTRICITY).
    LOCAL shipRp IS center:RADIUS+SHIP:PERIAPSIS.
    IF center:RADIUS+SHIP:APOAPSIS < rp-moon:SOIRADIUS
            OR shipRp > 2*a-rp+moon:SOIRADIUS { RETURN endUt. }
    IF NOT (shipRp > 0 AND rp > 0 AND a > 0 AND SHIP:ORBIT:ECCENTRICITY < 1) { RETURN 0. }
    LOCAL maxSpeed IS SQRT(center:MU*(1+SHIP:ORBIT:ECCENTRICITY)/shipRp)
        + SQRT(center:MU*(1+path:ECCENTRICITY)/rp).
    LOCAL epoch IS TIME:SECONDS.
    LOCAL samples IS 0.
    UNTIL epoch >= endUt {
        IF ABORT OR SHIP <> KUNIVERSE:ACTIVEVESSEL OR SHIP:BODY <> center { RETURN 0. }
        LOCAL gap IS (POSITIONAT(SHIP,epoch)-POSITIONAT(moon,epoch)):MAG-moon:SOIRADIUS.
        LOCAL stepSec IS gap/maxSpeed.
        SET samples TO samples+1.
        IF NOT (stepSec > 1 AND stepSec < 1e30) OR samples >= 512 {
            mLog("STATS transfer coast-limit moon="+moon:NAME+" ut="+epoch+" gapM="+ROUND(gap)
                +" samples="+samples+" budget="+(samples >= 512)).
            RETURN epoch-120.
        }
        SET epoch TO epoch+stepSec.
    }
    RETURN endUt.
}

LOCAL FUNCTION _localCoastEnd {
    PARAMETER endUt.
    LOCAL coast IS SHIP:ORBIT.
    IF coast:HASNEXTPATCH AND coast:NEXTPATCH:BODY <> SHIP:BODY {
        LOCAL boundary IS TIME:SECONDS+coast:NEXTPATCHETA.
        IF boundary-120 < endUt {
            mLog("STATS transfer coast-limit body="+coast:NEXTPATCH:BODY:NAME+" entryUt="+boundary).
            SET endUt TO boundary-120.
        }
    }
    LOCAL bodies IS LIST().
    LIST BODIES IN bodies.
    FOR moon IN bodies {
        IF moon:HASBODY AND moon:BODY = SHIP:BODY {
            SET endUt TO _moonCoastEnd(moon,endUt).
        }
    }
    RETURN endUt.
}

// Recheck saved nodes too: an old broad-encounter plan must not bypass the
// new local departure contract on reboot. Interrupted burns use resume rules.
GLOBAL FUNCTION transferDepartureReady {
    PARAMETER nd.
    PARAMETER targetBody.
    PARAMETER targetPe.
    PARAMETER report IS TRUE.
    IF targetBody:BODY <> BODY {
        // A free-plane interplanetary pass still needs a real encounter.
        // BPLANE owns the exact altitude after the finite ejection burn.
        IF targetBody = BODY:BODY OR targetPe <= 0 OR CAPTURE_INC >= 0 OR CAPTURE_DIR <> "" { RETURN TRUE. }
        LOCAL encounter IS _getTargetPatch(nd,targetBody).
        LOCAL valid IS encounter <> 0 AND encounter:PERIAPSIS > 0
            AND encounter:PERIAPSIS < targetBody:SOIRADIUS-targetBody:RADIUS.
        IF report AND NOT valid {
            LOCAL predicted IS "missing".
            IF encounter <> 0 { SET predicted TO ROUND(encounter:PERIAPSIS/1000,3). }
            mLogError("Departure blocked: missing or unsafe interplanetary encounter. target="+targetBody:NAME
                +" first="+_firstPatchBodyName(nd)+" predictedPeKm="+predicted+" nodeUt="+nd:TIME).
        }
        RETURN valid.
    }
    IF nd:ORBIT:BODY <> SHIP:BODY OR (SHIP:ORBIT:HASNEXTPATCH
            AND SHIP:ORBIT:NEXTPATCH:BODY <> SHIP:BODY
            AND SHIP:ORBIT:NEXTPATCHETA < nd:TIME-TIME:SECONDS+120) {
        IF report { mLogError("Departure blocked by a change of SOI before or near the burn."). }
        RETURN FALSE.
    }
    LOCAL patch IS _getTargetPatch(nd, targetBody).
    LOCAL pe IS -1.
    IF patch <> 0 { SET pe TO patch:PERIAPSIS. }
    LOCAL captureOk IS targetPe > 0 AND pe > 0 AND ABS(pe-targetPe) <= TRANSFER_PE_TOL.
    LOCAL impactOk IS FALSE.
    IF patch <> 0 AND transferImpactTargetEnabled(targetBody)
            AND pe <= 0 AND pe > -targetBody:RADIUS
            AND ABS(pe-TRANSFER_IMPACT_AIM_PE) <= TRANSFER_PE_TOL
            AND SHIP:MASS > 0 AND SHIP:MASS < 1e30
            AND SHIP:AVAILABLETHRUST > 0 AND SHIP:AVAILABLETHRUST < 1e30
            AND nd:DELTAV:MAG >= 0 AND nd:DELTAV:MAG < 1e30
            AND nd:TIME > TIME:SECONDS AND nd:TIME < 1e30 {
        LOCAL hit IS findArrivalPatch(nd,targetBody).
        IF hit <> 0 AND hit["entryUt"] < 1e30 {
            LOCAL burnSeconds IS nd:DELTAV:MAG/(SHIP:AVAILABLETHRUST/SHIP:MASS).
            SET impactOk TO hit["entryUt"]-nd:TIME > TRANSFER_IMPACT_MIN_LEAD+burnSeconds.
        }
    }
    LOCAL ok IS patch <> 0 AND (captureOk OR impactOk)
        AND _firstPatchBodyName(nd) = targetBody:NAME.
    IF report {
        mLog("STATS transfer departure-check target=" + targetBody:NAME
            + " accepted=" + ok + " hasTargetPatch=" + (patch <> 0)
            + " PeKm=" + ROUND(pe / 1000,3)
            + " targetPeKm=" + ROUND(targetPe / 1000,3)
            + " impactAimKm=" + (TRANSFER_IMPACT_AIM_PE/1000) + " impactAccepted=" + impactOk
            + " toleranceKm=" + (TRANSFER_PE_TOL / 1000)
            + " dv=" + ROUND(nd:DELTAV:MAG,3)).
        IF patch = 0 {
            mLogError("Departure blocked: missing encounter with "+targetBody:NAME+". No burn authorized.").
        } ELSE IF NOT ok {
            mLogError("Departure blocked: predicted arrival is outside the requested Pe corridor. No burn authorized.").
        }
    }
    RETURN ok.
}

// Minimum-norm Pe correction of the existing departure vector. Prograde
// alone can be nearly insensitive at a grazing encounter; probe all axes.
// Read numeric Pe BEFORE restoring a probe; patch objects may be live.
LOCAL FUNCTION _departurePeCanProbe {
    PARAMETER nd.
    PARAMETER stopUt.
    RETURN stopUt < 0 OR (NOT ABORT AND WARP = 0 AND SHIP = KUNIVERSE:ACTIVEVESSEL
        AND HASNODE AND ALLNODES:LENGTH = 1 AND NEXTNODE = nd AND TIME:SECONDS < stopUt
        AND stateGet("phase","") = "XING" AND stateGet("burn_started","false") = "false"
        AND SHIP:THRUST >= 0 AND SHIP:THRUST <= 0.001
        AND SHIP:CONTROL:MAINTHROTTLE <= 0 AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0).
}

LOCAL FUNCTION _refineLocalDeparturePe {
    PARAMETER nd.
    PARAMETER targetBody.
    PARAMETER targetPe.
    PARAMETER stopUt IS -1.
    LOCAL impact IS targetPe < 0 AND transferImpactTargetEnabled(targetBody)
        AND targetPe = TRANSFER_IMPACT_AIM_PE.
    IF (targetPe <= 0 AND NOT impact) OR TRANSFER_PE_REFINE_DV_CAP < 0 { RETURN FALSE. }
    LOCAL refineCap IS TRANSFER_PE_REFINE_DV_CAP.
    IF impact { SET refineCap TO MIN(refineCap,TRANSFER_IMPACT_REFINE_DV_CAP). }
    LOCAL seedPro IS nd:PROGRADE.
    LOCAL seedRad IS nd:RADIALOUT.
    LOCAL seedNrm IS nd:NORMAL.
    LOCAL iteration IS 0.
    // A fixed0.1m/s probe can cross the entire Minmus B-plane footprint
    // near a close pass, reversing the apparent Pe slope. Refine the probe
    // at the SAME restored node before abandoning this departure window.
    LOCAL probeDv IS 0.1.
    LOCAL recoveryAxis IS "none".
    LOCAL status IS "iteration-limit".
    UNTIL iteration >= 24 {
        IF NOT _departurePeCanProbe(nd,stopUt) { RETURN FALSE. }
        SET iteration TO iteration + 1.
        LOCAL patch IS _getTargetPatch(nd, targetBody).
        IF patch = 0 { SET status TO "no-patch". BREAK. }
        LOCAL peNow IS patch:PERIAPSIS.
        LOCAL err IS targetPe - peNow.
        IF ABS(err) <= MIN(500, TRANSFER_PE_TOL * 0.25) {
            SET status TO "converged". BREAK.
        }
        LOCAL basePro IS nd:PROGRADE.
        LOCAL baseRad IS nd:RADIALOUT.
        LOCAL baseNrm IS nd:NORMAL.
        LOCAL gradients IS LIST().
        FOR axis IN LIST("PROGRADE", "RADIALOUT", "NORMAL") {
            LOCAL oldVal IS _nodeAxisGet(nd, axis).
            LOCAL slope IS 0.
            FOR probe IN LIST(probeDv, -probeDv) {
                _nodeAxisSet(nd, axis, oldVal + probe).
                WAIT 0.1.
                IF NOT _departurePeCanProbe(nd,stopUt) { RETURN FALSE. }
                LOCAL sample IS _getTargetPatch(nd, targetBody).
                IF sample <> 0 { SET slope TO (sample:PERIAPSIS - peNow) / probe. }
                _nodeAxisSet(nd, axis, oldVal).
                WAIT 0.1.
                IF NOT _departurePeCanProbe(nd,stopUt) { RETURN FALSE. }
                IF sample <> 0 { BREAK. }
            }
            gradients:ADD(slope).
        }
        LOCAL grad2 IS gradients[0]^2 + gradients[1]^2 + gradients[2]^2.
        IF grad2 < 0.000001 {
            IF probeDv <= 0.00010001 { SET status TO "flat-gradient". BREAK. }
            SET probeDv TO MAX(0.0001,probeDv/10).
        } ELSE {
            // Near the bottom of a close pass, prograde can dominate the
            // gradient even though changing timing alone cannot lower Pe.
            // After the combined line search stalls, try the two transverse
            // components independently. Keep saved-node and impact budgets
            // on their original search, and avoid chasing tiny noisy gains.
            LOCAL steps IS LIST(LIST("combined",err*gradients[0]/grad2,
                err*gradients[1]/grad2,err*gradients[2]/grad2)).
            IF stopUt < 0 AND NOT impact AND probeDv <= 0.010001 AND ABS(err) > TRANSFER_PE_TOL {
                LOCAL axes IS LIST(2,1).
                IF ABS(gradients[1]) > ABS(gradients[2]) { SET axes TO LIST(1,2). }
                FOR axisIndex IN axes {
                    IF ABS(gradients[axisIndex]) >= 0.001 {
                        LOCAL delta IS err/gradients[axisIndex].
                        IF axisIndex = 2 { steps:ADD(LIST("NORMAL",0,0,delta)). }
                        ELSE { steps:ADD(LIST("RADIALOUT",0,delta,0)). }
                    }
                }
            }
            LOCAL improved IS FALSE.
            FOR step_ IN steps {
                LOCAL stepPro IS step_[1].
                LOCAL stepRad IS step_[2].
                LOCAL stepNrm IS step_[3].
                LOCAL fractions IS LIST(1,0.5,0.25).
                IF step_[0] = "combined" { SET fractions TO LIST(1,0.5,0.25,0.125,0.0625,0.03125). }
                LOCAL stepSize IS SQRT(stepPro^2 + stepRad^2 + stepNrm^2).
                LOCAL scale IS MIN(1, 20 / MAX(0.000001, stepSize)).
                FOR fraction IN fractions {
                    SET nd:PROGRADE TO basePro + stepPro * scale * fraction.
                    SET nd:RADIALOUT TO baseRad + stepRad * scale * fraction.
                    SET nd:NORMAL TO baseNrm + stepNrm * scale * fraction.
                    LOCAL change IS SQRT((nd:PROGRADE - seedPro)^2
                        + (nd:RADIALOUT - seedRad)^2 + (nd:NORMAL - seedNrm)^2).
                    // Keep the WHOLE correction inside its budget ball. Merely
                    // shrinking the next step can stall at the boundary even when
                    // a useful change in direction remains within the same budget.
                    IF change > refineCap {
                        LOCAL budgetScale IS refineCap / change.
                        SET nd:PROGRADE TO seedPro + (nd:PROGRADE - seedPro) * budgetScale.
                        SET nd:RADIALOUT TO seedRad + (nd:RADIALOUT - seedRad) * budgetScale.
                        SET nd:NORMAL TO seedNrm + (nd:NORMAL - seedNrm) * budgetScale.
                    }
                    WAIT 0.1.
                    IF NOT _departurePeCanProbe(nd,stopUt) { RETURN FALSE. }
                    SET change TO SQRT((nd:PROGRADE - seedPro)^2
                        + (nd:RADIALOUT - seedRad)^2 + (nd:NORMAL - seedNrm)^2).
                    IF change <= refineCap + 0.001 {
                        LOCAL trial IS _getTargetPatch(nd, targetBody).
                        IF trial <> 0 AND _firstPatchBodyName(nd) = targetBody:NAME {
                            LOCAL miss IS ABS(trial:PERIAPSIS - targetPe).
                            IF miss < ABS(err) AND (step_[0] = "combined"
                                    OR miss <= ABS(err)*0.75 OR miss <= TRANSFER_PE_TOL) {
                                IF step_[0] <> "combined" { SET recoveryAxis TO step_[0]. }
                                SET improved TO TRUE. BREAK.
                            }
                        }
                    }
                }
                IF improved { BREAK. }
            }
            IF NOT improved {
                SET nd:PROGRADE TO basePro.
                SET nd:RADIALOUT TO baseRad.
                SET nd:NORMAL TO baseNrm.
                WAIT 0.1.
                IF probeDv <= 0.00010001 { SET status TO "no-improving-step". BREAK. }
                SET probeDv TO MAX(0.0001,probeDv/10).
            }
        }
    }
    LOCAL finalPatch IS _getTargetPatch(nd, targetBody).
    LOCAL finalPe IS -1.
    IF finalPatch <> 0 { SET finalPe TO finalPatch:PERIAPSIS. }
    LOCAL accepted IS transferDepartureReady(nd, targetBody, targetPe, FALSE).
    mLog("STATS departure-pe solve status=" + status + " accepted=" + accepted
        + " recoveryAxis=" + recoveryAxis
        + " iterations=" + iteration + " probeDv=" + probeDv + " PeKm=" + ROUND(finalPe / 1000,3)
        + " targetPeKm=" + ROUND(targetPe / 1000,3)
        + " vectorChange=" + ROUND(SQRT((nd:PROGRADE - seedPro)^2
            + (nd:RADIALOUT - seedRad)^2 + (nd:NORMAL - seedNrm)^2),3)
        + " cap=" + refineCap
        + " dv=" + ROUND(nd:DELTAV:MAG,3)
        + " departT=" + ROUND(nd:TIME - TIME:SECONDS,1)).
    RETURN accepted.
}

// A saved flyby departure can lose the target patch on reload.
// Try small changes around the original vector, keeping its epoch and
// requiring a direct parent transit. Never authorize a closest approach alone.
LOCAL FUNCTION _flybyDeparturePath {
    PARAMETER nd, targetBody.
    IF nd:ORBIT:BODY <> SHIP:BODY OR NOT nd:ORBIT:HASNEXTPATCH { RETURN FALSE. }
    LOCAL transit IS nd:ORBIT:NEXTPATCH.
    RETURN transit:BODY = targetBody:BODY AND (NOT transit:HASNEXTPATCH
        OR transit:NEXTPATCH:BODY = targetBody).
}

LOCAL FUNCTION _repairFlybyDeparture {
    PARAMETER nd, targetBody, targetPe, stopUt.
    LOCAL cap IS MIN(1,TRANSFER_PE_REFINE_DV_CAP).
    IF NOT (cap > 0 AND cap <= 1) { RETURN FALSE. }
    LOCAL bestError IS 1e30.
    LOCAL bestAxis IS "".
    LOCAL bestValue IS 0.
    LOCAL probes IS 0.
    FOR fraction IN LIST(0.02,0.1,0.35,1) {
        FOR axis IN LIST("PROGRADE","NORMAL","RADIALOUT") {
            LOCAL original IS _nodeAxisGet(nd,axis).
            FOR sign_ IN LIST(1,-1) {
                IF NOT _departurePeCanProbe(nd,stopUt) { RETURN FALSE. }
                LOCAL value_ IS original+sign_*cap*fraction.
                _nodeAxisSet(nd,axis,value_).
                WAIT 0.1.
                IF NOT _departurePeCanProbe(nd,stopUt) { RETURN FALSE. }
                SET probes TO probes+1.
                IF _flybyDeparturePath(nd,targetBody) AND transferDepartureReady(nd,targetBody,targetPe,FALSE) {
                    LOCAL hit IS _getTargetPatch(nd,targetBody).
                    IF hit <> 0 AND ABS(hit:PERIAPSIS-targetPe) < bestError {
                        SET bestError TO ABS(hit:PERIAPSIS-targetPe).
                        SET bestAxis TO axis.
                        SET bestValue TO value_.
                    }
                }
            }
            _nodeAxisSet(nd,axis,original).
        }
    }
    IF bestAxis = "" OR NOT _departurePeCanProbe(nd,stopUt) { RETURN FALSE. }
    _nodeAxisSet(nd,bestAxis,bestValue).
    WAIT 0.2.
    IF NOT _departurePeCanProbe(nd,stopUt) OR NOT _flybyDeparturePath(nd,targetBody)
            OR NOT transferDepartureReady(nd,targetBody,targetPe,FALSE) { RETURN FALSE. }
    LOCAL finalHit IS _getTargetPatch(nd,targetBody).
    IF finalHit = 0 { RETURN FALSE. }
    mLog("STATS transfer flyby-repair probes="+probes+" axis="+bestAxis
        +" predictedPeKm="+ROUND(finalHit:PERIAPSIS/1000,3)).
    RETURN TRUE.
}

// A saved, never-ignited XING node can drift a little while coasting or
// reloading. Polish ONLY its vector, at most1m/s and20s, retaining the
// original Pe/first-body gate. Failure restores the exact original node.
GLOBAL FUNCTION transferRevalidateUnflown {
    PARAMETER nd.
    PARAMETER targetBody.
    PARAMETER targetPe.
    IF SHIP <> KUNIVERSE:ACTIVEVESSEL OR NOT HASNODE OR NEXTNODE <> nd { RETURN FALSE. }
    IF stateGet("burn_pending","false") = "true" AND stateGet("burn_phase","") = "XING"
            AND stateGet("burn_body",SHIP:BODY:NAME) <> SHIP:BODY:NAME {
        mLogError("Saved departure belongs to a different SOI.").
        RETURN FALSE.
    }
    IF targetBody:BODY = SHIP:BODY {
        LOCAL epoch IS nd:TIME.
        LOCAL limitUt IS _localCoastEnd(epoch).
        IF SHIP <> KUNIVERSE:ACTIVEVESSEL OR SHIP:BODY <> targetBody:BODY OR ABORT
                OR NOT HASNODE OR NEXTNODE <> nd OR ABS(nd:TIME-epoch) >= 0.001 { RETURN FALSE. }
        IF limitUt < epoch {
            mLogError("Unpowered coast reaches an SOI or prediction limit before departure.").
            RETURN FALSE.
        }
    }
    IF transferDepartureReady(nd,targetBody,targetPe,FALSE) { RETURN TRUE. }
    IF ABORT OR WARP <> 0 OR SHIP <> KUNIVERSE:ACTIVEVESSEL
            OR NOT HASNODE OR ALLNODES:LENGTH <> 1 OR NEXTNODE <> nd
            OR stateGet("phase","") <> "XING"
            OR stateGet("burn_pending","false") <> "true"
            OR stateGet("burn_started","false") <> "false"
            OR stateGet("burn_phase","") <> "XING" OR stateGet("burn_body","") <> SHIP:BODY:NAME
            OR stateGet("burn_mission_id",stateGet("mission_id","")) <> stateGet("mission_id","")
            OR stateGetNum("burn_launch_time",stateGetNum("launch_time",0)) <> stateGetNum("launch_time",0)
            OR NOT (ABS(nd:TIME-stateGetNum("burn_node_time",-1)) < 0.5)
            OR NOT (SHIP:THRUST >= 0 AND SHIP:THRUST <= 0.001
                AND SHIP:CONTROL:MAINTHROTTLE <= 0 AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0
                AND SHIP:MASS > 0 AND SHIP:AVAILABLETHRUST > 0) { RETURN FALSE. }
    LOCAL interplanetary IS targetBody:BODY <> SHIP:BODY.
    IF interplanetary {
        IF TRANSFER_FLYBY_ACQUIRE <> 1 OR NOT transferCorrectionFollows(SEQUENCE)
                OR maneuverDepartureFlown() OR NOT (targetPe > 0 AND targetPe < targetBody:SOIRADIUS-targetBody:RADIUS)
                OR NOT SHIP:BODY:HASBODY OR SHIP:BODY:BODY <> targetBody:BODY
                OR SHIP:STATUS <> "ORBITING" OR SHIP:ORBIT:HASNEXTPATCH
                OR stateGet("mission_id","") = "" OR stateGet("burn_mission_id","") <> stateGet("mission_id","")
                OR stateGetNum("burn_launch_time",-1) <> stateGetNum("launch_time",0)
                OR stateGet("target","") <> targetBody:NAME OR NOT _flybyDeparturePath(nd,targetBody) {
            RETURN FALSE.
        }
        LOCAL prior IS _getTargetPatch(nd,targetBody).
        LOCAL priorPe IS "missing".
        IF prior <> 0 { SET priorPe TO ROUND(prior:PERIAPSIS/1000,3). }
        mLog("STATS transfer flyby-recheck target="+targetBody:NAME+" initialPeKm="+priorPe+" nodeUt="+nd:TIME).
    } ELSE IF _firstPatchBodyName(nd) <> targetBody:NAME OR _getTargetPatch(nd,targetBody) = 0 {
        RETURN FALSE.
    }
    LOCAL nodeUt IS nd:TIME.
    LOCAL pro IS nd:PROGRADE.
    LOCAL rad IS nd:RADIALOUT.
    LOCAL nrm IS nd:NORMAL.
    LOCAL cost IS nd:DELTAV:MAG.
    IF NOT (cost > 0 AND cost < 1e30 AND ABS(cost-stateGetNum("burn_dv",-1)) < 0.5) { RETURN FALSE. }
    LOCAL stopUt IS MIN(TIME:SECONDS+20,nodeUt-MAX(180,cost/(SHIP:AVAILABLETHRUST/SHIP:MASS)/2+60)).
    IF stopUt <= TIME:SECONDS+2 { RETURN FALSE. }
    LOCAL solved IS FALSE.
    IF interplanetary {
        // Let native conics settle once after loading a background vessel.
        WAIT 0.5.
        IF NOT _departurePeCanProbe(nd,stopUt) OR nd:TIME <> nodeUt OR nd:PROGRADE <> pro
                OR nd:NORMAL <> nrm OR nd:RADIALOUT <> rad OR NOT _flybyDeparturePath(nd,targetBody) { RETURN FALSE. }
        SET solved TO transferDepartureReady(nd,targetBody,targetPe,FALSE).
        IF NOT solved { SET solved TO _repairFlybyDeparture(nd,targetBody,targetPe,stopUt). }
    } ELSE {
        LOCAL savedCap IS TRANSFER_PE_REFINE_DV_CAP.
        SET TRANSFER_PE_REFINE_DV_CAP TO MIN(savedCap,1).
        SET solved TO _refineLocalDeparturePe(nd,targetBody,transferDepartureAim(targetBody,targetPe),stopUt).
        SET TRANSFER_PE_REFINE_DV_CAP TO savedCap.
    }
    IF SHIP <> KUNIVERSE:ACTIVEVESSEL OR NOT HASNODE OR NEXTNODE <> nd { RETURN FALSE. }
    LOCAL change IS SQRT((nd:PROGRADE-pro)^2+(nd:RADIALOUT-rad)^2+(nd:NORMAL-nrm)^2).
    SET solved TO solved AND _departurePeCanProbe(nd,stopUt) AND nd:TIME = nodeUt AND change <= 1.001
        AND TIME:SECONDS <= stopUt AND transferDepartureReady(nd,targetBody,targetPe,FALSE).
    IF NOT solved {
        SET nd:TIME TO nodeUt. SET nd:PROGRADE TO pro.
        SET nd:RADIALOUT TO rad. SET nd:NORMAL TO nrm.
        WAIT 0.1.
    }
    mLog("STATS transfer resume-polish accepted="+solved+" vectorChange="+change
        +" cap=1 nodeUt="+nodeUt+" originalRestored="+(NOT solved)).
    RETURN solved.
}

// A patch can be live. Snapshot each Pe before changing the node again.
LOCAL FUNCTION _departureTimingSample {
    PARAMETER nd.
    PARAMETER targetBody.
    PARAMETER stopUt.
    PARAMETER trialUt.
    PARAMETER trialPro.
    IF NOT _departurePeCanProbe(nd,stopUt) { RETURN 9e15. }
    IF nd:TIME <> trialUt { SET nd:TIME TO trialUt. }
    SET nd:PROGRADE TO trialPro.
    WAIT 0.1.
    IF NOT _departurePeCanProbe(nd,stopUt) OR _firstPatchBodyName(nd) <> targetBody:NAME {
        RETURN 9e15.
    }
    LOCAL patch IS _getTargetPatch(nd,targetBody).
    IF patch = 0 { RETURN 9e15. }
    RETURN patch:PERIAPSIS.
}

// At a retimed closest pass, turn the departure velocity while holding
// its magnitude fixed. Adding normal alone also changes transfer energy
// and can move the tangential miss much faster than the cross-track miss.
LOCAL FUNCTION _fitDepartureNormal {
    PARAMETER nd.
    PARAMETER targetBody.
    PARAMETER targetPe.
    PARAMETER stopUt.
    PARAMETER seed.
    PARAMETER best.
    IF NOT _departurePeCanProbe(nd,stopUt) { RETURN FALSE. }
    LOCAL baseNormal IS nd:NORMAL.
    LOCAL remaining IS TRANSFER_PE_REFINE_DV_CAP-SQRT((best[1]-seed[0])^2
        +(baseNormal-seed[1])^2+(nd:RADIALOUT-seed[2])^2).
    IF remaining < 1 { RETURN FALSE. }
    // Query just before the trial epoch with the node at that epoch or
    // later so VELOCITYAT cannot return the post-impulse velocity.
    SET nd:TIME TO best[0].
    WAIT 0.1.
    IF NOT _departurePeCanProbe(nd,stopUt) { RETURN FALSE. }
    LOCAL speedAlong IS VELOCITYAT(SHIP,best[0]-0.1):ORBIT:MAG+best[1].
    IF NOT (speedAlong > 0 AND speedAlong < 1e30) { RETURN FALSE. }
    LOCAL step IS MIN(10,remaining/2).
    LOCAL lastDelta IS 0.
    LOCAL lastPe IS best[2].
    LOCAL trialDelta IS step.
    FOR attempt IN LIST(1,2,3,4,5) {
        IF NOT _departurePeCanProbe(nd,stopUt) { RETURN FALSE. }
        LOCAL trialNormal IS baseNormal+trialDelta.
        LOCAL along2 IS speedAlong^2+baseNormal^2-trialNormal^2.
        IF along2 <= 0 { BREAK. }
        LOCAL trialPro IS best[1]+SQRT(along2)-speedAlong.
        LOCAL change IS SQRT((trialPro-seed[0])^2+(trialNormal-seed[1])^2
            +(nd:RADIALOUT-seed[2])^2).
        IF NOT (change <= TRANSFER_PE_REFINE_DV_CAP) { BREAK. }
        SET nd:NORMAL TO trialNormal.
        LOCAL pe IS _departureTimingSample(nd,targetBody,stopUt,best[0],trialPro).
        IF pe < 9e15 AND ABS(pe-targetPe) <= TRANSFER_PE_TOL
                AND transferDepartureReady(nd,targetBody,targetPe,FALSE) {
            mLog("STATS departure-pe turn accepted=True nodeUt="+nd:TIME
                +" normal="+ROUND(nd:NORMAL,3)+" vectorChange="+ROUND(change,3)
                +" dv="+ROUND(nd:DELTAV:MAG,3)+" PeKm="+ROUND(pe/1000,3)).
            RETURN TRUE.
        }
        IF attempt = 1 AND (pe >= 9e15 OR ABS(pe-lastPe) < 1) {
            SET trialDelta TO -step.
        } ELSE {
            IF pe >= 9e15 OR ABS(pe-lastPe) < 1 { BREAK. }
            LOCAL proposed IS trialDelta+(targetPe-pe)*(trialDelta-lastDelta)/(pe-lastPe).
            SET lastDelta TO trialDelta.
            SET lastPe TO pe.
            SET trialDelta TO MAX(-remaining*0.99,MIN(remaining*0.99,proposed)).
            IF ABS(trialDelta-lastDelta) < 0.0001 { BREAK. }
        }
    }
    RETURN FALSE.
}

// Only for fresh windows. At a grazing pass a small timing change can
// lower the closest attainable Pe, but only if burn speed changes with it.
LOCAL FUNCTION _fitLocalDepartureWindow {
    PARAMETER nd.
    PARAMETER targetBody.
    PARAMETER targetPe.
    PARAMETER lastUt IS 1e30.
    LOCAL seedPro IS nd:PROGRADE.
    LOCAL seedRad IS nd:RADIALOUT.
    LOCAL seedNrm IS nd:NORMAL.
    IF _refineLocalDeparturePe(nd,targetBody,targetPe) { RETURN TRUE. }
    IF targetPe <= 0 OR _firstPatchBodyName(nd) <> targetBody:NAME { RETURN FALSE. }
    LOCAL patch IS _getTargetPatch(nd,targetBody).
    IF patch = 0 { RETURN FALSE. }
    LOCAL startPe IS patch:PERIAPSIS.
    IF startPe <= targetPe OR startPe-targetPe > targetBody:RADIUS { RETURN FALSE. }
    LOCAL startUt IS nd:TIME.
    LOCAL startPro IS nd:PROGRADE.
    LOCAL startNormal IS nd:NORMAL.
    LOCAL spare IS MIN(2,TRANSFER_PE_REFINE_DV_CAP-SQRT((startPro-seedPro)^2
        +(nd:RADIALOUT-seedRad)^2+(nd:NORMAL-seedNrm)^2)).
    LOCAL stopUt IS MIN(TIME:SECONDS+20,startUt-180).
    IF spare < 0.03 OR stopUt <= TIME:SECONDS OR NOT _departurePeCanProbe(nd,stopUt) { RETURN FALSE. }
    LOCAL best IS LIST(startUt,startPro,startPe).
    FOR signUt IN LIST(-1,1) {
        LOCAL lastPe IS startPe.
        LOCAL lastPro IS startPro.
        LOCAL drift IS 0.
        LOCAL shiftSec IS 0.
        UNTIL ABS(shiftSec) >= 60 OR NOT _departurePeCanProbe(nd,stopUt) {
            SET shiftSec TO shiftSec + signUt*6.
            LOCAL trialUt IS startUt+shiftSec.
            IF trialUt > lastUt { BREAK. }
            LOCAL trialPro IS lastPro+drift.
            LOCAL pe IS 9e15.
            FOR passNum IN LIST(1,2,3,4) {
                IF ABS(trialPro-startPro) > spare { SET pe TO 9e15. BREAK. }
                SET pe TO _departureTimingSample(nd,targetBody,stopUt,trialUt,trialPro).
                IF pe >= 9e15 { BREAK. }
                IF pe > targetPe AND pe < best[2] { SET best TO LIST(trialUt,trialPro,pe). }
                IF ABS(pe-targetPe) <= TRANSFER_PE_TOL
                        AND transferDepartureReady(nd,targetBody,targetPe,FALSE) {
                    mLog("STATS departure-pe retime accepted=True shiftSec="+shiftSec
                        +" progradeDelta="+(trialPro-startPro)+" PeKm="+ROUND(pe/1000,3)).
                    RETURN TRUE.
                }
                IF passNum = 4 OR ABS(trialPro-startPro)+0.03 > spare { BREAK. }
                // Fit the local Pe minimum from symmetric prograde probes.
                LOCAL lo IS _departureTimingSample(nd,targetBody,stopUt,trialUt,trialPro-0.03).
                LOCAL hi IS _departureTimingSample(nd,targetBody,stopUt,trialUt,trialPro+0.03).
                LOCAL curvature IS lo+hi-2*pe.
                IF lo >= 9e15 OR hi >= 9e15 OR curvature <= 0 { BREAK. }
                LOCAL adjustment IS MAX(-0.15,MIN(0.15,0.015*(lo-hi)/curvature)).
                IF ABS(adjustment) < 0.0004 { BREAK. }
                SET trialPro TO trialPro+adjustment.
            }
            IF pe >= lastPe OR pe < targetPe { BREAK. }
            SET drift TO trialPro-lastPro.
            SET lastPro TO trialPro.
            SET lastPe TO pe.
        }
    }
    IF best[2] < startPe
            AND _fitDepartureNormal(nd,targetBody,targetPe,stopUt,LIST(seedPro,seedNrm,seedRad),best) {
        RETURN TRUE.
    }
    IF SHIP = KUNIVERSE:ACTIVEVESSEL AND HASNODE AND NEXTNODE = nd {
        SET nd:TIME TO startUt.
        SET nd:PROGRADE TO startPro.
        SET nd:NORMAL TO startNormal.
        WAIT 0.1.
    }
    mLog("STATS departure-pe retime accepted=False originalPeKm="+ROUND(startPe/1000,3)).
    RETURN FALSE.
}

LOCAL FUNCTION _refineLocalDepartureCandidates {
    PARAMETER nd.
    PARAMETER targetBody.
    PARAMETER targetPe.
    PARAMETER scanTimes.
    PARAMETER seedDv.
    PARAMETER lastUt IS 1e30.
    IF _fitLocalDepartureWindow(nd, targetBody, targetPe,lastUt) { RETURN TRUE. }
    LOCAL initialTime IS nd:TIME.
    LOCAL bestAxes IS LIST(nd:TIME, nd:PROGRADE, nd:NORMAL, nd:RADIALOUT).
    LOCAL bestError IS 9e15.
    LOCAL patch IS _getTargetPatch(nd, targetBody).
    IF patch <> 0 { SET bestError TO ABS(patch:PERIAPSIS - targetPe). }
    LOCAL rank IS 0.
    FOR candidateTime IN scanTimes {
        SET rank TO rank + 1.
        // These coarse seeds were evaluated at the original Hohmann dV
        // with zero normal/radial components, not the failed refined vector.
        IF candidateTime <= lastUt AND candidateTime > TIME:SECONDS + 120 AND ABS(candidateTime - initialTime) > 1 {
            SET nd:TIME TO candidateTime.
            SET nd:PROGRADE TO seedDv.
            SET nd:NORMAL TO 0.
            SET nd:RADIALOUT TO 0.
            WAIT 0.1.
            mLog("STATS departure-pe alternate rank=" + rank
                + " departT=" + ROUND(nd:TIME - TIME:SECONDS,1)).
            IF _fitLocalDepartureWindow(nd, targetBody, targetPe,lastUt) { RETURN TRUE. }
            SET patch TO _getTargetPatch(nd, targetBody).
            IF patch <> 0 {
                LOCAL peError IS ABS(patch:PERIAPSIS - targetPe).
                IF peError < bestError {
                    SET bestError TO peError.
                    SET bestAxes TO LIST(nd:TIME, nd:PROGRADE, nd:NORMAL, nd:RADIALOUT).
                }
            }
        }
    }
    // Report the best failed attempt, not whichever rejected trial ran last.
    SET nd:TIME TO bestAxes[0].
    SET nd:PROGRADE TO bestAxes[1].
    SET nd:NORMAL TO bestAxes[2].
    SET nd:RADIALOUT TO bestAxes[3].
    WAIT 0.1.
    RETURN FALSE.
}

LOCAL FUNCTION _angleErrorDeg {
    PARAMETER a.
    PARAMETER b.

    LOCAL e IS ABS(a - b).
    IF e > 180 { SET e TO 360 - e. }
    RETURN ABS(e).
}

LOCAL FUNCTION _tmiHandoffOk {
    PARAMETER meas.
    PARAMETER peMax.

    IF meas = 0 { RETURN FALSE. }
    IF meas["pe"] <= 0 { RETURN FALSE. }
    RETURN meas["pe"] <= peMax.
}

LOCAL FUNCTION _tmiHandoffScore {
    PARAMETER meas.

    IF meas = 0 { RETURN 9e15. }
    IF meas["pe"] <= 0 { RETURN 9e15. }
    RETURN meas["pe"].
}

LOCAL FUNCTION _refineEjectionTarget {
    PARAMETER nd.
    PARAMETER targetBody.
    PARAMETER targetPe.
    PARAMETER captureInc.
    PARAMETER captureLan.

    LOCAL soiMult IS MAX(0.25, TRANSFER_TMI_HANDOFF_SOI_MULT).
    LOCAL peMax IS targetBody:SOIRADIUS * soiMult.
    LOCAL maxSteps IS MAX(0, TRANSFER_TMI_HANDOFF_MAX_STEPS).
    LOCAL status IS "handoff-failed".

    mLog("Targeted TMI: validating handoff to BPLANE Pe="
        + ROUND(targetPe / 1000, 1)
        + "km inc=" + ROUND(captureInc, 1)
        + " lan=" + ROUND(captureLan, 1)
        + " handoffPeMax=" + ROUND(peMax / 1000, 1) + "km.").

    LOCAL seedMeas IS measureArrival(nd, targetBody).
    IF seedMeas = 0 {
        mLogWarn("Targeted TMI: no seed " + targetBody:NAME
            + " arrival patch; trying coarse handoff recovery.").
    } ELSE {
        LOCAL seedIncErr IS _angleErrorDeg(seedMeas["inc"], captureInc).
        SET status TO "handoff-ok".
        IF NOT _tmiHandoffOk(seedMeas, peMax) {
            SET status TO "needs-coarse-refine".
        }
        mLog("STATS targeted-tmi-seed target=" + targetBody:NAME
            + " status=" + status
            + " PeKm=" + ROUND(seedMeas["pe"] / 1000, 1)
            + " soiMult=" + ROUND(seedMeas["pe"] / targetBody:SOIRADIUS, 3)
            + " inc=" + ROUND(seedMeas["inc"], 1)
            + " incErr=" + ROUND(seedIncErr, 2)
            + " dv=" + ROUND(nd:DELTAV:MAG, 1)).
        IF status = "handoff-ok" {
            mLog("STATS targeted-tmi target=" + targetBody:NAME
                + " status=handoff-ok"
                + " dv=" + ROUND(nd:DELTAV:MAG, 1)
                + " PeKm=" + ROUND(seedMeas["pe"] / 1000, 1)
                + " soiMult=" + ROUND(seedMeas["pe"] / targetBody:SOIRADIUS, 3)
                + " inc=" + ROUND(seedMeas["inc"], 1)
                + " incErr=" + ROUND(seedIncErr, 2)
                + " handoffPeMaxKm=" + ROUND(peMax / 1000, 1)).
            RETURN TRUE.
        }
    }

    LOCAL axes IS LIST("PROGRADE", "NORMAL", "RADIALOUT", "TIME").
    LOCAL steps IS LEXICON(
        "PROGRADE", 10.0,
        "NORMAL", 20.0,
        "RADIALOUT", 20.0,
        "TIME", 180.0
    ).
    LOCAL mins IS LEXICON(
        "PROGRADE", 0.5,
        "NORMAL", 0.5,
        "RADIALOUT", 0.5,
        "TIME", 5.0
    ).
    LOCAL signs IS LIST(1, -1).
    LOCAL bestRad IS nd:RADIALOUT.
    LOCAL bestNrm IS nd:NORMAL.
    LOCAL bestPro IS nd:PROGRADE.
    LOCAL bestTime IS nd:TIME.
    LOCAL bestMeas IS seedMeas.
    LOCAL bestScore IS _tmiHandoffScore(seedMeas).

    FROM { LOCAL i IS 0. } UNTIL i >= maxSteps STEP { SET i TO i + 1. } DO {
        LOCAL bestAxis IS "".
        LOCAL bestValue IS 0.
        LOCAL bestTrial IS bestMeas.
        LOCAL bestTrialScore IS bestScore.

        FOR axis IN axes {
            LOCAL oldVal IS _nodeAxisGet(nd, axis).
            FOR sgn IN signs {
                LOCAL trialVal IS oldVal + sgn * steps[axis].
                IF axis <> "TIME" OR trialVal > TIME:SECONDS + 30 {
                    _nodeAxisSet(nd, axis, trialVal).
                    WAIT 0.02.
                    LOCAL trial IS measureArrival(nd, targetBody).
                    LOCAL trialScore IS _tmiHandoffScore(trial).
                    IF _tmiHandoffOk(trial, peMax) {
                        LOCAL trialIncErr IS _angleErrorDeg(trial["inc"], captureInc).
                        mLog("  Targeted TMI[" + i + "] handoff "
                            + axis + "=" + ROUND(trialVal,2)
                            + " PeKm=" + ROUND(trial["pe"] / 1000,1)
                            + " inc=" + ROUND(trial["inc"],1)
                            + " incErr=" + ROUND(trialIncErr,2)
                            + " dv=" + ROUND(nd:DELTAV:MAG,1)).
                        mLog("STATS targeted-tmi target=" + targetBody:NAME
                            + " status=handoff-ok"
                            + " dv=" + ROUND(nd:DELTAV:MAG, 1)
                            + " PeKm=" + ROUND(trial["pe"] / 1000, 1)
                            + " soiMult=" + ROUND(trial["pe"] / targetBody:SOIRADIUS, 3)
                            + " inc=" + ROUND(trial["inc"], 1)
                            + " incErr=" + ROUND(trialIncErr, 2)
                            + " handoffPeMaxKm=" + ROUND(peMax / 1000, 1)
                            + " refined=True").
                        RETURN TRUE.
                    }
                    IF trialScore < bestTrialScore {
                        SET bestAxis TO axis.
                        SET bestValue TO trialVal.
                        SET bestTrial TO trial.
                        SET bestTrialScore TO trialScore.
                    }
                }
            }
            _nodeAxisSet(nd, axis, oldVal).
            WAIT 0.01.
        }

        IF bestAxis <> "" {
            _nodeAxisSet(nd, bestAxis, bestValue).
            WAIT 0.02.
            SET bestScore TO bestTrialScore.
            SET bestMeas TO bestTrial.
            SET bestPro TO nd:PROGRADE.
            SET bestNrm TO nd:NORMAL.
            SET bestRad TO nd:RADIALOUT.
            SET bestTime TO nd:TIME.
            mLog("  Targeted TMI[" + i + "] coarse "
                + bestAxis + "=" + ROUND(bestValue,2)
                + " PeKm=" + ROUND(bestScore / 1000,1)
                + " patch=" + (bestMeas <> 0)
                + " dv=" + ROUND(nd:DELTAV:MAG,1)).
        } ELSE {
            FOR axis IN axes {
                SET steps[axis] TO steps[axis] / 2.
            }
            LOCAL small IS TRUE.
            FOR axis IN axes {
                IF steps[axis] >= mins[axis] { SET small TO FALSE. }
            }
            IF small { BREAK. }
        }
    }

    SET nd:PROGRADE TO bestPro.
    SET nd:NORMAL TO bestNrm.
    SET nd:RADIALOUT TO bestRad.
    _nodeAxisSet(nd, "TIME", bestTime).
    WAIT 0.02.
    LOCAL finalMeas IS measureArrival(nd, targetBody).
    LOCAL finalPe IS -1.
    LOCAL finalInc IS -1.
    LOCAL finalIncErr IS -1.
    LOCAL finalSoiMult IS -1.
    IF finalMeas <> 0 {
        SET finalPe TO finalMeas["pe"].
        SET finalInc TO finalMeas["inc"].
        SET finalIncErr TO _angleErrorDeg(finalMeas["inc"], captureInc).
        SET finalSoiMult TO finalMeas["pe"] / targetBody:SOIRADIUS.
    }
    IF _tmiHandoffOk(finalMeas, peMax) {
        SET status TO "handoff-ok".
    } ELSE IF finalMeas <> 0 {
        SET status TO "handoff-outside-corridor".
    } ELSE {
        SET status TO "no-patch".
    }
    mLog("STATS targeted-tmi target=" + targetBody:NAME
        + " status=" + status
        + " dv=" + ROUND(nd:DELTAV:MAG, 1)
        + " PeKm=" + ROUND(finalPe / 1000, 1)
        + " inc=" + ROUND(finalInc, 1)
        + " incErr=" + ROUND(finalIncErr, 2)
        + " soiMult=" + ROUND(finalSoiMult, 3)
        + " handoffPeMaxKm=" + ROUND(peMax / 1000, 1)
        + " refined=True").

    RETURN status = "handoff-ok".
}

// ============================================================
// Local transfer (Mun, Minmus) — closest-approach optimization.
//
// Instead of relying on phase angle math (which assumes circular
// coplanar orbits), we use the Hohmann estimate as a seed, then
// optimize departure time and prograde dV to minimize closest
// approach distance to the target body via POSITIONAT. This is
// a smooth, continuous objective — no binary "encounter or not"
// cliff — so the optimizer converges reliably.
//
// Pipeline:
//   1. Hohmann dV + TOF estimate (seed values)
//   2. Coarse scan of departure times (one per orbit, ±N orbits)
//   3. Golden section refine departure time
//   4. Coarse scan of prograde dV (±20% of Hohmann)
//   5. Golden section refine dV
//   6. Optional normal dV scan for inclined target SOI intercepts
// ============================================================
LOCAL FUNCTION _localInterceptEval {
    PARAMETER nd.
    PARAMETER targetBody.
    PARAMETER hohmannTof.
    PARAMETER captureInc IS -1.

    LOCAL ca IS _findClosestApproach(targetBody,
        nd:TIME + hohmannTof * 0.3,
        nd:TIME + hohmannTof * 2.0,
        45).
    LOCAL patch IS _getTargetPatch(nd, targetBody).
    LOCAL score IS ca["distance"] + nd:DELTAV:MAG * 100.
    LOCAL incErr IS 999.
    LOCAL obstacleName IS _firstPatchBodyName(nd).
    IF obstacleName <> "none" AND obstacleName <> targetBody:NAME {
        SET score TO score + 50000000.
    }
    IF patch <> 0 {
        // Any real SOI patch is better than a near miss. BPLANE can
        // move a rough patch; it cannot correct a non-encounter.
        SET score TO score - targetBody:SOIRADIUS * 2.
        IF captureInc >= 0 {
            SET incErr TO ABS(_angleError(patch:INCLINATION, captureInc)).
            IF incErr > TRANSFER_DEFERRED_INC_ERR_TOL {
                SET score TO score
                    + ((incErr - TRANSFER_DEFERRED_INC_ERR_TOL) / 5) ^ 2
                    * 20000.
            }
        }
        // Once a safe direct encounter is inside the correction corridor,
        // prefer lower departure dV over a smaller center-of-body miss.
        // This is departure cost, not a promise of minimum total mission dV.
        IF obstacleName = targetBody:NAME AND patch:PERIAPSIS > 0
                AND ca["distance"] < targetBody:SOIRADIUS * 0.85
                AND (captureInc < 0 OR incErr <= TRANSFER_DEFERRED_INC_ERR_TOL) {
            SET score TO -1e9 + nd:DELTAV:MAG.
        }
    }
    RETURN LEXICON(
        "SCORE", score,
        "CA", ca,
        "PATCH", patch <> 0,
        "INC_ERR", incErr,
        "OBSTACLE", obstacleName,
        "DV", nd:DELTAV:MAG
    ).
}

LOCAL FUNCTION _firstPatchBodyName {
    PARAMETER nd.

    LOCAL p IS nd:ORBIT.
    IF p:HASNEXTPATCH {
        SET p TO p:NEXTPATCH.
        RETURN p:BODY:NAME.
    }
    RETURN "none".
}

LOCAL FUNCTION _refineLocalSoiIntercept {
    PARAMETER nd.
    PARAMETER targetBody.
    PARAMETER hohmannTof.
    PARAMETER captureInc IS -1.
    PARAMETER lastUt IS 1e30.

    LOCAL best IS _localInterceptEval(nd, targetBody, hohmannTof, captureInc).
    IF best["PATCH"] AND best["CA"]["distance"] < targetBody:SOIRADIUS * 0.85 {
        RETURN best.
    }

    LOCAL axes IS LIST("PROGRADE", "NORMAL", "RADIALOUT", "TIME").
    LOCAL steps IS LEXICON(
        "PROGRADE", 8.0,
        "NORMAL", 30.0,
        "RADIALOUT", 12.0,
        "TIME", 240.0
    ).
    LOCAL mins IS LEXICON(
        "PROGRADE", 0.25,
        "NORMAL", 0.25,
        "RADIALOUT", 0.25,
        "TIME", 5.0
    ).
    LOCAL signs IS LIST(1, -1).

    LOCAL startCA IS best["CA"]["distance"].
    LOCAL startPatch IS best["PATCH"].
    mLog("SOI intercept refine: start CA=" + ROUND(startCA / 1000, 1)
        + "km patch=" + startPatch
        + " SOI=" + ROUND(targetBody:SOIRADIUS / 1000, 0) + "km").

    FROM { LOCAL iter IS 0. } UNTIL iter >= 32 STEP { SET iter TO iter + 1. } DO {
        LOCAL bestAxis IS "".
        LOCAL bestValue IS 0.
        LOCAL bestTrial IS best.

        FOR axis IN axes {
            LOCAL oldVal IS _nodeAxisGet(nd, axis).
            FOR sgn IN signs {
                LOCAL trialVal IS oldVal + sgn * steps[axis].
                LOCAL timeOk IS TRUE.
                IF axis = "TIME" AND (trialVal <= TIME:SECONDS + 30 OR trialVal > lastUt) { SET timeOk TO FALSE. }
                IF timeOk {
                    _nodeAxisSet(nd, axis, trialVal).
                    WAIT 0.02.
                    LOCAL trial IS _localInterceptEval(nd, targetBody, hohmannTof, captureInc).
                    IF trial["SCORE"] < bestTrial["SCORE"] {
                        SET bestTrial TO trial.
                        SET bestAxis TO axis.
                        SET bestValue TO trialVal.
                    }
                }
            }
            _nodeAxisSet(nd, axis, oldVal).
            WAIT 0.01.
        }

        IF bestAxis <> "" {
            _nodeAxisSet(nd, bestAxis, bestValue).
            WAIT 0.02.
            SET best TO _localInterceptEval(nd, targetBody, hohmannTof, captureInc).
            mLog("  SOI[" + iter + "] " + bestAxis + "="
                + ROUND(bestValue, 2)
                + " CA=" + ROUND(best["CA"]["distance"] / 1000, 1)
                + "km patch=" + best["PATCH"]
                + " dV=" + ROUND(nd:DELTAV:MAG, 1)).
            IF best["PATCH"] AND best["CA"]["distance"] < targetBody:SOIRADIUS * 0.6 {
                BREAK.
            }
        } ELSE {
            FOR axis IN axes {
                SET steps[axis] TO steps[axis] / 2.
            }
            mLog("  SOI[" + iter + "] refining steps: P="
                + ROUND(steps["PROGRADE"], 2)
                + " N=" + ROUND(steps["NORMAL"], 2)
                + " R=" + ROUND(steps["RADIALOUT"], 2)
                + " T=" + ROUND(steps["TIME"], 1)).

            LOCAL small IS TRUE.
            FOR axis IN axes {
                IF steps[axis] >= mins[axis] { SET small TO FALSE. }
            }
            IF small { BREAK. }
        }
    }

    LOCAL final IS _localInterceptEval(nd, targetBody, hohmannTof, captureInc).
    mLog("STATS soi-refine target=" + targetBody:NAME
        + " startCaKm=" + ROUND(startCA / 1000, 1)
        + " finalCaKm=" + ROUND(final["CA"]["distance"] / 1000, 1)
        + " startPatch=" + startPatch
        + " finalPatch=" + final["PATCH"]
        + " incErr=" + ROUND(final["INC_ERR"], 1)
        + " prograde=" + ROUND(nd:PROGRADE, 1)
        + " normal=" + ROUND(nd:NORMAL, 1)
        + " radial=" + ROUND(nd:RADIALOUT, 1)
        + " departT=" + ROUND(nd:TIME - TIME:SECONDS, 0)).
    RETURN final.
}

LOCAL FUNCTION _planLocalTransfer {
    PARAMETER targetBody.
    PARAMETER targetPe.
    PARAMETER captureInc.
    PARAMETER lanTarget.
    PARAMETER aopTarget.
    PARAMETER centralBody.
    PARAMETER mu.
    PARAMETER safePe IS -1.

    LOCAL shipPeriod IS SHIP:ORBIT:PERIOD.
    LOCAL targetPeriod IS targetBody:ORBIT:PERIOD.

    LOCAL rShip   IS SHIP:ORBIT:SEMIMAJORAXIS.
    LOCAL rTarget IS targetBody:ORBIT:SEMIMAJORAXIS.
    LOCAL seed IS _hohmannSeed(rShip, rTarget, mu, targetPeriod).
    LOCAL hohmannTof IS seed["TOF"].
    LOCAL hohmannDv IS seed["DV"].

    mLog("Local transfer to " + targetBody:NAME
        + ": Hohmann dV=" + ROUND(hohmannDv, 1) + " m/s"
        + "  TOF=" + ROUND(hohmannTof, 0) + "s").

    LOCAL idealPhaseAngle IS seed["IDEAL_PHASE"].

    SET TARGET TO targetBody.
    WAIT 0.1.
    LOCAL currentPhase IS phaseAngle().

    LOCAL phasePlan IS _hohmannPhaseWait(currentPhase, idealPhaseAngle,
        shipPeriod, targetPeriod, 60).
    LOCAL synodicPeriod IS phasePlan["SYNODIC"].
    LOCAL waitTime IS phasePlan["WAIT"].

    LOCAL departUt IS TIME:SECONDS + waitTime.

    mLog("Phase: current=" + ROUND(currentPhase, 1)
        + "  ideal=" + ROUND(idealPhaseAngle, 1)
        + "  diff=" + ROUND(phasePlan["DIFF"], 1)
        + "  wait=" + ROUND(waitTime, 0) + "s").

    LOCAL samplesPerOrbit IS MAX(4, TRANSFER_SCAN_SAMPLES_PER_ORBIT).
    LOCAL scanHours IS MAX(0.25, TRANSFER_SCAN_LOOKAHEAD_HOURS).
    LOCAL maxScanStep IS MAX(60, TRANSFER_SCAN_STEP_MINUTES * 60).
    LOCAL scanEnd IS _localCoastEnd(TIME:SECONDS + scanHours * 3600).
    LOCAL scanStart IS TIME:SECONDS + 30.
    IF ABORT OR SHIP <> KUNIVERSE:ACTIVEVESSEL OR SHIP:BODY <> centralBody OR HASNODE
            OR NOT (scanEnd > scanStart) {
        mLogWarn("Local transfer: no clear departure window or planning context changed.").
        yieldToPrompt(). RETURN 0.
    }
    LOCAL scanDt IS MIN(shipPeriod / samplesPerOrbit, maxScanStep).
    SET scanDt TO MAX(30, scanDt).
    LOCAL scanSteps IS MAX(1, CEILING((scanEnd - scanStart) / scanDt)).

    LOCAL bestTime IS MAX(scanStart, MIN(scanEnd, departUt)).
    LOCAL nd IS NODE(bestTime, 0, 0, hohmannDv).
    ADD nd.
    WAIT 0.1.
    LOCAL bestEval IS _localInterceptEval(nd, targetBody, hohmannTof, captureInc).
    LOCAL bestCA IS bestEval["CA"].
    LOCAL bestSeed IS bestEval.
    LOCAL encounterCount IS 0.
    IF bestSeed["PATCH"] { SET encounterCount TO 1. }
    LOCAL previewShortlist IS MAX(1, TRANSFER_PREVIEW_SHORTLIST).
    LOCAL scanTimes IS LIST().
    LOCAL scanCAs IS LIST().
    LOCAL scanSeeds IS LIST().
    FROM { LOCAL siInit IS 0. } UNTIL siInit >= previewShortlist STEP { SET siInit TO siInit + 1. } DO {
        scanTimes:ADD(0).
        scanCAs:ADD(0).
        scanSeeds:ADD(LEXICON("SCORE", 999999999)).
    }
    SET scanTimes[0] TO bestTime.
    SET scanCAs[0] TO bestCA.
    SET scanSeeds[0] TO bestSeed.

    mLog("Raw transfer scan: " + scanSteps
        + " steps over next " + ROUND((scanEnd-TIME:SECONDS)/3600, 2) + "h"
        + "  step=" + ROUND(scanDt, 0) + "s"
        + "  phaseSeed T+" + ROUND(departUt - TIME:SECONDS, 0) + "s"
        + "  samples/orbit=" + samplesPerOrbit).

    FROM { LOCAL si IS 0. } UNTIL si > scanSteps STEP { SET si TO si + 1. } DO {
        LOCAL tryTime IS scanStart + si * scanDt.
        IF tryTime <= scanEnd {
            SET nd:TIME TO tryTime.
            WAIT 0.02.
            LOCAL tryEval IS _localInterceptEval(nd, targetBody, hohmannTof, captureInc).
            LOCAL tryCa IS tryEval["CA"].
            LOCAL trySeed IS tryEval.
            LOCAL insertAt IS -1.
            FROM { LOCAL ti IS 0. } UNTIL ti >= previewShortlist STEP { SET ti TO ti + 1. } DO {
                IF insertAt < 0 AND trySeed["SCORE"] < scanSeeds[ti]["SCORE"] {
                    SET insertAt TO ti.
                }
            }
            IF insertAt >= 0 {
                FROM { LOCAL tj IS previewShortlist - 1. } UNTIL tj <= insertAt STEP { SET tj TO tj - 1. } DO {
                    SET scanTimes[tj] TO scanTimes[tj - 1].
                    SET scanCAs[tj] TO scanCAs[tj - 1].
                    SET scanSeeds[tj] TO scanSeeds[tj - 1].
                }
                SET scanTimes[insertAt] TO tryTime.
                SET scanCAs[insertAt] TO tryCa.
                SET scanSeeds[insertAt] TO trySeed.
            }
            IF trySeed["SCORE"] < bestSeed["SCORE"] {
                SET bestCA TO tryCa.
                SET bestSeed TO trySeed.
                SET bestTime TO tryTime.
            }
            IF trySeed["PATCH"] {
                SET encounterCount TO encounterCount + 1.
            }
        }
    }
    SET nd:TIME TO bestTime.
    WAIT 0.1.
    LOCAL scanBest IS _localInterceptEval(nd, targetBody, hohmannTof, captureInc).
    LOCAL scanBestAxes IS LIST(nd:TIME, nd:PROGRADE, nd:NORMAL, nd:RADIALOUT).
    mLog("Time scan: best CA=" + ROUND(bestCA["distance"]/1000, 1) + "km"
        + " score=" + ROUND(bestSeed["SCORE"], 2)
        + " encounters=" + encounterCount
        + " at T+" + ROUND(bestCA["time"] - TIME:SECONDS, 0) + "s"
        + "  depart T+" + ROUND(bestTime - TIME:SECONDS, 0) + "s").
    _logLocalTransferShortlist(scanTimes, scanCAs, scanSeeds, previewShortlist).

    // --- Golden section refine departure time + dV ---
    LOCAL tA IS MAX(scanStart, bestTime - scanDt).
    LOCAL tB IS MIN(scanEnd, bestTime + scanDt).
    LOCAL gr IS (SQRT(5) + 1) / 2.

    FROM { LOCAL gi IS 0. } UNTIL gi >= 15 STEP { SET gi TO gi + 1. } DO {
        LOCAL tC IS tB - (tB - tA) / gr.
        LOCAL tD IS tA + (tB - tA) / gr.

        SET nd:TIME TO tC. WAIT 0.02.
        LOCAL seedC IS _localInterceptEval(nd, targetBody, hohmannTof, captureInc).
        SET nd:TIME TO tD. WAIT 0.02.
        LOCAL seedD IS _localInterceptEval(nd, targetBody, hohmannTof, captureInc).

        IF seedC["SCORE"] < seedD["SCORE"] {
            SET tB TO tD.
        } ELSE {
            SET tA TO tC.
        }
    }
    SET nd:TIME TO (tA + tB) / 2.
    WAIT 0.1.

    LOCAL dvRange IS MAX(10, ABS(hohmannDv) * 0.2).
    LOCAL dvSteps IS 20.
    LOCAL dvStep IS dvRange * 2 / dvSteps.
    LOCAL bestDv IS hohmannDv.
    SET bestEval TO _localInterceptEval(nd, targetBody, hohmannTof, captureInc).
    SET bestCA TO bestEval["CA"].
    SET bestSeed TO bestEval.

    FROM { LOCAL di IS 0. } UNTIL di > dvSteps STEP { SET di TO di + 1. } DO {
        LOCAL tryDv IS hohmannDv - dvRange + di * dvStep.
        SET nd:PROGRADE TO tryDv.
        WAIT 0.02.
        LOCAL trySeed IS _localInterceptEval(nd, targetBody, hohmannTof, captureInc).
        LOCAL tryCa IS trySeed["CA"].
        IF trySeed["SCORE"] < bestSeed["SCORE"] {
            SET bestCA TO tryCa.
            SET bestSeed TO trySeed.
            SET bestDv TO tryDv.
        }
    }
    SET nd:PROGRADE TO bestDv.
    WAIT 0.1.

    LOCAL dvA IS MAX(bestDv - dvStep, hohmannDv - dvRange).
    LOCAL dvB IS MIN(bestDv + dvStep, hohmannDv + dvRange).

    FROM { LOCAL gi IS 0. } UNTIL gi >= 15 STEP { SET gi TO gi + 1. } DO {
        LOCAL dvC IS dvB - (dvB - dvA) / gr.
        LOCAL dvD IS dvA + (dvB - dvA) / gr.

        SET nd:PROGRADE TO dvC. WAIT 0.02.
        LOCAL seedC IS _localInterceptEval(nd, targetBody, hohmannTof, captureInc).
        SET nd:PROGRADE TO dvD. WAIT 0.02.
        LOCAL seedD IS _localInterceptEval(nd, targetBody, hohmannTof, captureInc).

        IF seedC["SCORE"] < seedD["SCORE"] {
            SET dvB TO dvD.
        } ELSE {
            SET dvA TO dvC.
        }
    }
    SET nd:PROGRADE TO (dvA + dvB) / 2.
    WAIT 0.1.

    LOCAL gateCA IS _findClosestApproach(targetBody, nd:TIME + hohmannTof * 0.4, nd:TIME + hohmannTof * 1.6, 40).
    IF gateCA["distance"] > targetBody:SOIRADIUS * 0.7 {
        LOCAL vInj IS SQRT(mu / rShip) + ABS(nd:PROGRADE).
        LOCAL relIncEst IS ABS(targetBody:ORBIT:INCLINATION) + ABS(SHIP:ORBIT:INCLINATION).
        LOCAL nrmRange IS MAX(50, 2 * vInj * SIN(relIncEst / 2)).
        LOCAL nrmSteps IS 20.
        LOCAL nrmStep IS nrmRange * 2 / nrmSteps.
        LOCAL bestNrm IS nd:NORMAL.
        LOCAL centerNrm IS bestNrm.
        LOCAL nrmGoodEnough IS FALSE.
        SET bestCA TO gateCA.
        SET bestEval TO _localInterceptEval(nd, targetBody, hohmannTof, captureInc).
        SET bestSeed TO bestEval.

        FROM { LOCAL ni IS 0. } UNTIL ni > nrmSteps STEP { SET ni TO ni + 1. } DO {
            LOCAL tryNrm IS centerNrm - nrmRange + ni * nrmStep.
            SET nd:NORMAL TO tryNrm.
            WAIT 0.02.
            LOCAL trySeed IS _localInterceptEval(nd, targetBody, hohmannTof, captureInc).
            LOCAL tryCa IS trySeed["CA"].
            IF trySeed["SCORE"] < bestSeed["SCORE"] {
                SET bestCA TO tryCa.
                SET bestSeed TO trySeed.
                SET bestNrm TO tryNrm.
            }
            IF tryCa["distance"] < targetBody:SOIRADIUS * 0.7 {
                SET nrmGoodEnough TO TRUE.
            }
        }
        SET nd:NORMAL TO bestNrm.
        WAIT 0.1.

        IF NOT nrmGoodEnough {
            LOCAL nrmA IS bestNrm - nrmStep.
            LOCAL nrmB IS bestNrm + nrmStep.
            FROM { LOCAL gi IS 0. } UNTIL gi >= 15 STEP { SET gi TO gi + 1. } DO {
                LOCAL nrmC IS nrmB - (nrmB - nrmA) / gr.
                LOCAL nrmD IS nrmA + (nrmB - nrmA) / gr.

                SET nd:NORMAL TO nrmC. WAIT 0.02.
                LOCAL seedC IS _localInterceptEval(nd, targetBody, hohmannTof, captureInc).
                SET nd:NORMAL TO nrmD. WAIT 0.02.
                LOCAL seedD IS _localInterceptEval(nd, targetBody, hohmannTof, captureInc).

                IF seedC["SCORE"] < seedD["SCORE"] {
                    SET nrmB TO nrmD.
                } ELSE {
                    SET nrmA TO nrmC.
                }
            }
            SET nd:NORMAL TO (nrmA + nrmB) / 2.
            WAIT 0.1.
        }

        LOCAL postNrmCA IS _findClosestApproach(targetBody, nd:TIME + hohmannTof * 0.4, nd:TIME + hohmannTof * 1.6, 40).
        mLog("Normal scan: CA " + ROUND(gateCA["distance"]/1000, 1) + "km -> "
            + ROUND(postNrmCA["distance"]/1000, 1) + "km"
            + "  normal=" + ROUND(nd:NORMAL, 1) + " m/s"
            + "  prograde=" + ROUND(nd:PROGRADE, 1)
            + "  goodEnough=" + nrmGoodEnough
            + "  (range +-" + ROUND(nrmRange, 0)
            + ", SOI=" + ROUND(targetBody:SOIRADIUS/1000, 0) + "km)").
    }

    LOCAL interceptCheck IS _localInterceptEval(nd, targetBody, hohmannTof, captureInc).
    IF (NOT interceptCheck["PATCH"]) OR interceptCheck["CA"]["distance"] > targetBody:SOIRADIUS * 0.85 {
        SET interceptCheck TO _refineLocalSoiIntercept(nd, targetBody, hohmannTof, captureInc,scanEnd).
    }

    LOCAL finalSeed IS _localInterceptEval(nd, targetBody, hohmannTof, captureInc).
    // Golden-section searches assume a smooth unimodal objective. The
    // encounter gate isn't one; never lose a better coarse candidate.
    IF scanBest["SCORE"] < finalSeed["SCORE"] AND scanBestAxes[0] > TIME:SECONDS + 30 {
        SET nd:TIME TO scanBestAxes[0].
        SET nd:PROGRADE TO scanBestAxes[1].
        SET nd:NORMAL TO scanBestAxes[2].
        SET nd:RADIALOUT TO scanBestAxes[3].
        WAIT 0.1.
        SET finalSeed TO _localInterceptEval(nd, targetBody, hohmannTof, captureInc).
    }
    LOCAL finalCA IS finalSeed["CA"].
    mLog("Optimized: CA=" + ROUND(finalCA["distance"]/1000, 1) + "km"
        + " score=" + ROUND(finalSeed["SCORE"], 2)
        + "  dV=" + ROUND(nd:DELTAV:MAG, 1) + " m/s"
        + "  depart T+" + ROUND(nd:TIME - TIME:SECONDS, 0) + "s").
    mLog("STATS local-transfer target=" + targetBody:NAME
        + " caKm=" + ROUND(finalCA["distance"]/1000,1)
        + " score=" + ROUND(finalSeed["SCORE"],2)
        + " patch=" + finalSeed["PATCH"]
        + " incErr=" + ROUND(finalSeed["INC_ERR"],1)
        + " firstPatch=" + _firstPatchBodyName(nd)
        + " obstacle=" + finalSeed["OBSTACLE"]
        + " prograde=" + ROUND(nd:PROGRADE,1)
        + " normal=" + ROUND(nd:NORMAL,1)
        + " radial=" + ROUND(nd:RADIALOUT,1)
        + " departT=" + ROUND(nd:TIME - TIME:SECONDS,0)).

    LOCAL departureSolved IS _refineLocalDepartureCandidates(nd, targetBody, targetPe, scanTimes, hohmannDv,scanEnd).
    IF NOT departureSolved AND targetPe < 0 AND safePe > 0 {
        // Preference is optional: use the same shortlist to recover a safe
        // positive arrival if cheap impact polishing cannot validate a node.
        _refineLocalDepartureCandidates(nd,targetBody,safePe,scanTimes,hohmannDv,scanEnd).
    }
    RETURN nd.
}

LOCAL FUNCTION _logLocalTransferShortlist {
    PARAMETER scanTimes.
    PARAMETER scanCAs.
    PARAMETER scanSeeds.
    PARAMETER count.

    LOCAL shown IS 0.
    FROM { LOCAL qi IS 0. } UNTIL qi >= count STEP { SET qi TO qi + 1. } DO {
        IF scanSeeds[qi]["SCORE"] < 999999999 {
            SET shown TO shown + 1.
            LOCAL ca IS scanCAs[qi].
            LOCAL seed IS scanSeeds[qi].
            mLog("STATS local-candidate rank=" + shown
                + " departT=" + ROUND(scanTimes[qi] - TIME:SECONDS, 0)
                + " caKm=" + ROUND(ca["distance"] / 1000, 1)
                + " closestT=" + ROUND(ca["time"] - TIME:SECONDS, 0)
                + " score=" + ROUND(seed["SCORE"], 2)
                + " patch=" + seed["PATCH"]
                + " incErr=" + ROUND(seed["INC_ERR"], 1)
                + " obstacle=" + seed["OBSTACLE"]
                + " dv=" + ROUND(seed["DV"], 1)).
        }
    }
}

// Estimate KSC longitude penalty for a candidate escape node.
// Uses the Kerbin patch's orbital elements + Kerbin rotation to
// estimate surface longitude of periapsis. Returns a penalty
// score term (0 = perfect alignment).
LOCAL FUNCTION _escapeKscPenalty {
    PARAMETER nd.
    PARAMETER targetBody.
    PARAMETER departTime.
    PARAMETER transitA.
    PARAMETER muParent.
    PARAMETER kscLng.

    LOCAL patch IS _getTargetPatch(nd, targetBody).
    IF patch = 0 { RETURN 0. }

    LOCAL peLngInertial IS patch:LAN + patch:ARGUMENTOFPERIAPSIS.
    LOCAL transitTime IS CONSTANT:PI * SQRT(transitA^3 / muParent).
    LOCAL arrivalUt IS departTime + transitTime.
    LOCAL kerbinRotDeg IS (arrivalUt / targetBody:ROTATIONPERIOD) * 360.
    LOCAL peLngSurface IS MOD(peLngInertial - kerbinRotDeg, 360).
    IF peLngSurface > 180 { SET peLngSurface TO peLngSurface - 360. }
    IF peLngSurface < -180 { SET peLngSurface TO peLngSurface + 360. }
    LOCAL lngErr IS ABS(peLngSurface - kscLng).
    IF lngErr > 180 { SET lngErr TO 360 - lngErr. }
    RETURN (lngErr / 10)^2.
}

// ============================================================
// Escape transfer (Mun/Minmus -> Kerbin) — two-level vis-viva seed
// with departure scan, optional KSC longitude scoring.
//
// Pipeline:
//   1. Two-level vis-viva seed for escape dV
//   2. Departure time scan (one ship orbital period, KSC scoring)
//   3. Golden section refine departure time
//   4. dV scan ±20%
//   5. Golden section refine dV
// ============================================================
LOCAL FUNCTION _planEscapeTransfer {
    PARAMETER targetBody.
    PARAMETER targetPe.
    PARAMETER captureInc.
    PARAMETER lanTarget.
    PARAMETER aopTarget.
    PARAMETER centralBody.
    PARAMETER mu.

    LOCAL shipPeriod IS SHIP:ORBIT:PERIOD.
    LOCAL muParent IS targetBody:MU.
    LOCAL muMoon IS mu.

    // --- Two-level vis-viva seed ---
    // Outer level (parent frame): velocity at moon's orbit for desired PE
    LOCAL rMoon IS BODY:ORBIT:SEMIMAJORAXIS.
    LOCAL vMoon IS SQRT(muParent / rMoon).
    LOCAL rTarget IS targetBody:RADIUS + targetPe.
    LOCAL aTransfer IS (rMoon + rTarget) / 2.
    LOCAL vNeeded IS SQRT(muParent * (2/rMoon - 1/aTransfer)).
    LOCAL vInf IS ABS(vMoon - vNeeded).

    // Inner level (moon frame): prograde burn at periapsis
    LOCAL rShipPe IS BODY:RADIUS + SHIP:PERIAPSIS.
    LOCAL aShip IS SHIP:ORBIT:SEMIMAJORAXIS.
    LOCAL vEscape IS SQRT(2 * muMoon / rShipPe).
    LOCAL vBurn IS SQRT(vInf^2 + vEscape^2).
    LOCAL vAtPe IS SQRT(muMoon * (2/rShipPe - 1/aShip)).
    LOCAL escapeDv IS vBurn - vAtPe.

    mLog("Escape transfer to " + targetBody:NAME
        + ": vis-viva dV=" + ROUND(escapeDv, 1) + " m/s"
        + "  vInf=" + ROUND(vInf, 1) + " m/s"
        + "  shipPe=" + ROUND(SHIP:PERIAPSIS/1000, 1) + "km").

    // --- Place initial node at next periapsis ---
    LOCAL departUt IS TIME:SECONDS + ETA:PERIAPSIS.
    IF departUt < TIME:SECONDS + 30 { SET departUt TO departUt + shipPeriod. }
    LOCAL nd IS NODE(departUt, 0, 0, escapeDv).
    ADD nd.
    WAIT 0.1.

    // --- KSC targeting setup ---
    LOCAL kscTarget IS ESCAPE_KSC_TARGET <> 0.
    LOCAL KSC_LNG IS -74.6.
    LOCAL kscTransitA IS (rMoon + targetBody:RADIUS + targetPe) / 2.

    // --- Departure time scan ---
    // Scan future departure times to find best ejection angle.
    // If KSC targeting, scan enough forward orbits for Kerbin to
    // rotate once. The old ± scan spent about half its nominal
    // range in the past and could miss the actual return window.
    LOCAL nScanOrbits IS 1.
    IF kscTarget {
        SET nScanOrbits TO MAX(6, CEILING(targetBody:ROTATIONPERIOD / shipPeriod)).
    }
    SET nScanOrbits TO MAX(nScanOrbits, 1).

    LOCAL samplesPerOrbit IS 12.
    LOCAL scanSteps IS nScanOrbits * samplesPerOrbit.
    LOCAL scanDt IS shipPeriod / samplesPerOrbit.
    LOCAL scanStart IS departUt.
    LOCAL scanEnd IS departUt + nScanOrbits * shipPeriod.

    LOCAL bestTime IS departUt.
    LOCAL bestScore IS 999999999.

    mLog("Escape departure scan: " + (scanSteps + 1) + " steps"
        + " over next " + nScanOrbits + " orbits"
        + "  KSC=" + kscTarget).

    FROM { LOCAL si IS 0. } UNTIL si > scanSteps STEP { SET si TO si + 1. } DO {
        LOCAL tryTime IS departUt + si * scanDt.
        IF tryTime > TIME:SECONDS + 30 {
            SET nd:TIME TO tryTime.
            WAIT 0.02.
            LOCAL trySeed IS _transferSeedScore(nd, targetBody, targetPe, captureInc, lanTarget, aopTarget).
            LOCAL score IS trySeed["SCORE"].

            // KSC longitude scoring
            IF kscTarget AND trySeed["PATCH"] {
                SET score TO score + _escapeKscPenalty(nd, targetBody, tryTime, kscTransitA, muParent, KSC_LNG).
            }

            IF score < bestScore {
                SET bestScore TO score.
                SET bestTime TO tryTime.
            }
        }
    }

    SET nd:TIME TO bestTime.
    WAIT 0.1.

    mLog("Time scan: best score=" + ROUND(bestScore, 2)
        + "  depart T+" + ROUND(bestTime - TIME:SECONDS, 0) + "s").

    // --- Golden section refine departure time ---
    LOCAL tA IS MAX(scanStart, bestTime - scanDt).
    LOCAL tB IS MIN(scanEnd, bestTime + scanDt).
    LOCAL gr IS (SQRT(5) + 1) / 2.

    FROM { LOCAL gi IS 0. } UNTIL gi >= 15 STEP { SET gi TO gi + 1. } DO {
        LOCAL tC IS tB - (tB - tA) / gr.
        LOCAL tD IS tA + (tB - tA) / gr.

        SET nd:TIME TO tC. WAIT 0.02.
        LOCAL seedC IS _transferSeedScore(nd, targetBody, targetPe, captureInc, lanTarget, aopTarget).
        LOCAL scoreC IS seedC["SCORE"].
        IF kscTarget AND seedC["PATCH"] {
            SET scoreC TO scoreC + _escapeKscPenalty(nd, targetBody, tC, kscTransitA, muParent, KSC_LNG).
        }

        SET nd:TIME TO tD. WAIT 0.02.
        LOCAL seedD IS _transferSeedScore(nd, targetBody, targetPe, captureInc, lanTarget, aopTarget).
        LOCAL scoreD IS seedD["SCORE"].
        IF kscTarget AND seedD["PATCH"] {
            SET scoreD TO scoreD + _escapeKscPenalty(nd, targetBody, tD, kscTransitA, muParent, KSC_LNG).
        }

        IF scoreC < scoreD {
            SET tB TO tD.
        } ELSE {
            SET tA TO tC.
        }
    }
    SET nd:TIME TO (tA + tB) / 2.
    WAIT 0.1.

    // --- dV scan ±20% ---
    LOCAL dvRange IS MAX(10, ABS(escapeDv) * 0.2).
    LOCAL dvSteps IS 20.
    LOCAL dvStep IS dvRange * 2 / dvSteps.
    LOCAL bestDv IS escapeDv.
    LOCAL bestDvSeed IS _transferSeedScore(nd, targetBody, targetPe, captureInc, lanTarget, aopTarget).
    LOCAL bestDvScore IS bestDvSeed["SCORE"].
    IF kscTarget AND bestDvSeed["PATCH"] {
        SET bestDvScore TO bestDvScore + _escapeKscPenalty(nd, targetBody, nd:TIME, kscTransitA, muParent, KSC_LNG).
    }

    FROM { LOCAL di IS 0. } UNTIL di > dvSteps STEP { SET di TO di + 1. } DO {
        LOCAL tryDv IS escapeDv - dvRange + di * dvStep.
        SET nd:PROGRADE TO tryDv.
        WAIT 0.02.
        LOCAL trySeed IS _transferSeedScore(nd, targetBody, targetPe, captureInc, lanTarget, aopTarget).
        LOCAL tryScore IS trySeed["SCORE"].
        IF kscTarget AND trySeed["PATCH"] {
            SET tryScore TO tryScore + _escapeKscPenalty(nd, targetBody, nd:TIME, kscTransitA, muParent, KSC_LNG).
        }
        IF tryScore < bestDvScore {
            SET bestDvScore TO tryScore.
            SET bestDv TO tryDv.
        }
    }
    SET nd:PROGRADE TO bestDv.
    WAIT 0.1.

    // Golden section refine dV
    LOCAL dvA IS MAX(bestDv - dvStep, escapeDv - dvRange).
    LOCAL dvB IS MIN(bestDv + dvStep, escapeDv + dvRange).

    FROM { LOCAL gi IS 0. } UNTIL gi >= 15 STEP { SET gi TO gi + 1. } DO {
        LOCAL dvC IS dvB - (dvB - dvA) / gr.
        LOCAL dvD IS dvA + (dvB - dvA) / gr.

        SET nd:PROGRADE TO dvC. WAIT 0.02.
        LOCAL seedC IS _transferSeedScore(nd, targetBody, targetPe, captureInc, lanTarget, aopTarget).
        LOCAL scoreC IS seedC["SCORE"].
        IF kscTarget AND seedC["PATCH"] {
            SET scoreC TO scoreC + _escapeKscPenalty(nd, targetBody, nd:TIME, kscTransitA, muParent, KSC_LNG).
        }
        SET nd:PROGRADE TO dvD. WAIT 0.02.
        LOCAL seedD IS _transferSeedScore(nd, targetBody, targetPe, captureInc, lanTarget, aopTarget).
        LOCAL scoreD IS seedD["SCORE"].
        IF kscTarget AND seedD["PATCH"] {
            SET scoreD TO scoreD + _escapeKscPenalty(nd, targetBody, nd:TIME, kscTransitA, muParent, KSC_LNG).
        }

        IF scoreC < scoreD {
            SET dvB TO dvD.
        } ELSE {
            SET dvA TO dvC.
        }
    }
    SET nd:PROGRADE TO (dvA + dvB) / 2.
    WAIT 0.1.

    LOCAL finalSeed IS _transferSeedScore(nd, targetBody, targetPe, captureInc, lanTarget, aopTarget).
    mLog("Escape optimized: dV=" + ROUND(nd:PROGRADE, 1) + " m/s"
        + " score=" + ROUND(finalSeed["SCORE"], 2)
        + " patch=" + finalSeed["PATCH"]
        + " depart T+" + ROUND(nd:TIME - TIME:SECONDS, 0) + "s").
    mLog("STATS escape-transfer target=" + targetBody:NAME
        + " dv=" + ROUND(nd:PROGRADE,1)
        + " score=" + ROUND(finalSeed["SCORE"],2)
        + " patch=" + finalSeed["PATCH"]
        + " departT=" + ROUND(nd:TIME - TIME:SECONDS,0)).

    RETURN nd.
}
