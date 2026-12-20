// Optional sample-carrier refinement. Compare the natural flyby with
// rotations of its B vector at the SAME science periapsis.
@LAZYGLOBAL OFF.
GLOBAL FLYBY_HAS_AIM IS TRUE.

LOCAL FUNCTION _aimValid {
    PARAMETER ctx.
    RETURN NOT ABORT AND NOT phaseShouldYield AND WARP = 0 AND SHIP:BODY = SUN
        AND SHIP:THRUST <= 0.001 AND SHIP:CONTROL:MAINTHROTTLE <= 0
        AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0 AND TIME:SECONDS < ctx["deadline"]
        AND rendezvousOwned(ctx["ship"],ctx["node"],ctx["stamp"]).
}

LOCAL FUNCTION _aimMeasure {
    PARAMETER ctx, axes.
    IF NOT _aimValid(ctx) { RETURN 0. }
    LOCAL nd IS ctx["node"].
    SET nd:PROGRADE TO axes[0].
    SET nd:RADIALOUT TO axes[1].
    SET nd:NORMAL TO axes[2].
    SET ctx["stamp"] TO rendezvousStamp(nd).
    WAIT 0.04.
    IF NOT _aimValid(ctx) OR NOT nd:ORBIT:HASNEXTPATCH
            OR nd:ORBIT:NEXTPATCH:BODY <> ctx["target"] { RETURN 0. }
    RETURN measureArrival(nd,ctx["target"]).
}

// Measure the local response once. Re-evaluate every correction on the
// native conic, including a second iteration for nonlinear residuals.
LOCAL FUNCTION _aimResponse {
    PARAMETER ctx, base.
    LOCAL rowT IS LIST().
    LOCAL rowR IS LIST().
    FOR index IN LIST(0,1,2) {
        LOCAL axes IS LIST(0,0,0).
        SET axes[index] TO 0.05.
        LOCAL probe IS _aimMeasure(ctx,axes).
        IF probe = 0 { RETURN FALSE. }
        rowT:ADD((probe["bt"]-base["bt"])/0.05).
        rowR:ADD((probe["br"]-base["br"])/0.05).
    }
    SET ctx["rowT"] TO rowT.
    SET ctx["rowR"] TO rowR.
    RETURN TRUE.
}

LOCAL FUNCTION _aimSide {
    PARAMETER ctx, base, angle.
    LOCAL rp IS ctx["target"]:RADIUS+ctx["pe"].
    LOCAL ratio IS SQRT(rp^2+2*ctx["target"]:MU*rp/base["vinf2"])/base["bMag"].
    LOCAL bt IS ratio*(base["bt"]*COS(angle)-base["br"]*SIN(angle)).
    LOCAL br IS ratio*(base["bt"]*SIN(angle)+base["br"]*COS(angle)).
    LOCAL meas IS base.
    LOCAL axes IS LIST(0,0,0).
    LOCAL iter IS 0.
    UNTIL iter >= 4 {
        LOCAL step IS bplaneLeastSquares(ctx["rowT"],ctx["rowR"],meas["bt"]-bt,meas["br"]-br,1).
        IF step:LENGTH <> 3 { RETURN 0. }
        FOR index IN LIST(0,1,2) { SET axes[index] TO axes[index]+step[index]. }
        IF SQRT(axes[0]^2+axes[1]^2+axes[2]^2) > ctx["cap"] { RETURN 0. }
        SET meas TO _aimMeasure(ctx,axes).
        IF meas = 0 { RETURN 0. }
        IF ABS(meas["pe"]-ctx["pe"]) <= MIN(500,BPLANE_PE_TOL)
                AND ABS(meas["bt"]-bt) < 500 AND ABS(meas["br"]-br) < 500 { RETURN axes. }
        SET iter TO iter+1.
    }
    RETURN 0.
}

