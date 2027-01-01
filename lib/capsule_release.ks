// Shared Kerbin capsule separation geometry. Each flight controller owns
// its latch, hardware checks, steering lock and durable one-shot marker.
@LAZYGLOBAL OFF.

// Shared 30-degree turn for lateral clearance of the spent stack.
GLOBAL FUNCTION _sampleSideAim {
    LOCAL aft IS SHIP:SRFRETROGRADE:FOREVECTOR.
    IF ABORT OR phaseShouldYield { RETURN aft. }
    LOCAL side IS VCRS(SHIP:UP:VECTOR,aft).
    IF side:MAG < 0.1 { RETURN aft. }
    RETURN aft*COS(30)+side:NORMALIZED*SIN(30).
}

GLOBAL FUNCTION capsuleReleaseAttitude {
    PARAMETER turning IS FALSE.
    IF stateGet("aerobrake_ap_active",FALSE)
            OR stateGet("aerobrake_capture_active",FALSE)
            OR NOT (SHIP:VERTICALSPEED < 0 AND SHIP:Q >= 0 AND SHIP:Q <= AEROBRAKE_AP_MAX_Q) {
        RETURN FALSE.
    }
    LOCAL aft IS SHIP:SRFRETROGRADE:FOREVECTOR.
    LOCAL noseVec IS SHIP:FACING:FOREVECTOR.
    IF NOT turning { RETURN VANG(noseVec,aft) <= 5. }
    // Take the achieved angle at the gate, even with weak wheels. Keep
    // the 5 degree alignment check along the commanded arc only.
    LOCAL arc IS _sampleSideAim()-aft.
    IF arc:MAG < 0.001 { RETURN VANG(noseVec,aft) <= 5. }
    LOCAL fraction IS MAX(0,MIN(1,VDOT(noseVec-aft,arc)/VDOT(arc,arc))).
    RETURN VANG(noseVec,aft+arc*fraction) <= 5 AND VANG(noseVec,aft) <= 33.
}

GLOBAL FUNCTION capsuleAdaptiveRelease {
    PARAMETER nominal.
    RETURN nominal = 49500 OR nominal = 50500.
}

GLOBAL FUNCTION capsuleDecisionAltitude {
    PARAMETER nominal.
    IF capsuleAdaptiveRelease(nominal) { RETURN 53000. }
    // Preserve fixed 58 km plans and older passive entries.
    IF nominal = 58000 { RETURN 58000. }
    RETURN 56000.
}

GLOBAL FUNCTION capsuleFire {
    PARAMETER dc.
    IF stateGet("vehicle","") = "4A1" {
        dc:GETMODULE("ModuleAnchoredDecoupler"):DOEVENT("Decouple").
    } ELSE {
        dc:GETMODULE("ModuleDecouple"):DOEVENT("Decouple").
    }
}

// Before crossing, predict the gate for steering only. Callers retain the
// first decision at or below decision altitude until the end of descent.
GLOBAL FUNCTION capsuleReleaseGate {
    PARAMETER nominal, latched.
    IF latched > 0 { RETURN latched. }
    LOCAL decisionAlt IS capsuleDecisionAltitude(nominal).
    // Upgrade previous 49.5 km adaptive plans, preserving fixed plans.
    IF capsuleAdaptiveRelease(nominal) { SET nominal TO 50500. }
    LOCAL gate IS nominal.
    IF SHIP:AIRSPEED > 2700 { SET gate TO decisionAlt. }
    IF SHIP:ALTITUDE <= decisionAlt {
        IF decisionAlt = 56000 {
            mLog("STATS sample-entry gate="+gate+" altitude="+SHIP:ALTITUDE+" airspeed="+SHIP:AIRSPEED).
        } ELSE {
            KUNIVERSE:DEBUGLOG("ENTRY "+SHIP:NAME+" ut="+TIME:SECONDS+" gate="+gate
                +" nominalAlt="+nominal+" altitude="+SHIP:ALTITUDE+" airspeed="+SHIP:AIRSPEED+" qAtm="+SHIP:Q
                +" err="+VANG(SHIP:FACING:FOREVECTOR,SHIP:SRFRETROGRADE:FOREVECTOR)).
        }
    }
    RETURN gate.
}

GLOBAL FUNCTION capsuleTurnDue {
    PARAMETER gate.
    // Allow 10 s at 3 deg/s plus a second to settle.
    RETURN SHIP:ALTITUDE <= gate+MIN(3500,-11*SHIP:VERTICALSPEED).
}
