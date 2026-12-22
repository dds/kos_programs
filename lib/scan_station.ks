// Each processor runs its own copy. No vessel-wide actions while attached.
@LAZYGLOBAL OFF.

GLOBAL FUNCTION scanStationFree {
    LOCAL own IS SHIP:PARTSTAGGED(CORE:TAG).
    IF own:LENGTH <> 1 OR own[0]:UID <> CORE:PART:UID
            OR SHIP:PARTSTAGGED("main_core"):LENGTH > 0 { RETURN FALSE. }
    LOCAL scanner IS FALSE.
    FOR p IN SHIP:PARTS {
        IF (p:UID <> CORE:PART:UID AND p:HASMODULE("ModuleCommand"))
                OR p:HASMODULE("ModuleEngines") OR p:HASMODULE("ModuleEnginesFX") { RETURN FALSE. }
        IF p:HASMODULE("SCANsat") { SET scanner TO TRUE. }
    }
    // Preserve power even after a separation kick outside the target band.
    RETURN scanner AND SHIP:STATUS = "ORBITING" AND NOT SHIP:ORBIT:HASNEXTPATCH
        AND SHIP:PERIAPSIS > MAX(10000,SHIP:BODY:ATM:HEIGHT).
}

LOCAL FUNCTION _stationPower {
    PARAMETER running, charge.
    IF charge <= 0.30 { RETURN FALSE. }
    IF charge >= 0.60 { RETURN TRUE. }
    RETURN running.
}

LOCAL FUNCTION _stationScan {
    PARAMETER enable.
    LOCAL verb IS "stop".
    IF enable { SET verb TO "start". }
    FOR p IN SHIP:PARTS {
        IF p:HASMODULE("SCANsat") {
            LOCAL modu IS p:GETMODULE("SCANsat").
            FOR ev IN modu:ALLEVENTNAMES {
                IF ev:TOLOWER:CONTAINS(verb) AND ev:TOLOWER:CONTAINS("scan") AND modu:HASEVENT(ev) {
                    modu:DOEVENT(ev).
                    PRINT "SCANsat " + ev.
                    BREAK.
                }
            }
        }
    }
}

// Both the satellite and the carrier independently check separation.
// On a later isolated boot the carrier may already have been disposed of.
GLOBAL FUNCTION scanStationClear {
    IF NOT SHIP:UNPACKED OR NOT scanStationFree() { RETURN FALSE. }
    LOCAL nearby IS LIST(). LIST TARGETS IN nearby.
    FOR other IN nearby {
        IF other <> SHIP AND NOT other:ISDEAD AND other:BODY = SHIP:BODY
                AND (other:POSITION-SHIP:POSITION):MAG < 50 {
            IF NOT relayClearOf(other) { RETURN FALSE. }
        }
    }
    RETURN TRUE.
}

// Opposing folding arrays track around radial hinges. Put the Sun along
// the probe axis so both can track without one shadowing its partner.
LOCAL FUNCTION _stationAim {
    LOCAL aim IS ROTATEFROMTO(SHIP:FACING:FOREVECTOR,SUN:POSITION)*SHIP:FACING.
    SET SAS TO FALSE.
    LOCK STEERING TO aim.
    LOCAL stopUt IS TIME:SECONDS+35.
    UNTIL ABORT OR WARP <> 0 OR TIME:SECONDS >= stopUt
            OR NOT SHIP:UNPACKED OR SHIP:PARTSTAGGED("main_core"):LENGTH > 0 {
        IF VANG(SHIP:FACING:FOREVECTOR,SUN:POSITION) < 4
                AND SHIP:ANGULARVEL:MAG < 0.002 { BREAK. }
        WAIT 0.2.
    }
    UNLOCK STEERING.
    SET SAS TO TRUE.
    PRINT "Relay solar flow " + shipSolarFlow().
}

GLOBAL FUNCTION scanStation {
    PRINT CORE:TAG + " waiting for independent orbit.".
    UNTIL scanStationFree() { WAIT 3. }
    PRINT "Waiting for clearance before solar tracking and scanning.".
    WAIT 3.
    UNTIL FALSE {
        IF WARP = 0 AND NOT ABORT AND scanStationClear() {
            WAIT 1.
            IF WARP = 0 AND NOT ABORT AND scanStationClear() { BREAK. }
        }
        WAIT 0.5.
    }
    stateSet("phase","SCAN_STATION").
    relayActivatePayload(LEXICON("PARTS",SHIP:PARTS)).
    LOCAL running IS FALSE.
    LOCAL nextAim IS 0.
    LOCAL nextCheck IS 0.
    UNTIL ABORT OR NOT scanStationFree() {
        LOCAL desired IS _stationPower(running,shipPowerFraction()).
        IF desired <> running OR TIME:SECONDS >= nextCheck {
            _stationScan(desired).
            SET running TO desired.
            SET nextCheck TO TIME:SECONDS+60.
        }
        IF WARP = 0 AND KUNIVERSE:TIMEWARP:ISSETTLED
                AND TIME:SECONDS >= nextAim AND scanStationClear() {
            _stationAim().
            SET nextAim TO TIME:SECONDS+600.
            IF shipSolarFlow() <= 0 { SET nextAim TO TIME:SECONDS+60. }
        }
        WAIT 3.
    }
}
