// Read-only Duna capture comparison. No changes to the active orbit or budget.
@LAZYGLOBAL OFF.
GLOBAL DUNA_HAS_PASS_PREVIEW IS TRUE.

// Straight-through drag screen along an unperturbed conic. Integrate both
// halves with eight midpoint samples in true anomaly. beta = mass / CdA.
// No lift, rotation, heating or trajectory response. Never use as admission.
GLOBAL FUNCTION dunaPassColumn {
    PARAMETER atm, rp, pe, ecc.
    LOCAL latus IS rp*(1+ecc).
    LOCAL edge IS ARCCOS((latus/(rp+atm:HEIGHT-pe)-1)/ecc).
    LOCAL column IS 0.
    FOR i IN LIST(0,1,2,3,4,5,6,7) {
        LOCAL angle IS (i+0.5)*edge/8.
        LOCAL denom IS 1+ecc*COS(angle).
        LOCAL radius_ IS latus/denom.
        LOCAL alt_ IS pe+(radius_-rp).
        LOCAL kelvin IS atm:ALTITUDETEMPERATURE(alt_).
        LOCAL pressure IS 101325*atm:ALTITUDEPRESSURE(alt_).
        IF NOT (kelvin > 0 AND pressure >= 0) { RETURN 0. }
        LOCAL slope IS ecc*SIN(angle)/denom.
        SET column TO column+pressure/kelvin*radius_*SQRT(1+slope^2).
    }
    RETURN column*atm:MOLARMASS/8.31446*2*edge*CONSTANT:DEGTORAD/8.
}

LOCAL FUNCTION _dunaPassRow {
    PARAMETER planet, vinf2, pe.
    LOCAL rp IS planet:RADIUS+pe.
    LOCAL ra IS planet:RADIUS+TARGET_AP.
    LOCAL mu_ IS planet:MU.
    LOCAL escapeSpeed IS SQRT(2*mu_/rp).
    LOCAL incoming IS SQRT(vinf2+2*mu_/rp).
    LOCAL desired IS SQRT(2*mu_*(1/rp-1/(rp+ra))).
    // At the first Ap lift Pe to the powered parking target.
    LOCAL lift IS SQRT(2*mu_*(1/ra-1/(ra+planet:RADIUS+CAPTURE_PE)))
        -SQRT(2*mu_*(1/ra-1/(ra+rp))).
    LOCAL column IS dunaPassColumn(planet:ATM,rp,pe,1+rp*vinf2/mu_).
    IF NOT (column > 0 AND incoming > escapeSpeed AND escapeSpeed > desired) { RETURN LEXICON(). }
    RETURN LEXICON("pe",pe,"pa",ROUND(101325*planet:ATM:ALTITUDEPRESSURE(pe),2),
        "bindDv",ROUND(incoming-escapeSpeed,1),"targetDv",ROUND(incoming-desired,1),
        "raisePeDv",ROUND(lift,1),"betaBind",ROUND(column/(2*LN(incoming/escapeSpeed)),1),
        "betaTarget",ROUND(column/(2*LN(incoming/desired)),1)).
}

// Find a future, untruncated Duna Pe. An intervening Ike patch must
// actually reach its safe flyby before we use the outgoing energy.
GLOBAL FUNCTION dunaPassReview {
    PARAMETER checkpoint, nd.
    IF ABORT OR WARP <> 0 OR SHIP <> KUNIVERSE:ACTIVEVESSEL { RETURN "". }
    LOCAL patch IS SHIP:ORBIT.
    LOCAL startUt IS TIME:SECONDS.
    IF nd <> 0 {
        IF NOT HASNODE OR ALLNODES:LENGTH <> 1 OR NEXTNODE <> nd { RETURN "". }
        IF nd:TIME < startUt+120 { RETURN "". }
        SET patch TO nd:ORBIT. SET startUt TO nd:TIME.
    }
    LOCAL via IS "direct".
    LOCAL clearance IS 20000.
    IF MISSION_ASSIST_ROUTE:LENGTH = 2 {
        IF MISSION_ASSIST_ROUTE[0]["BODY"] = "Ike" { SET clearance TO MISSION_ASSIST_ROUTE[0]["MIN_PE"]. }
        LOCAL bodies IS assistRouteBodies(MISSION_ASSIST_ROUTE).
        IF bodies:LENGTH = 2 {
            LOCAL proof IS assistEvaluate(nd,MISSION_ASSIST_ROUTE,bodies,0,"",SHIP:BODY:NAME).
            IF proof["OK"] {
                mLogSummary("STATS duna-pass vacuumGeometry=True checkpoint=" + checkpoint
                    + " legs=" + configLiteral(proof["LEGS"]) + " captureDv=" + ROUND(proof["CAPTURE_DV"],1)
                    + " validAfterDrag=False previewOnly=True").
            }
        }
    }
    LOCAL depth IS 0.
    UNTIL depth >= 6 {
        LOCAL world IS patch:BODY.
        LOCAL peUt IS arrivalPatchPeUt(patch,startUt).
        IF world:NAME = "Duna" {
            IF NOT world:ATM:EXISTS { RETURN "". }
            IF peUt > startUt {
                IF peUt < TIME:SECONDS+180 OR patch:ECCENTRICITY <= 1 { RETURN "". }
                LOCAL nextLeg IS "parking".
                IF SEQUENCE:CONTAINS("IKE_SETUP") { SET nextLeg TO "retarget-Ike-after-drag". }
                RETURN dunaPassCompare(world,patch:PERIAPSIS,patch:ECCENTRICITY,checkpoint,via,nextLeg).
            }
            IF patch:PERIAPSIS <= world:ATM:HEIGHT { RETURN "". }
        } ELSE IF world:NAME = "Ike" {
            IF via <> "direct" OR patch:ECCENTRICITY <= 1 OR patch:PERIAPSIS < clearance { RETURN "". }
            IF peUt <= startUt AND NOT (depth = 0 AND patch:ETA:PERIAPSIS <= 0) { RETURN "". }
            SET via TO "Ike".
        } ELSE IF world:HASBODY { RETURN "". }
        IF NOT patch:HASNEXTPATCH { RETURN "". }
        LOCAL exitUt IS TIME:SECONDS+patch:NEXTPATCHETA.
        IF NOT (exitUt > startUt AND exitUt < 1e30) { RETURN "". }
        SET startUt TO exitUt. SET patch TO patch:NEXTPATCH. SET depth TO depth+1.
    }
    RETURN "".
}

