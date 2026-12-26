// Temporary-node XING survey. Check an ideal flyby against KSP's finite
// patches. Only measurements survive removal of each temporary node.
@LAZYGLOBAL OFF.

LOCAL FUNCTION _mtActive {
    PARAMETER ctx.
    RETURN SHIP = ctx["ship"] AND SHIP:BODY = ctx["center"] AND sampleIdle()
        AND HOMECONNECTION:ISCONNECTED AND stateGet("phase","") = "XING"
        AND stateGet("mission_id","") = ctx["mission"] AND stateGet("target","") = "MINMUS"
        AND stateGetNum("burn_departure_time",-1) < 0 AND NOT SHIP:ORBIT:HASNEXTPATCH
        AND TIME:SECONDS < ctx["deadline"] AND KUNIVERSE:REALTIME < ctx["wallEnd"].
}

// Project the native hyperbola to the outbound SOI boundary. Extrapolate
// the Mun patch itself, avoiding frame changes in vessel position wrappers.
LOCAL FUNCTION _mtExit {
    PARAMETER ctx, fly, exitUt.
    LOCAL moon IS ctx["via"].
    LOCAL mu IS moon:MU.
    LOCAL r IS fly:POSITION-moon:POSITION.
    LOCAL v0 IS fly:VELOCITY:ORBIT.
    LOCAL h IS VCRS(r,v0).
    IF NOT (r:MAG > 0 AND h:MAG > 0 AND fly:ECCENTRICITY > 1) { RETURN 0. }
    LOCAL ev IS VCRS(v0,h)/mu-r:NORMALIZED.
    LOCAL latus IS h:MAG^2/mu.
    LOCAL cosine IS (latus/moon:SOIRADIUS-1)/fly:ECCENTRICITY.
    IF NOT (ABS(ev:MAG-fly:ECCENTRICITY) < 0.0001 AND ABS(cosine) < 1
            AND ABS(latus/(1+ev:MAG)-moon:RADIUS-fly:PERIAPSIS) < 50) { RETURN 0. }
    LOCAL sine IS SQRT(1-cosine^2).
    LOCAL xAxis IS ev:NORMALIZED.
    LOCAL yAxis IS VCRS(h:NORMALIZED,xAxis).
    LOCAL via IS orbitalStateVectors(moon,exitUt,ctx["center"]).
    SET via["p"] TO via["p"]+moon:SOIRADIUS*(cosine*xAxis+sine*yAxis).
    SET via["v"] TO via["v"]+mu/h:MAG*((fly:ECCENTRICITY+cosine)*yAxis-sine*xAxis).
    RETURN via.
}

// Fixed-UT moon positions provide an inertial reference even if KSP
// rotates its raw coordinates during a multi-tick trace.
LOCAL FUNCTION _mtSnapshot {
    PARAMETER ctx, state.
    LOCAL datum IS (POSITIONAT(ctx["via"],ctx["meetUt"])-ctx["center"]:POSITION):NORMALIZED.
    IF NOT (VDOT(datum,ctx["datum"]) > 0.99) { RETURN FALSE. }
    SET state["p"] TO previewReframe(state["p"],datum,ctx["datum"]).
    SET state["v"] TO previewReframe(state["v"],datum,ctx["datum"]).
    RETURN TRUE.
}

LOCAL FUNCTION _mtMeasure {
    PARAMETER ctx, nd, row.
    LOCAL first IS nd:ORBIT.
    IF NOT (first:BODY = ctx["center"] AND first:PERIAPSIS > first:BODY:ATM:HEIGHT
            AND first:HASNEXTPATCH AND first:NEXTPATCH:BODY = ctx["via"]) { RETURN "no-safe-mun-approach". }
    LOCAL fly IS first:NEXTPATCH.
    SET row["munPe"] TO fly:PERIAPSIS.
    LOCAL entryUt IS TIME:SECONDS+first:NEXTPATCHETA.
    LOCAL peUt IS arrivalPatchPeUt(fly,entryUt).
    IF NOT (entryUt > nd:TIME AND peUt > entryUt AND fly:PERIAPSIS >= 25000
            AND fly:HASNEXTPATCH AND fly:NEXTPATCH:BODY = ctx["center"]) { RETURN "unsafe-or-missing-mun-exit". }
    LOCAL exitUt IS TIME:SECONDS+fly:NEXTPATCHETA.
    LOCAL dt IS ctx["arrival"]-exitUt.
    IF NOT (dt > 3600 AND exitUt > peUt AND ABS(peUt-ctx["depart"]-ctx["dt"]) < 12000) { RETURN "wrong-encounter-time". }
    LOCAL start IS _mtExit(ctx,fly,exitUt).
    IF start = 0 OR NOT _mtSnapshot(ctx,start) { RETURN "invalid-mun-frame". }
    LOCAL dest IS ctx["dest"].
    LOCAL post IS fly:NEXTPATCH.
    IF post:HASNEXTPATCH AND post:NEXTPATCH:BODY = dest {
        LOCAL hit IS post:NEXTPATCH.
        SET row["pe"] TO hit:PERIAPSIS.
        SET row["inc"] TO hit:INCLINATION.
        LOCAL result IS assistEvaluate(nd,ctx["route"],LIST(ctx["via"],dest),0).
        IF result["OK"] AND hit:ECCENTRICITY > 1
                AND ABS(result["LEGS"][1]["PE_UT"]-ctx["arrival"]) < 12000 {
            SET row["capture"] TO result["CAPTURE_DV"].
            RETURN "polar-encounter".
        }
    }
    RETURN _mtOnward(ctx,start,dt,row).
}

