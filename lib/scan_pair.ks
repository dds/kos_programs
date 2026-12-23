// Shared launch inventory, on-station review and explicit one-payload release.
// SHAPE flies both legs. The second LAN is measured from the first satellite.
@LAZYGLOBAL OFF.
GLOBAL SCAN_SECOND_ALT IS -1.
GLOBAL SCAN_PLANE_GAP IS -1.

LOCAL FUNCTION _scanCarrierReason {
    LOCAL mainParts IS SHIP:PARTSTAGGED("main_core").
    IF mainParts:LENGTH <> 1 { RETURN "carrier-tags="+mainParts:LENGTH. }
    IF CORE:TAG <> "main_core" OR mainParts[0]:UID <> CORE:PART:UID { RETURN "wrong-processor". }
    IF SHIP <> KUNIVERSE:ACTIVEVESSEL { RETURN "carrier-inactive". }
    IF ABORT { RETURN "abort". }
    IF WARP <> 0 OR NOT KUNIVERSE:TIMEWARP:ISSETTLED { RETURN "warp-unsettled". }
    IF NOT (SHIP:THRUST <= 0.001) { RETURN "thrust="+SHIP:THRUST. }
    IF NOT (SHIP:CONTROL:MAINTHROTTLE <= 0) { RETURN "throttle="+SHIP:CONTROL:MAINTHROTTLE. }
    IF NOT (SHIP:CONTROL:PILOTMAINTHROTTLE <= 0) { RETURN "pilot-throttle="+SHIP:CONTROL:PILOTMAINTHROTTLE. }
    IF stateGet("burn_pending","false") = "true" OR stateGet("burn_started","false") = "true" {
        RETURN "interrupted-burn".
    }
    RETURN "".
}

LOCAL FUNCTION _scanCarrier { RETURN _scanCarrierReason() = "". }

LOCAL FUNCTION _scanHold {
    PARAMETER reason.
    mLogWarn("STATS scan-pair hold reason="+reason).
    RETURN FALSE.
}

LOCAL FUNCTION _scanPolicy {
    RETURN RELAY_VERIFY_HARDWARE = 1 AND RELAY_TAG_PREFIX = "scansat_decoupler"
        AND RELAY_COUNT = 2 AND RELAY_MIN_EC >= 200
        AND RELAY_ALT >= 72000 AND SCAN_SECOND_ALT > RELAY_ALT AND SCAN_SECOND_ALT <= 89000
        AND SCAN_PLANE_GAP >= 1 AND SCAN_PLANE_GAP <= 90
        AND RELAY_RESERVE_DV >= 50 AND RELAY_RESERVE_DV < 1e30
        AND LIST("MUN","MINMUS","KERBIN"):CONTAINS(getTarget():TOUPPER)
        AND stateGet("vehicle","") = "Espoir"
        AND stateGet("mission_id","") = getTarget():TOLOWER+"_scan_pair".
}

LOCAL FUNCTION _scanPayload {
    PARAMETER idx.
    LOCAL info IS relayPayloadInfo(idx).
    LOCAL tagName IS "scansat_core"+idx.
    IF NOT info["OK"] {
        LOCAL detail IS "".
        IF info:HASKEY("DC") { SET detail TO " stage="+info["DC"]:STAGE. }
        mLogWarn("STATS scan-check tag="+RELAY_TAG_PREFIX+idx+" reason="+info["REASON"]+detail).
        RETURN FALSE.
    }
    LOCAL cores IS SHIP:PARTSTAGGED(tagName).
    IF cores:LENGTH <> 1 OR NOT info["UIDS"]:CONTAINS(cores[0]:UID)
            OR NOT cores[0]:HASMODULE("ModuleCommand") OR NOT cores[0]:HASMODULE("kOSProcessor")
            OR info["COMMAND"] <> 1 {
        mLogWarn("Expected one tagged OKTO under its own separator, "+tagName+"."). RETURN FALSE.
    }
    LOCAL scanners IS 0.
    FOR p IN info["PARTS"] { IF p:HASMODULE("SCANsat") { SET scanners TO scanners+1. } }
    mLog("STATS scan-check tag="+tagName+" stage="+info["DC"]:STAGE+" staged="+info["DC"]:STAGED
        +" radar="+scanners+" relay="+info["RELAYS"]+" solar="+info["PANELS"]
        +" EC="+ROUND(info["EC"],1)+"/"+info["CAPACITY"]+" separation="+info["FORCE"]).
    IF info["FORCE"] = 0 { PRINT "Zero force. Nudge the carrier clear by hand after release.". }
    RETURN scanners > 0 AND info["FORCE"] >= 0 AND info["FORCE"] < 1e30.
}

