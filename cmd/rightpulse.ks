// Last-resort ground rocking test for the single-Pug 4A1. Quicksave first.
// RUNPATH("0:/cmd/rightpulse.ks"). Check only. Add ,"pulse" to try once.
@LAZYGLOBAL OFF.
PARAMETER action IS "check".

LOCAL FUNCTION _rpTilt {
    RETURN VANG(SHIP:FACING:FOREVECTOR,SHIP:UP:VECTOR).
}

LOCAL FUNCTION _rpControl {
    PARAMETER craftRef, slot.
    RETURN craftRef = SHIP AND SHIP = KUNIVERSE:ACTIVEVESSEL
        AND NOT ABORT AND NOT HASNODE AND WARP = 0 AND KUNIVERSE:TIMEWARP:ISSETTLED
        AND NOT CONFIG:SUPPRESSAUTOPILOT AND NOT SAS AND NOT RCS AND GEAR
        AND STAGE:NUMBER = slot AND NOT TERMINAL:INPUT:HASCHAR
        AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0 AND SHIP:CONTROL:PILOTROTATION:MAG < 0.05.
}

LOCAL FUNCTION _rpRest {
    RETURN SHIP:STATUS = "LANDED" AND SHIP:VELOCITY:SURFACE:MAG < 0.15
        AND SHIP:ANGULARVEL:MAG*CONSTANT:RADTODEG < 1
        AND SHIP:THRUST <= 0.001 AND SHIP:CONTROL:MAINTHROTTLE <= 0.
}

// Run the interlocks inside the throttle lock, even between main loop ticks.
// Latch the first cutoff. No throttle resumption if a foot touches down again.
LOCAL FUNCTION _rpPower {
    PARAMETER guard.
    IF guard["stop"] <> "" { RETURN 0. }
    SET guard["peak"] TO MAX(guard["peak"],SHIP:THRUST).
    SET guard["speed"] TO MAX(guard["speed"],SHIP:VELOCITY:SURFACE:MAG).
    IF TIME:SECONDS >= guard["end"] { SET guard["stop"] TO "time". }
    ELSE IF NOT _rpControl(guard["craft"],guard["slot"]) { SET guard["stop"] TO "interrupted". }
    ELSE IF SHIP:STATUS <> "LANDED" OR NOT (SHIP:VELOCITY:SURFACE:MAG < 0.45)
            OR NOT (SHIP:ANGULARVEL:MAG < 0.18) { SET guard["stop"] TO "motion". }
    ELSE {
        LOCAL tiltDeg IS _rpTilt().
        IF tiltDeg > guard["start"]-3 AND tiltDeg < guard["start"]+0.7 {
            RETURN guard["power"].
        }
        SET guard["stop"] TO "tilt".
    }
    RETURN 0.
}