LOCAL FUNCTION _mtOnward {
    PARAMETER ctx, start, dt, row.
    LOCAL dest IS ctx["dest"].
    // Minimize the difference between the free exit velocity and the
    // Lambert velocity needed to reach a polar offset near Minmus.
    LOCAL finish IS LEXICON("p",ctx["finish"]["p"],"v",ctx["finish"]["v"]).
    LOCAL leg IS solarTransferLeg(start,finish,dt,ctx["center"]:MU).
    IF leg = 0 { RETURN "no-onward-leg". }
    LOCAL a IS leg["arrival"].
    IF NOT (a:MAG > 1 AND dest:ANGULARVEL:MAG > 0) { RETURN "invalid-arrival". }
    LOCAL side IS VXCL(a,dest:ANGULARVEL:NORMALIZED).
    IF side:MAG < 0.001 { RETURN "polar-axis-degenerate". }
    LOCAL rp IS dest:RADIUS+14750.
    SET finish["p"] TO finish["p"]+side:NORMALIZED*rp*SQRT(1+2*dest:MU/(rp*a:MAG^2)).
    SET leg TO solarTransferLeg(start,finish,dt,ctx["center"]:MU).
    IF leg = 0 { RETURN "no-offset-leg". }
    SET row["err"] TO leg["departure"].
    RETURN "refine".
}

// The Lambert endpoint is inside the Mun SOI. Propagate the unperturbed
// Kerbin ellipse by dt using the eccentric anomaly difference (radians).
LOCAL FUNCTION _mtEllipse {
    PARAMETER mu, r, vel, dt.
    LOCAL invA IS 2/r:MAG-vel:MAG^2/mu.
    IF invA <= 0 { RETURN 0. }
    LOCAL a IS 1/invA.
    LOCAL n IS SQRT(mu/a^3).
    LOCAL k IS VDOT(r,vel)/SQRT(mu*a).
    LOCAL d IS n*dt*a/r:MAG.
    FOR j IN RANGE(0,7) {
        LOCAL sn IS SIN(d*CONSTANT:RADTODEG).
        LOCAL cs IS COS(d*CONSTANT:RADTODEG).
        LOCAL err IS d-(1-r:MAG/a)*sn+k*(1-cs)-n*dt.
        LOCAL slope IS 1-(1-r:MAG/a)*cs+k*sn.
        IF slope < 0.001 { RETURN 0. }
        IF ABS(err) < 1e-11 {
            LOCAL pos IS (1-a*(1-cs)/r:MAG)*r+(dt+(sn-d)/n)*vel.
            IF pos:MAG < 1 { RETURN 0. }
            RETURN LIST(pos,(1-a*(1-cs)/pos:MAG)*vel-SQRT(mu*a)*sn/(r:MAG*pos:MAG)*r).
        }
        SET d TO d-err/slope.
    }
    RETURN 0.
}