// Both probes take their batteries and arrays with them. The empty
// carrier needs its own power and command module for the disposal burn.
LOCAL FUNCTION _scanCarrierPower {
    LOCAL excluded IS LIST().
    FOR idx IN LIST(1,2) {
        LOCAL info IS relayPayloadInfo(idx).
        FOR uid_ IN info["UIDS"] { excluded:ADD(uid_). }
    }
    LOCAL panel IS FALSE.
    LOCAL charge IS 0.
    FOR p IN SHIP:PARTS {
        IF NOT excluded:CONTAINS(p:UID) {
            IF p:HASMODULE("ModuleDeployableSolarPanel") { SET panel TO TRUE. }
            FOR res IN p:RESOURCES {
                IF res:NAME = "ElectricCharge" { SET charge TO charge+res:AMOUNT. }
            }
        }
    }
    IF NOT panel OR charge <= 0 { mLogWarn("Check retained carrier power."). RETURN FALSE. }
    RETURN CORE:PART:HASMODULE("ModuleCommand").
}

GLOBAL FUNCTION scanPairInventory {
    IF CORE:TAG <> "main_core" OR NOT _scanCarrier() OR HASNODE {
        mLogWarn("Use main_core on the active, idle carrier at 1x with no maneuver."). RETURN FALSE.
    }
    LOCAL firstOk IS _scanPayload(1).
    LOCAL secondOk IS _scanPayload(2).
    RETURN firstOk AND secondOk AND _scanCarrierPower().
}

GLOBAL FUNCTION phaseScanCheck {
    IF NOT _scanPolicy() OR SHIP:STATUS <> "PRELAUNCH" {
        mLogWarn("SCAN_CHECK requires the matching pair mission on the launchpad.").
        yieldToPrompt(). RETURN.
    }
    IF NOT scanPairInventory() {
        mLogWarn("SCAN_CHECK held. Verify both branches before launching."). yieldToPrompt(). RETURN.
    }
    nextPhase(xferSeq).
}

LOCAL FUNCTION _scanOrbit {
    PARAMETER craft.
    LOCAL orb IS craft:ORBIT.
    RETURN craft:BODY = SHIP:BODY AND NOT orb:HASNEXTPATCH
        AND orb:PERIAPSIS >= 70000 AND orb:APOAPSIS <= 90000
        AND orb:APOAPSIS >= orb:PERIAPSIS AND ABS(orb:INCLINATION-90) <= 1
        AND orb:LAN >= 0 AND orb:LAN < 360
        AND (NOT craft:BODY:ATM:EXISTS OR orb:PERIAPSIS >= craft:BODY:ATM:HEIGHT+10000).
}

LOCAL FUNCTION _scanCampaign {
    RETURN stateGet("mission_id","")+":"+stateGetNum("launch_time",0)+":"+CORE:PART:UID.
}

