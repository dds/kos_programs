// Optional 4A1 direct-return ranking. Only use the surviving Onion stack,
// before assist or separation. No staging, no out-of-corridor targeting.
@LAZYGLOBAL OFF.

LOCAL FUNCTION _ctEligible {
    PARAMETER phaseKey.
    LOCAL plan IS stateGet("sample_plan",LEXICON()).
    RETURN stateGet("vehicle","") = "4A1" AND stateGet("mission_id","") = "kerbin_return"
        AND stateGet("phase","") = phaseKey AND NOT phaseShouldYield
        AND plan:HASKEY("releaseAlt") AND plan["releaseAlt"] = 50500
        AND plan:HASKEY("firstPass") AND plan:HASKEY("mission") AND plan:HASKEY("launch")
        AND plan:HASKEY("core") AND plan:HASKEY("capsule")
        AND plan["firstPass"] AND plan["mission"] = "kerbin_return"
        AND plan["launch"] = stateGetNum("launch_time",0) AND plan["launch"] > 0
        AND plan["core"] = CORE:PART:UID AND plan["capsule"] = SHIP:ROOTPART:UID
        AND NOT stateGet("sample_capsule_attempt",FALSE)
        AND NOT stateGet("aerobrake_ap_pass_used",FALSE) AND NOT stateGet("aerobrake_ap_active",FALSE)
        AND STAGE:NUMBER = 2 AND BURN_STAGE_LIMIT = 2 AND AEROBRAKE_AP_BURN > 0
        AND AEROBRAKE_AP_STAGE_TAGS:LENGTH = 0 AND CAPSULE_KSC_DV > 0
        AND MCC_AEROBRAKE_SAFE_PE_MIN = 45500 AND MCC_AEROBRAKE_SAFE_PE_MAX = 46500.
}

LOCAL FUNCTION _ctMiss {
    PARAMETER la,lo.
    LOCAL dotPad IS SIN(la)*SIN(-0.0972)+COS(la)*COS(-0.0972)*COS(lo+74.5577).
    RETURN 600*CONSTANT:PI/180*ARCCOS(MAX(-1,MIN(1,dotPad))).
}

// Ground distance from the *unpowered* 70 km intercept, including the
// vacuum assist. 875 and 1068-1077 m/s flown -> 351 and 521-528 km to
// release. Two measured capsule coasts add ~250 km. For weaker braking
// use a broad bracket for departure timing only. No separate trim there.
LOCAL FUNCTION _ctFootprint {
    PARAMETER world,la,lo,course,braking.
    LOCAL nominal IS 601+175*MAX(0,MIN(1,(braking-875)/193)).
    LOCAL spread IS 130.
    IF braking < 825 { SET nominal TO 600. SET spread TO 350. }
    LOCAL row IS LEXICON("water",TRUE,"assist",braking,"km",nominal).
    FOR delta IN LIST(-spread,0,spread) {
        LOCAL arc IS (nominal+delta)*180/(600*CONSTANT:PI).
        LOCAL phi IS ARCSIN(MAX(-1,MIN(1,SIN(la)*COS(arc)+COS(la)*SIN(arc)*COS(course)))).
        LOCAL lon IS lo+ARCTAN2(SIN(course)*SIN(arc)*COS(la),COS(arc)-SIN(la)*SIN(phi)).
        SET lon TO ARCTAN2(SIN(lon),COS(lon)).
        LOCAL miss IS _ctMiss(phi,lon).
        IF delta = 0 {
            SET row["miss"] TO miss. SET row["lat"] TO phi. SET row["lng"] TO lon.
        } ELSE IF delta < 0 { SET row["short"] TO miss. }
        ELSE { SET row["long"] TO miss. }
        // LATLNG alone would sample the moon during ESCAPE.
        IF row["water"] AND NOT (world:GEOPOSITIONLATLNG(phi,lon):TERRAINHEIGHT < -10) {
            SET row["water"] TO FALSE.
        }
    }
    RETURN row.
}