// Only sample the post-encounter solar arc. Keep the same departure
// horizon as SOLAR_RETURN and never extrapolate through another SOI.
LOCAL FUNCTION _aimReturn {
    PARAMETER ctx, home.
    LOCAL post IS ctx["node"]:ORBIT.
    IF NOT post:HASNEXTPATCH { RETURN 0. }
    LOCAL hit IS post:NEXTPATCH.
    IF hit:BODY <> ctx["target"] OR NOT hit:HASNEXTPATCH
            OR arrivalPatchPeUt(hit,TIME:SECONDS+post:NEXTPATCHETA) <= 0 { RETURN 0. }
    LOCAL out IS hit:NEXTPATCH.
    IF out:BODY <> SUN OR out:ECCENTRICITY >= 1 OR out:PERIAPSIS <= 0
            OR NOT (out:PERIOD > 0 AND out:PERIOD < 1e30) { RETURN 0. }
    LOCAL firstUt IS TIME:SECONDS+hit:NEXTPATCHETA+3600.
    LOCAL yr IS home:ORBIT:PERIOD.
    LOCAL lastUt IS firstUt+MIN(3*yr,MAX(2*yr,4*out:PERIOD)).
    IF out:HASNEXTPATCH { SET lastUt TO MIN(lastUt,TIME:SECONDS+out:NEXTPATCHETA-600). }
    IF NOT (lastUt > firstUt AND firstUt > ctx["node"]:TIME) { RETURN 0. }
    // Detect wrappers which did not follow the node through the SOI.
    LOCAL start IS orbitalStateVectors(SHIP,firstUt,SUN).
    IF start["p"]:MAG <= 0 OR ABS(2/start["p"]:MAG-start["v"]:MAG^2/SUN:MU
            -1/out:SEMIMAJORAXIS)*out:SEMIMAJORAXIS > 0.0001 { RETURN 0. }
    LOCAL priced IS solarDirectPreview(ctx,home,firstUt,lastUt).
    IF BODYEXISTS("Eve") AND _aimValid(ctx) AND TIME:SECONDS < ctx["deadline"]-60 {
        // Bound the extra work per side and leave the final minute for direct targeting.
        LOCAL previewCtx IS ctx:COPY.
        SET previewCtx["deadline"] TO MIN(ctx["deadline"]-60,TIME:SECONDS+25).
        LOCAL via IS solarAssistPreview(previewCtx,BODY("Eve"),home,firstUt,lastUt).
        mLog("STATS flyby-return advisory=Eve angle="+ctx["angle"]
            +" timedOut="+(TIME:SECONDS >= previewCtx["deadline"])
            +solarAssistRow(via,ctx["fuel"],priced)).
    }
    RETURN priced.
}

LOCAL FUNCTION _aimCompare {
    PARAMETER ctx, base, fuel, minimum.
    IF NOT _aimResponse(ctx,base) { RETURN 0. }
    LOCAL home IS BODY("Kerbin").
    SET ctx["fuel"] TO fuel.
    LOCAL natural IS 0.
    LOCAL best IS 0.
    FOR angle IN LIST(0,90,-90,180,45,-45,135,-135) {
        IF NOT _aimValid(ctx) { RETURN 0. }
        LOCAL axes IS _aimSide(ctx,base,angle).
        IF axes <> 0 AND _aimValid(ctx) {
            LOCAL dv IS ctx["node"]:DELTAV:MAG.
            IF angle = 0 OR dv > minimum {
                SET ctx["angle"] TO angle.
                LOCAL plan IS _aimReturn(ctx,home).
                IF plan <> 0 {
                    SET plan["score"] TO plan["cost"]+dv.
                    SET plan["axes"] TO axes.
                    SET plan["angle"] TO angle.
                    mLog("STATS flyby-return angle="+angle+" correctionDv="+ROUND(dv,3)
                        +" departUt="+ROUND(plan["depart"],0)+" departDv="+ROUND(plan["dv"],1)
                        +" homeUt="+ROUND(plan["depart"]+plan["duration"],0)
                        +" captureDv="+ROUND(plan["capture"],1)+" marginDv="
                        +ROUND(fuel-plan["cost"]-SAMPLE_RETURN_RESERVE,1)).
                    IF angle = 0 { SET natural TO plan. }
                    ELSE IF plan["cost"]+SAMPLE_RETURN_RESERVE <= fuel
                            AND (best = 0 OR plan["score"] < best["score"]) { SET best TO plan. }
                }
            }
        }
    }
    IF natural = 0 {
        mLog("STATS flyby-return skip reason=unpriced-natural-pass check conic patch limit and outgoing solar orbit").
        RETURN 0.
    }
    // Small differences are within the uncertainty of a coarse forecast.
    IF best = 0 OR NOT (natural["score"]-best["score"] >= 50) {
        mLog("STATS flyby-return skip reason=no-affordable-improvement").
        RETURN 0.
    }
    SET best["saving"] TO natural["score"]-best["score"].
    RETURN best.
}

LOCAL FUNCTION _aimHardware {
    IF sampleBox() = 0 OR NOT sampleCapsuleEquipped() { RETURN 0. }
    RETURN samplePropulsion(TRUE,BURN_PROTECT_TAG).
}

LOCAL FUNCTION _aimHold {
    mLogError("STATS flyby-return hold interrupted search or changed controls/node. Inspect before arrival replan.").
    yieldToPrompt().
    RETURN 0.
}

