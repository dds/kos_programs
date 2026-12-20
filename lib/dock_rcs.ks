// Explicit, attended docking from a matched stand-off. No main engine,
// staging, bow fallback or automatic restart. Keep out of flight bands.
@LAZYGLOBAL OFF.

LOCAL FUNCTION _dockAxisInput {
    PARAMETER error_.
    // Clear the stock translation dead zone with bounded, brief pulses.
    IF ABS(error_) <= 0.002 { RETURN 0. }
    RETURN (error_/ABS(error_))*MIN(0.6,MAX(0.07,2*ABS(error_))).
}

// The receiver holds a fixed attitude. Steer onto its outward axis first,
// then close slowly. Velocities are inertial, relative to the same body.
GLOBAL FUNCTION dockRcsDemand {
    PARAMETER offset_, axis_, velocity_, facingError, rateDeg.
    LOCAL gap IS VDOT(offset_,axis_).
    LOCAL side IS offset_-axis_*gap.
    LOCAL result IS LEX("GAP",gap,"SIDE",side:MAG,"DEMAND",V(0,0,0),"STATUS","tracking").
    IF NOT (gap > 0 AND gap <= 250 AND side:MAG <= MAX(0.25,0.25*gap)
            AND velocity_:MAG < 0.8 AND rateDeg >= 0 AND facingError >= 0 AND facingError <= 180) {
        SET result["STATUS"] TO "outside-corridor". RETURN result.
    }
    // Let the initial turn settle before translating. A rapid turn near
    // contact is a fault even if the ports happen to point at each other.
    IF rateDeg > 0.25 {
        IF gap < 5 { SET result["STATUS"] TO "unsafe-final". }
        RETURN result.
    }
    LOCAL closing IS 0.
    LOCAL lateral IS side/MAX(6,side:MAG/0.15).
    IF facingError <= 1 AND side:MAG <= MAX(0.04,0.035*gap) {
        SET closing TO MIN(0.5,MAX(0.04,gap/38)).
        IF gap < 5 { SET closing TO MIN(0.1,closing). }
    }
    IF gap < 1 AND (facingError > 2 OR side:MAG > 0.06 OR velocity_:MAG > 0.16) {
        SET result["STATUS"] TO "unsafe-final". RETURN result.
    }
    LOCAL error_ IS axis_*closing+lateral-velocity_.
    SET result["DEMAND"] TO V(
        _dockAxisInput(VDOT(error_,SHIP:FACING:STARVECTOR)),
        _dockAxisInput(VDOT(error_,SHIP:FACING:TOPVECTOR)),
        _dockAxisInput(VDOT(error_,SHIP:FACING:FOREVECTOR))).
    RETURN result.
}

LOCAL FUNCTION _dockConfirmed {
    PARAMETER ownEnd, peerEnd.
    RETURN ownEnd["PART"]:STATE:STARTSWITH("Docked (")
        AND peerEnd["PART"]:STATE:STARTSWITH("Docked (")
        AND rendezvousDocked(ownEnd,peerEnd).
}

GLOBAL FUNCTION dockRcsAvailable {
    LOCAL fore_ IS FALSE. LOCAL side_ IS FALSE. LOCAL up_ IS FALSE.
    FOR jet IN SHIP:RCS {
        IF jet:ENABLED AND jet:AVAILABLETHRUST > 0 {
            IF jet:FOREENABLED { SET fore_ TO TRUE. }
            IF jet:STARBOARDENABLED { SET side_ TO TRUE. }
            IF jet:TOPENABLED { SET up_ TO TRUE. }
        }
    }
    RETURN fore_ AND side_ AND up_.
}

