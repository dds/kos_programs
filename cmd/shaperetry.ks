// Replan SHAPE or LAND_PREP from the achieved orbit after an interrupted burn.
// RUNPATH("0:/cmd/shaperetry.ks"). Then REBOOT. Does not ignite or advance.
// Pass "unflown" to explicitly cancel an owned, never-ignited scheduled trim.
@LAZYGLOBAL OFF.
PARAMETER mode IS "interrupted".

LOCAL FUNCTION _cmdShaperetry {
    RUNPATH("1:/lib/boot_lib").
    bootPreamble().
    IF mode <> "interrupted" AND mode <> "unflown" {
        PRINT "Use interrupted (default) or unflown. Nothing changed.". RETURN.
    }
    LOCAL hadNode IS HASNODE.
    LOCAL FUNCTION ready {
        LOCAL floorAlt IS 0.
        IF SHIP:BODY:ATM:EXISTS { SET floorAlt TO SHIP:BODY:ATM:HEIGHT. }
        LOCAL phase_ IS stateGet("phase","").
        LOCAL expectedStarted IS "true".
        IF mode = "unflown" {
            SET expectedStarted TO "false".
            IF SHIP <> KUNIVERSE:ACTIVEVESSEL OR HASNODE <> hadNode
                    OR stateGet("mission_id","") = "" OR stateGetNum("launch_time",0) <= 0
                    OR stateGet("burn_mission_id","") <> stateGet("mission_id","")
                    OR stateGetNum("burn_launch_time",-1) <> stateGetNum("launch_time",0)
                    OR stateGet("burn_started","") <> "false" OR stateGet("burn_status","") <> "" {
                PRINT "Check active vessel, launch and unflown mission ownership.".
                RETURN FALSE.
            }
            LOCAL savedDv IS stateGetNum("burn_dv",-1).
            LOCAL savedUt IS stateGetNum("burn_node_time",-1).
            LOCAL startUt IS stateGetNum("burn_start_time",-1).
            IF NOT (savedDv > 0 AND savedDv < 1e30 AND savedUt < 1e30
                    AND savedUt >= startUt AND startUt >= stateGetNum("launch_time",0)) { RETURN FALSE. }
            IF HASNODE {
                IF ALLNODES:LENGTH <> 1 { PRINT "Multiple nodes present.". RETURN FALSE. }
                LOCAL nd IS NEXTNODE.
                // Cancellation identifies the planned axes. The live burn
                // vector is recomputed against the vessel's current orbit.
                LOCAL axesDv IS SQRT(nd:RADIALOUT^2+nd:NORMAL^2+nd:PROGRADE^2).
                LOCAL stamp IS stateGet("burn_shape_node",LIST()).
                LOCAL drift IS 0.001.
                IF stamp:LENGTH = 4 { SET drift TO MAX(drift,MIN(0.05,axesDv*0.0001)). }
                IF NOT (ABS(axesDv-savedDv) <= drift AND ABS(nd:TIME-savedUt) < 0.5) {
                    PRINT "Node mismatch. UT offset="+(nd:TIME-savedUt)+" dV offset="+(axesDv-savedDv).
                    RETURN FALSE.
                }
                IF stamp:LENGTH > 0 AND NOT (stamp:LENGTH = 4 AND ABS(nd:TIME-stamp[0]) < 0.001
                        AND ABS(nd:RADIALOUT-stamp[1]) < 0.001 AND ABS(nd:NORMAL-stamp[2]) < 0.001
                        AND ABS(nd:PROGRADE-stamp[3]) < 0.001) {
                    PRINT "Node direction or time changed.". RETURN FALSE.
                }
            } ELSE IF ALLNODES:LENGTH <> 0 { RETURN FALSE. }
        }
        RETURN (phase_ = "SHAPE" OR phase_ = "LAND_PREP")
            AND stateGet("burn_phase","") = phase_
            AND stateGet("burn_body","") = SHIP:BODY:NAME
            AND stateGet("burn_pending","false") = "true"
            AND stateGet("burn_started","false") = expectedStarted
            AND SHIP:STATUS = "ORBITING" AND SHIP:PERIAPSIS > floorAlt
            AND SHIP:ORBIT:ECCENTRICITY >= 0 AND SHIP:ORBIT:ECCENTRICITY < 1
            AND NOT SHIP:ORBIT:HASNEXTPATCH
            AND NOT ABORT AND SHIP:THRUST <= 0.001
            AND SHIP:CONTROL:MAINTHROTTLE <= 0 AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0.
    }
    LOCAL FUNCTION resetShape {
        IF NOT ready() {
            PRINT "Retry refused. Nothing changed. mode="+mode+" phase="+stateGet("phase","")
                +" burn="+stateGet("burn_phase","")+" pending="+stateGet("burn_pending","")
                +" started="+stateGet("burn_started","")+" status="+stateGet("burn_status","").
            PRINT "Body="+SHIP:BODY:NAME+" saved="+stateGet("burn_body","")+" orbit="+SHIP:STATUS
                +" nextPatch="+SHIP:ORBIT:HASNEXTPATCH+" node="+HASNODE+" abort="+ABORT.
            PRINT "Thrust="+SHIP:THRUST+" throttle="+SHIP:CONTROL:MAINTHROTTLE
                +" pilot="+SHIP:CONTROL:PILOTMAINTHROTTLE.
            RETURN FALSE.
        }
        SET WARP TO 0.
        WAIT UNTIL KUNIVERSE:TIMEWARP:ISSETTLED.
        IF NOT ready() {
            PRINT "Vehicle state changed while settling warp; node and state preserved.".
            RETURN FALSE.
        }
        IF HASNODE {
            LOCAL nodeUt IS NEXTNODE:TIME.
            IF NOT (ABS(nodeUt - stateGetNum("burn_node_time",-1)) < 0.5) {
                PRINT "Remaining node does not match the interrupted SHAPE burn. Nothing changed.".
                PRINT "Inspect it; if it is an unwanted SHAPE retry node, REMOVE NEXTNODE. then run this command again.".
                RETURN FALSE.
            }
            REMOVE NEXTNODE.
        }
        IF mode = "unflown" AND ADDONS:KAC:AVAILABLE {
            LOCAL alarmUt IS stateGetNum("burn_start_time",-1)-60.
            FOR alarm_ IN LISTALARMS("All") {
                IF alarm_:NAME = kacShipAlarmName("Burn") AND ABS(alarm_:TIME-alarmUt) < 60 {
                    DELETEALARM(alarm_:ID).
                }
            }
        }
        // A stamped retask reserved this burn before the wait. Release
        // only that reservation, never a flown or unstamped charge.
        LOCAL credit IS 0.
        LOCAL spent IS stateGetNum("shape_budget_spent",-1).
        IF mode = "unflown" AND stateGet("phase","") = "SHAPE"
                AND stateGet("burn_shape_target","") <> ""
                AND stateGet("shape_budget_id","") = SHIP:BODY:NAME+":"+stateGetNum("launch_time",0) {
            LOCAL stamp IS stateGet("burn_shape_node",LIST()).
            IF stamp:LENGTH = 4 AND ABS(stamp[0]-stateGetNum("burn_node_time",-1)) < 0.001 {
                LOCAL planned IS SQRT(stamp[1]^2+stamp[2]^2+stamp[3]^2).
                LOCAL saved IS stateGetNum("burn_dv",-1).
                IF planned > 0 AND planned <= spent+0.001 AND spent < 1e30
                        AND ABS(planned-saved) <= MAX(0.001,MIN(0.05,planned*0.0001)) {
                    SET credit TO MIN(spent,MIN(planned,saved)).
                }
            }
        }
        // Consume the attempt first so a reboot cannot issue credit twice.
        // bootPreamble restores any interrupted CPU setting before clearing it.
        stateRemovePrefix("burn_").
        IF credit > 0 {
            stateSet("shape_budget_spent",spent-credit).
            PRINT "Released unflown reservation "+ROUND(credit,3)+" m/s. Prior charges retained.".
        }
        mLog("STATS shape retry reset=True phase="+stateGet("phase","")+" replan=achieved-orbit releasedDv="+credit).
        RETURN TRUE.
    }
    IF resetShape() {
        PRINT "Orbit-shaping attempt cleared; achieved orbit and mission budget retained.".
        PRINT "REBOOT. to load updates and plan remaining corrections. No burn started here.".
    }
}

_cmdShaperetry().