LOCAL FUNCTION _cmdRightpulse {
    IF action <> "check" AND action <> "pulse" { PRINT "Use check or pulse.". RETURN. }
    LOCAL craftRef IS SHIP.
    LOCAL slot IS STAGE:NUMBER.
    RUNPATH("1:/lib/boot_lib").
    bootLibLoad("core").
    IF stateGet("vehicle","") <> "4A1" OR stateGet("phase","") <> "SURFACE_REVIEW"
            OR SHIP:BODY:ATM:EXISTS OR stateGet("hop_route_active",FALSE)
            OR stateGet("burn_pending","false") = "true" OR stateGet("burn_started","false") = "true"
            OR stateGet("deorbit_burn_started","false") = "true" {
        PRINT "Requires idle 4A1 airless SURFACE_REVIEW. No hop or pending burn.". RETURN.
    }
    IF action = "pulse" {
        bootLibLoad("thrust_cutoff").
        IF NOT BOOT_LIB_RAN:CONTAINS("thrust_cutoff") { PRINT "Cutoff unavailable.". RETURN. }
    }
    LOCAL enginesNow IS SHIP:ENGINES.
    IF enginesNow:LENGTH <> 1 OR SHIP:MODULESNAMED("ModuleReactionWheel"):LENGTH = 0 {
        PRINT "Requires one engine and a reaction wheel.". RETURN.
    }
    LOCAL motor IS enginesNow[0].
    IF motor:NAME <> "restock-engine-125-pug" OR NOT motor:IGNITION OR motor:FLAMEOUT
            OR motor:THROTTLELOCK OR NOT motor:ALLOWSHUTDOWN
            OR NOT (VANG(SHIP:ROOTPART:POSITION-motor:POSITION,SHIP:FACING:FOREVECTOR) < 5)
            OR NOT (SHIP:MASS > 0 AND motor:AVAILABLETHRUST > 0) {
        PRINT "Requires active throttleable Pug behind the upright control point.". RETURN.
    }
    LOCAL charge IS 0.
    FOR res IN SHIP:RESOURCES {
        IF res:NAME = "ElectricCharge" { SET charge TO charge+res:AMOUNT. }
    }
    LOCAL startTilt IS _rpTilt().
    LOCAL fraction IS MIN(0.30,2*SHIP:MASS/motor:AVAILABLETHRUST).
    PRINT "Tilt "+ROUND(startTilt,1)+" deg. Pulse "+ROUND(100*fraction,1)+"% for up to 0.20s.".
    IF NOT (charge >= 20 AND startTilt >= 55 AND startTilt <= 87 AND fraction > 0)
            OR NOT _rpControl(craftRef,slot) OR NOT _rpRest() {
        PRINT "Need 20 EC, tilt 55-87, settled 1x, gear down, SAS/RCS off, idle controls, Abort clear and no node.". RETURN.
    }
    IF action = "check" {
        PRINT "Check only. Quicksave. A fixed engine can slide or break the ship.". RETURN.
    }
    PRINT "One wheel-assisted pulse. Any terminal key cancels. Watch throttle.".
    LOCAL initialFacing IS SHIP:FACING.
    LOCAL aim IS ROTATEFROMTO(initialFacing:FOREVECTOR,SHIP:UP:VECTOR)*initialFacing.
    LOCAL priorStop IS STEERINGMANAGER:MAXSTOPPINGTIME.
    SET STEERINGMANAGER:MAXSTOPPINGTIME TO MIN(priorStop,0.6).
    LOCK STEERING TO aim.
    LOCAL readyAt IS TIME:SECONDS+1.
    UNTIL TIME:SECONDS >= readyAt {
        IF NOT _rpControl(craftRef,slot) OR NOT _rpRest() OR ABS(_rpTilt()-startTilt) >= 0.4 { BREAK. }
        WAIT 0.02.
    }
    LOCAL reason IS "wheel moved or interrupted, no pulse".
    LOCAL proceed IS TRUE.
    IF TIME:SECONDS >= readyAt AND _rpControl(craftRef,slot) AND _rpRest()
            AND ABS(_rpTilt()-startTilt) < 0.4 AND motor:IGNITION AND NOT motor:FLAMEOUT
            AND motor:AVAILABLETHRUST > 0 AND fraction*motor:AVAILABLETHRUST <= 2.01*SHIP:MASS {
        LOCAL guard IS LEXICON("craft",craftRef,"slot",slot,"start",startTilt,
            "power",fraction,"end",TIME:SECONDS+0.20,"stop","","peak",0,"speed",0).
        LOCK THROTTLE TO _rpPower(guard).
        UNTIL guard["stop"] <> "" OR TIME:SECONDS >= guard["end"] { WAIT 0. }
        LOCK THROTTLE TO 0.
        SET proceed TO thrustCutoffOk().
        SET reason TO guard["stop"].
        IF reason = "" { SET reason TO "time". }
        PRINT "Pulse peak "+ROUND(guard["peak"],2)+" kN, speed "+ROUND(guard["speed"],2)+" m/s.".
    }
    LOCAL best IS MIN(startTilt,_rpTilt()).
    LOCAL lastGain IS TIME:SECONDS.
    LOCAL deadline IS lastGain+12.
    UNTIL NOT proceed OR TIME:SECONDS >= deadline OR TIME:SECONDS-lastGain >= 2 {
        IF NOT _rpControl(craftRef,slot) OR SHIP:THRUST > 0.001 OR SHIP:CONTROL:MAINTHROTTLE > 0
                OR SHIP:VELOCITY:SURFACE:MAG > 1 OR SHIP:ANGULARVEL:MAG > 0.6
                OR _rpTilt() > best+5 { BREAK. }
        IF _rpTilt() < best-0.5 { SET best TO _rpTilt(). SET lastGain TO TIME:SECONDS. }
        WAIT 0.05.
    }
    UNLOCK STEERING.
    SET STEERINGMANAGER:MAXSTOPPINGTIME TO priorStop.
    IF NOT proceed { PRINT "CUT OFF THROTTLE NOW. Check engine.". RETURN. }
    PRINT "Stop "+reason+" start="+ROUND(startTilt,1)+" best="+ROUND(best,1)+" now="+ROUND(_rpTilt(),1)+" deg.".
    PRINT "Check throttle and feet. No retry or phase change.".
}

_cmdRightpulse().