// Analytical inbound crossing works on the parent patch even before SOI.
LOCAL FUNCTION _ctTrack {
    PARAMETER patch,startEta,braking.
    LOCAL world IS patch:BODY.
    LOCAL ecc IS patch:ECCENTRICITY.
    LOCAL peEta IS patch:ETA:PERIAPSIS.
    IF world:NAME <> "Kerbin" OR patch:HASNEXTPATCH OR NOT (ecc > 0 AND ecc < 1
            AND world:ROTATIONPERIOD > 0 AND startEta >= 0
            AND ABS(patch:PERIAPSIS-46000) <= 500 AND peEta > startEta AND peEta < 1e8
            AND braking >= 0 AND braking < 1e6) { RETURN 0. }
    LOCAL radiusAtm IS world:RADIUS+world:ATM:HEIGHT.
    LOCAL p IS (world:RADIUS+patch:PERIAPSIS)*(1+ecc).
    LOCAL c IS (p/radiusAtm-1)/ecc.
    IF ABS(c) >= 1 { RETURN 0. }
    LOCAL dt IS peEta-conicTimeFromPe(ecc,p,world:MU,c,SQRT(1-c^2)).
    IF dt < startEta+600 { RETURN 0. }
    LOCAL u IS patch:ARGUMENTOFPERIAPSIS-ARCCOS(c).
    LOCAL inc IS patch:INCLINATION.
    LOCAL la IS ARCSIN(MAX(-1,MIN(1,SIN(inc)*SIN(u)))).
    IF ABS(la) > 89.5 { RETURN 0. }
    LOCAL lo IS patch:LAN+ARCTAN2(COS(inc)*SIN(u),COS(u))
        -world:ROTATIONANGLE-360*dt/world:ROTATIONPERIOD.
    LOCAL scale IS SQRT(world:MU*p)/radiusAtm/COS(la).
    LOCAL vEast IS scale*COS(inc)-2*CONSTANT:PI*radiusAtm*COS(la)/world:ROTATIONPERIOD.
    LOCAL vNorth IS scale*SIN(inc)*COS(u).
    LOCAL row IS _ctFootprint(world,la,lo,ARCTAN2(vEast,vNorth),braking).
    SET row["entry"] TO TIME:SECONDS+dt.
    RETURN row.
}

LOCAL FUNCTION _ctRobust {
    PARAMETER base,row.
    // No benefit for moving closer only under the nominal release model.
    RETURN MIN(base["miss"]-row["miss"],MIN(base["short"]-row["short"],base["long"]-row["long"])).
}

LOCAL FUNCTION _ctGain {
    PARAMETER base,row.
    LOCAL gain IS _ctRobust(base,row).
    // Prefer three wet samples on a distant miss, within 100 km of a tie.
    IF MIN(base["miss"],row["miss"]) > 250 AND row["water"] <> base["water"] {
        IF row["water"] { RETURN gain+100. }
        RETURN gain-100.
    }
    RETURN gain.
}

LOCAL FUNCTION _ctReport {
    PARAMETER label,row,dv.
    mLog("STATS capsule-target "+label+" missKm="+ROUND(row["miss"],1)
        +" shortKm="+ROUND(row["short"],1)+" longKm="+ROUND(row["long"],1)
        +" lat="+ROUND(row["lat"],3)+" lng="+ROUND(row["lng"],3)
        +" waterSamples="+row["water"]+" assistEstimate="+ROUND(row["assist"])+" dv="+ROUND(dv,2)).
}

LOCAL FUNCTION _ctContext {
    PARAMETER nd,phaseKey.
    RETURN LEXICON("craft",SHIP,"node",nd,"stamp",rendezvousStamp(nd),"phase",phaseKey,
        "launch",stateGetNum("launch_time",0),"end",TIME:SECONDS+24,"trials",0).
}

LOCAL FUNCTION _ctLive {
    PARAMETER ctx.
    RETURN rendezvousOwned(ctx["craft"],ctx["node"],ctx["stamp"]) AND sampleControlsIdle()
        AND ctx["launch"] = stateGetNum("launch_time",0) AND _ctEligible(ctx["phase"]).
}

