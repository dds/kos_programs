// Stock sample return. Record the multiset BEFORE moving any data. A
// successful Collect All request alone never authorizes disposal.
@LAZYGLOBAL OFF.

GLOBAL FUNCTION sampleBox {
    LOCAL boxes IS SHIP:PARTSNAMED("ScienceBox").
    IF boxes:LENGTH <> 1 { RETURN 0. }
    LOCAL box IS boxes[0].
    IF box:DECOUPLEDIN <> CORE:PART:DECOUPLEDIN
            OR NOT box:HASMODULE("ModuleScienceContainer") { RETURN 0. }
    RETURN box:GETMODULE("ModuleScienceContainer").
}

LOCAL _sampleRetryAfter IS 0.

LOCAL FUNCTION _sampleCount {
    PARAMETER inventory.
    PARAMETER title_.
    IF NOT inventory:HASKEY(title_) { SET inventory[title_] TO 0. }
    SET inventory[title_] TO inventory[title_]+1.
}

LOCAL FUNCTION _sampleBoxCounts {
    PARAMETER box.
    LOCAL actual IS LEXICON().
    FOR datum IN box:DATA { _sampleCount(actual,datum:TITLE). }
    RETURN actual.
}

LOCAL FUNCTION _sampleContains {
    PARAMETER actual.
    PARAMETER expected.
    IF expected:LENGTH = 0 { RETURN FALSE. }
    FOR key IN expected:KEYS {
        IF NOT actual:HASKEY(key) OR actual[key] < expected[key] { RETURN FALSE. }
    }
    RETURN TRUE.
}

GLOBAL FUNCTION sampleStored {
    LOCAL box IS sampleBox().
    IF box = 0 { RETURN FALSE. }
    IF stateGet("vehicle","") = "4A1" { RETURN box:DATA:LENGTH > 0. }
    RETURN _sampleContains(_sampleBoxCounts(box),stateGet("sample_manifest",LEXICON())).
}

// After Moho exit the flight cannot acquire any more Moho readings. A
// missed observation is distinct from losing data already on the vehicle.
// Recheck this flight's pass on every direct/Eve release validation.
LOCAL FUNCTION _sampleMohoExit {
    PARAMETER lowTag.
    LOCAL phase IS stateGet("phase","").
    IF lowTag <> "flyby_low" OR stateGet("mission_id","") <> "moho_flyby"
            OR (phase <> "FLYBY" AND phase <> "SOLAR_RETURN")
            OR NOT stateGet("sample_return",FALSE) OR SHIP:BODY <> SUN { RETURN FALSE. }
    LOCAL launched IS stateGetNum("launch_time",0).
    LOCAL peUt IS stateGetNum("flyby_pe_ut",-1).
    RETURN launched > 0 AND stateGet("flyby_pass_id","") = "moho_flyby:"+launched+":Moho"
        AND peUt > launched AND TIME:SECONDS > peUt.
}