// Locate the inbound crossing, then reflect the state about the apsides
// to get the outbound crossing. This estimate cannot validate an encounter.
LOCAL FUNCTION _mtModel {
    PARAMETER ctx, offset, aim.
    LOCAL moon IS ctx["via"].
    LOCAL center IS ctx["center"].
    LOCAL leg IS solarTransferLeg(ctx["start"],aim,ctx["dt"],center:MU).
    IF leg = 0 OR offset:MAG >= moon:SOIRADIUS OR leg["arrival"]:MAG < 1 { RETURN 0. }
    LOCAL vel IS aim["v"]+leg["arrival"].
    LOCAL dt IS -moon:SOIRADIUS/leg["arrival"]:MAG.
    FOR j IN RANGE(0,6) {
        IF dt >= 0 OR dt <= -ctx["dt"] { RETURN 0. }
        LOCAL atUt IS ctx["depart"]+ctx["dt"]+dt.
        LOCAL state IS _mtEllipse(center:MU,aim["p"],vel,dt).
        IF state = 0 { RETURN 0. }
        LOCAL via IS _mtEllipse(center:MU,ctx["meet"]["p"],ctx["meet"]["v"],dt).
        IF via = 0 { RETURN 0. }
        LOCAL r IS state[0]-via[0].
        LOCAL rel IS state[1]-via[1].
        LOCAL rate IS VDOT(r:NORMALIZED,rel).
        IF rate >= -1 { RETURN 0. }
        LOCAL gap IS r:MAG-moon:SOIRADIUS.
        IF ABS(gap) < 0.1 {
            LOCAL energy2 IS rel:MAG^2-2*moon:MU/r:MAG.
            IF energy2 <= 0 { RETURN 0. }
            LOCAL a IS moon:MU/energy2.
            LOCAL ev IS VCRS(rel,VCRS(r,rel))/moon:MU-r:NORMALIZED.
            LOCAL pe IS a*(ev:MAG-1)-moon:RADIUS.
            IF pe < 25000 { RETURN 0. }
            LOCAL ch IS (r:MAG/a+1)/ev:MAG.
            IF ch <= 1 { RETURN 0. }
            LOCAL sh IS SQRT(ch^2-1).
            LOCAL exitUt IS atUt+2*(ev:MAG*sh-LN(ch+sh))*SQRT(a^3/moon:MU).
            IF exitUt >= ctx["arrival"]-3600 { RETURN 0. }
            LOCAL outbound IS _mtEllipse(center:MU,ctx["meet"]["p"],ctx["meet"]["v"],exitUt-ctx["meetUt"]).
            IF outbound = 0 { RETURN 0. }
            LOCAL axis IS ev:NORMALIZED.
            LOCAL post IS LEXICON("p",outbound[0]+2*VDOT(r,axis)*axis-r,
                "v",outbound[1]+rel-2*VDOT(rel,axis)*axis).
            LOCAL row IS LEXICON("munPe",pe).
            SET row["status"] TO _mtOnward(ctx,post,ctx["arrival"]-exitUt,row).
            IF row["status"] = "refine" { RETURN row. }
            RETURN 0.
        }
        SET dt TO dt-gap/rate.
    }
    RETURN 0.
}

LOCAL FUNCTION _mtProbe {
    PARAMETER ctx, offset.
    LOCAL aim IS LEXICON("p",ctx["meet"]["p"]+offset,"v",ctx["meet"]["v"]).
    IF ctx["model"] {
        IF NOT _mtActive(ctx) { RETURN 0. }
        RETURN _mtModel(ctx,offset,aim).
    }
    IF ctx["count"] >= 37 { SET ctx["reason"] TO "probe-limit". RETURN 0. }
    // Start all samples with a fresh instruction budget so that the
    // position read and the node write are a repeatable number of ticks apart.
    WAIT 0.
    IF NOT _mtActive(ctx) { RETURN 0. }
    LOCAL readUt IS TIME:SECONDS.
    // Keep the dates and moon aim fixed, but match the parking orbit KSP
    // will use for THIS node. Even a small phase change corrupts derivatives.
    LOCAL live IS orbitalStateVectors(SHIP,ctx["depart"],ctx["center"]).
    SET ctx["rawShift"] TO MAX(ctx["rawShift"],(live["p"]-ctx["start"]["p"]):MAG).
    IF NOT _mtSnapshot(ctx,live) { SET ctx["reason"] TO "invalid-preview-frame". RETURN 0. }
    SET ctx["maxShift"] TO MAX(ctx["maxShift"],(live["p"]-ctx["start"]["p"]):MAG).
    LOCAL leg IS solarTransferLeg(live,aim,ctx["dt"],ctx["center"]:MU).
    IF leg = 0 OR NOT (leg["departure"]:MAG > 0 AND leg["departure"]:MAG <= 1100) {
        SET ctx["reason"] TO "departure-out-of-range". RETURN 0.
    }
    LOCAL nd IS nativeVectorNode(ctx["depart"],leg["departure"],ctx).
    IF nd = 0 { RETURN 0. }
    LOCAL elapsed IS TIME:SECONDS-readUt.
    SET ctx["minLag"] TO MIN(ctx["minLag"],elapsed).
    SET ctx["maxLag"] TO MAX(ctx["maxLag"],elapsed).
    SET ctx["reason"] TO "context-or-deadline".
    LOCAL stamp IS rendezvousStamp(nd).
    LOCAL row IS LEXICON("dv",nd:DELTAV:MAG,"munPe",-1,"pe",-1,"inc",-1,"stamp",stamp).
    LOCAL status IS "context-or-deadline".
    IF rendezvousOwned(ctx["ship"],nd,stamp) AND sampleControlsIdle() AND HOMECONNECTION:ISCONNECTED {
        SET status TO _mtMeasure(ctx,nd,row).
    }
    IF NOT rendezvousRelease(ctx["ship"],nd,stamp) {
        SET ctx["reason"] TO "ownership-lost-inspect-node". RETURN 0.
    }
    IF NOT _mtActive(ctx) { RETURN 0. }
    SET ctx["count"] TO ctx["count"]+1.
    SET row["status"] TO status.
    SET row["offset"] TO offset.
    IF status <> "refine" AND status <> "polar-encounter" {
        SET ctx["reason"] TO status+" munPe="+row["munPe"]. RETURN 0.
    }
    RETURN row.
}

