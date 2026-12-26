// Always restore the direct node before offering an optional vacuum route.
@LAZYGLOBAL OFF.
GLOBAL ASSIST_HAS_MIDCOURSE_PREVIEW IS TRUE.

LOCAL FUNCTION _assistMidcourseBound {
    PARAMETER record.
    PARAMETER targetBody.
    IF NOT record:HASKEY("status") { RETURN FALSE. }
    RETURN record["mission"] = stateGet("mission_id","")
        AND record["launch"] = stateGetNum("launch_time",0)
        AND record["vehicle"] = stateGet("vehicle","")
        AND record["target"] = targetBody:NAME.
}

LOCAL FUNCTION _assistMidcourseHold {
    PARAMETER reason.
    LOCAL pending IS stateGet("assist_mcc_preview",LEXICON()):COPY.
    IF pending:HASKEY("status") {
        IF pending["status"] = "done" {
            SET pending["status"] TO "started".
            stateSet("assist_mcc_preview",pending).
        }
    }
    mLogError("STATS assist-mcc decision=hold reason=" + reason).
    PRINT "Assist preview needs review: " + reason + "; no correction authorized.".
    IF stateGet("phase","") = "CAPTURE" {
        PRINT "Inspect any node. When idle with no node, run".
        PRINT "RUNPATH("+CHAR(34)+"0:/cmd/assistmcc.ks"+CHAR(34)+","+CHAR(34)+"decline"+CHAR(34)+"). REBOOT.".
    } ELSE { PRINT "Inspect the archived original vector. Arrival replan discards the retained node and retries.". }
    yieldToPrompt().
    RETURN FALSE.
}

LOCAL FUNCTION _assistMccPolicy {
    RETURN configLiteral(LIST(MISSION_ASSIST_ROUTE,MISSION_ASSIST_SETTINGS,
        MISSION_ASSIST_SEQUENCE,assistPreviewMissionFallback())).
}

LOCAL FUNCTION _assistMccPrompt {
    PARAMETER record.
    // At SOI the caller compares this restored proposal with live pass quotes.
    IF record:HASKEY("slot") AND record["slot"] = 3 { RETURN TRUE. }
    PRINT "Vacuum assist for review. Burn " + ROUND(assistSearchMagnitude(record["choice"]),3)
        + " m/s at UT " + ROUND(record["ut"],1).
    FOR leg IN record["legs"] {
        PRINT "  "+leg["BODY"]+" Pe "+ROUND(leg["PE"]/1000,2)+" km at UT "+ROUND(leg["PE_UT"],1).
    }
    PRINT "Correction + capture "+ROUND(record["total"],1)+" vs direct >= "
        + ROUND(record["direct"],1)+" m/s. Approve before UT "+ROUND(record["expiry"],1)+".".
    LOCAL actions IS LIST("decline","approve").
    IF DEFINED DUNA_HAS_PASS_PREVIEW {
        PRINT "1 decline = direct     2 approve = vacuum assist".
        PRINT "3 air = direct, pause at Duna for atmospheric review".
        actions:ADD("air").
        IF record["legs"][1]["BODY"] = "Duna" {
            PRINT "4 combined = Ike assist, then pause at Duna for review".
            actions:ADD("combined").
        }
        PRINT "No drag credit. Every pass requires separate approval.".
    }
    FOR action IN actions {
        PRINT "RUNPATH("+CHAR(34)+"0:/cmd/assistmcc.ks"+CHAR(34)+","+CHAR(34)+action+CHAR(34)+").".
    }
    PRINT "Then REBOOT. Direct maneuver restored. Atmospheric entry excluded.".
    yieldToPrompt().
    RETURN FALSE.
}

