// Record a decision only. Reboot revalidates before any ignition.
// RUNPATH("0:/cmd/assistmcc.ks",1). REBOOT. Use 0 to disable.
@LAZYGLOBAL OFF.
PARAMETER enabled IS 1.

LOCAL FUNCTION _cmdAssistmcc {
    LOCAL fly IS enabled = "approve" OR enabled = "combined".
    LOCAL decision IS fly OR enabled = "decline" OR enabled = "air".
    IF NOT decision AND enabled <> 0 AND enabled <> 1 { PRINT "Use 1 or 0 for previews, approve, combined, air or decline for a pending proposal.". RETURN. }
    RUNPATH("1:/lib/boot_lib").
    bootPreamble().
    IF stateGet("mission_id","") = "" { PRINT "No selected mission. Nothing changed.". RETURN. }
    IF decision {
        LOCAL record IS stateGet("assist_mcc_preview",LEXICON()):COPY.
        LOCAL phase IS "REFINE_BPLANE".
        IF record:HASKEY("slot") AND record["slot"] = 3 { SET phase TO "CAPTURE". }
        IF stateGet("phase","") <> phase OR NOT record:HASKEY("status")
                OR (record["status"] <> "review" AND record["status"] <> "approved"
                    AND NOT (phase = "CAPTURE" AND enabled = "decline" AND record["status"] = "started"))
                OR record["mission"] <> stateGet("mission_id","") OR record["vehicle"] <> stateGet("vehicle","")
                OR record["launch"] <> stateGetNum("launch_time",0) OR (record:HASKEY("body") AND record["body"] <> SHIP:BODY:NAME) {
            PRINT "No pending assist for this flight.". RETURN.
        }
        IF phase = "CAPTURE" {
            IF enabled <> "decline" OR SHIP:BODY:NAME <> "Duna" OR SHIP <> KUNIVERSE:ACTIVEVESSEL
                    OR ABORT OR WARP <> 0 OR HASNODE OR stateGet("burn_pending","false") = "true"
                    OR SHIP:THRUST > 0.001 OR SHIP:CONTROL:MAINTHROTTLE > 0 OR SHIP:CONTROL:PILOTMAINTHROTTLE > 0
                    OR stateGet("assist_flight",LEXICON()):LENGTH > 0 OR NOT record["seeded"] {
                PRINT "Use the arrival menu. Decline requires idle Duna CAPTURE and no pending node or burn.". RETURN.
            }
            SET record["status"] TO "done". SET record["declined"] TO TRUE.
            stateSet("assist_mcc_preview",record).
            stateSet("duna_arrival_seen",record["mission"]+":"+record["launch"]).
            PRINT "Arrival preview declined. REBOOT for powered capture.". RETURN.
        }
        IF enabled = "combined" OR enabled = "air" {
            IF record["vehicle"] <> "Espoir" OR record["target"] <> "Duna"
                    OR record["legs"]:LENGTH <> 2 OR (enabled = "combined" AND record["legs"][1]["BODY"] <> "Duna") {
                PRINT "No matching Duna pass review option.". RETURN.
            }
        }
        IF fly AND (TIME:SECONDS >= record["expiry"] OR ABORT OR WARP <> 0) {
            PRINT "Expired, Abort or warp active. Decline or replan.". RETURN.
        }
        SET record["status"] TO "declined".
        IF fly { SET record["status"] TO "approved". }
        SET record["combined"] TO enabled = "combined".
        SET record["air"] TO enabled = "air".
        stateSet("assist_mcc_preview",record).
        PRINT "Decision saved. REBOOT. to revalidate. No burn started.". RETURN.
    }
    missionOverrideUpdate(LEXICON("ASSIST_MIDCOURSE_PREVIEW",enabled)).
    PRINT "Midcourse assist preview saved: enabled=" + enabled + ". REBOOT. to apply.".
    PRINT "One preview per eligible cruise checkpoint. New routes need approval.".
}

_cmdAssistmcc().