// Three independent aim-point displacements measure the exit-velocity
// response. Once Minmus is close, use its measured Pe and inclination.
LOCAL FUNCTION _mtStep {
    PARAMETER ctx, offset, row, axes, polish, h.
    LOCAL cols IS LIST().
    LOCAL bestError IS row["err"]:MAG.
    SET ctx["single"] TO 0.
    FOR axis IN axes {
        LOCAL test IS _mtProbe(ctx,offset+h*axis).
        IF test = 0 { RETURN V(0,0,0). }
        // Keep the measured result. Repeating a winning probe later may
        // lose the encounter as the live parking orbit changes.
        IF test["status"] = "polar-encounter" { SET ctx["hit"] TO test. RETURN V(0,0,0). }
        IF polish {
            IF test["inc"] < 0 { SET ctx["reason"] TO "lost-minmus". RETURN V(0,0,0). }
            cols:ADD(V(test["pe"]-row["pe"],test["inc"]-row["inc"],0)).
            IF cols:LENGTH = 2 { BREAK. }
        } ELSE IF ctx["model"] {
            LOCAL minus IS _mtProbe(ctx,offset-h*axis).
            IF minus = 0 { RETURN V(0,0,0). }
            cols:ADD((test["err"]-minus["err"])/2).
            // Save the best measured single-axis move if the combined
            // direction fails at every scale. No additional KSP nodes.
            FOR sign_ IN LIST(1,-1) {
                LOCAL sample IS test.
                IF sign_ < 0 { SET sample TO minus. }
                IF sample["err"]:MAG < bestError {
                    SET bestError TO sample["err"]:MAG.
                    SET ctx["single"] TO sample.
                    SET sample["offset"] TO offset+sign_*h*axis.
                }
            }
        } ELSE { cols:ADD(test["err"]-row["err"]). }
    }
    LOCAL rhs IS -row["err"].
    IF polish {
        SET rhs TO V(14750-row["pe"],90-row["inc"],0).
        // Repeat the unperturbed aim after both samples. Remove the
        // per-probe drift from the columns and predict the fourth probe.
        LOCAL ref IS _mtProbe(ctx,offset).
        IF ref = 0 { RETURN V(0,0,0). }
        IF ref["status"] = "polar-encounter" { SET ctx["hit"] TO ref. RETURN V(0,0,0). }
        IF ref["inc"] < 0 { SET ctx["reason"] TO "lost-minmus". RETURN V(0,0,0). }
        LOCAL drift IS V(ref["pe"]-row["pe"],ref["inc"]-row["inc"],0)/3.
        SET cols[0] TO cols[0]-drift.
        SET cols[1] TO cols[1]-2*drift.
        SET rhs TO rhs-4*drift.
        cols:ADD(V(0,0,1)).
    }
    LOCAL a IS cols[0]. LOCAL b IS cols[1]. LOCAL c IS cols[2].
    // Eliminate the best resolved (transverse) directions first.
    // The along-track response can be much smaller than either one.
    IF NOT (ABS(VDOT(a,VCRS(b,c))) > 1e-9*a:MAG*b:MAG*c:MAG) { SET ctx["reason"] TO "singular-response". RETURN V(0,0,0). }
    IF a:MAG < 1e-10 { SET ctx["reason"] TO "singular-response". RETURN V(0,0,0). }
    LOCAL bPerp IS VXCL(a,b).
    IF bPerp:MAG <= MAX(1e-10,1e-9*b:MAG) { SET ctx["reason"] TO "singular-response". RETURN V(0,0,0). }
    LOCAL cPerp IS VXCL(bPerp,VXCL(a,c)).
    IF cPerp:MAG <= MAX(1e-10,1e-9*c:MAG) { SET ctx["reason"] TO "singular-response". RETURN V(0,0,0). }
    LOCAL dz IS VDOT(cPerp,rhs)/cPerp:MAG^2.
    LOCAL dy IS VDOT(bPerp,rhs-dz*c)/bPerp:MAG^2.
    LOCAL dx IS VDOT(a,rhs-dz*c-dy*b)/a:MAG^2.
    LOCAL stepVec IS h*(dx*axes[0]+dy*axes[1]+dz*axes[2]).
    IF NOT (stepVec:MAG > 0.00001 AND stepVec:MAG < 1e8) { SET ctx["reason"] TO "stalled". RETURN V(0,0,0). }
    RETURN MIN(200000,stepVec:MAG)*stepVec:NORMALIZED.
}