LOCAL FUNCTION _ctWrite {
    PARAMETER ctx,stamp.
    IF NOT _ctLive(ctx) { RETURN FALSE. }
    LOCAL nd IS ctx["node"].
    IF nd:TIME <> stamp[0] { SET nd:TIME TO stamp[0]. }
    SET nd:RADIALOUT TO stamp[1]. SET nd:NORMAL TO stamp[2]. SET nd:PROGRADE TO stamp[3].
    SET ctx["stamp"] TO stamp.
    WAIT 0.08.
    RETURN _ctLive(ctx).
}

LOCAL FUNCTION _ctPatch {
    PARAMETER ctx.
    LOCAL patch IS ctx["node"]:ORBIT.
    IF ctx["phase"] = "ESCAPE" {
        IF NOT patch:HASNEXTPATCH { RETURN 0. }
        SET patch TO patch:NEXTPATCH.
    }
    IF patch:BODY:NAME <> "Kerbin" OR patch:HASNEXTPATCH OR patch:ECCENTRICITY >= 1 { RETURN 0. }
    RETURN patch.
}

// Fit prograde independently on each timing or transverse trial. At high
// apoapsis even a small normal or radial step can shift Pe by kilometres.
LOCAL FUNCTION _ctFit {
    PARAMETER ctx,epoch,radialDv,normalDv,seed,limit.
    LOCAL pro IS seed.
    LOCAL oldPe IS 0.
    LOCAL oldPro IS seed.
    LOCAL iteration IS 0.
    UNTIL iteration >= 6 OR ctx["trials"] >= 60 OR TIME:SECONDS >= ctx["end"] {
        SET ctx["trials"] TO ctx["trials"]+1.
        IF NOT _ctWrite(ctx,LIST(epoch,radialDv,normalDv,pro)) { RETURN FALSE. }
        LOCAL patch IS _ctPatch(ctx).
        IF patch = 0 { RETURN FALSE. }
        LOCAL pe IS patch:PERIAPSIS.
        IF ABS(pe-46000) <= 100 { RETURN TRUE. }
        LOCAL nextPro IS pro+0.05.
        IF iteration > 0 {
            IF ABS(pe-oldPe) < 0.001 { RETURN FALSE. }
            SET nextPro TO pro+(46000-pe)*(pro-oldPro)/(pe-oldPe).
        }
        SET oldPe TO pe. SET oldPro TO pro.
        SET pro TO MAX(seed-limit,MIN(seed+limit,nextPro)).
        IF ABS(pro-oldPro) < 0.000001 { RETURN FALSE. }
        SET iteration TO iteration+1.
    }
    RETURN FALSE.
}

LOCAL FUNCTION _ctBrake {
    PARAMETER cost.
    IF NOT (STAGE:DELTAV:VACUUM > 0 AND STAGE:DELTAV:VACUUM < 1e6) { RETURN -1. }
    RETURN MIN(1075,STAGE:DELTAV:VACUUM-cost-MAX(10,AEROBRAKE_AP_RESERVE_DV)).
}

LOCAL FUNCTION _ctDeparture {
    PARAMETER ctx,cap.
    LOCAL patch IS _ctPatch(ctx).
    LOCAL nd IS ctx["node"].
    LOCAL cost IS nd:DELTAV:MAG.
    IF patch = 0 OR NOT (cost > 0 AND cost <= cap AND nd:ETA > 60
            AND STAGE:DELTAV:VACUUM >= cost+MCC_RETURN_RESERVE_DV) { RETURN 0. }
    RETURN _ctTrack(patch,nd:ORBIT:NEXTPATCHETA,_ctBrake(cost)).
}