GLOBAL FUNCTION dockRcsRun {
    PARAMETER other, ownEnd, peerEnd, receive, report.
    LOCAL craftRef IS SHIP.
    LOCAL ownPort IS ownEnd["PART"]. LOCAL peerPort IS peerEnd["PART"].
    LOCAL startStage IS STAGE:NUMBER. LOCAL initial IS SHIP:FACING.
    LOCAL axis_ IS ownEnd["AXIS"].
    LOCAL fixed_ IS (peerEnd["POINT"]-ownEnd["POINT"]):NORMALIZED.
    LOCAL wanted IS ROTATEFROMTO(axis_,fixed_)*initial.
    LOCAL expires IS TIME:SECONDS+900. LOCAL nextLog IS 0.
    LOCAL reason IS "timeout". LOCAL lastBeat IS TIME:SECONDS.
    LOCAL lastProgress IS lastBeat. LOCAL bestDistance IS 1e6.
    IF NOT thrustCutoffOk(FALSE) { RETURN "throttle-cutoff". }
    LOCAL alarm IS kacEnsureAlarm("Docking control expiry",expires,"Resident 1x docking attempt ends.",1).
    SAS OFF. RCS OFF.
    SET SHIP:CONTROL:TRANSLATION TO V(0,0,0).
    LOCK STEERING TO wanted.
    IF NOT receive { RCS ON. }
    WAIT 0.05.
    UNTIL TIME:SECONDS >= expires {
        // Check the saved port pair before reading the peer vessel. A merge
        // can invalidate either vessel and both tags now share one vessel.
        IF _dockConfirmed(ownEnd,peerEnd) { SET reason TO "docked". BREAK. }
        IF NOT rendezvousContext(craftRef,other,FALSE,receive)
                OR STAGE:NUMBER <> startStage OR NOT other:LOADED OR NOT other:UNPACKED
                OR other:THRUST > 0.001 OR SHIP:CONTROL:PILOTTRANSLATION:MAG > 0.01
                OR TIME:SECONDS-lastBeat > 0.5 OR (NOT receive AND NOT RCS) OR (receive AND RCS) {
            SET reason TO "context-changed". BREAK.
        }
        SET lastBeat TO TIME:SECONDS.
        IF ownPort:STATE <> "Ready" OR peerPort:STATE <> "Ready" {
            // PreAttached is magnetic acquisition, not confirmed docking.
            SET reason TO "port-state-changed". BREAK.
        }
        LOCAL offset_ IS peerPort:NODEPOSITION-ownPort:NODEPOSITION.
        LOCAL velocity_ IS SHIP:VELOCITY:ORBIT-other:VELOCITY:ORBIT.
        IF offset_:MAG > 250 OR velocity_:MAG >= 0.8 {
            SET reason TO "range-or-speed". BREAK.
        }
        LOCAL desiredAxis IS fixed_.
        IF NOT receive { SET desiredAxis TO -peerPort:PORTFACING:FOREVECTOR. }
        SET wanted TO ROTATEFROMTO(axis_,desiredAxis)*initial.
        LOCAL angle_ IS VANG(ownPort:PORTFACING:FOREVECTOR,desiredAxis).
        LOCAL rateDeg IS MAX(SHIP:ANGULARVEL:MAG,other:ANGULARVEL:MAG)*CONSTANT:RADTODEG.
        IF TIME:SECONDS >= nextLog {
            diagnosticArchiveLine(report,"STATS dock ut="+TIME:SECONDS+" distance="+offset_:MAG
                +" speed="+velocity_:MAG+" angle="+angle_+" rate="+rateDeg
                +" side="+(offset_-desiredAxis*VDOT(offset_,desiredAxis)):MAG).
            SET nextLog TO TIME:SECONDS+5.
            // Resample after archive I/O before issuing another pulse.
            WAIT 0.
        } ELSE IF receive { WAIT 0.1. }
        ELSE {
            LOCAL guide IS dockRcsDemand(offset_,desiredAxis,velocity_,angle_,rateDeg).
            IF guide["STATUS"] <> "tracking" { SET reason TO guide["STATUS"]. BREAK. }
            IF offset_:MAG+0.1 < bestDistance {
                SET bestDistance TO offset_:MAG. SET lastProgress TO TIME:SECONDS.
            }
            IF TIME:SECONDS-lastProgress > 60 OR other:ANGULARVEL:MAG*CONSTANT:RADTODEG > 0.2 {
                SET reason TO "no-progress-or-target-turning". BREAK.
            }
            // Only publish across one wait. No raw translation during
            // logging, troubleshooting, or native docking confirmation.
            SET SHIP:CONTROL:TRANSLATION TO guide["DEMAND"].
            WAIT 0.05.
            SET SHIP:CONTROL:TRANSLATION TO V(0,0,0).
        }
    }
    SET SHIP:CONTROL:TRANSLATION TO V(0,0,0).
    RCS OFF. UNLOCK STEERING. SAS ON.
    thrustCutoffOk().
    IF alarm <> "" { DELETEALARM(alarm). }
    IF reason = "port-state-changed" {
        LOCAL untilUt IS TIME:SECONDS+10.
        UNTIL TIME:SECONDS >= untilUt OR ABORT OR WARP <> 0 {
            IF _dockConfirmed(ownEnd,peerEnd) { SET reason TO "docked". BREAK. }
            WAIT 0.1.
        }
    }
    RETURN reason.
}