LOCAL FUNCTION _mtError {
    PARAMETER row, polish.
    IF NOT polish { RETURN row["err"]:MAG. }
    IF row["inc"] < 0 { RETURN 1e30. }
    RETURN MAX(ABS(row["pe"]-14750)/250,ABS(row["inc"]-90)/0.5).
}

// Solve the coarse aim against one fixed parking state. In flight the
// predicted departure position can move hundreds of metres between nodes.
LOCAL FUNCTION _mtSeed {
    PARAMETER ctx, offset, axes, report.
    LOCAL row IS _mtProbe(ctx,offset).
    IF row = 0 { RETURN offset. }
    LOCAL steps IS 0.
    LOCAL history IS "".
    LOCAL reduced IS 0.
    LOCAL singles IS 0.
    UNTIL steps >= 7 OR row["err"]:MAG < 0.02 {
        LOCAL h IS MIN(15000,MAX(1000,500*row["err"]:MAG)).
        LOCAL change IS _mtStep(ctx,offset,row,axes,FALSE,h).
        IF change:MAG = 0 { BREAK. }
        LOCAL improved IS FALSE.
        SET history TO history+" "+ROUND(row["err"]:MAG,3).
        FOR fraction IN LIST(1,0.5,0.25,0.125) {
            LOCAL trial IS _mtProbe(ctx,offset+fraction*change).
            IF trial <> 0 AND trial["err"]:MAG < row["err"]:MAG {
                SET offset TO offset+fraction*change.
                SET row TO trial.
                IF fraction < 1 { SET reduced TO reduced+1. }
                SET improved TO TRUE.
                BREAK.
            }
        }
        IF NOT improved {
            IF ctx["single"] = 0 { BREAK. }
            SET row TO ctx["single"].
            SET offset TO row["offset"].
            SET singles TO singles+1.
        }
        SET steps TO steps+1.
    }
    diagnosticArchiveLine(report,"STATS muntrace model steps="+steps+" munPe="+row["munPe"]+" exitError="+row["err"]:MAG
        +" sideM="+ROUND(VDOT(offset,axes[0]))+" crossM="+ROUND(VDOT(offset,axes[1]))
        +" alongM="+ROUND(VDOT(offset,axes[2]))+" reduced="+reduced+" singles="+singles+" errors="+history).
    RETURN offset.
}

