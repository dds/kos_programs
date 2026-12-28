// One reaction-wheel attempt from the surface review prompt. No propulsion,
// staging, gear changes or mission advance. Quicksave before trying.
// RUNPATH("0:/cmd/rightlander.ks").
@LAZYGLOBAL OFF.

LOCAL FUNCTION _rlIdle {
    PARAMETER craftRef, slot.
    RETURN craftRef = SHIP AND SHIP = KUNIVERSE:ACTIVEVESSEL
        AND NOT ABORT AND NOT HASNODE AND WARP = 0 AND KUNIVERSE:TIMEWARP:ISSETTLED
        AND NOT SAS AND NOT RCS AND GEAR AND STAGE:NUMBER = slot
        AND SHIP:THRUST <= 0.001 AND SHIP:CONTROL:MAINTHROTTLE <= 0
        AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0 AND SHIP:CONTROL:PILOTROTATION:MAG < 0.05.
}

LOCAL FUNCTION _rlTilt {
    RETURN VANG(SHIP:FACING:FOREVECTOR,SHIP:UP:VECTOR).
}

LOCAL FUNCTION _rlRest {
    RETURN SHIP:STATUS = "LANDED" AND SHIP:VELOCITY:SURFACE:MAG < 0.15
        AND SHIP:ANGULARVEL:MAG*CONSTANT:RADTODEG < 1.
}

LOCAL FUNCTION _cmdRightlander {
    RUNONCEPATH("1:/lib/state").
    LOCAL craftRef IS SHIP.
    LOCAL slot IS STAGE:NUMBER.
    IF stateGet("phase","") <> "SURFACE_REVIEW" OR SHIP:BODY:ATM:EXISTS
            OR stateGet("burn_pending","false") = "true" OR stateGet("burn_started","false") = "true"
            OR stateGet("deorbit_burn_started","false") = "true" {
        PRINT "Requires airless SURFACE_REVIEW without a pending burn.". RETURN.
    }
    LOCAL startTilt IS _rlTilt().
    PRINT "Tilt from vertical "+ROUND(startTilt,1)+" deg. Wheel only.".
    IF NOT (startTilt > 8 AND startTilt < 120) {
        PRINT "Outside 8 to 120 degree recovery range. No steering.". RETURN.
    }
    LOCAL charge IS 0.
    FOR res IN SHIP:RESOURCES {
        IF res:NAME = "ElectricCharge" { SET charge TO charge+res:AMOUNT. }
    }
    LOCAL hasWheel IS FALSE.
    FOR p IN SHIP:PARTS {
        IF p:HASMODULE("ModuleReactionWheel") { SET hasWheel TO TRUE. }
    }
    IF NOT hasWheel OR charge < 20 { PRINT "Check wheel and battery (20 EC minimum).". RETURN. }
    IF NOT _rlIdle(craftRef,slot) OR NOT _rlRest() {
        PRINT "Set 1x, SAS/RCS off, gear down, Abort clear, no node. Settle at zero throttle.". RETURN.
    }
    IF TERMINAL:INPUT:HASCHAR { PRINT "Clear terminal input and retry.". RETURN. }
    PRINT "Trying once. Any terminal key stops steering.".
    // Snapshot the shortest lift without asking for an arbitrary roll.
    LOCAL initialFacing IS SHIP:FACING.
    LOCAL aim IS ROTATEFROMTO(initialFacing:FOREVECTOR,SHIP:UP:VECTOR)*initialFacing.
    LOCAL best IS startTilt.
    LOCAL began IS TIME:SECONDS.
    LOCAL progress IS began.
    LOCAL stable IS -1.
    LOCAL outcome IS "timeout".
    LOCAL priorStop IS STEERINGMANAGER:MAXSTOPPINGTIME.
    SET STEERINGMANAGER:MAXSTOPPINGTIME TO MIN(priorStop,0.6).
    LOCK STEERING TO aim.
    UNTIL TIME:SECONDS-began >= 15 {
        IF NOT _rlIdle(craftRef,slot) OR TERMINAL:INPUT:HASCHAR {
            SET outcome TO "interrupted". BREAK.
        }
        LOCAL tiltDeg IS _rlTilt().
        IF tiltDeg < best-0.5 { SET best TO tiltDeg. SET progress TO TIME:SECONDS. }
        IF tiltDeg > best+8 OR SHIP:ANGULARVEL:MAG*CONSTANT:RADTODEG > 35 {
            SET outcome TO "excess motion".
            LOCK STEERING TO "kill".
            LOCAL endDamp IS TIME:SECONDS+2.
            UNTIL NOT _rlIdle(craftRef,slot) OR TERMINAL:INPUT:HASCHAR
                    OR SHIP:ANGULARVEL:MAG < 0.04 OR TIME:SECONDS >= endDamp { WAIT 0.05. }
            BREAK.
        }
        IF tiltDeg <= 5 AND _rlRest() {
            IF stable < 0 { SET stable TO TIME:SECONDS. }
            IF TIME:SECONDS-stable >= 1 { SET outcome TO "check contact". BREAK. }
        } ELSE { SET stable TO -1. }
        IF tiltDeg > 5 AND TIME:SECONDS-progress > 2 {
            SET outcome TO "stalled". BREAK.
        }
        WAIT 0.05.
    }
    UNLOCK STEERING.
    SET STEERINGMANAGER:MAXSTOPPINGTIME TO priorStop.
    // A wheel-supported balance is not a stable recovery.
    IF outcome = "check contact" {
        SET outcome TO "upright".
        LOCAL checkEnd IS TIME:SECONDS+2.
        UNTIL TIME:SECONDS >= checkEnd {
            WAIT 0.1.
            IF NOT _rlIdle(craftRef,slot) OR NOT _rlRest() OR _rlTilt() > 5 {
                SET outcome TO "unstable". BREAK.
            }
        }
    }
    PRINT "Wheel attempt "+outcome+" start="+ROUND(startTilt,1)+" best="+ROUND(best,1)
        +" now="+ROUND(_rlTilt(),1)+" deg. Steering released.".
    PRINT "Confirm stable on all feet before departure. No phase change.".
}

_cmdRightlander().