GLOBAL FUNCTION flybyReturnAim {
    PARAMETER targetBody, wantPe, cap, minimum.
    IF stateGet("flyby_aim_pending",FALSE) { RETURN _aimHold(). }
    IF FLYBY_RETURN_SEARCH <= 0 OR BPLANE_ARRIVAL_MODE <> "FLYBY" OR BPLANE_PE_ONLY = 0
            OR BPLANE_REQUIRE_PLANE <> 0 OR SHIP:BODY <> SUN OR targetBody:BODY <> SUN
            OR BURN_PROTECT_TAG = "" OR cap <= minimum { RETURN 0. }
    IF NOT sampleIdle() { RETURN _aimHold(). }
    LOCAL hardware IS _aimHardware().
    IF hardware = 0 {
        mLog("STATS flyby-return skip reason=no-verified-return-stage"). RETURN 0.
    }
    LOCAL hit IS _bplaneCoastEncounter(targetBody).
    IF hit = 0 OR NOT arrivalGoalPolicyOk(hit,targetBody,wantPe)
            OR hit["patch"]:PERIAPSIS < wantPe-BPLANE_PE_TOL { RETURN 0. }
    LOCAL craftRef IS SHIP.
    // Far out, a complete change of flyby side can be below the burn floor.
    // Re-evaluate from the live orbit closer in. Never postpone an impact repair.
    LOCAL wake IS hit["entryUt"]-86400.
    IF wake > TIME:SECONDS+60 {
        LOCAL alarmId IS kacEnsureAlarm("Flyby return: "+targetBody:NAME,wake,"Compare return paths before flyby.").
        mLog("STATS flyby-return wakeUt="+wake+" alarm="+alarmId+" automaticResume=True").
        LOCAL refFlow IS enterSolarCoast("Flyby return",TRUE,TRUE,wake).
        waitUntilOrSOI(targetBody,wake,10,alarmId,refFlow).
        IF alarmId <> "" { DELETEALARM(alarmId). }
        SET WARP TO 0.
        WAIT UNTIL KUNIVERSE:TIMEWARP:ISSETTLED.
    }
    IF NOT sampleIdle() OR phaseShouldYield OR SHIP <> craftRef OR SHIP:BODY <> SUN
            OR TIME:SECONDS < wake-60 { RETURN _aimHold(). }
    SET hit TO _bplaneCoastEncounter(targetBody).
    SET hardware TO _aimHardware().
    IF hardware = 0 OR hit = 0 OR hit["entryUt"] < TIME:SECONDS+3600
            OR hit["patch"]:PERIAPSIS < wantPe-BPLANE_PE_TOL { RETURN 0. }
    SET cap TO MIN(cap,STAGE:DELTAV:VACUUM-1).
    IF cap <= minimum {
        mLog("STATS flyby-return skip reason=stage-budget cap="+cap).
        RETURN 0.
    }
    mLog("STATS flyby-return begin returnStageDv="+ROUND(hardware["fuel"],1)
        +" reserveDv="+SAMPLE_RETURN_RESERVE+" keep active at 1x").
    IF NOT sampleIdle() OR SHIP <> craftRef { RETURN _aimHold(). }
    stateSet("flyby_aim_pending",TRUE).
    IF NOT sampleIdle() OR SHIP <> craftRef { RETURN _aimHold(). }
    LOCAL nd IS _bplaneCreateCorrectionNode(targetBody,TRUE,cap,600).
    IF nd = 0 {
        IF NOT HASNODE { stateRemove("flyby_aim_pending"). }
        RETURN _aimHold().
    }
    LOCAL ctx IS LEXICON("ship",craftRef,"target",targetBody,"node",nd,"stamp",rendezvousStamp(nd),
        "pe",wantPe,"cap",cap,"deadline",MIN(TIME:SECONDS+600,nd:TIME-300)).
    WAIT 0.04.
    LOCAL best IS 0.
    IF _aimValid(ctx) {
        LOCAL base IS measureArrival(nd,targetBody).
        IF base <> 0 { SET best TO _aimCompare(ctx,base,hardware["fuel"],minimum). }
    }
    IF TIME:SECONDS >= ctx["deadline"] { mLog("STATS flyby-return skip reason=search-deadline"). }
    IF best <> 0 AND _aimValid(ctx) {
        LOCAL check IS _aimMeasure(ctx,best["axes"]).
        LOCAL live IS _aimHardware().
        IF check <> 0 AND ABS(check["pe"]-wantPe) <= BPLANE_PE_TOL AND live <> 0
                AND live["capsule"] = hardware["capsule"] AND live["release"] = hardware["release"]
                AND best["cost"]+SAMPLE_RETURN_RESERVE <= live["fuel"] AND _aimValid(ctx)
                AND nd:DELTAV:MAG > minimum AND nd:DELTAV:MAG <= MIN(cap,STAGE:DELTAV:VACUUM-1) {
            mLogSummary("STATS flyby-return selected angle="+best["angle"]+" estimatedSavingDv="
                +ROUND(best["saving"],1)+" returnDv="+ROUND(best["cost"],1)
                +" homeUt="+ROUND(best["depart"]+best["duration"],0)+" correctionDv="+ROUND(nd:DELTAV:MAG,3)+" predictedPe="+ROUND(check["pe"],0)).
            IF NOT _aimValid(ctx) { RETURN _aimHold(). }
            stateRemove("flyby_aim_pending").
            IF NOT _aimValid(ctx) { RETURN _aimHold(). }
            RETURN nd.
        }
    }
    IF NOT rendezvousRelease(craftRef,nd,ctx["stamp"]) OR NOT sampleIdle() { RETURN _aimHold(). }
    stateRemove("flyby_aim_pending").
    mLog("STATS flyby-return fallback to ordinary periapsis refinement.").
    RETURN 0.
}