LOCAL FUNCTION _mtSolve {
    PARAMETER ctx, report.
    LOCAL mu IS ctx["center"]:MU.
    LOCAL first IS solarTransferLeg(ctx["start"],ctx["meet"],ctx["dt"],mu).
    LOCAL second IS solarTransferLeg(ctx["meet"],ctx["finish"],
        ctx["arrival"]-ctx["depart"]-ctx["dt"],mu).
    IF first = 0 OR second = 0 { RETURN "invalid-dates". }
    LOCAL incoming IS first["arrival"].
    LOCAL trial IS _viaMatch(incoming,second["departure"],ctx["via"],25000).
    IF trial = 0 OR NOT trial["fits"] { RETURN "seed-no-longer-fits". }
    LOCAL side IS -VXCL(incoming,second["departure"]).
    IF side:MAG < 0.001 { RETURN "degenerate-turn". }
    SET side TO side:NORMALIZED.
    LOCAL axes IS LIST(side,VCRS(incoming,side):NORMALIZED,incoming:NORMALIZED).
    LOCAL rp IS ctx["via"]:RADIUS+trial["pe"].
    LOCAL offset IS side*rp*SQRT(1+2*ctx["via"]:MU/(rp*incoming:MAG^2)).
    SET ctx["model"] TO TRUE.
    SET offset TO _mtSeed(ctx,offset,axes,report).
    SET ctx["model"] TO FALSE.
    SET ctx["reason"] TO "context-or-deadline".
    LOCAL polish IS FALSE.
    LOCAL retry IS FALSE.
    LOCAL row IS _mtProbe(ctx,offset).
    IF row = 0 { RETURN ctx["reason"]. }
    FOR i IN RANGE(0,10) {
        LOCAL line IS "STATS muntrace step="+i+" status="+row["status"]+" departureDv="+row["dv"]
            +" munPe="+row["munPe"]+" minmusPe="+row["pe"]+" inc="+row["inc"].
        IF row["status"] = "polar-encounter" {
            LOCAL stamp IS row["stamp"].
            diagnosticArchiveLine(report,line+" captureDv="+row["capture"]+" totalDv="+(row["capture"]+row["dv"])
                +" radial="+stamp[1]+" normal="+stamp[2]+" prograde="+stamp[3]
                +" stageDv="+STAGE:DELTAV:VACUUM+" available="+SHIP:DELTAV:VACUUM).
            SET ctx["solution"] TO row.
            RETURN "polar-encounter".
        }
        // Once the actual encounter is close, optimize its measured Pe and
        // inclination. Only assistEvaluate can declare the route successful.
        IF row["err"]:MAG < 0.05 AND row["inc"] >= 0 AND ABS(row["pe"]-14750) < 20000
                AND ABS(row["inc"]-90) < 15 { SET polish TO TRUE. }
        // Resolve the coarse response above inter-probe drift. Use smaller
        // differences once near the requested exit velocity and at Minmus.
        LOCAL h IS 2500.
        IF row["err"]:MAG < 10 { SET h TO 500. }
        IF polish { SET h TO 25. }
        IF retry { SET h TO 3*h. }
        diagnosticArchiveLine(report,line+" exitError="+row["err"]:MAG+" polish="+polish+" probes="+ctx["count"]
            +" sampleM="+h+" retry="+retry).
        IF i = 9 { BREAK. }
        LOCAL change IS _mtStep(ctx,offset,row,axes,polish,h).
        IF ctx["hit"] <> 0 {
            SET row TO ctx["hit"].
        } ELSE {
            IF change:MAG = 0 { RETURN ctx["reason"]. }
            LOCAL score IS _mtError(row,polish).
            LOCAL accepted IS FALSE.
            LOCAL scores IS "".
            FOR fraction IN LIST(1,0.5,0.25,0.125) {
                LOCAL candidate IS offset+fraction*change.
                LOCAL trialRow IS _mtProbe(ctx,candidate).
                IF trialRow = 0 { RETURN ctx["reason"]. }
                IF trialRow["status"] = "polar-encounter" OR _mtError(trialRow,polish) < score {
                    SET offset TO candidate.
                    SET row TO trialRow.
                    SET accepted TO TRUE.
                    BREAK.
                }
                SET scores TO scores+" "+ROUND(_mtError(trialRow,polish),5).
                SET ctx["backtracks"] TO ctx["backtracks"]+1.
            }
            IF NOT accepted {
                diagnosticArchiveLine(report,"STATS muntrace rejected score="+score+" trials="+scores).
                IF retry OR ctx["count"] > 33 OR i >= 8 { RETURN "no-improving-step". }
            }
            SET retry TO NOT accepted.
        }
    }
    RETURN "iteration-limit".
}

