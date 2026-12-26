// After Moho exit, at the stopped SOLAR_RETURN prompt. No flight authority.
// RUNPATH("0:/cmd/evecheck.ks").
@LAZYGLOBAL OFF.
PARAMETER quote IS LEXICON().

LOCAL FUNCTION _eveContext {
    PARAMETER ctx.
    RETURN SHIP = ctx["ship"] AND SHIP:BODY = SUN AND sampleIdle()
        AND stateGet("phase","") = "SOLAR_RETURN" AND stateGet("sample_return",FALSE)
        AND NOT stateGet("sample_departure_attempt",FALSE) AND NOT stateGet("sample_release_attempt",FALSE)
        AND stateGet("sample_plan",LEXICON()):LENGTH = 0 AND HOMECONNECTION:ISCONNECTED
        AND TIME:SECONDS < ctx["deadline"].
}

// The result contains only scalar dates, costs and native node components.
// A caller must still revalidate it before any flight decision.
LOCAL FUNCTION _eveNative {
    PARAMETER ctx, viaBody, home, trial, fuel, report.
    SET ctx["via"] TO viaBody. SET ctx["dest"] TO home. SET ctx["center"] TO SUN.
    SET ctx["phase"] TO "SOLAR_RETURN".
    SET ctx["viaFloor"] TO viaBody:ATM:HEIGHT+10000.
    SET ctx["parentFloor"] TO 0.
    IF SUN:ATM:EXISTS { SET ctx["parentFloor"] TO SUN:ATM:HEIGHT. }
    SET ctx["epochTol"] TO 86400.
    SET ctx["polar"] TO FALSE. SET ctx["aimPe"] TO 100000.
    SET ctx["scale"] TO MAX(1,viaBody:SOIRADIUS/2500000).
    SET ctx["maxDv"] TO fuel-SAMPLE_RETURN_RESERVE.
    SET ctx["route"] TO LIST(LEXICON("BODY",viaBody:NAME,"MIN_PE",ctx["viaFloor"]),
        LEXICON("BODY",home:NAME,"MIN_PE",95000,"MAX_PE",105000,"AP",9500000)).
    flybyTrace(ctx,trial["depart"],trial["viaUt"],trial["homeUt"],FALSE,report).
    LOCAL hit IS ctx["solution"].
    IF hit = 0 {
        diagnosticArchiveLine(report,"STATS evecheck native=False reason="+ctx["reason"]). RETURN 0.
    }
    LOCAL cost IS hit["dv"]+hit["capture"].
    LOCAL margin IS fuel-cost-SAMPLE_RETURN_RESERVE.
    diagnosticArchiveLine(report,"STATS evecheck native=True evePe="+ROUND(hit["viaPe"])
        +" homePe="+ROUND(hit["pe"])+" totalDv="+ROUND(cost,1)
        +" marginDv="+ROUND(margin,1)+" affordable="+(margin >= 0)).
    IF NOT (cost > 0 AND margin >= 0) { RETURN 0. }
    RETURN LEXICON("depart",trial["depart"],"duration",trial["homeUt"]-trial["depart"],
        "via","Eve","viaUt",hit["legs"][0]["PE_UT"],"arrival",hit["legs"][1]["PE_UT"],
        "viaPe",hit["viaPe"],"homePe",hit["pe"],"stamp",hit["stamp"],"cost",cost,"capture",hit["capture"]).
}