LOCAL FUNCTION _assistMccResume {
    PARAMETER saved.
    PARAMETER targetBody.
    LOCAL origin IS "REFINE_BPLANE".
    IF saved:HASKEY("slot") AND saved["slot"] = 3 { SET origin TO "CAPTURE". }
    IF stateGet("phase","") <> origin { RETURN _assistMidcourseHold("review-phase-changed"). }
    IF saved["status"] = "review" { RETURN _assistMccPrompt(saved). }
    IF (saved["status"] <> "approved" AND saved["status"] <> "declined")
            OR NOT assistSearchIdle()
            OR saved["body"] <> SHIP:BODY:NAME OR stateGet("assist_flight",LEXICON()):LENGTH > 0 {
        RETURN _assistMidcourseHold("wrong-context-or-interrupted-approval").
    }
    LOCAL nd IS 0.
    IF HASNODE { SET nd TO NEXTNODE. }
    LOCAL ctx IS assistSearchContext(nd,saved["ut"]).
    SET ctx["UT"] TO saved["ut"].
    SET ctx["EXPECTED"] TO saved["axes"].
    IF saved["seeded"] {
        IF HASNODE { RETURN _assistMidcourseHold("unexpected-node"). }
    } ELSE IF NOT assistSearchOwns(ctx) OR ALLNODES:LENGTH <> 1 {
        RETURN _assistMidcourseHold("original-node-changed").
    }
    LOCAL record IS saved:COPY.
    IF saved["status"] = "declined" {
        IF saved:HASKEY("air") AND saved["air"] {
            IF stateGet("duna_trial",LEXICON()):LENGTH > 0 OR _assistMccPolicy() <> saved["policy"] {
                RETURN _assistMidcourseHold("trial-or-policy-changed").
            }
            stateSet("duna_trial",LEXICON("step","armed","mission",saved["mission"],"launch",saved["launch"])).
        }
        SET record["status"] TO "done". SET record["declined"] TO TRUE.
        stateSet("assist_mcc_preview",record).
        RETURN TRUE.
    }
    IF ASSIST_MIDCOURSE_REVIEW <= 0 OR ASSIST_MIDCOURSE_PREVIEW <= 0
            OR TIME:SECONDS >= saved["expiry"] OR _assistMccPolicy() <> saved["policy"]
            OR NOT HOMECONNECTION:ISCONNECTED OR stateGet("duna_trial",LEXICON()):LENGTH > 0
            OR NOT xferSeq:CONTAINS("ASSIST") OR NOT xferSeq:CONTAINS("ASSIST_COAST")
            OR assistGoalMode(MISSION_ASSIST_ROUTE) <> "ORBIT" {
        RETURN _assistMidcourseHold("approval-expired-or-policy-changed").
    }
    IF origin = "CAPTURE" AND (SHIP:BODY <> targetBody OR NOT saved["seeded"]
            OR arrivalPatchPeUt(SHIP:ORBIT,TIME:SECONDS) <= saved["ut"]+300) {
        RETURN _assistMidcourseHold("arrival-window-changed").
    }
    LOCAL settings IS assistContinuationSettings().
    LOCAL bodies IS assistRouteBodies(MISSION_ASSIST_ROUTE).
    IF settings:LENGTH = 0 OR bodies:LENGTH <> MISSION_ASSIST_ROUTE:LENGTH {
        RETURN _assistMidcourseHold("invalid-continuation").
    }
    // An interrupted mutation is never an implicit permit on the next boot.
    SET record["status"] TO "started".
    stateSet("assist_mcc_preview",record).
    IF saved["seeded"] {
        SET nd TO NODE(saved["ut"],0,0,0).
        ADD nd.
        SET ctx["NODE"] TO nd.
        WAIT 0.1.
    }
    IF NOT assistSearchOwns(ctx) OR ALLNODES:LENGTH <> 1 OR NOT assistSearchIdle() {
        RETURN _assistMidcourseHold("ownership-lost").
    }
    LOCAL limits IS assistSearchLimits().
    SET limits["STOP_UT"] TO saved["expiry"].
    SET limits["RESERVE_DV"] TO MAX(limits["RESERVE_DV"],MAX(ASSIST_RESERVE_DV,MAX(CAPTURE_RESERVE_DV,BPLANE_CAPTURE_MARGIN))).
    SET limits["MIN_GAIN"] TO MAX(ASSIST_MIN_GAIN,limits["MIN_GAIN"]).
    LOCAL budget IS assistSearchBudget(limits).
    LOCAL direct IS assistPreviewDirect(nd,MISSION_ASSIST_ROUTE[bodies:LENGTH-1],budget,assistPreviewMissionFallback()).
    LOCAL cap IS _bplaneTrimCap(targetBody,MIN(ASSIST_DV_CAP,REFINE_BPLANE_DV_CAP)).
    LOCAL valid IS FALSE.
    IF direct["OK"] AND assistSearchOwns(ctx) AND ALLNODES:LENGTH = 1 AND assistSearchIdle() {
        SET ctx["DIRECT"] TO direct. SET ctx["LIMITS"] TO limits.
        SET ctx["BASE_HAS_ROUTE"] TO TRUE. SET ctx["PRICE_GUARD_DV"] TO saved["guard"].
        _assistSearchPut(ctx,saved["choice"]).
        WAIT 0.1.
        IF assistSearchOwns(ctx) AND ALLNODES:LENGTH = 1 AND assistSearchIdle() {
            LOCAL proof IS assistEvaluate(nd,MISSION_ASSIST_ROUTE,bodies).
            SET valid TO _assistSearchAdmissible(ctx,proof) AND nd:DELTAV:MAG > limits["MIN_BURN_DV"]
                AND nd:DELTAV:MAG <= cap AND proof["COST"] <= saved["total"]+1
                AND assistSearchTimeLeft(budget) AND assistSearchOwns(ctx) AND ALLNODES:LENGTH = 1 AND assistSearchIdle().
        }
    }
    IF NOT valid {
        IF _assistSearchRestore(ctx) AND saved["seeded"] { REMOVE nd. }
        RETURN _assistMidcourseHold("fresh-price-route-or-budget-failed").
    }
    LOCAL flight IS assistNewFlight(settings).
    SET flight["reserve"] TO limits["RESERVE_DV"].
    SET flight["mccMax"] TO MIN(saved["total"]+1,direct["COST"]-limits["MIN_GAIN"]-saved["guard"]).
    SET flight["mccCap"] TO cap.
    IF origin = "CAPTURE" { SET flight["arrivalPeUt"] TO arrivalPatchPeUt(SHIP:ORBIT,TIME:SECONDS). }
    IF saved:HASKEY("combined") AND saved["combined"] { SET flight["reviewPass"] TO TRUE. }
    SET flight["mccPolicy"] TO configLiteral(LIST(MISSION_ASSIST_ROUTE,settings)).
    _bplaneReserveCorrection(nd,targetBody).
    assistStorePlan(flight,nd).
    stateSaveReloadState("MCC_ASSIST","ASSIST","ASSIST_PLAN").
    stateRemove("assist_mcc_preview").
    REBOOT.
    RETURN FALSE.
}

