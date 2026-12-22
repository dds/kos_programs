// Record a decision only. Reboot revalidates before any ignition.
// RUNPATH("0:/cmd/assistmcc.ks",1). REBOOT. Use 0 to disable.
@LAZYGLOBAL OFF.
PARAMETER enabled IS 1.

LOCAL FUNCTION _cmdAssistmcc {
    LOCAL decision IS enabled = "approve" OR enabled = "decline".
    IF NOT decision AND enabled <> 0 AND enabled <> 1 { PRINT "Use 1 or 0 for previews, approve or decline for a pending proposal.". RETURN. }
    RUNPATH("1:/lib/boot_lib").
    bootPreamble().
    IF stateGet("mission_id","") = "" { PRINT "No selected mission. Nothing changed.". RETURN. }
    IF decision {
        LOCAL record IS stateGet("assist_mcc_preview",LEXICON()):COPY.
        IF stateGet("phase","") <> "REFINE_BPLANE" OR NOT record:HASKEY("status")
                OR (record["status"] <> "review" AND record["status"] <> "approved")
                OR record["mission"] <> stateGet("mission_id","") OR record["vehicle"] <> stateGet("vehicle","")
                OR record["launch"] <> stateGetNum("launch_time",0) OR record["body"] <> SHIP:BODY:NAME {
            PRINT "No pending assist for this flight.". RETURN.
        }
        IF enabled = "approve" AND (TIME:SECONDS >= record["expiry"] OR ABORT OR WARP <> 0) {
            PRINT "Expired, Abort or warp active. Decline or replan.". RETURN.
        }
        SET record["status"] TO "declined".
        IF enabled = "approve" { SET record["status"] TO "approved". }
        stateSet("assist_mcc_preview",record).
        PRINT "Decision saved. REBOOT. to revalidate. No burn started.". RETURN.
    }
    missionOverrideUpdate(LEXICON("ASSIST_MIDCOURSE_PREVIEW",enabled)).
    PRINT "Midcourse assist preview saved: enabled=" + enabled + ". REBOOT. to apply.".
    PRINT "One diagnostic search per mission leg; any new route requires separate approval.".
}

_cmdAssistmcc().