LOCAL FUNCTION _cmdEvecheck {
    SET quote["ready"] TO FALSE.
    IF NOT HOMECONNECTION:ISCONNECTED OR SHIP <> KUNIVERSE:ACTIVEVESSEL OR SHIP:BODY <> SUN
            OR WARP <> 0 OR ABORT OR HASNODE OR NOT BODYEXISTS("Eve") OR NOT BODYEXISTS("Kerbin") {
        PRINT "Use an active, linked solar orbit at 1x with no node and Abort off.". RETURN.
    }
    RUNPATH("1:/lib/boot_lib").
    bootLibLoad("core").
    RUNONCEPATH("0:/lib/diagnostic_log.ks").
    RUNONCEPATH("0:/lib/lambert.ks").
    RUNONCEPATH("0:/lib/sample_storage.ks").
    RUNONCEPATH("0:/lib/aerobrake_staging.ks").
    RUNONCEPATH("0:/lib/sample_return_math.ks").
    RUNONCEPATH("0:/lib/rendezvous_geometry.ks").
    RUNONCEPATH("0:/lib/arrival_policy.ks").
    RUNONCEPATH("0:/lib/assist_route.ks").
    RUNONCEPATH("0:/lib/solar_assist.ks").
    RUNONCEPATH("0:/lib/flyby_fit.ks").
    RUNONCEPATH("0:/lib/flyby_trace.ks").
    LOCAL ctx IS LEXICON("ship",SHIP,"node",0,"deadline",TIME:SECONDS+300).
    IF NOT _eveContext(ctx) OR SHIP:ORBIT:ECCENTRICITY >= 1 OR SHIP:PERIAPSIS <= 0 {
        PRINT "Requires a stopped, unapproved SOLAR_RETURN before any separation or burn.". RETURN.
    }
    LOCAL hardware IS samplePropulsion(TRUE,stateGet("sample_release_tag","")).
    IF hardware = 0 { PRINT "Unable to verify the attached return stage.". RETURN. }
    LOCAL home IS BODY("Kerbin").
    LOCAL viaBody IS BODY("Eve").
    LOCAL firstUt IS TIME:SECONDS+3600.
    LOCAL yr IS home:ORBIT:PERIOD.
    LOCAL lastUt IS firstUt+MIN(3*yr,MAX(2*yr,4*SHIP:ORBIT:PERIOD)).
    IF SHIP:ORBIT:HASNEXTPATCH { SET lastUt TO MIN(lastUt,TIME:SECONDS+SHIP:ORBIT:NEXTPATCHETA-600). }
    IF lastUt <= firstUt { PRINT "No clear departure window on this solar patch.". RETURN. }
    LOCAL report IS diagnosticArchiveOpen("evecheck").
    IF NOT report["READY"] { RETURN. }
    LOCAL fuel IS hardware["fuel"].
    diagnosticArchiveLine(report,"STATS evecheck advisory=True returnStageDv="+ROUND(fuel,1)+" reserve="+SAMPLE_RETURN_RESERVE).
    LOCAL plan IS 0.
    LOCAL direct IS solarDirectPreview(ctx,home,firstUt,lastUt).
    IF direct <> 0 {
        diagnosticArchiveLine(report,"STATS evecheck directEstimateDv="+ROUND(direct["cost"],1)
            +" departUt="+ROUND(direct["depart"],0)+" captureDv="+ROUND(direct["capture"],1)).
    }
    IF _eveContext(ctx) {
        LOCAL trial IS solarAssistPreview(ctx,viaBody,home,firstUt,lastUt).
        diagnosticArchiveLine(report,"STATS evecheck"+solarAssistRow(trial,fuel,direct)).
        IF trial <> 0 AND trial["fits"] AND trial["cost"]+SAMPLE_RETURN_RESERVE <= fuel {
            SET plan TO _eveNative(ctx,viaBody,home,trial,fuel,report).
        } ELSE {
            diagnosticArchiveLine(report,"STATS evecheck native=skipped reason=no-affordable-match").
        }
    }
    IF NOT _eveContext(ctx) {
        SET report["COMPLETE"] TO FALSE.
        diagnosticArchiveLine(report,"STATS evecheck interrupted=True nodePresent="+HASNODE).
    }
    IF diagnosticArchiveClose(report,"EVE CHECK") AND plan <> 0 AND _eveContext(ctx) {
        SET plan["direct"] TO -1.
        IF direct <> 0 { SET plan["direct"] TO direct["cost"]. }
        SET plan["release"] TO hardware["release"]. SET plan["capsule"] TO hardware["capsule"].
        SET plan["core"] TO CORE:PART:UID.
        SET plan["launch"] TO stateGetNum("launch_time",0).
        SET plan["mission"] TO stateGet("mission_id","").
        SET quote["plan"] TO plan.
        SET quote["ready"] TO TRUE.
    }
}

_cmdEvecheck().
