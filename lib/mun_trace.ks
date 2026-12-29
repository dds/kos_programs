// Kerbin parking to polar Minmus via the Mun.
@LAZYGLOBAL OFF.

GLOBAL FUNCTION munTrace {
    PARAMETER ctx, depart, meetUt, arrival, approved IS FALSE.
    SET ctx["solution"] TO 0.
    SET ctx["reason"] TO "archive-unavailable".
    LOCAL report IS diagnosticArchiveOpen("muntrace").
    IF NOT report["READY"] { RETURN. }
    SET ctx["phase"] TO "XING".
    SET ctx["deadline"] TO TIME:SECONDS+90.
    SET ctx["parentFloor"] TO ctx["center"]:ATM:HEIGHT.
    SET ctx["viaFloor"] TO 25000.
    SET ctx["epochTol"] TO 12000.
    SET ctx["polar"] TO TRUE.
    LOCAL parkingAlt IS ctx["captureAlt"].
    SET ctx["aimPe"] TO parkingAlt-250.
    SET ctx["maxDv"] TO 1100.
    SET ctx["scale"] TO 1.
    SET ctx["route"] TO LIST(LEXICON("BODY","Mun","MIN_PE",25000),
        LEXICON("BODY","Minmus","MIN_PE",parkingAlt-500,"MAX_PE",parkingAlt,"AP",parkingAlt,"INC",90)).
    diagnosticArchiveLine(report,"STATS muntrace previewOnly="+(NOT approved)+" departUt="+depart+" munUt="+meetUt+" arrivalUt="+arrival).
    flybyTrace(ctx,depart,meetUt,arrival,approved,report).
    diagnosticArchiveClose(report,"MUN TRACE").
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
    // Older approved assists always targeted 15 km, even across a profile refresh.
    LOCAL parkingAlt IS 15000.
    IF plan:HASKEY("captureAlt") { SET parkingAlt TO plan["captureAlt"]. }
    IF parkingAlt <> 12000 AND parkingAlt <> 15000 { RETURN FALSE. }
    LOCAL ctx IS LEXICON("via",fly:BODY,"center",first:BODY,"dest",dest,"polar",TRUE,"aimPe",parkingAlt-250,
        "finish",orbitalStateVectors(dest,plan["arrival"],first:BODY)).
    LOCAL start IS flybyExit(ctx,fly,exitUt).
    LOCAL row IS LEXICON().
    IF start = 0 OR flybyOnward(ctx,start,plan["arrival"]-exitUt,row) <> "refine" { RETURN FALSE. }
    LOCAL gap IS row["err"]:MAG.
    mLog("STATS mun-xing munPe="+fly:PERIAPSIS+" exitGapDv="+gap+" exitUt="+exitUt).
    RETURN gap >= 0 AND gap <= MIN(ASSIST_DV_CAP,ASSIST_RESERVE_DV).
}
