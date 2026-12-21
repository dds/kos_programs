// Per-vessel opt-in. Review holds CAPTURE but cannot authorize any maneuver.
@LAZYGLOBAL OFF.
PARAMETER action IS "review".
PARAMETER peKm IS 40.
PARAMETER effectiveBeta IS 0.

LOCAL FUNCTION _cmdDunapass {
    RUNPATH("1:/lib/boot_lib").
    bootPreamble().
    IF action = "report" {
        bootLibLoad("duna_trial").
        IF DEFINED DUNA_HAS_TRIAL { dunaTrialReport(). }
        RETURN.
    }
    LOCAL mid IS stateGet("mission_id","").
    LOCAL phase IS stateGet("phase","").
    IF NOT HOMECONNECTION:ISCONNECTED OR stateGet("vehicle","") <> "Espoir"
            OR NOT LIST("duna_lander","duna_impactor","duna_science_impact","duna_orbital_surveyor",
                "ike_lander","ike_orbital_surveyor"):CONTAINS(mid)
            OR NOT LIST("BPLANE","COAST_1HALF","REFINE_BPLANE","COAST_2HALF","ASSIST_COAST","CAPTURE"):CONTAINS(phase) {
        PRINT "Use a linked Espoir Duna or Ike flight in cruise or at Duna CAPTURE.". RETURN.
    }
    LOCAL record IS stateGet("duna_trial",LEXICON()).
    IF record:HASKEY("step") AND NOT LIST("armed","review","approved","inbound"):CONTAINS(record["step"]) {
        PRINT "Trial committed at "+record["step"]+". Inspect the live orbit before resuming.". RETURN.
    }
    bootLibLoad("duna_trial").
    IF DEFINED DUNA_HAS_TRIAL {} ELSE { PRINT "Refresh the local flight libraries before retrying.". RETURN. }
    IF NOT dunaTrialIdle() { PRINT "Requires active vessel, 1x, idle throttle, Abort clear and no pending maneuver.". RETURN. }
    IF action = "cancel" {
        stateRemove("duna_trial").
        PRINT "Review cancelled. REBOOT. for normal powered capture.". RETURN.
    }
    LOCAL path_ IS bootArchivePath("missions/Espoir/"+bootMissionProfileId("Espoir",mid)).
    IF NOT EXISTS(path_) { PRINT "Profile unavailable.". RETURN. }
    RUNPATH(path_).
    bootMissionProfileIntent("Espoir",mid).
    applyMissionOverrides().
    IF TARGET_ <> "DUNA" OR MISSION_TYPE <> "interplanetary" OR DUNA_PASS_PREVIEW:LENGTH = 0
            OR NOT SEQUENCE:CONTAINS("CAPTURE") { PRINT "No Duna capture in this leg.". RETURN. }
    IF action = "arm" AND phase <> "CAPTURE" {
        stateSet("duna_trial",LEXICON("step","armed","mission",mid,"launch",stateGetNum("launch_time",0))).
        PRINT "REBOOT. Flight will stop at Duna CAPTURE. A link and operator decision will be required before Pe.".
        RETURN.
    }
    IF phase <> "CAPTURE" OR SHIP:BODY:NAME <> "Duna" {
        PRINT "Use arm in cruise. Review and approve only at Duna CAPTURE.". RETURN.
    }
    LOCAL quote IS dunaTrialQuote(peKm*1000).
    IF quote:LENGTH = 0 {
        PRINT "Need 30-45 km, safe incoming Duna orbit and plane, 600s to Pe and idle controls. Use cancel for standard capture.". RETURN.
    }
    IF action = "review" {
        stateSet("duna_trial",quote).
        PRINT "Duna trial "+peKm+" km, vacuum pass "+ROUND(quote["passSpeed"])+" m/s, pressure "+ROUND(quote["passPa"],2)+" Pa.".
        PRINT "Estimated dynamic pressure "+ROUND(quote["qEstimatePa"],2)+" Pa before drag. Trial budget "+ROUND(quote["budget"],1)+" m/s plus reserve.".
        PRINT "Target drag loss "+ROUND(quote["targetLoss"],1)+" m/s at effective beta "+ROUND(quote["betaTarget"],1)+" kg/m^2. Heating unknown.".
        PRINT "Break even near "+ROUND(quote["breakEvenLoss"],1)+" m/s drag loss, exit Ap "+ROUND(quote["breakEvenAp"]/1000,1)+" km.".
        LOCAL estimate IS dunaTrialLoss(quote,effectiveBeta).
        IF estimate >= 0 {
            PRINT "Prior beta implies ~"+ROUND(estimate,1)+" m/s drag loss at Pe. No fuel credit.".
            IF estimate >= quote["targetLoss"] { PRINT "Risk of overshooting the target orbit. Review a higher Pe.". }
        }
        PRINT "Capture/lower/lift/trim m/s "+ROUND(quote["capture"],1)+"/"+ROUND(quote["lower"],1)+"/"+ROUND(quote["lift"],1)+"/"+ROUND(quote["trim"],1).
        PRINT "Direct "+ROUND(quote["direct"],1)+" vs no drag "+ROUND(quote["noDrag"],1)+" m/s. Stage "+ROUND(quote["stageDv"])+" total "+ROUND(quote["shipDv"])+" reserve "+quote["reserve"]+".".
        IF NOT dunaTrialFunded(quote) { PRINT "Insufficient fuel for a trial. Use cancel then REBOOT.". RETURN. }
        PRINT "For one pass within 300s run RUNPATH("+CHAR(34)+"0:/cmd/dunapass.ks"+CHAR(34)+","+CHAR(34)+"approve"+CHAR(34)+","+peKm+").".
        RETURN.
    }
    IF action <> "approve" OR NOT record:HASKEY("step") OR record["step"] <> "review"
            OR TIME:SECONDS < record["ut"] OR TIME:SECONDS-record["ut"] > 300
            OR NOT dunaTrialMatches(record,quote) {
        PRINT "Review this exact altitude and fuel budget first. No new approval.". RETURN.
    }
    SET quote["step"] TO "approved".
    stateSet("duna_trial",quote).
    PRINT "One bound Duna pass approved. REBOOT. within 300s. Stay with this probe through Pe recovery.".
}

_cmdDunapass().
