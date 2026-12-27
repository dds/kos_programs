// Discard only the next UNFLOWN landing node; keep target/mission/overrides.
// RUNPATH("0:/cmd/deorbitretry.ks"). Then REBOOT to replan the saved target.
@LAZYGLOBAL OFF.

LOCAL FUNCTION _cmdDeorbitretry {
    RUNPATH("1:/lib/boot_lib").
    bootPreamble().
    LOCAL FUNCTION ready {
        LOCAL phase IS stateGet("phase","").
        IF phase = "KSC_DEORBIT" {
            IF SHIP:BODY:NAME <> "Kerbin" OR SHIP:PERIAPSIS <= SHIP:BODY:ATM:HEIGHT+1000
                    OR SHIP <> KUNIVERSE:ACTIVEVESSEL OR stateGet("burn_pending","false") = "true"
                    OR stateGet("burn_started","false") = "true" { RETURN FALSE. }
            IF HASNODE {
                LOCAL plan IS stateGet("atmo_deorbit_plan",LEXICON()).
                IF ALLNODES:LENGTH <> 1 OR NOT plan:HASKEY("phase") OR plan["phase"] <> phase
                        OR NOT plan:HASKEY("mission") OR plan["mission"] <> stateGet("mission_id","")
                        OR NOT plan:HASKEY("launch") OR plan["launch"] <> stateGetNum("launch_time",-1)
                        OR NOT plan:HASKEY("body") OR plan["body"] <> SHIP:BODY:NAME
                        OR NOT plan:HASKEY("ut") OR NOT plan:HASKEY("normal")
                        OR NOT plan:HASKEY("prograde") { RETURN FALSE. }
                LOCAL candidate IS NEXTNODE.
                IF NOT (ABS(candidate:TIME-plan["ut"]) < 0.00001 AND ABS(candidate:RADIALOUT) < 0.00001
                        AND ABS(candidate:NORMAL-plan["normal"]) < 0.00001
                        AND ABS(candidate:PROGRADE-plan["prograde"]) < 0.00001) { RETURN FALSE. }
            }
        }
        RETURN ((phase = "LAND_DEORBIT"
                AND (SHIP:BODY:NAME = "Mun" OR SHIP:BODY:NAME = "Minmus" OR SHIP:BODY:NAME = "Ike"))
                OR ((phase = "ATMO_DEORBIT" OR phase = "KSC_DEORBIT") AND SHIP:BODY:ATM:EXISTS AND SHIP:PERIAPSIS > SHIP:BODY:ATM:HEIGHT))
            AND SHIP:STATUS = "ORBITING" AND SHIP:PERIAPSIS > 0
            AND SHIP:ORBIT:ECCENTRICITY >= 0 AND SHIP:ORBIT:ECCENTRICITY < 1
            AND NOT SHIP:ORBIT:HASNEXTPATCH
            AND stateGet("deorbit_burn_started","false") <> "true"
            AND NOT (stateGet("burn_pending","false") = "true"
                AND stateGet("burn_started","false") = "true")
            AND NOT ABORT AND SHIP:THRUST <= 0.001
            AND SHIP:CONTROL:MAINTHROTTLE <= 0 AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0.
    }
    IF NOT ready() {
        PRINT "Retry requires an unflown deorbit, stable orbit and idle controls. KSC requires no node or its single unchanged planned node. Nothing changed.".
        RETURN.
    }
    SET WARP TO 0.
    WAIT UNTIL KUNIVERSE:TIMEWARP:ISSETTLED.
    IF NOT ready() {
        PRINT "Vehicle state changed while settling warp; node and mission preserved.".
        RETURN.
    }
    IF HASNODE {
        LOCAL nd IS NEXTNODE.
        // Capture suffixes before REMOVE: a detached node cannot be read.
        LOCAL nodeUt IS nd:TIME.
        LOCAL nodeDv IS nd:DELTAV:MAG.
        REMOVE nd.
        mLog("STATS deorbit retry removed=True nodeUt=" + nodeUt + " dv=" + nodeDv
            + " targetPreserved=True phase=" + stateGet("phase","")).
        IF ADDONS:KAC:AVAILABLE {
            LOCAL alarmName IS kacShipAlarmName("Deorbit burn").
            FOR alarm IN LISTALARMS("All") {
                IF alarm:NAME = alarmName { DELETEALARM(alarm:ID). }
            }
        }
    }
    IF stateGet("phase","") = "ATMO_DEORBIT" OR stateGet("phase","") = "KSC_DEORBIT" { stateRemove("atmo_deorbit_plan"). }
    PRINT "Saved landing target, mission/return sequence and all overrides preserved.".
    IF HASNODE {
        PRINT "Another maneuver remains and was preserved. Review it before rebooting.".
    } ELSE {
        PRINT "REBOOT. to plan and execute a new deorbit for the saved target. No burn started here.".
    }
}

_cmdDeorbitretry().