GLOBAL FUNCTION munTrace {
    PARAMETER ctx, depart, meetUt, arrival.
    SET ctx["solution"] TO 0.
    SET ctx["reason"] TO "archive-unavailable".
    LOCAL report IS diagnosticArchiveOpen("muntrace").
    IF NOT report["READY"] { RETURN. }
    SET ctx["mission"] TO stateGet("mission_id","").
    SET ctx["depart"] TO depart.
    SET ctx["arrival"] TO arrival.
    SET ctx["dt"] TO meetUt-depart.
    SET ctx["count"] TO 0.
    SET ctx["hit"] TO 0.
    SET ctx["maxShift"] TO 0.
    SET ctx["rawShift"] TO 0.
    SET ctx["meetUt"] TO meetUt.
    SET ctx["minLag"] TO 1e30.
    SET ctx["maxLag"] TO 0.
    SET ctx["backtracks"] TO 0.
    SET ctx["maxInitial"] TO 0.
    SET ctx["maxFinal"] TO -1.
    SET ctx["maxAttempts"] TO 0.
    SET ctx["maxDrift"] TO 0.
    SET ctx["maxSettled"] TO -1.
    SET ctx["reason"] TO "context-or-deadline".
    SET ctx["wallEnd"] TO KUNIVERSE:REALTIME+120.
    SET ctx["deadline"] TO MIN(TIME:SECONDS+90,depart-300).
    SET ctx["route"] TO LIST(LEXICON("BODY","Mun","MIN_PE",25000),
        LEXICON("BODY","Minmus","MIN_PE",14500,"MAX_PE",15000,"AP",15000,"INC",90)).
    diagnosticArchiveLine(report,"STATS muntrace previewOnly=True departUt="+depart+" munUt="+meetUt+" arrivalUt="+arrival).
    IF NOT _mtActive(ctx) {
        diagnosticArchiveLine(report,"Trace stopped before the first probe. Check flight context and link.").
        diagnosticArchiveClose(report,"MUN TRACE"). RETURN.
    }
    WAIT 0.
    SET ctx["meet"] TO orbitalStateVectors(ctx["via"],meetUt,ctx["center"]).
    SET ctx["datum"] TO ctx["meet"]["p"]:NORMALIZED.
    SET ctx["start"] TO orbitalStateVectors(SHIP,depart,ctx["center"]).
    SET ctx["finish"] TO orbitalStateVectors(ctx["dest"],arrival,ctx["center"]).
    LOCAL outcome IS _mtSolve(ctx,report).
    SET ctx["reason"] TO outcome.
    IF ctx["minLag"] = 1e30 { SET ctx["minLag"] TO -1. }
    LOCAL nodeFree IS SHIP = ctx["ship"] AND SHIP = KUNIVERSE:ACTIVEVESSEL AND NOT HASNODE.
    IF NOT nodeFree { SET ctx["solution"] TO 0. PRINT "Inspect the flight plan before resuming. Do not execute a test node.". }
    diagnosticArchiveLine(report,"STATS muntrace result="+outcome+" probes="+ctx["count"]+" nodeFree="+nodeFree
        +" noBurn=True impulsiveOnly=True maxInitialWriteError="+ctx["maxInitial"]+" maxFinalWriteError="+ctx["maxFinal"]
        +" maxAttempts="+ctx["maxAttempts"]+" maxTickDrift="+ctx["maxDrift"]+" maxSettledError="+ctx["maxSettled"]
        +" rawShiftM="+ctx["rawShift"]+" maxDepartureShiftM="+ctx["maxShift"]+" backtracks="+ctx["backtracks"]
        +" minLag="+ctx["minLag"]+" maxLag="+ctx["maxLag"]).
    diagnosticArchiveClose(report,"MUN TRACE").
}

