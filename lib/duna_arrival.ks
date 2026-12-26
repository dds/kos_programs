// Optional one-shot arrival review. The existing CAPTURE and ASSIST phases
// own all burns. Only dunapass can authorize atmospheric flight.
@LAZYGLOBAL OFF.
GLOBAL DUNA_HAS_ARRIVAL_MENU IS TRUE.

LOCAL FUNCTION _dunaArrivalChoice {
    PARAMETER quote, offer, gravity, air, combined.
    PRINT "DUNA ARRIVAL   1x   Pe in "+ROUND(ETA:PERIAPSIS)+"s".
    PRINT "1  Powered capture "+ROUND(quote["direct"],1)+" m/s".
    IF SEQUENCE:CONTAINS("IKE_SETUP") { PRINT "   Later Ike transfer and capture extra.". }
    IF gravity {
        PRINT "2  Via "+offer["legs"][0]["BODY"]+" to "+offer["legs"][1]["BODY"]
            +"  correction + capture "+ROUND(offer["total"],1)+" m/s".
        FOR leg IN offer["legs"] {
            PRINT "   "+leg["BODY"]+" Pe "+ROUND(leg["PE"]/1000,2)+" km UT "+ROUND(leg["PE_UT"]).
        }
        PRINT "   Correction "+ROUND(assistSearchMagnitude(offer["choice"]),2)+" m/s at UT "+ROUND(offer["ut"]).
    } ELSE { PRINT "   No verified assist available.". }
    IF air {
        PRINT "3  Review 40 km pass after powered capture".
        PRINT "   No drag "+ROUND(quote["noDrag"],1)+" m/s, break even at "+ROUND(quote["breakEvenLoss"],1)+" m/s drag".
        PRINT "   Est. q "+ROUND(quote["qEstimatePa"],1)+" Pa. Heating unknown.".
        IF SEQUENCE:CONTAINS("IKE_SETUP") { PRINT "   Replan Ike from the recovered orbit.". }
    } ELSE { PRINT "   No funded 40 km trial available.". }
    IF combined { PRINT "4  Fly by Ike, review a pass at Duna arrival". }
    IF gravity { PRINT "Choosing a flyby authorizes its correction.". }
    PRINT "Air always needs separate approval.".
    PRINT "5  Hold     Default 1 in 30 seconds".
    UNTIL NOT TERMINAL:INPUT:HASCHAR { TERMINAL:INPUT:GETCHAR(). }
    LOCAL deadline IS TIME:SECONDS+30.
    UNTIL TIME:SECONDS >= deadline {
        IF NOT dunaTrialIdle() { RETURN "5". }
        IF TERMINAL:INPUT:HASCHAR {
            LOCAL key IS TERMINAL:INPUT:GETCHAR().
            IF key = "1" OR key = "5" OR (gravity AND key = "2") OR (air AND key = "3")
                    OR (combined AND key = "4") { RETURN key. }
        }
        WAIT 0.2.
    }
    RETURN "1".
}

GLOBAL FUNCTION dunaArrivalReview {
    PARAMETER targetBody.
    LOCAL prior IS stateGet("assist_mcc_preview",LEXICON()).
    LOCAL pending IS prior:HASKEY("status") AND prior["status"] <> "done".
    IF stateGet("vehicle","") <> "Espoir" OR stateGet("assist_flight",LEXICON()):LENGTH > 0
            OR stateGet("duna_trial",LEXICON()):LENGTH > 0 OR NOT dunaTrialIdle() {
        yieldToPrompt("Duna review interrupted. Check flight and controls."). RETURN FALSE.
    }
    IF pending {
        IF NOT previewMidcourseAssist(targetBody,0,TRUE) { RETURN FALSE. }
        IF prior["status"] = "declined" { RETURN TRUE. }
    }
    LOCAL id IS stateGet("mission_id","")+":"+stateGetNum("launch_time",0).
    IF NOT pending AND stateGet("duna_arrival_seen","") = id { RETURN TRUE. }
    LOCAL powered IS dunaDirectCaptureDv().
    LOCAL duration IS -1.
    IF powered > 0 { SET duration TO arrivalBurnSeconds(powered). }
    IF NOT HOMECONNECTION:ISCONNECTED OR NOT (duration >= 0 AND duration < 1e30
            AND arrivalPatchPeUt(SHIP:ORBIT,TIME:SECONDS) > TIME:SECONDS+1800+duration/2) {
        IF pending { yieldToPrompt("Review pending. Decline the assist to proceed with capture."). RETURN FALSE. }
        mLog("STATS duna-arrival decision=direct reason=link-geometry-or-time").
        RETURN TRUE.
    }
    IF NOT pending {
        PRINT "Checking Ike routes before Duna capture. Stay active at 1x.".
        IF NOT previewMidcourseAssist(targetBody,0) { RETURN FALSE. }
    }
    LOCAL offer IS stateGet("assist_mcc_preview",LEXICON()):COPY.
    LOCAL gravity IS offer:HASKEY("status") AND offer["status"] = "review" AND offer["slot"] = 3
        AND TIME:SECONDS+30 < offer["expiry"].
    LOCAL combined IS gravity AND offer["legs"][0]["BODY"] = "Ike" AND offer["legs"][1]["BODY"] = "Duna".
    LOCAL quote IS dunaTrialQuote(40000).
    LOCAL air IS quote:LENGTH > 0 AND dunaTrialFunded(quote).
    IF quote:LENGTH = 0 { SET quote TO LEXICON("direct",powered). }
    LOCAL choice IS "1".
    IF gravity OR air { SET choice TO _dunaArrivalChoice(quote,offer,gravity,air,combined). }
    mLogSummary("STATS duna-arrival choice="+choice+" poweredDv="+quote["direct"]
        +" gravity="+gravity+" trialFunded="+air+" combined="+combined).
    IF choice = "5" OR NOT dunaTrialIdle() OR SHIP:BODY <> targetBody OR stateGet("phase","") <> "CAPTURE"
            OR id <> stateGet("mission_id","")+":"+stateGetNum("launch_time",0) {
        yieldToPrompt("Duna arrival held. REBOOT to review."). RETURN FALSE.
    }
    IF choice = "2" OR choice = "4" {
        SET offer["combined"] TO choice = "4".
        SET offer["status"] TO "approved".
        stateSet("assist_mcc_preview",offer).
        previewMidcourseAssist(targetBody,0,TRUE).
        RETURN FALSE.
    }
    IF offer:HASKEY("status") AND offer["status"] = "review" {
        SET offer["status"] TO "done". SET offer["declined"] TO TRUE.
        stateSet("assist_mcc_preview",offer).
    }
    IF choice = "3" {
        LOCAL fresh IS dunaTrialQuote(40000).
        IF NOT dunaTrialMatches(quote,fresh) {
            yieldToPrompt("Pass estimate changed. REBOOT to review."). RETURN FALSE.
        }
        stateSet("duna_trial",fresh).
        stateSet("duna_arrival_seen",id).
        PRINT "Within 300s run RUNPATH("+CHAR(34)+"0:/cmd/dunapass.ks"+CHAR(34)+","+CHAR(34)+"approve"+CHAR(34)+",40).".
        PRINT "Or use dunapass cancel for powered capture. Then REBOOT.".
        yieldToPrompt(). RETURN FALSE.
    }
    stateSet("duna_arrival_seen",id).
    RETURN TRUE.
}