GLOBAL FUNCTION capsuleDeparture {
    PARAMETER nd.
    IF NOT _ctEligible("ESCAPE") OR nd:ETA < 150 OR NOT sampleControlsIdle()
            OR NOT (BODY:NAME = "Mun" OR BODY:NAME = "Minmus") { RETURN TRUE. }
    LOCAL ctx IS _ctContext(nd,"ESCAPE").
    LOCAL original IS ctx["stamp"].
    LOCAL initial IS nd:DELTAV:MAG.
    LOCAL cap IS MIN(initial+MIN(20,CAPSULE_KSC_DV),SHIP:DELTAV:VACUUM-MCC_RETURN_RESERVE_DV).
    LOCAL base IS _ctDeparture(ctx,cap).
    IF base = 0 { mLog("STATS capsule-target escape skip=outside-model"). RETURN TRUE. }
    IF base["assist"] < 825 {
        // Protect braking fuel. Admit at most 2 m/s extra for large
        // improvements across 250, 600 and 950 km of downrange travel.
        SET cap TO MIN(cap,initial+2).
    }
    _ctReport("escape-base",base,initial).
    LOCAL best IS original.
    LOCAL bestGain IS 0.
    LOCAL period IS SHIP:ORBIT:PERIOD.
    LOCAL stepTime IS period/(1-COS(SHIP:ORBIT:INCLINATION)*period/BODY:ORBIT:PERIOD).
    FOR lap IN LIST(1,2,3,4,5,6,7,8) {
        IF TIME:SECONDS >= ctx["end"] OR ctx["trials"] >= 60 OR NOT _ctLive(ctx) { BREAK. }
        IF _ctFit(ctx,original[0]+lap*stepTime,original[1],original[2],original[3],20) {
            LOCAL row IS _ctDeparture(ctx,cap).
            IF row <> 0 AND (row["assist"] < 825) = (base["assist"] < 825) {
                LOCAL gain IS _ctGain(base,row)-5*MAX(0,nd:DELTAV:MAG-initial)-4*lap.
                IF base["assist"] < 825 { SET gain TO MIN(gain,_ctRobust(base,row)-100). }
                IF gain > bestGain+10 { SET bestGain TO gain. SET best TO ctx["stamp"]. }
            }
        }
    }
    IF NOT _ctWrite(ctx,best) { RETURN FALSE. }
    LOCAL chosen IS _ctDeparture(ctx,cap).
    IF chosen = 0 OR _ctGain(base,chosen) < bestGain {
        IF NOT _ctWrite(ctx,original) { RETURN FALSE. }
        SET chosen TO _ctDeparture(ctx,cap).
    }
    IF chosen = 0 { RETURN FALSE. }
    _ctReport("escape-selected delay="+ROUND(nd:TIME-original[0]),chosen,nd:DELTAV:MAG).
    RETURN _ctLive(ctx).
}

// TR sees the attached stack. Use its predicted change as independent
// evidence only. Never treat its ballistic impact as capsule touchdown.
LOCAL FUNCTION _ctTr {
    PARAMETER row.
    IF NOT ADDONS:TR:AVAILABLE OR NOT ADDONS:TR:ISVERTWOTWO OR NOT ADDONS:TR:HASIMPACT { RETURN -1. }
    LOCAL delay IS TIME:SECONDS+ADDONS:TR:TIMETILLIMPACT-row["entry"].
    IF NOT (delay > 0 AND delay < 1200) { RETURN -1. }
    LOCAL hit IS ADDONS:TR:IMPACTPOS.
    RETURN _ctMiss(hit:LAT,hit:LNG).
}

LOCAL FUNCTION _ctTrimCap {
    PARAMETER late.
    LOCAL cap IS MIN(CAPSULE_KSC_DV,20).
    IF late { SET cap TO MIN(cap,8). }
    // No stage crossing or spending the energy burn on site accuracy.
    RETURN MIN(cap,MIN(returnMccBudget(),STAGE:DELTAV:VACUUM-MAX(10,AEROBRAKE_AP_RESERVE_DV)-825)).
}