LOCAL FUNCTION _scanContextReason {
    LOCAL reason IS _scanCarrierReason().
    IF reason <> "" { RETURN reason. }
    IF HASNODE { RETURN "maneuver-node". }
    IF stateGet("phase","") <> "SCAN_PAIR" { RETURN "phase="+stateGet("phase",""). }
    IF NOT _scanPolicy() { RETURN "policy mission="+stateGet("mission_id","")+" target="+getTarget()
        +" alt="+RELAY_ALT+"/"+SCAN_SECOND_ALT+" gap="+SCAN_PLANE_GAP. }
    IF SHIP:BODY:NAME:TOUPPER <> getTarget():TOUPPER { RETURN "wrong-body". }
    IF SHIP:STATUS <> "ORBITING" { RETURN "status="+SHIP:STATUS. }
    IF SHIP:ORBIT:HASNEXTPATCH { RETURN "orbit-transition". }
    IF NOT (SHIP:PERIAPSIS > MAX(10000,SHIP:BODY:ATM:HEIGHT)) { RETURN "low-pe". }
    RETURN "".
}

LOCAL FUNCTION _scanContext { RETURN _scanContextReason() = "". }

LOCAL FUNCTION _scanPlaced {
    PARAMETER craft, idx.
    IF NOT _scanOrbit(craft) { RETURN FALSE. }
    IF idx = 1 { RETURN TRUE. }
    LOCAL initial IS stateGetNum("scan_first_lan",-1).
    RETURN initial >= 0 AND initial < 360
        AND ABS(MOD(craft:ORBIT:LAN-initial-SCAN_PLANE_GAP+540,360)-180) <= 1.
}

LOCAL FUNCTION _scanValidate {
    PARAMETER idx, released.
    LOCAL intent IS stateGet("relay_"+idx+"_intent",LEXICON()).
    LOCAL cores IS released:PARTSTAGGED("scansat_core"+idx).
    LOCAL valid IS cores:LENGTH = 1 AND intent:HASKEY("UIDS")
        AND intent["UIDS"]:CONTAINS(cores[0]:UID) AND _scanPlaced(released,idx)
        AND released:PARTS:LENGTH = intent["UIDS"]:LENGTH AND relayClearOf(released).
    IF valid {
        FOR p IN released:PARTS { IF NOT intent["UIDS"]:CONTAINS(p:UID) { SET valid TO FALSE. } }
    }
    IF valid {
        WAIT 1.
        SET valid TO _scanContext() AND relayClearOf(released) AND _scanPlaced(released,idx).
    }
    IF valid AND idx = 1 { stateSet("scan_first_lan",released:ORBIT:LAN). }
    RETURN LEXICON("VALID",valid,"REFERENCE",SHIP:ORBIT:PERIOD).
}

GLOBAL FUNCTION scanReleased {
    PARAMETER idx.
    LOCAL rec IS stateGet("relay_"+idx+"_record",LEXICON()).
    LOCAL intent IS stateGet("relay_"+idx+"_intent",LEXICON()).
    RETURN stateGet("scan_campaign","") = _scanCampaign()
        AND rec:HASKEY("VALID") AND rec["VALID"] AND rec:HASKEY("UID")
        AND intent:HASKEY("UIDS") AND intent["UIDS"]:CONTAINS(rec["UID"])
        AND relayAttachedCount(intent["UIDS"]) = 0
        AND SHIP:PARTSTAGGED("scansat_core"+idx):LENGTH = 0.
}

