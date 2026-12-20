// After Moho exit, at the stopped SOLAR_RETURN prompt. No flight authority.
// RUNPATH("0:/cmd/evecheck.ks").
@LAZYGLOBAL OFF.

LOCAL FUNCTION _eveContext {
    PARAMETER ctx.
    RETURN SHIP = ctx["ship"] AND SHIP:BODY = SUN AND sampleIdle()
        AND stateGet("phase","") = "SOLAR_RETURN" AND stateGet("sample_return",FALSE)
        AND NOT stateGet("sample_departure_attempt",FALSE) AND NOT stateGet("sample_release_attempt",FALSE)
        AND stateGet("sample_plan",LEXICON()):LENGTH = 0 AND HOMECONNECTION:ISCONNECTED
        AND TIME:SECONDS < ctx["deadline"].
}

// The incoming B vector points away from the requested deflection.
// Solve again for the offset aim point. Let KSP decide which SOIs follow.
LOCAL FUNCTION _eveNative {
    PARAMETER ctx, viaBody, home, trial, fuel, report.
    LOCAL start IS orbitalStateVectors(SHIP,trial["depart"],SUN).
    LOCAL via IS orbitalStateVectors(viaBody,trial["viaUt"],SUN).
    LOCAL duration IS trial["viaUt"]-trial["depart"].
    LOCAL leg IS solarTransferLeg(start,via,duration).
    IF leg = 0 { RETURN. }
    LOCAL incoming IS leg["arrival"].
    IF incoming:MAG < 1 { RETURN. }
    LOCAL side IS VXCL(incoming,trial["out"]).
    IF side:MAG < 0.001 { RETURN. }
    LOCAL rp IS viaBody:RADIUS+trial["pe"].
    LOCAL b IS rp*SQRT(1+2*viaBody:MU/(rp*incoming:MAG^2)).
    LOCAL center IS via["p"].
    LOCAL route IS LIST(LEXICON("BODY",viaBody:NAME,"MIN_PE",viaBody:ATM:HEIGHT+10000),
        LEXICON("BODY",home:NAME,"MIN_PE",95000,"MAX_PE",105000,"AP",9500000)).
    LOCAL bodies IS LIST(viaBody,home).
    FOR i IN RANGE(0,5) {
        SET via["p"] TO center-side:NORMALIZED*b.
        SET leg TO solarTransferLeg(start,via,duration).
        IF leg = 0 OR NOT _eveContext(ctx) OR trial["depart"] <= TIME:SECONDS+300
                OR NOT report["COMPLETE"] { RETURN. }
        LOCAL nd IS nativeVectorNode(trial["depart"],leg["departure"]).
        IF nd = 0 { PRINT "Node creation interrupted. Inspect the map.". RETURN. }
        LOCAL stamp IS rendezvousStamp(nd).
        WAIT 0.1.
        IF NOT rendezvousOwned(ctx["ship"],nd,stamp) {
            PRINT "Node ownership changed. Inspect the map.". RETURN.
        }
        LOCAL proof IS assistEvaluate(nd,route,bodies,0).
        LOCAL ratio IS 0.
        LOCAL actual IS -1.
        IF nd:ORBIT:HASNEXTPATCH AND nd:ORBIT:NEXTPATCH:BODY = viaBody {
            LOCAL patch IS nd:ORBIT:NEXTPATCH.
            SET actual TO patch:PERIAPSIS.
            LOCAL r IS actual+viaBody:RADIUS.
            IF r > 0 AND patch:ECCENTRICITY > 1 {
                LOCAL v2 IS viaBody:MU*(patch:ECCENTRICITY-1)/r.
                SET ratio TO SQRT(rp*(rp*v2+2*viaBody:MU)/(r*(r*v2+2*viaBody:MU))).
            }
        }
        IF NOT rendezvousRelease(ctx["ship"],nd,stamp) OR NOT _eveContext(ctx) {
            PRINT "Preview interrupted. Check for a retained or edited node.". RETURN.
        }
        LOCAL row IS "STATS evecheck native="+proof["OK"]+" reason="+proof["REASON"]+" evePe="+ROUND(actual,0).
        IF proof["OK"] {
            SET row TO row+" homePe="+ROUND(proof["LEGS"][1]["PE"],0)
                +" totalDv="+ROUND(proof["COST"],1)+" marginDv="+ROUND(fuel-proof["COST"]-SAMPLE_RETURN_RESERVE,1)
                +" affordable="+(proof["COST"]+SAMPLE_RETURN_RESERVE <= fuel).
        }
        diagnosticArchiveLine(report,row).
        IF proof["OK"] OR NOT (ratio > 0.25 AND ratio < 4) OR ABS(ratio-1) < 0.000001 { RETURN. }
        SET b TO b*ratio.
    }
}

LOCAL FUNCTION _cmdEvecheck {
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
    RUNPATH("0:/lib/solar_assist.ks").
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
    LOCAL direct IS solarDirectPreview(ctx,home,firstUt,lastUt).
    IF direct <> 0 {
        diagnosticArchiveLine(report,"STATS evecheck directEstimateDv="+ROUND(direct["cost"],1)
            +" departUt="+ROUND(direct["depart"],0)+" captureDv="+ROUND(direct["capture"],1)).
    }
    IF _eveContext(ctx) {
        LOCAL trial IS solarAssistPreview(ctx,viaBody,home,firstUt,lastUt).
        diagnosticArchiveLine(report,"STATS evecheck"+solarAssistRow(trial,fuel,direct)).
        IF trial <> 0 AND trial["fits"] AND trial["cost"]+SAMPLE_RETURN_RESERVE <= fuel {
            _eveNative(ctx,viaBody,home,trial,fuel,report).
        } ELSE {
            diagnosticArchiveLine(report,"STATS evecheck native=skipped reason=no-affordable-match").
        }
    }
    IF NOT _eveContext(ctx) {
        SET report["COMPLETE"] TO FALSE.
        diagnosticArchiveLine(report,"STATS evecheck interrupted=True nodePresent="+HASNODE).
    }
    diagnosticArchiveClose(report,"EVE CHECK").
}

_cmdEvecheck().