LOCAL FUNCTION _ctTrimRow {
    PARAMETER ctx.
    LOCAL nd IS ctx["node"].
    LOCAL patch IS _ctPatch(ctx).
    LOCAL cost IS nd:DELTAV:MAG.
    IF patch = 0 OR NOT (ABS(patch:PERIAPSIS-46000) <= 150 AND cost >= 0.5
            AND cost <= ctx["cap"] AND cost <= _ctTrimCap(ctx["late"])) { RETURN 0. }
    RETURN _ctTrack(patch,MAX(0,nd:ETA),_ctBrake(cost)).
}

LOCAL FUNCTION _ctTrimGain {
    PARAMETER ctx,row.
    IF row = 0 { RETURN 0. }
    IF ctx["late"] {
        // A water preference alone must never trigger a late correction.
        RETURN MIN(_ctRobust(ctx["base"],row),_ctGain(ctx["base"],row))-4.
    }
    RETURN _ctGain(ctx["base"],row)-ctx["node"]:DELTAV:MAG-25.
}

LOCAL _ctArmed IS 0.
LOCAL FUNCTION _ctIgnition {
    PARAMETER nd.
    LOCAL ctx IS _ctArmed.
    IF ctx = 0 OR nd <> ctx["node"] OR NOT _ctLive(ctx)
            OR SHIP:BODY:NAME <> "Kerbin" OR SHIP:ALTITUDE <= SHIP:BODY:ATM:HEIGHT
            OR ABS(SHIP:PERIAPSIS-46000) > 500 OR VANG(SHIP:FACING:FOREVECTOR,nd:BURNVECTOR) > 2 {
        RETURN FALSE.
    }
    // Only a rejected, unchanged forecast may continue without a burn.
    SET ctx["veto"] TO TRUE.
    LOCAL row IS _ctTrimRow(ctx).
    IF _ctTrimGain(ctx,row) <= 0 { RETURN FALSE. }
    IF ctx["late"] {
        LOCAL check IS _ctTr(row).
        IF NOT (check > 0 AND check+3 < ctx["tr"] AND ABS(check-ctx["confirmed"]) < 2) { RETURN FALSE. }
    }
    SET ctx["veto"] TO FALSE.
    RETURN _ctLive(ctx).
}

LOCAL FUNCTION _ctClear {
    PARAMETER ctx.
    RETURN rendezvousRelease(ctx["craft"],ctx["node"],ctx["stamp"])
        AND sampleIdle() AND _ctEligible(ctx["phase"]) AND ctx["launch"] = stateGetNum("launch_time",0).
}

GLOBAL FUNCTION capsuleTrimAvailable {
    PARAMETER late.
    RETURN _ctTrimCap(late) >= 0.5 AND SHIP:AVAILABLETHRUST > 0
        AND SHIP:ALTITUDE > SHIP:BODY:ATM:HEIGHT AND SHIP:BODY:NAME = "Kerbin"
        AND NOT SHIP:ORBIT:HASNEXTPATCH AND CAREER():CANMAKENODES AND sampleCapsuleOk().
}