LOCAL FUNCTION _sampleInventory {
    PARAMETER collect.
    PARAMETER lowTag.
    PARAMETER surface.
    PARAMETER entry.
    LOCAL box IS sampleBox().
    IF box = 0 OR ABORT { RETURN FALSE. }
    LOCAL inventory IS _sampleBoxCounts(box).
    LOCAL observed IS stateGet("science_flight_samples",LEXICON()).
    LOCAL pending IS stateGet("science_flight_pending",LEXICON()).
    LOCAL reserved IS 0.
    LOCAL missed IS 0.
    LOCAL loose IS FALSE.
    // The crew can move or transmit any boxed record between visits. Verify
    // only the current transfer on 4A1, without persisting a title history.
    LOCAL onion IS surface AND stateGet("vehicle","") = "4A1".
    // A new crew report can stay in the returning pod at entry.
    LOCAL onionEntry IS entry AND onion
        AND stateGet("phase","") = "SAMPLE_ENTRY" AND sampleOnionReady().
    FOR part IN SHIP:PARTS {
        LOCAL index IS 0.
        UNTIL index >= part:MODULES:LENGTH {
            LOCAL instrument IS part:GETMODULEBYINDEX(index).
            IF instrument:ISTYPE("ScienceExperimentModule") {
                LOCAL key IS part:UID+":"+index.
                IF lowTag <> "" AND part:TAG = lowTag {
                    SET reserved TO reserved+1.
                    IF NOT observed:HASKEY(key) OR NOT observed[key]:CONTAINS(":SPACE_LOW") {
                        SET missed TO missed+1.
                    }
                }
                IF instrument:HASDATA {
                    // Let the shared pulse acknowledge the deployment first.
                    IF pending:HASKEY(key) OR instrument:DATA:LENGTH = 0 { RETURN FALSE. }
                    IF onionEntry AND part = SHIP:ROOTPART {
                        mLog("STATS sample-entry retained pod records="+instrument:DATA:LENGTH).
                    } ELSE {
                        SET loose TO TRUE.
                        FOR datum IN instrument:DATA {
                            // Identical landed Goo readings share one stock container slot.
                            IF NOT surface OR NOT inventory:HASKEY(datum:TITLE) {
                                _sampleCount(inventory,datum:TITLE).
                            }
                        }
                    }
                }
            }
            SET index TO index+1.
        }
    }
    LOCAL afterPass IS NOT surface AND _sampleMohoExit(lowTag).
    IF afterPass AND (pending:LENGTH > 0 OR NOT sampleStored()) { RETURN FALSE. }
    IF (loose OR surface OR afterPass) AND collect AND NOT ABORT AND TIME:SECONDS >= _sampleRetryAfter {
        IF NOT onion {
            LOCAL expected IS stateGet("sample_manifest",LEXICON()):COPY.
            FOR key IN inventory:KEYS {
                IF NOT expected:HASKEY(key) OR expected[key] < inventory[key] {
                    SET expected[key] TO inventory[key].
                }
            }
            stateSet("sample_manifest",expected).
        }
        IF loose {
            SET _sampleRetryAfter TO TIME:SECONDS+3.
            box:COLLECTALL().
        }
        mLog("STATS sample collection records="+box:DATA:LENGTH+" stored="+sampleStored()).
    }
    IF surface {
        // A later Collect All can add orbital science to a verified surface
        // load. Never replace missing records or credit data still on an
        // experiment. Re-read after collection before protecting additions.
        LOCAL stored IS _sampleBoxCounts(box).
        LOCAL prior IS stateGet("sample_manifest",LEXICON()).
        IF ABORT OR (NOT onion AND NOT _sampleContains(stored,prior)) { RETURN FALSE. }
        IF onion AND inventory:LENGTH = 0 { RETURN TRUE. }
        IF NOT _sampleContains(stored,inventory) {
            // One bounded transfer of new readings before the rack is lost.
            // Never rewrite the manifest on a failed or incomplete transfer.
            IF NOT onionEntry OR NOT sampleIdle() OR SHIP:BODY:NAME <> "Kerbin"
                    OR SHIP:ALTITUDE <= SHIP:BODY:ATM:HEIGHT { RETURN FALSE. }
            mLog("STATS sample-entry collecting new experiment readings before release").
            box:COLLECTALL().
            WAIT 1.
            IF NOT sampleIdle() OR NOT sampleOnionReady() { RETURN FALSE. }
            SET stored TO _sampleBoxCounts(box).
            IF NOT _sampleContains(stored,inventory) { RETURN FALSE. }
        }
        IF NOT onion AND NOT _sampleContains(prior,stored) {
            stateSet("sample_manifest",stored).
            mLog("STATS sample manifest extended titles="+stored:LENGTH+" records="+box:DATA:LENGTH).
        }
        RETURN TRUE.
    }
    IF loose OR pending:LENGTH > 0 OR reserved = 0 OR NOT sampleStored() { RETURN FALSE. }
    IF missed = 0 { RETURN TRUE. }
    IF NOT afterPass { RETURN FALSE. }
    LOCAL seen IS FALSE.
    FOR key IN observed:KEYS {
        IF observed[key] = "moho_flyby:Moho:SPACE_HIGH" OR observed[key] = "moho_flyby:Moho:SPACE_LOW" {
            SET seen TO TRUE.
        }
    }
    IF seen AND NOT collect {
        mLogWarn("STATS flyby partial science missedLow="+missed+"/"+reserved
            +" boxed="+box:DATA:LENGTH+" verified=True. Review before approving rack release.").
    }
    RETURN seen.
}

