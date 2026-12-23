// No payload deorbit. The operator reboots into this phase only after
// reviewing the two separations. Use the normal executor and its KAC waits.
@LAZYGLOBAL OFF.
// Separation is prograde. Wait for room to turn the carrier, then leave
// that line before building a node. Solar coast can change this attitude.
LOCAL FUNCTION _disposeTurn {
    LOCAL nearby IS LIST(). LIST TARGETS IN nearby.
    FOR other IN nearby {
        IF other <> SHIP AND NOT other:ISDEAD AND other:BODY = SHIP:BODY {
            LOCAL gap IS (other:POSITION-SHIP:POSITION):MAG.
            IF NOT (gap >= 30) {
                mLogWarn("STATS scan-dispose hold before turn vessel="+other:NAME+" range="+gap).
                RETURN FALSE.
            }
        }
    }
    LOCAL forward_ IS SHIP:PROGRADE:FOREVECTOR.
    LOCAL normal_ IS VCRS(SHIP:UP:VECTOR,forward_):NORMALIZED.
    LOCAL aim IS forward_*COS(20)+normal_*SIN(20).
    SET SAS TO FALSE.
    LOCK STEERING TO aim.
    LOCAL deadline IS TIME:SECONDS+45.
    LOCAL quiet IS -1.
    UNTIL TIME:SECONDS >= deadline OR NOT scanDisposalReady() OR HASNODE {
        IF VANG(SHIP:FACING:FOREVECTOR,aim) < 2 AND SHIP:ANGULARVEL:MAG < 0.002 {
            IF quiet < 0 { SET quiet TO TIME:SECONDS. }
            IF TIME:SECONDS-quiet >= 1 { BREAK. }
        } ELSE { SET quiet TO -1. }
        WAIT 0.1.
    }
    UNLOCK STEERING.
    SET SAS TO TRUE.
    RETURN quiet >= 0 AND TIME:SECONDS-quiet >= 1 AND TIME:SECONDS < deadline
        AND scanDisposalReady() AND NOT HASNODE.
}

// Check both the flight path and exhaust. Compare positions at the same
// epoch, then repeat from live positions after the executor's coast.
LOCAL FUNCTION _disposeClear {
    PARAMETER nd, live_.
    IF ABORT OR SHIP <> KUNIVERSE:ACTIVEVESSEL OR NOT HASNODE OR NEXTNODE <> nd
            OR ALLNODES:LENGTH <> 1 OR NOT (nd:BURNVECTOR:MAG > 0) { RETURN FALSE. }
    LOCAL epoch IS nd:TIME.
    LOCAL origin IS SHIP:POSITION.
    IF NOT live_ { SET origin TO POSITIONAT(SHIP,epoch). }
    LOCAL nearby IS LIST(). LIST TARGETS IN nearby.
    FOR other IN nearby {
        IF other <> SHIP AND NOT other:ISDEAD AND other:BODY = SHIP:BODY
                AND other:STATUS <> "LANDED" AND other:STATUS <> "SPLASHED" AND other:STATUS <> "PRELAUNCH" {
            LOCAL offset_ IS other:POSITION-origin.
            IF NOT live_ { SET offset_ TO POSITIONAT(other,epoch)-origin. }
            LOCAL range_ IS offset_:MAG.
            IF NOT (range_ >= 100 AND range_ < 1e30) {
                mLogWarn("STATS scan-dispose hold live="+live_+" vessel="+other:NAME+" range="+range_).
                RETURN FALSE.
            }
            IF range_ < 2500 {
                LOCAL miss IS VXCL(nd:BURNVECTOR,offset_):MAG.
                IF live_ {
                    SET miss TO MIN(miss,VXCL(SHIP:FACING:FOREVECTOR,offset_):MAG)
                        -15*(other:VELOCITY:ORBIT-SHIP:VELOCITY:ORBIT):MAG.
                }
                mLog("STATS scan-dispose live="+live_+" vessel="+other:NAME+" range="+range_+" marginM="+miss).
                IF NOT (miss >= 30) { RETURN FALSE. }
            }
        }
    }
    RETURN TRUE.
}

LOCAL FUNCTION _disposeIgnition {
    PARAMETER nd.
    RETURN WARP = 0 AND KUNIVERSE:TIMEWARP:ISSETTLED AND NOT ABORT
        AND HASNODE AND NEXTNODE = nd AND SHIP = KUNIVERSE:ACTIVEVESSEL
        AND nd:BURNVECTOR:MAG > 0 AND VANG(SHIP:FACING:FOREVECTOR,nd:BURNVECTOR) <= 2
        AND _disposeClear(nd,TRUE).
}

