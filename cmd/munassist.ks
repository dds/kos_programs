// Optional pause at XING and a read-only Kerbin -> Mun -> Minmus survey.
// Default survey has no nodes. Explicit trace uses temporary nodes only.
@LAZYGLOBAL OFF.
PARAMETER action IS "preview".
PARAMETER departUt IS 0, munUt IS 0, arrivalUt IS 0.

// Removing a map node does not remove the maneuver executor's saved wait.
// Explain the interlock without changing the attempt or creating probe nodes.
LOCAL FUNCTION _maBlocked {
    IF SHIP <> KUNIVERSE:ACTIVEVESSEL { PRINT "Select this craft before running Mun assist.". RETURN. }
    LOCAL pending IS stateGet("burn_pending","false").
    LOCAL started IS stateGet("burn_started","").
    LOCAL phase IS stateGet("burn_phase","").
    LOCAL report IS diagnosticArchiveOpen("munassist").
    diagnosticArchiveLine(report,"STATS munassist blocked action="+action+" node="+HASNODE
        +" pending="+pending+" started="+started+" burnPhase="+phase
        +" savedNodeUT="+stateGetNum("burn_node_time",-1)+" dv="+ROUND(stateGetNum("burn_dv",0),2)).
    diagnosticArchiveLine(report,"Abort="+ABORT+" warp="+WARP+" settled="+KUNIVERSE:TIMEWARP:ISSETTLED
        +" thrust="+SHIP:THRUST+" throttle="+SHIP:CONTROL:MAINTHROTTLE
        +" pilot="+SHIP:CONTROL:PILOTMAINTHROTTLE).
    IF NOT sampleControlsIdle() {
        diagnosticArchiveLine(report,"Wait at 1x with Abort clear, thrust and both throttles zero.").
    } ELSE IF HASNODE {
        diagnosticArchiveLine(report,"Inspect the existing map node before tracing. No node removed.").
    } ELSE IF pending = "true" AND started = "false" AND phase = "XING" AND stateGet("phase","") = "XING"
            AND stateGet("burn_body","") = "Kerbin" AND stateGet("burn_mission_id","") = stateGet("mission_id","")
            AND stateGetNum("burn_launch_time",-1) = stateGetNum("launch_time",0) {
        diagnosticArchiveLine(report,"Saved XING wait without a node. ONLY if no departure thrust was applied:").
        diagnosticArchiveLine(report,"RUNPATH("+CHAR(34)+"0:/cmd/transferretry.ks"+CHAR(34)+").").
        diagnosticArchiveLine(report,"Then retry Mun assist here without rebooting.").
    } ELSE {
        diagnosticArchiveLine(report,"Inspect the saved burn with cmd/burnreport.ks before proceeding.").
    }
    diagnosticArchiveClose(report,"MUN ASSIST").
}

LOCAL FUNCTION _cmdMunassist {
    IF NOT HOMECONNECTION:ISCONNECTED OR SHIP:BODY:NAME <> "Kerbin" {
        PRINT "Requires a link at Kerbin.". RETURN.
    }
    RUNPATH("1:/lib/boot_lib").
    bootLibLoad("core").
    RUNONCEPATH("0:/lib/sample_storage.ks").
    LOCAL mid IS stateGet("mission_id","").
    IF mid = "" OR stateGet("target","") <> "MINMUS" {
        PRINT "Select a Minmus mission. Current target: "+stateGet("target","unset")+".".
        RETURN.
    }
    IF stateGetNum("burn_departure_time",-1) >= 0 {
        PRINT "Departure already recorded. Run the preview before the transfer burn.". RETURN.
    }
    RUNONCEPATH("0:/lib/diagnostic_log.ks").
    IF NOT sampleIdle() { _maBlocked(). RETURN. }
    IF action = "pause" AND SHIP:STATUS = "PRELAUNCH" AND stateGet("phase","") = "PRELAUNCH" {
        stateSet("munassist_pause",mid).
        PRINT "One stop requested before XING. REBOOT. for normal launch.".
        RETURN.
    }
    IF (action <> "preview" AND action <> "trace") OR stateGet("phase","") <> "XING" OR SHIP:STATUS <> "ORBITING"
            OR SHIP:ORBIT:HASNEXTPATCH OR SHIP:PERIAPSIS <= SHIP:BODY:ATM:HEIGHT
            OR SHIP:APOAPSIS > 150000 OR SHIP:ORBIT:ECCENTRICITY > 0.02 OR SHIP:ORBIT:INCLINATION > 10 {
        PRINT "Use pause at held PRELAUNCH, or preview at stopped XING in near-circular low Kerbin orbit.". RETURN.
    }
    RUNONCEPATH("0:/lib/lambert.ks").
    RUNONCEPATH("0:/lib/aerobrake_ap_math.ks").
    RUNONCEPATH("0:/lib/sample_return_math.ks").
    RUNONCEPATH("0:/lib/solar_assist.ks").
    RUNONCEPATH("0:/lib/mun_survey.ks").
    LOCAL nowUt IS TIME:SECONDS.
    LOCAL ctx IS munSurveyContext().
    // Manual previews can run after the XING globals have gone out of scope.
    IF stateGet("vehicle","") = "4A1" AND (mid = "minmus_lander" OR mid = "minmus_orbit") {
        SET ctx["captureAlt"] TO 12000.
    }
    LOCAL via IS ctx["via"].
    IF action = "trace" {
        IF NOT (departUt > nowUt+600 AND departUt <= ctx["last"]
                AND munUt > departUt+3600 AND munUt < departUt+via:ORBIT:PERIOD
                AND arrivalUt > munUt+12000 AND arrivalUt < munUt+ctx["dest"]:ORBIT:PERIOD) {
            PRINT "Trace needs future departure, Mun and Minmus UTs from a preview. Leave 10 minutes before departure.".
            RETURN.
        }
        RUNONCEPATH("0:/lib/rendezvous_geometry.ks").
        RUNONCEPATH("0:/lib/arrival_policy.ks").
        RUNONCEPATH("0:/lib/assist_route.ks").
        RUNONCEPATH("0:/lib/flyby_fit.ks").
        RUNONCEPATH("0:/lib/flyby_trace.ks").
        RUNONCEPATH("0:/lib/mun_trace.ks").
        munTrace(ctx,departUt,munUt,arrivalUt).
        RETURN.
    }
    IF munSurvey(ctx) { PRINT "No node created. REBOOT. resumes XING route selection.". }
}

_cmdMunassist().