GLOBAL FUNCTION sampleInventory {
    PARAMETER collect.
    PARAMETER lowTag.
    RETURN _sampleInventory(collect,lowTag,FALSE,FALSE).
}

GLOBAL FUNCTION sampleSurfaceStored {
    PARAMETER collect.
    RETURN _sampleInventory(collect,"",TRUE,FALSE).
}

GLOBAL FUNCTION sampleOnionEntryStored {
    RETURN _sampleInventory(FALSE,"",TRUE,TRUE).
}

// The Onion releases its bottom node, while the root and the entire
// top stack stay aboard. kOS assigns the same DECOUPLEDIN to both
// branches of an integrated separator, so check the actual part tree.
LOCAL FUNCTION _onionRetained {
    PARAMETER part_.
    LOCAL branch IS part_.
    UNTIL NOT branch:HASPARENT {
        IF branch:HASMODULE("ModuleScienceExperiment") OR branch:HASMODULE("ModuleDecouple")
                OR branch:HASMODULE("ModuleAnchoredDecoupler") { RETURN FALSE. }
        SET branch TO branch:PARENT.
    }
    RETURN branch = SHIP:ROOTPART.
}

GLOBAL FUNCTION sampleOnionReady {
    PARAMETER requireBox IS TRUE.
    LOCAL pod IS SHIP:ROOTPART.
    IF NOT pod:HASMODULE("ModuleAnchoredDecoupler") OR NOT pod:HASMODULE("ModuleCommand")
            OR NOT pod:HASMODULE("ModuleAblator") OR NOT pod:ISTYPE("Separator")
            OR pod:ISDECOUPLED OR pod:STAGE <> 1 OR NOT pod:STAGED
            OR NOT pod:GETMODULE("ModuleAnchoredDecoupler"):HASEVENT("Decouple")
            OR SHIP:PARTSTAGGED("return_decoupler"):LENGTH <> 0
            OR NOT _onionRetained(CORE:PART) { RETURN FALSE. }
    IF requireBox OR SHIP:PARTSNAMED("ScienceBox"):LENGTH > 0 {
        IF sampleBox() = 0 OR NOT _onionRetained(SHIP:PARTSNAMED("ScienceBox")[0]) { RETURN FALSE. }
    }
    LOCAL chute IS FALSE.
    LOCAL charged IS FALSE.
    LOCAL rack IS FALSE.
    FOR res IN pod:RESOURCES {
        IF res:NAME = "Ablator" AND res:AMOUNT > 0 { SET charged TO TRUE. }
    }
    FOR child IN pod:CHILDREN {
        // Exclude the standalone instruments attached to the pod.
        IF child:HASMODULE("ModuleScienceExperiment") AND child:CHILDREN:LENGTH > 0 { SET rack TO TRUE. }
    }
    FOR part IN SHIP:PARTS {
        IF part:STAGE = 0 AND part:HASMODULE("ModuleParachute") AND _onionRetained(part) {
            SET chute TO TRUE.
        }
    }
    RETURN charged AND chute AND rack.
}