// Rebuild a *new* executable node from the approved aim in the current
// frame. Node components survive raw frame rotation. Compare the settled
// readback against the independent Lambert vector in that same frame,
// using the flight tolerance, then price KSP's patches.
GLOBAL FUNCTION munFlightNode {
    PARAMETER ctx.
    WAIT 0.
    IF NOT _mtActive(ctx) OR ctx["solution"] = 0 { RETURN 0. }
    LOCAL center IS ctx["center"].
    LOCAL live IS orbitalStateVectors(SHIP,ctx["depart"],center).
    LOCAL aim IS orbitalStateVectors(ctx["via"],ctx["meetUt"],center).
    LOCAL datum IS aim["p"]:NORMALIZED.
    IF NOT (VDOT(ctx["datum"],datum) > 0.99) { RETURN 0. }
    SET aim["p"] TO aim["p"]+previewReframe(ctx["solution"]["offset"],ctx["datum"],datum).
    LOCAL leg IS solarTransferLeg(live,aim,ctx["dt"],center:MU).
    IF leg = 0 OR NOT _mtActive(ctx) { RETURN 0. }
    LOCAL stamp IS ctx["solution"]["stamp"].
    LOCAL nd IS NODE(stamp[0],stamp[1],stamp[2],stamp[3]).
    ADD nd. WAIT 0.02.
    IF NOT rendezvousOwned(ctx["ship"],nd,stamp) { RETURN 0. }
    LOCAL axis IS (POSITIONAT(ctx["via"],ctx["meetUt"])-center:POSITION):NORMALIZED.
    LOCAL requested IS leg["departure"].
    IF NOT (VDOT(datum,axis) > 0.99 AND requested:MAG > 0 AND requested:MAG <= 1100) {
        rendezvousRelease(ctx["ship"],nd,stamp). RETURN 0.
    }
    LOCAL error IS (nd:DELTAV-previewReframe(requested,datum,axis)):MAG.
    IF NOT (error <= MAX(0.001,requested:MAG*0.00001)) {
        mLogWarn("Mun flight node readback error="+error+" m/s.").
        rendezvousRelease(ctx["ship"],nd,stamp). RETURN 0.
    }
    LOCAL result IS assistEvaluate(nd,ctx["route"],LIST(ctx["via"],ctx["dest"]),0).
    IF NOT rendezvousOwned(ctx["ship"],nd,stamp) { RETURN 0. }
    IF result["OK"] AND ABS(result["LEGS"][0]["PE_UT"]-ctx["meetUt"]) < 12000
            AND ABS(result["LEGS"][1]["PE_UT"]-ctx["arrival"]) < 12000
            AND nd:ORBIT:NEXTPATCH:BODY = ctx["via"]
            AND nd:ORBIT:NEXTPATCH:NEXTPATCH:BODY = center
            AND nd:ORBIT:NEXTPATCH:NEXTPATCH:NEXTPATCH:BODY = ctx["dest"]
            AND nd:ORBIT:NEXTPATCH:NEXTPATCH:NEXTPATCH:ECCENTRICITY > 1
            AND rendezvousOwned(ctx["ship"],nd,stamp) AND sampleControlsIdle()
            AND HOMECONNECTION:ISCONNECTED AND TIME:SECONDS < ctx["deadline"] {
        SET ctx["flight"] TO result.
        RETURN nd.
    }
    rendezvousRelease(ctx["ship"],nd,stamp).
    RETURN 0.
}

// Finite thrust and propagation can lose the distant Minmus patch. Require
// the real unpowered Mun passage and bound the velocity error at SOI exit.
// BPLANE independently solves and admits any correction after the flyby.
GLOBAL FUNCTION munExitCheck {
    PARAMETER plan, first, startUt.
    IF NOT (first:BODY:NAME = "Kerbin" AND first:PERIAPSIS > first:BODY:ATM:HEIGHT
            AND first:HASNEXTPATCH AND first:NEXTPATCH:BODY:NAME = "Mun"
            AND TIME:SECONDS+first:NEXTPATCHETA > startUt) { RETURN FALSE. }
    LOCAL fly IS first:NEXTPATCH.
    LOCAL peUt IS arrivalPatchPeUt(fly,TIME:SECONDS+first:NEXTPATCHETA).
    IF NOT (peUt > startUt AND ABS(peUt-plan["viaUt"]) < 12000
            AND fly:ECCENTRICITY > 1 AND fly:PERIAPSIS >= 25000
            AND fly:HASNEXTPATCH AND fly:NEXTPATCH:BODY = first:BODY
            AND fly:NEXTPATCH:PERIAPSIS > first:BODY:ATM:HEIGHT) { RETURN FALSE. }
    LOCAL exitUt IS TIME:SECONDS+fly:NEXTPATCHETA.
    IF NOT (exitUt > peUt AND plan["arrival"] > exitUt+3600) { RETURN FALSE. }
    LOCAL dest IS BODY("Minmus").
    LOCAL ctx IS LEXICON("via",fly:BODY,"center",first:BODY,"dest",dest,
        "finish",orbitalStateVectors(dest,plan["arrival"],first:BODY)).
    LOCAL start IS _mtExit(ctx,fly,exitUt).
    LOCAL row IS LEXICON().
    IF start = 0 OR _mtOnward(ctx,start,plan["arrival"]-exitUt,row) <> "refine" { RETURN FALSE. }
    LOCAL gap IS row["err"]:MAG.
    mLog("STATS mun-xing munPe="+fly:PERIAPSIS+" exitGapDv="+gap+" exitUt="+exitUt).
    RETURN gap >= 0 AND gap <= MIN(ASSIST_DV_CAP,ASSIST_RESERVE_DV).
}