GLOBAL FUNCTION capsuleSiteTrim {
    PARAMETER late.
    LOCAL phaseKey IS "MCC".
    IF late { SET phaseKey TO "SAMPLE_ENTRY". }
    LOCAL marker IS "ksc_trim_"+phaseKey.
    IF NOT _ctEligible(phaseKey) OR stateGetNum(marker,-1) = stateGetNum("launch_time",0) { RETURN TRUE. }
    IF NOT sampleIdle() { RETURN FALSE. }
    IF NOT capsuleTrimAvailable(late) {
        mLog("STATS capsule-target "+phaseKey+" skip=budget-or-context stageDv="+ROUND(STAGE:DELTAV:VACUUM)).
        RETURN TRUE.
    }
    LOCAL cap IS _ctTrimCap(late).
    LOCAL base IS _ctTrack(SHIP:ORBIT,0,_ctBrake(0)).
    IF base = 0 OR base["entry"] < TIME:SECONDS+1100 { RETURN TRUE. }
    _ctReport(phaseKey+"-base",base,0).
    LOCAL trMiss IS -1.
    IF late {
        SET trMiss TO _ctTr(base).
        IF trMiss <= 0 { mLog("STATS capsule-target skip=no-current-TR"). RETURN TRUE. }
    }
    LOCAL epoch IS TIME:SECONDS+150.
    LOCAL nd IS NODE(epoch,0,0,0).
    IF NOT sampleIdle() { RETURN FALSE. }
    ADD nd.
    LOCAL ctx IS _ctContext(nd,phaseKey).
    SET ctx["base"] TO base. SET ctx["cap"] TO cap.
    SET ctx["veto"] TO FALSE.
    SET ctx["late"] TO late. SET ctx["tr"] TO trMiss.
    WAIT 0.1.
    LOCAL best IS 0.
    LOCAL bestGain IS 0.
    FOR size IN LIST(0.95,0.4,0.12) {
        FOR axis IN LIST(1,-1,2,-2) {
            IF NOT _ctLive(ctx) { RETURN _ctClear(ctx). }
            LOCAL r IS 0.
            LOCAL n IS 0.
            IF ABS(axis) = 1 { SET r TO axis*size*cap. }
            ELSE { SET n TO axis*size*cap/2. }
            IF _ctFit(ctx,epoch,r,n,0,cap) {
                LOCAL gain IS _ctTrimGain(ctx,_ctTrimRow(ctx)).
                IF gain > bestGain {
                    SET bestGain TO gain. SET best TO ctx["stamp"].
                }
            }
        }
    }
    IF best = 0 {
        mLog("STATS capsule-target "+phaseKey+" skip=no-robust-gain trials="+ctx["trials"]).
        RETURN _ctClear(ctx).
    }
    IF NOT _ctWrite(ctx,best) { RETURN _ctClear(ctx). }
    IF late { WAIT 1. }
    IF NOT _ctLive(ctx) { RETURN _ctClear(ctx). }
    LOCAL finalRow IS _ctTrimRow(ctx).
    IF _ctTrimGain(ctx,finalRow) <= 0 { RETURN _ctClear(ctx). }
    IF late {
        LOCAL confirmed IS _ctTr(finalRow).
        WAIT 0.5.
        IF NOT _ctLive(ctx) OR NOT (confirmed > 0 AND confirmed+3 < trMiss
                AND ABS(_ctTr(finalRow)-confirmed) < 1) {
            mLog("STATS capsule-target skip=TR-unconfirmed").
            RETURN _ctClear(ctx).
        }
        SET ctx["confirmed"] TO confirmed.
    }
    IF NOT _ctLive(ctx) OR nd:ETA < 90 OR NOT sampleCapsuleOk() { RETURN _ctClear(ctx). }
    _ctReport(phaseKey+"-plan",finalRow,nd:DELTAV:MAG).
    stateSet(marker,ctx["launch"]).
    SET _ctArmed TO ctx.
    LOCAL oldAbs IS BURN_TRIM_ABS_COMPLETE_DV.
    LOCAL oldMax IS BURN_TRIM_COMPLETE_MAX_DV.
    SET BURN_TRIM_ABS_COMPLETE_DV TO MIN(oldAbs,0.005).
    SET BURN_TRIM_COMPLETE_MAX_DV TO MIN(oldMax,0.005).
    LOCAL flown IS executeManeuver(0,_ctIgnition@).
    SET BURN_TRIM_ABS_COMPLETE_DV TO oldAbs.
    SET BURN_TRIM_COMPLETE_MAX_DV TO oldMax.
    SET _ctArmed TO 0.
    WAIT 1.
    mLog("STATS capsule-target flown="+flown+" phase="+phaseKey+" Pe="+SHIP:PERIAPSIS).
    RETURN (flown OR ctx["veto"]) AND sampleIdle() AND _ctEligible(phaseKey)
        AND SHIP = ctx["craft"] AND SHIP:BODY:NAME = "Kerbin" AND NOT SHIP:ORBIT:HASNEXTPATCH.
}