// Follow the two existing cruise alarms. Never schedule a new wake or
// repeat a missed checkpoint. Legacy completed previews count as slot 0.
LOCAL FUNCTION _assistCruiseSlot {
    PARAMETER targetBody.
    LOCAL cruise IS stateGet("midcourse_cruise",LEXICON()).
    LOCAL pending IS stateGet("bplane_retry_wait",LEXICON()).
    LOCAL slot IS 0.
    IF cruise:LENGTH > 0 AND cruise["mission"] = stateGet("mission_id","")
            AND cruise["launch"] = stateGetNum("launch_time",0) AND cruise["target"] = targetBody:NAME {
        IF TIME:SECONDS >= cruise["first"] { SET slot TO 1. }
        IF TIME:SECONDS >= cruise["second"] { SET slot TO 2. }
    }
    IF pending:LENGTH > 0 {
        IF slot = 0 OR NOT pending:HASKEY("checkpoint") OR pending["checkpoint"] <> "cruise"
                OR pending["waiting"] OR pending["mission"] <> cruise["mission"]
                OR pending["launch"] <> cruise["launch"] OR pending["target"] <> targetBody:NAME
                OR pending["phase"] <> "REFINE_BPLANE" OR pending["wakeUt"] > TIME:SECONDS { RETURN -1. }
    }
    IF slot > 0 AND (NOT SHIP:ORBIT:HASNEXTPATCH OR SHIP:ORBIT:NEXTPATCH:BODY <> targetBody
            OR SHIP:ORBIT:NEXTPATCHETA <= 21600) { RETURN -1. }
    RETURN slot.
}