GLOBAL FUNCTION sampleSeparator {
    PARAMETER tag_.
    IF tag_ = "" { RETURN 0. }
    IF tag_ = "return_decoupler" AND stateGet("vehicle","") = "4A1" {
        IF sampleOnionReady() { RETURN SHIP:ROOTPART. }
        RETURN 0.
    }
    LOCAL parts IS SHIP:PARTSTAGGED(tag_).
    IF parts:LENGTH <> 1 OR NOT parts[0]:ISTYPE("Separator") OR parts[0]:ISDECOUPLED
            OR NOT parts[0]:HASMODULE("ModuleDecouple")
            OR parts[0]:STAGE <= CORE:PART:DECOUPLEDIN
            OR NOT parts[0]:GETMODULE("ModuleDecouple"):HASEVENT("Decouple") { RETURN 0. }
    // Optional assembly cross-check. A shield never authorizes staging
    // or traversal to some more distant separator.
    IF tag_ = "return_decoupler" {
        LOCAL shields IS SHIP:PARTSTAGGED("lander_heatshield").
        LOCAL existing IS SHIP:PARTSTAGGED("reentry_heatshield").
        IF shields:LENGTH > 0 AND existing:LENGTH > 0 { RETURN 0. }
        IF existing:LENGTH > 0 { SET shields TO existing. }
        IF shields:LENGTH > 0 {
            IF shields:LENGTH <> 1 OR NOT shields[0]:HASMODULE("ModuleAblator")
                    OR shields[0]:DECOUPLEDIN <> CORE:PART:DECOUPLEDIN
                    OR NOT shields[0]:CHILDREN:CONTAINS(parts[0]) { RETURN 0. }
            FOR res IN shields[0]:RESOURCES {
                IF res:NAME = "Ablator" AND res:AMOUNT > 0 { RETURN parts[0]. }
            }
            RETURN 0.
        }
    }
    RETURN parts[0].
}

GLOBAL FUNCTION sampleCapsuleEquipped {
    IF stateGet("vehicle","") = "4A1" { RETURN sampleOnionReady(). }
    LOCAL chute IS FALSE.
    LOCAL shield IS FALSE.
    FOR part IN SHIP:PARTS {
        IF part:DECOUPLEDIN = CORE:PART:DECOUPLEDIN {
            IF part:HASMODULE("ModuleParachute") { SET chute TO TRUE. }
            IF part:HASMODULE("ModuleAblator") {
                FOR res IN part:RESOURCES {
                    IF res:NAME = "Ablator" AND res:AMOUNT > 0 { SET shield TO TRUE. }
                }
            }
        }
    }
    RETURN chute AND shield.
}

GLOBAL FUNCTION sampleCapsuleOk {
    RETURN sampleCapsuleEquipped() AND (stateGet("vehicle","") = "4A1" OR sampleStored()).
}

GLOBAL FUNCTION sampleControlsIdle {
    RETURN NOT ABORT AND SHIP = KUNIVERSE:ACTIVEVESSEL AND WARP = 0
        AND KUNIVERSE:TIMEWARP:ISSETTLED
        AND SHIP:THRUST >= 0 AND SHIP:THRUST <= 0.001
        AND SHIP:CONTROL:MAINTHROTTLE <= 0 AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0.
}

GLOBAL FUNCTION sampleIdle {
    RETURN sampleControlsIdle() AND NOT HASNODE
        AND stateGet("burn_pending","false") <> "true"
        AND stateGet("burn_started","false") <> "true".
}

// Shared 30-degree turn for lateral clearance of the spent stack.
GLOBAL FUNCTION _sampleSideAim {
    LOCAL aft IS SHIP:SRFRETROGRADE:FOREVECTOR.
    IF ABORT OR phaseShouldYield { RETURN aft. }
    LOCAL side IS VCRS(SHIP:UP:VECTOR,aft).
    IF side:MAG < 0.1 { RETURN aft. }
    RETURN aft*COS(30)+side:NORMALIZED*SIN(30).
}