LOCAL FUNCTION _scanReady {
    PARAMETER idx.
    IF NOT _scanContext() OR NOT _scanPlaced(SHIP,idx) OR NOT _scanPayload(idx)
            OR NOT (SHIP:AVAILABLETHRUST > 0 AND SHIP:AVAILABLETHRUST < 1e30) { RETURN FALSE. }
    LOCAL alt IS RELAY_ALT.
    LOCAL needed IS RELAY_RESERVE_DV.
    IF idx = 1 {
        IF NOT _scanPayload(2) { RETURN FALSE. }
        // Plane rotation plus altitude change, with no credit for shedding mass.
        LOCAL speed IS SQRT(SHIP:BODY:MU/(SHIP:BODY:RADIUS+RELAY_ALT)).
        LOCAL turn IS 2*speed*SIN(SCAN_PLANE_GAP/2).
        LOCAL climb IS speed-SQRT(SHIP:BODY:MU/(SHIP:BODY:RADIUS+SCAN_SECOND_ALT)).
        SET needed TO needed+1.1*(turn+climb)+10.
    } ELSE {
        IF NOT scanReleased(1) { RETURN FALSE. }
        SET alt TO SCAN_SECOND_ALT.
    }
    PRINT "Carrier active stage "+ROUND(STAGE:DELTAV:VACUUM,1)+" m/s, need "+ROUND(needed,1)+".".
    RETURN _scanCarrierPower() AND ABS(SHIP:PERIAPSIS-alt) <= 1500 AND ABS(SHIP:APOAPSIS-alt) <= 1500
        AND STAGE:DELTAV:VACUUM >= needed AND STAGE:DELTAV:VACUUM < 1e30.
}

LOCAL FUNCTION _scanSelectLeg {
    PARAMETER idx.
    IF NOT scanReleased(idx) OR NOT _scanContext() { RETURN FALSE. }
    IF idx = 1 {
        LOCAL firstLan IS stateGetNum("scan_first_lan",-1).
        IF NOT (firstLan >= 0 AND firstLan < 360) { RETURN FALSE. }
        missionOverrideUpdate(LEXICON("SHAPE_LAN",MOD(firstLan+SCAN_PLANE_GAP,360),
            "SHAPE_AP",SCAN_SECOND_ALT,"SHAPE_PE",SCAN_SECOND_ALT,"SHAPE_RESERVE_DV",RELAY_RESERVE_DV)).
        stateSaveReloadState("SCAN_SECOND_PLANE","SHAPE","SHAPE").
        PRINT "A released. REBOOT. to shape the second polar orbit.".
    } ELSE {
        IF NOT scanReleased(1) { RETURN FALSE. }
        stateSaveReloadState("SCAN_CARRIER_ONLY","SCAN_DISPOSE","SCAN_DISPOSE").
        PRINT "B released. Stay at 1x. Check antennas and panels. Get 100 m clear before disposal REBOOT.".
    }
    RETURN TRUE.
}

// A power loss or zero-force separation may leave intent without proof.
// Locate the original branch by flight IDs, never by a reusable craft name.
// This path cannot send a decoupler event, even if the first event failed.
LOCAL FUNCTION _scanProveRelease {
    PARAMETER idx.
    LOCAL key IS "relay_"+idx.
    LOCAL intent IS stateGet(key+"_intent",LEXICON()).
    IF stateGet("scan_campaign","") <> _scanCampaign() { RETURN _scanHold("campaign-mismatch"). }
    IF NOT intent:HASKEY("UIDS") OR intent["UIDS"]:LENGTH = 0 { RETURN _scanHold("missing-release-ids"). }
    IF relayAttachedCount(intent["UIDS"]) <> 0 OR SHIP:PARTSTAGGED("scansat_core"+idx):LENGTH <> 0 {
        RETURN _scanHold("payload-still-attached index="+idx).
    }
    LOCAL nearby IS LIST(). LIST TARGETS IN nearby.
    FOR sat IN nearby {
        IF sat <> SHIP AND NOT sat:ISDEAD AND sat:LOADED AND sat:UNPACKED {
            LOCAL cores IS sat:PARTSTAGGED("scansat_core"+idx).
            IF cores:LENGTH = 1 AND intent["UIDS"]:CONTAINS(cores[0]:UID) {
                LOCAL proof IS _scanValidate(idx,sat).
                IF NOT proof["VALID"] {
                    RETURN _scanHold("proof-failed index="+idx+" parts="+sat:PARTS:LENGTH+"/"+intent["UIDS"]:LENGTH
                        +" range="+ROUND((sat:POSITION-SHIP:POSITION):MAG,1)+" clear="+relayClearOf(sat)
                        +" orbit="+_scanPlaced(sat,idx)+" context="+_scanContextReason()).
                }
                stateSet(key+"_record",LEXICON("TIME",TIME:SECONDS,"PERIOD",sat:ORBIT:PERIOD,
                    "VALID",TRUE,"UID",cores[0]:UID)).
                RETURN _scanSelectLeg(idx).
            }
        }
    }
    RETURN _scanHold("released-core-not-in-physics-range index="+idx).
}

