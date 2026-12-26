// Archive-only XING experiment. Check an ideal flyby against KSP's finite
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
    IF start = 0 { RETURN "invalid-mun-frame". }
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
    // Minimize the difference between the free exit velocity and the
    // Lambert velocity needed to reach a polar offset near Minmus.
    LOCAL finish IS orbitalStateVectors(dest,ctx["arrival"],ctx["center"]).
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

LOCAL FUNCTION _mtProbe {
    PARAMETER ctx, offset.
    IF ctx["count"] >= 37 { SET ctx["reason"] TO "probe-limit". RETURN 0. }
    // Start all samples with a fresh instruction budget so that the
    // position read and the node write are a repeatable number of ticks apart.
    WAIT 0.
    IF NOT _mtActive(ctx) { RETURN 0. }
    LOCAL readUt IS TIME:SECONDS.
    LOCAL aim IS LEXICON("p",ctx["meet"]["p"]+offset,"v",ctx["meet"]["v"]).
    // Keep the dates and moon aim fixed, but match the parking orbit KSP
    // will use for THIS node. Even a small phase change corrupts derivatives.
    LOCAL live IS orbitalStateVectors(SHIP,ctx["depart"],ctx["center"]).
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
        } ELSE { cols:ADD(test["err"]-row["err"]). }
    }
    LOCAL rhs IS -row["err"].
    IF polish {
        SET rhs TO V(14750-row["pe"],90-row["inc"],0).
        cols:ADD(V(0,0,1)).
    }
    LOCAL a IS cols[0]. LOCAL b IS cols[1]. LOCAL c IS cols[2].
    LOCAL det IS VDOT(a,VCRS(b,c)).
    IF NOT (ABS(det) > 1e-9*a:MAG*b:MAG*c:MAG) { SET ctx["reason"] TO "singular-response". RETURN V(0,0,0). }
    LOCAL stepVec IS h/det*(VDOT(rhs,VCRS(b,c))*axes[0]+VDOT(rhs,VCRS(c,a))*axes[1]+VDOT(rhs,VCRS(a,b))*axes[2]).
    IF NOT (stepVec:MAG > 0.00001 AND stepVec:MAG < 1e8) { SET ctx["reason"] TO "stalled". RETURN V(0,0,0). }
    RETURN MIN(200000,stepVec:MAG)*stepVec:NORMALIZED.
}

LOCAL FUNCTION _mtError {
    PARAMETER row, polish.
    IF NOT polish { RETURN row["err"]:MAG. }
    IF row["inc"] < 0 { RETURN 1e30. }
    RETURN MAX(ABS(row["pe"]-14750)/250,ABS(row["inc"]-90)/0.5).
}

LOCAL FUNCTION _mtSolve {
    PARAMETER ctx, report.
    LOCAL mu IS ctx["center"]:MU.
    LOCAL first IS solarTransferLeg(ctx["start"],ctx["meet"],ctx["dt"],mu).
    LOCAL second IS solarTransferLeg(ctx["meet"],orbitalStateVectors(ctx["dest"],ctx["arrival"],ctx["center"]),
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
    LOCAL report IS diagnosticArchiveOpen("muntrace").
    IF NOT report["READY"] { RETURN. }
    SET ctx["mission"] TO stateGet("mission_id","").
    SET ctx["depart"] TO depart.
    SET ctx["arrival"] TO arrival.
    SET ctx["dt"] TO meetUt-depart.
    SET ctx["count"] TO 0.
    SET ctx["hit"] TO 0.
    SET ctx["maxShift"] TO 0.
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
    SET ctx["start"] TO orbitalStateVectors(SHIP,depart,ctx["center"]).
    SET ctx["meet"] TO orbitalStateVectors(ctx["via"],meetUt,ctx["center"]).
    LOCAL outcome IS _mtSolve(ctx,report).
    IF ctx["minLag"] = 1e30 { SET ctx["minLag"] TO -1. }
    LOCAL nodeFree IS SHIP = ctx["ship"] AND SHIP = KUNIVERSE:ACTIVEVESSEL AND NOT HASNODE.
    IF NOT nodeFree { PRINT "Inspect the flight plan before resuming. Do not execute a test node.". }
    diagnosticArchiveLine(report,"STATS muntrace result="+outcome+" probes="+ctx["count"]+" nodeFree="+nodeFree
        +" noBurn=True impulsiveOnly=True maxInitialWriteError="+ctx["maxInitial"]+" maxFinalWriteError="+ctx["maxFinal"]
        +" maxAttempts="+ctx["maxAttempts"]+" maxTickDrift="+ctx["maxDrift"]+" maxSettledError="+ctx["maxSettled"]
        +" maxDepartureShiftM="+ctx["maxShift"]+" backtracks="+ctx["backtracks"]
        +" minLag="+ctx["minLag"]+" maxLag="+ctx["maxLag"]).
    diagnosticArchiveClose(report,"MUN TRACE").
}
