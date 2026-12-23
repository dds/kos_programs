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

// Return the nearest vessel distance, capped at 100 m. Even debris can
// obstruct a folding array. Negative means we cannot prove a safe gap.
LOCAL FUNCTION _stationGap {
    IF NOT SHIP:UNPACKED OR NOT scanStationFree() { RETURN -1. }
    LOCAL nearest IS 100.
    LOCAL nearby IS LIST(). LIST TARGETS IN nearby.
    FOR other IN nearby {
        IF other <> SHIP AND NOT other:ISDEAD AND other:BODY = SHIP:BODY {
            LOCAL separation IS (other:POSITION-SHIP:POSITION):MAG.
            IF separation < 100 {
                IF NOT relayClearOf(other) { RETURN -1. }
                SET nearest TO MIN(nearest,separation).
            }
        }
    }
    RETURN nearest.
}

GLOBAL FUNCTION scanStationClear { RETURN _stationGap() >= 0. }

// Only fresh samples at settled 1x count. A keypress can shorten the
// countdown, never override the independent orbit and clearance checks.
LOCAL FUNCTION _stationDeploy {
    LOCAL second IS CORE:TAG = "scansat_core2".
    IF second {
        UNTIL NOT TERMINAL:INPUT:HASCHAR { TERMINAL:INPUT:GETCHAR(). }
        PRINT "B folded. Deploy at 100 m or after 60s clear at 1x.".
        PRINT "SPACE in this terminal once clear to deploy sooner.".
    }
    LOCAL since IS -1.
    LOCAL previous IS -1.
    LOCAL farSince IS -1.
    LOCAL reason IS "clear".
    UNTIL FALSE {
        LOCAL gap IS -1.
        IF WARP = 0 AND KUNIVERSE:TIMEWARP:ISSETTLED AND NOT ABORT {
            SET gap TO _stationGap().
        }
        LOCAL now IS TIME:SECONDS.
        IF gap < 0 OR now < previous OR now-previous > 2 {
            SET since TO -1. SET farSince TO -1.
        }
        SET previous TO now.
        LOCAL pressed IS FALSE.
        IF second AND TERMINAL:INPUT:HASCHAR {
            SET pressed TO UNCHAR(TERMINAL:INPUT:GETCHAR()) = 32.
        }
        IF gap >= 0 {
            IF since < 0 { SET since TO now. }
            IF gap < 100 { SET farSince TO -1. }
            ELSE IF farSince < 0 { SET farSince TO now. }
            IF now-since >= 1 {
                IF NOT second { BREAK. }
                IF pressed { SET reason TO "space". BREAK. }
                IF farSince >= 0 AND now-farSince >= 1 { SET reason TO "100m". BREAK. }
                IF now-since >= 60 { SET reason TO "60s". BREAK. }
            }
        }
        WAIT 0.5.
    }
    LOCAL info IS LEXICON("PARTS",SHIP:PARTS).
    relayActivatePayload(info).
    stateSet("phase","SCAN_STATION").
    mLog("STATS scanner-deploy core="+CORE:TAG+" reason="+reason+" clearSeconds="+ROUND(previous-since,1)).
    LOCAL deadline IS TIME:SECONDS+30.
    UNTIL relayAntennaReady(info) OR ABORT OR TIME:SECONDS >= deadline { WAIT 0.5. }
    IF NOT relayAntennaReady(info) { mLogWarn("Check relay antenna deployment and link."). }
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
    IF CORE:TAG = "scansat_core1" { WAIT 3. }
    _stationDeploy().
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
