// Shared passive-payload separation: align, activate, persist intent, and prove
// physical departure plus the caller's actual native orbit. No carrier burns.
@LAZYGLOBAL OFF.

LOCAL FUNCTION _relayStop {
    PARAMETER reason.
    UNLOCK STEERING.
    mLogWarn("STATS relay-release held reason="+reason
        +" errDeg="+ROUND(VANG(SHIP:FACING:FOREVECTOR,SHIP:PROGRADE:FOREVECTOR),3)
        +" rateRad="+ROUND(SHIP:ANGULARVEL:MAG,5)).
    RETURN FALSE.
}

LOCAL FUNCTION _relaySettled {
    RETURN VANG(SHIP:FACING:FOREVECTOR,SHIP:PROGRADE:FOREVECTOR) < 2
        AND SHIP:ANGULARVEL:MAG < 0.002.
}

GLOBAL FUNCTION relayAlignRelease {
    PARAMETER contextCheck.

    LOCAL deadline IS TIME:SECONDS+45.
    LOCAL quiet IS -1.
    // Prograde sweeps at 0.00333 rad/s in an 83 km Kerbin orbit.
    // Hold a snapshot while settling, refreshing before it drifts out
    // of the release cone. Always measure against live prograde.
    LOCAL aim IS SHIP:PROGRADE.
    SET SAS TO FALSE.
    LOCK STEERING TO aim.
    UNTIL TIME:SECONDS >= deadline {
        IF NOT contextCheck:CALL() { RETURN _relayStop("alignment-context"). }
        IF VANG(aim:FOREVECTOR,SHIP:PROGRADE:FOREVECTOR) >= 1.5 {
            SET aim TO SHIP:PROGRADE.
            SET quiet TO -1.
        }
        IF _relaySettled() {
            IF quiet < 0 { SET quiet TO TIME:SECONDS. }
            IF TIME:SECONDS-quiet >= 1 { RETURN TRUE. }
        } ELSE { SET quiet TO -1. }
        WAIT 0.1.
    }
    RETURN _relayStop("alignment-timeout").
}

GLOBAL FUNCTION relayReleasePayload {

    PARAMETER idx, contextCheck, validateReleased, deployBeforeRelease IS TRUE.
    IF stateGet("relay_"+idx+"_record",LEXICON()):LENGTH > 0
            OR stateGet("relay_"+idx+"_intent",LEXICON()):LENGTH > 0 { RETURN FALSE. }
    LOCAL info IS relayPayloadInfo(idx).
    IF NOT info["OK"] OR NOT contextCheck:CALL() {
        mLogWarn("STATS relay-release held reason=preflight inventory="+info["REASON"]).
        RETURN FALSE.
    }
    IF NOT relayAlignRelease(contextCheck) { RETURN FALSE. }
    IF NOT thrustCutoffOk() { RETURN _relayStop("thrust-cutoff"). }
    IF deployBeforeRelease {
        relayActivatePayload(info).
        LOCAL deadline IS TIME:SECONDS+30.
        UNTIL relayAntennaReady(info) OR TIME:SECONDS >= deadline OR NOT contextCheck:CALL() { WAIT 0.1. }
        IF NOT contextCheck:CALL() { RETURN _relayStop("antenna-context"). }
        IF NOT relayAntennaReady(info) { RETURN _relayStop("antenna-timeout"). }
        IF NOT _relaySettled() {
            IF NOT relayAlignRelease(contextCheck) { RETURN FALSE. }
        }
    }
    // Recheck the complete branch after alignment/deployment waits.
    SET info TO relayPayloadInfo(idx).
    IF NOT info["OK"] { RETURN _relayStop(info["REASON"]). }
    IF deployBeforeRelease AND NOT relayAntennaReady(info) { RETURN _relayStop("antenna-not-ready"). }
    IF NOT deployBeforeRelease AND NOT relayPayloadStowed(info) {
        RETURN _relayStop("antennas-or-panels-not-folded").
    }
    LOCAL dc IS info["DC"].
    LOCAL root IS info["PARTS"][0].
    LOCAL key IS "relay_"+idx.
    LOCAL modu IS 0.
    IF dc:HASMODULE("ModuleDecouple") { SET modu TO dc:GETMODULE("ModuleDecouple"). }
    ELSE { SET modu TO dc:GETMODULE("ModuleAnchoredDecoupler"). }
    IF NOT modu:HASEVENT("Decouple") { RETURN _relayStop("decouple-unavailable"). }
    IF NOT contextCheck:CALL() { RETURN _relayStop("release-context"). }
    IF NOT _relaySettled() { RETURN _relayStop("alignment-lost"). }
    mLog("STATS relay-release begin index="+idx+" carrierPeriod="+SHIP:ORBIT:PERIOD
        +" ejectionForce="+info["FORCE"]+" battery="+info["EC"]+"/"+info["CAPACITY"]).
    stateSet(key+"_intent",LEXICON("UIDS",info["UIDS"],"DC",dc:UID,"TIME",TIME:SECONDS)).
    modu:DOEVENT("Decouple").
    // Hand steering back before the operator translates a zero-force stack.
    IF info["FORCE"] = 0 { UNLOCK STEERING. SET SAS TO TRUE. }
    WAIT 1.
    IF NOT contextCheck:CALL() OR relayAttachedCount(info["UIDS"]) <> 0 OR root:SHIP = SHIP {
        UNLOCK STEERING. RETURN FALSE.
    }
    LOCAL released IS root:SHIP.
    IF released:ISDEAD { UNLOCK STEERING. RETURN FALSE. }
    LOCAL period IS released:ORBIT:PERIOD.
    LOCAL validation IS validateReleased:CALL(idx,released).
    LOCAL expected IS validation["REFERENCE"].
    LOCAL valid IS released:BODY = SHIP:BODY AND validation["VALID"]
        AND period > 0 AND period < 1e30.
    IF NOT (period > 0 AND period < 1e30) { SET period TO -1. }
    stateSet(key+"_record",LEXICON("TIME",TIME:SECONDS,"PERIOD",period,"VALID",valid,"UID",root:UID)).
    IF RELAY_NAME_PREFIX <> "" { SET released:NAME TO RELAY_NAME_PREFIX+"-"+idx. }
    mLog("STATS relay-release index="+idx+" vessel="+released:NAME+" valid="+valid
        +" period="+period+" reference="+expected+" errorSeconds="+(period-expected)
        +" pe="+released:ORBIT:PERIAPSIS+" ap="+released:ORBIT:APOAPSIS
        +" inc="+released:ORBIT:INCLINATION+" lan="+released:ORBIT:LAN
        +" aop="+released:ORBIT:ARGUMENTOFPERIAPSIS+" ecc="+released:ORBIT:ECCENTRICITY).
    UNLOCK STEERING.
    SET SAS TO TRUE.
    RETURN valid.
}