// At apoapsis keep the original target speed, with a 20 degree offset
// from retrograde. Solve (v-x)^2 + (x*tan(20))^2 = (v-dv)^2 for small x.
LOCAL FUNCTION _disposeAngle {
    PARAMETER nd.
    LOCAL radius IS SHIP:BODY:RADIUS+SHIP:APOAPSIS.
    LOCAL speed IS SQRT(SHIP:BODY:MU*(2/radius-1/SHIP:ORBIT:SEMIMAJORAXIS)).
    LOCAL dv IS -nd:PROGRADE.
    LOCAL drop IS dv*(2*speed-dv).
    LOCAL slope IS TAN(20).
    LOCAL disc IS speed^2-(1+slope^2)*drop.
    IF NOT (dv > 0 AND dv < speed AND disc > 0) { RETURN FALSE. }
    LOCAL back IS drop/(speed+SQRT(disc)).
    FOR sign_ IN LIST(1,-1) {
        IF NOT scanDisposalReady() OR NOT HASNODE OR NEXTNODE <> nd { RETURN FALSE. }
        SET nd:PROGRADE TO -back.
        SET nd:NORMAL TO sign_*back*slope.
        WAIT 0.5.
        IF _disposeClear(nd,FALSE) { RETURN TRUE. }
    }
    RETURN FALSE.
}

// Check loaded descendants against release IDs. An unloaded relay has
// no reliable part inventory, so report the scope of the inspection.
LOCAL FUNCTION _disposeInventory {
    LOCAL nearby IS LIST(). LIST TARGETS IN nearby.
    LOCAL checked IS 0.
    FOR idx IN LIST(1,2) {
        LOCAL ids IS stateGet("relay_"+idx+"_intent",LEXICON())["UIDS"].
        FOR sat IN nearby {
            IF sat <> SHIP AND NOT sat:ISDEAD AND sat:LOADED AND sat:UNPACKED AND sat:BODY = SHIP:BODY {
                LOCAL cores IS sat:PARTSTAGGED("scansat_core"+idx).
                IF cores:LENGTH = 1 AND ids:CONTAINS(cores[0]:UID) {
                    SET checked TO checked+1.
                    IF sat:PARTS:LENGTH <> ids:LENGTH { RETURN FALSE. }
                    FOR p IN sat:PARTS { IF NOT ids:CONTAINS(p:UID) { RETURN FALSE. } }
                }
            }
        }
    }
    mLog("STATS scan-dispose relay inventories checked="+checked+"/2").
    RETURN TRUE.
}

GLOBAL FUNCTION phaseScanDispose {
    LOCAL bodyName IS SHIP:BODY:NAME.
    IF NOT scanDisposalReady() OR HASNODE OR NOT (SHIP:AVAILABLETHRUST > 0)
            OR BURN_STAGE_MAX_EVENTS <> 0 OR BURN_STAGE_MANUAL_WAIT <> 0 {
        PRINT "Disposal held. Check both releases, carrier orbit, node and engine.". yieldToPrompt(). RETURN.
    }
    IF NOT _disposeTurn() {
        PRINT "Disposal held. Wait for 30 m clearance and a settled turn, then REBOOT.".
        yieldToPrompt(). RETURN.
    }
    LOCAL pe IS -5000.
    IF bodyName = "Kerbin" { SET pe TO 25000. }
    LOCAL nd IS planLowerPe(pe).
    IF nd:TIME-TIME:SECONDS < 180 { SET nd:TIME TO nd:TIME+SHIP:ORBIT:PERIOD. }
    IF NOT _disposeAngle(nd) {
        IF HASNODE AND NEXTNODE = nd AND ALLNODES:LENGTH = 1 AND NOT ABORT { REMOVE nd. }
        PRINT "Disposal held. Check separation and drift before retrying.".
        yieldToPrompt(). RETURN.
    }
    IF NOT HASNODE OR NEXTNODE <> nd OR NOT scanDisposalReady() {
        PRINT "Disposal interrupted. Inspect the maneuver.". yieldToPrompt(). RETURN.
    }
    IF NOT (nd:ORBIT:BODY = SHIP:BODY AND ABS(nd:ORBIT:PERIAPSIS-pe) <= 1000
            AND nd:DELTAV:MAG > 0 AND nd:DELTAV:MAG < 150
            AND STAGE:DELTAV:VACUUM >= nd:DELTAV:MAG+5 AND STAGE:DELTAV:VACUUM < 1e30) {
        REMOVE nd.
        PRINT "Disposal node failed Pe or active stage budget.". yieldToPrompt(). RETURN.
    }
    mLog("STATS scan-dispose angled retro="+nd:PROGRADE+" normal="+nd:NORMAL+" pe="+nd:ORBIT:PERIAPSIS).
    LOCAL ok IS executeManeuver(0,_disposeIgnition@).
    IF NOT thrustCutoffOk() OR NOT ok OR HASNODE OR SHIP:BODY:NAME <> bodyName
            OR NOT (SHIP:PERIAPSIS < pe+5000) {
        PRINT "Carrier disposal incomplete. Inspect the actual trajectory.". yieldToPrompt(). RETURN.
    }
    mLogSummary("STATS scan-pair carrier disposal body="+bodyName+" Pe="+SHIP:PERIAPSIS).
    IF NOT _disposeInventory() {
        mLogWarn("Carrier committed to disposal. Relay parts changed. Inspect relays, do not repeat burn.").
        yieldToPrompt(). RETURN.
    }
    nextPhase(xferSeq).
}