GLOBAL FUNCTION scanPairReview {
    PARAMETER requested IS 0.
    LOCAL reason IS _scanContextReason().
    IF reason <> "" { RETURN _scanHold(reason). }
    LOCAL campaign IS stateGet("scan_campaign","").
    IF campaign <> "" AND campaign <> _scanCampaign() { RETURN _scanHold("campaign-mismatch"). }
    LOCAL idx IS 1.
    IF scanReleased(1) {
        IF scanReleased(2) { RETURN _scanSelectLeg(2). }
        // A manual nudge can change the carrier's orbit. Prove a pending
        // separation before considering another maneuver with the carrier.
        IF stateGet("relay_2_intent",LEXICON()):LENGTH = 0 AND NOT _scanPlaced(SHIP,2) {
            PRINT "First release verified. Restoring second orbit plan.".
            RETURN _scanSelectLeg(1).
        }
        SET idx TO 2.
    } ELSE IF stateGet("relay_2_record",LEXICON()):LENGTH > 0
            OR stateGet("relay_2_intent",LEXICON()):LENGTH > 0 { RETURN FALSE. }
    IF stateGet("relay_"+idx+"_intent",LEXICON()):LENGTH > 0
            OR stateGet("relay_"+idx+"_record",LEXICON()):LENGTH > 0 {
        IF (requested = idx OR requested = 0 OR requested = "verify") AND _scanProveRelease(idx) { RETURN TRUE. }
        PRINT "Verify only. Once clear, repeat scanpair with index "+idx+". No replay.". RETURN FALSE.
    }
    IF requested = "verify" { RETURN _scanHold("no-pending-release index="+idx). }
    IF NOT _scanReady(idx) { PRINT "Check polar orbit, payload, active engine and reserve.". RETURN FALSE. }
    IF requested <> idx {
        LOCAL commandPath IS "0:/cmd/scanpair.ks".
        IF EXISTS("1:/cmd/scanpair.ksm") { SET commandPath TO "1:/cmd/scanpair.ksm". }
        PRINT "Review orbit and separation path. Release only with".
        PRINT "RUNPATH("+CHAR(34)+commandPath+CHAR(34)+","+idx+").".
        RETURN FALSE.
    }
    stateSet("scan_campaign",_scanCampaign()).
    IF NOT relayReleasePayload(idx,_scanContext@,_scanValidate@,2) {
        IF stateGet("relay_"+idx+"_intent",LEXICON()):LENGTH = 0 {
            PRINT "No separation commanded. Check hold reason above before retrying.".
        } ELSE {
            PRINT "Release recorded. If separated, nudge clear to 15 m, stop thrust, repeat index "+idx+" for verification.".
        }
        RETURN FALSE.
    }
    RETURN _scanSelectLeg(idx).
}

GLOBAL FUNCTION phaseScanPair {
    IF scanPairReview() { yieldToPrompt(). RETURN. }
    yieldToPrompt("SCAN_PAIR paused for operator review.").
}

GLOBAL FUNCTION scanDisposalReady {
    RETURN _scanCarrier() AND _scanPolicy() AND stateGet("phase","") = "SCAN_DISPOSE"
        AND SHIP:BODY:NAME:TOUPPER = getTarget():TOUPPER AND SHIP:STATUS = "ORBITING"
        AND scanReleased(1) AND scanReleased(2) AND _scanPlaced(SHIP,2).
}