GLOBAL FUNCTION dunaPassCompare {
    PARAMETER planet, actualPe, ecc, checkpoint, via, nextLeg.
    LOCAL top IS planet:ATM:HEIGHT.
    IF NOT (planet:NAME = "Duna" AND top > 0 AND CAPTURE_PE > top
            AND TARGET_AP >= CAPTURE_PE AND TARGET_AP < planet:SOIRADIUS-planet:RADIUS
            AND actualPe > 0 AND ecc > 1 AND ecc < 1e6) { RETURN "". }
    LOCAL mu_ IS planet:MU.
    LOCAL vinf2 IS mu_*(ecc-1)/(planet:RADIUS+actualPe).
    LOCAL rp IS planet:RADIUS+CAPTURE_PE.
    LOCAL direct IS SQRT(vinf2+2*mu_/rp)-SQRT(2*mu_*(1/rp-1/(rp+planet:RADIUS+TARGET_AP))).
    LOCAL rows IS LIST().
    FOR pe IN DUNA_PASS_PREVIEW {
        IF ABORT OR WARP <> 0 OR rows:LENGTH >= 6 { BREAK. }
        IF pe > 0 AND pe < top {
            LOCAL row IS _dunaPassRow(planet,vinf2,pe).
            IF row:LENGTH > 0 { rows:ADD(row). }
        }
    }
    IF NOT ABORT AND WARP = 0 AND actualPe >= 10000 AND actualPe < top AND NOT DUNA_PASS_PREVIEW:CONTAINS(actualPe) {
        LOCAL measured IS _dunaPassRow(planet,vinf2,actualPe).
        IF measured:LENGTH > 0 { rows:ADD(measured). }
    }
    LOCAL summary IS "STATS duna-pass previewOnly=True checkpoint=" + checkpoint + " via=" + via
        + " next=" + nextLeg + " topM=" + top + " patchPe=" + ROUND(actualPe)
        + " vinf=" + ROUND(SQRT(vinf2),1) + " poweredDv=" + ROUND(direct,1)
        + " targetAp=" + TARGET_AP + " rows=" + configLiteral(rows).
    mLogSummary(summary).
    RETURN summary.
}

// Replace only the last vacuum goal for a parallel geometry check. An
// atmospheric FIRST leg would invalidate an ensuing native Ike intercept.
GLOBAL FUNCTION dunaPassRoute {
    PARAMETER route, planet.
    IF route:LENGTH <> 2 OR planet:NAME <> "Duna" OR assistGoalMode(route) <> "ORBIT"
            OR NOT route[1]:HASKEY("MAX_PE") OR NOT route[1]:HASKEY("AP")
            OR route[0]["BODY"] <> "Ike" OR route[1]["BODY"] <> "Duna"
            OR NOT planet:ATM:EXISTS OR DUNA_PASS_PREVIEW:LENGTH = 0 { RETURN LIST(). }
    LOCAL low IS planet:ATM:HEIGHT. LOCAL high IS 0.
    FOR pe IN DUNA_PASS_PREVIEW { SET low TO MIN(low,pe). SET high TO MAX(high,pe). }
    IF NOT (low > 0 AND high < planet:ATM:HEIGHT) { RETURN LIST(). }
    LOCAL entry IS route[1]:COPY.
    SET entry["MODE"] TO "ENTRY". SET entry["MIN_PE"] TO low. SET entry["MAX_PE"] TO high.
    entry:REMOVE("AP").
    RETURN LIST(route[0],entry).
}