GLOBAL FUNCTION previewMidcourseAssist {
    PARAMETER targetBody.
    PARAMETER nd.
    PARAMETER checkOnly IS FALSE.
    LOCAL previous IS stateGet("assist_mcc_preview",LEXICON()).
    IF previous:HASKEY("status") AND previous["status"] <> "done" AND NOT _assistMidcourseBound(previous,targetBody) {
        RETURN _assistMidcourseHold("pending-review-mismatch").
    }
    IF _assistMidcourseBound(previous,targetBody) {
        IF previous["status"] = "started" { RETURN _assistMidcourseHold("interrupted-preview"). }
        IF previous["status"] <> "done" { RETURN _assistMccResume(previous,targetBody). }
        IF previous:HASKEY("declined") AND previous["declined"] { RETURN TRUE. }
    }
    IF checkOnly OR ASSIST_MIDCOURSE_PREVIEW <= 0 { RETURN TRUE. }
    LOCAL atCapture IS stateGet("phase","") = "CAPTURE".
    IF (NOT atCapture AND stateGet("phase","") <> "REFINE_BPLANE") OR missionTypeDetect() <> "interplanetary"
            OR MISSION_ASSIST_ROUTE:LENGTH < 2 { RETURN TRUE. }
    IF stateGet("duna_trial",LEXICON()):LENGTH > 0 { RETURN TRUE. }
    LOCAL slot IS 3.
    IF atCapture {
        IF SHIP:BODY <> targetBody OR targetBody:NAME <> "Duna" OR nd <> 0
                OR stateGet("assist_flight",LEXICON()):LENGTH > 0 { RETURN TRUE. }
    } ELSE { SET slot TO _assistCruiseSlot(targetBody). }
    IF slot < 0 { RETURN TRUE. }
    IF _assistMidcourseBound(previous,targetBody) {
        LOCAL lastSlot IS 0.
        IF previous:HASKEY("slot") { SET lastSlot TO previous["slot"]. }
        IF slot <= lastSlot OR (NOT atCapture AND TIME:SECONDS < previous["ut"]+21600) { RETURN TRUE. }
    }
    // Planetary transfers only, including their arrival checkpoint.
    IF NOT targetBody:HASBODY { RETURN TRUE. }
    IF targetBody:BODY:HASBODY OR (NOT atCapture AND SHIP:BODY <> targetBody:BODY) { RETURN TRUE. }
    LOCAL passReport IS "".
    IF DEFINED DUNA_HAS_PASS_PREVIEW {
        IF NOT atCapture AND assistSearchIdle() { SET passReport TO dunaPassReview("midcourse",nd). }
    }
    IF NOT HOMECONNECTION:ISCONNECTED {
        mLog("STATS assist-mcc decision=skip reason=no-archive-link"). RETURN TRUE.
    }
    IF WARP <> 0 {
        mLog("STATS assist-mcc decision=skip reason=timewarp-active"). RETURN TRUE.
    }
    IF ABORT { RETURN FALSE. }
    IF NOT assistSearchIdle() { RETURN _assistMidcourseHold("unsafe-controls"). }
    LOCAL seeded IS nd = 0.
    IF seeded { IF HASNODE { RETURN _assistMidcourseHold("unexpected-node"). } }
    ELSE {
        IF NOT HASNODE OR ALLNODES:LENGTH <> 1 { RETURN _assistMidcourseHold("node-count-changed"). }
        IF NEXTNODE <> nd { RETURN _assistMidcourseHold("node-changed"). }
    }
    LOCAL fallback IS assistPreviewMissionFallback().
    IF fallback:LENGTH = 0 {
        mLog("STATS assist-mcc decision=skip reason=unsupported-fallback"). RETURN TRUE.
    }
    LOCAL limits IS assistSearchLimits().
    SET limits["CHANGE_DV"] TO 50.
    IF DEFINED DUNA_HAS_PASS_PREVIEW {
        SET limits["PASS_ROUTE"] TO dunaPassRoute(MISSION_ASSIST_ROUTE,targetBody).
    }
    SET limits["RESERVE_DV"] TO MAX(limits["RESERVE_DV"],ASSIST_RESERVE_DV).
    SET limits["RESERVE_DV"] TO MAX(limits["RESERVE_DV"],MAX(CAPTURE_RESERVE_DV,BPLANE_CAPTURE_MARGIN)).
    IF atCapture {
        SET limits["CHANGE_DV"] TO MIN(50,_bplaneTrimCap(targetBody,MIN(REFINE_BPLANE_DV_CAP,ASSIST_DV_CAP))).
        IF limits["CHANGE_DV"] <= limits["MIN_BURN_DV"] { RETURN TRUE. }
    }
    LOCAL nodeDv IS 0.
    IF NOT seeded { SET nodeDv TO nd:DELTAV:MAG. }
    LOCAL duration IS arrivalBurnSeconds(nodeDv+limits["CHANGE_DV"]).
    IF NOT (duration >= 0 AND duration < 1e30) {
        mLog("STATS assist-mcc decision=skip reason=unavailable-burn-duration"). RETURN TRUE.
    }
    LOCAL epoch IS TIME:SECONDS+600+duration/2.
    IF NOT seeded { SET epoch TO nd:TIME. }
    ELSE IF NOT atCapture { SET epoch TO MAX(epoch,TIME:SECONDS+arrivalCorrectionLead(duration)). }
    SET limits["STOP_UT"] TO epoch-duration/2-180.
    // Do not consume final approach time or a nearly due correction.
    LOCAL boundary IS 0.
    IF atCapture { SET boundary TO arrivalPatchPeUt(SHIP:ORBIT,TIME:SECONDS)-300. }
    ELSE IF SHIP:ORBIT:HASNEXTPATCH { SET boundary TO TIME:SECONDS+SHIP:ORBIT:NEXTPATCHETA. }
    IF NOT (limits["STOP_UT"] > TIME:SECONDS+limits["GAME_SECONDS"]+5
            AND epoch+duration/2+SOI_BUFFER_TIME < boundary) {
        mLog("STATS assist-mcc decision=skip reason=insufficient-time"). RETURN TRUE.
    }
    LOCAL owner IS assistSearchContext(nd,epoch).
    LOCAL reportState IS diagnosticArchiveOpen("assistmcc").
    IF NOT reportState["READY"] { RETURN TRUE. }
    diagnosticArchiveLine(reportState,"STATS assist-mcc schema=1 mode=preview-only ut=" + TIME:SECONDS
        + " phase=" + owner["PHASE"] + " mission=" + owner["MISSION"] + " target=" + targetBody:NAME
        + " slot=" + slot + " seeded=" + seeded + " nodeUt=" + epoch + " originalAxes=" + configLiteral(owner["BASE"])
        + " referencePolicy=bounded-native-drift-v2").
    diagnosticArchiveLine(reportState,"STATS assist-mcc policy route=" + configLiteral(MISSION_ASSIST_ROUTE)
        + " fallback=" + configLiteral(fallback) + " reserve=" + limits["RESERVE_DV"]
        + " changeDv=" + limits["CHANGE_DV"] + " scienceExtraDv=0 stopUt=" + limits["STOP_UT"]
        + " maxTrials=" + limits["TRIALS"] + " maxPositions=" + limits["POSITIONS"]).
    IF passReport <> "" { diagnosticArchiveLine(reportState,passReport). }
    IF NOT reportState["COMPLETE"] { RETURN TRUE. }
    LOCAL record IS LEXICON("mission",owner["MISSION"],"launch",owner["LAUNCH"],
        "vehicle",stateGet("vehicle",""),"target",targetBody:NAME,"status","started",
        "slot",slot,"body",SHIP:BODY:NAME,"ut",epoch,"axes",owner["BASE"],"seeded",seeded,"report",reportState["PATH"]).
    // Save before the first mutation. A reboot cannot silently repeat an
    // interrupted experiment, even if its temporary node survived.
    stateSet("assist_mcc_preview",record).
    IF NOT assistSearchContextBound(owner) OR NOT assistSearchIdle() {
        RETURN _assistMidcourseHold("context-changed-before-search").
    }
    IF seeded {
        IF HASNODE { RETURN _assistMidcourseHold("node-appeared-before-seed"). }
        SET nd TO NODE(epoch,0,0,0).
        ADD nd.
        SET owner["NODE"] TO nd.
        WAIT 0.1.
    }
    IF NOT assistSearchOwns(owner) OR ALLNODES:LENGTH <> 1 { RETURN _assistMidcourseHold("node-changed-before-search"). }
    assistPreviewPatchRows(nd,reportState).
    LOCAL startedGame IS TIME:SECONDS.
    LOCAL startedWall IS KUNIVERSE:REALTIME.
    LOCAL FUNCTION direct {
        PARAMETER originalNode.
        PARAMETER terminal.
        PARAMETER budget.
        RETURN assistPreviewDirect(originalNode,terminal,budget,fallback).
    }
    LOCAL result IS searchAssistNode(nd,MISSION_ASSIST_ROUTE,assistPreviewSeekIndex(nd,MISSION_ASSIST_ROUTE),direct@,limits).
    assistPreviewResult(result,reportState).
    IF result:HASKEY("PASS_SAMPLE") AND result["RESTORED"] AND NOT result["CANCELLED"] {
        LOCAL sample IS result["PASS_SAMPLE"].
        diagnosticArchiveLine(reportState,"STATS assist-mcc atmosphericGeometryOnly=True "
            + configLiteral(sample) + " noBurn=True").
        SET passReport TO dunaPassCompare(targetBody,sample["pe"],sample["ecc"],"midcourse-trial","Ike","parking").
        IF passReport <> "" { diagnosticArchiveLine(reportState,passReport). }
    }
    diagnosticArchiveLine(reportState,"STATS assist-mcc elapsed gameSeconds=" + (TIME:SECONDS-startedGame)
        + " wallSeconds=" + (KUNIVERSE:REALTIME-startedWall) + " candidateInstalled=False").
    LOCAL verified IS diagnosticArchiveClose(reportState,"ASSIST MCC").
    // Report I/O can itself span a takeover; recheck ownership after it.
    IF NOT result["RESTORED"] OR NOT assistSearchOwns(owner) OR ALLNODES:LENGTH <> 1
            OR maneuverBurnInterrupted() OR NOT (SHIP:THRUST <= 0.001
                AND SHIP:CONTROL:MAINTHROTTLE <= 0 AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0) {
        RETURN _assistMidcourseHold("restoration-unverified").
    }
    IF seeded { REMOVE nd. WAIT 0.1. }
    // A compute-budget expiry is an ordinary no-result when ownership and
    // idle controls are verified. It must not hold an otherwise safe MCC.
    SET record TO record:COPY.
    SET record["status"] TO "done". SET record["candidate"] TO result["OK"].
    stateSet("assist_mcc_preview",record).
    IF NOT assistSearchContextBound(owner) OR NOT assistSearchIdle() {
        RETURN _assistMidcourseHold("context-changed-after-preview").
    }
    IF seeded { IF HASNODE { RETURN _assistMidcourseHold("node-appeared-after-cleanup"). } }
    ELSE { IF NOT assistSearchOwns(owner) OR ALLNODES:LENGTH <> 1 { RETURN _assistMidcourseHold("node-changed-after-report"). } }
    IF ASSIST_MIDCOURSE_REVIEW > 0 AND result["OK"] AND verified
            AND assistGoalMode(MISSION_ASSIST_ROUTE) = "ORBIT"
            AND stateGet("duna_trial",LEXICON()):LENGTH = 0 {
        LOCAL cost IS assistSearchMagnitude(result["AXES"]).
        IF cost > limits["MIN_BURN_DV"] AND cost <= _bplaneTrimCap(targetBody,MIN(REFINE_BPLANE_DV_CAP,ASSIST_DV_CAP))
                AND result["COST"]+MAX(25,ASSIST_MIN_GAIN)+result["PRICE_GUARD_DV"] <= result["DIRECT_COST"]
                AND TIME:SECONDS < limits["STOP_UT"] AND assistContinuationSettings():LENGTH > 0 {
            SET record TO record:COPY.
            SET record["status"] TO "review".
            SET record["policy"] TO _assistMccPolicy().
            SET record["choice"] TO result["AXES"].
            SET record["legs"] TO result["LEGS"].
            SET record["total"] TO result["COST"].
            SET record["direct"] TO result["DIRECT_COST"].
            SET record["guard"] TO result["PRICE_GUARD_DV"].
            SET record["expiry"] TO limits["STOP_UT"].
            stateSet("assist_mcc_preview",record).
            RETURN _assistMccPrompt(record).
        }
    }
    mLogSummary("STATS assist-mcc decision=continue-direct candidate=" + result["OK"]
        + " slot=" + slot + " seeded=" + seeded + " report=" + reportState["PATH"]).
    RETURN TRUE.
}
