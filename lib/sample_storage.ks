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
    RETURN _sampleContains(_sampleBoxCounts(box),stateGet("sample_manifest",LEXICON())).
}

LOCAL FUNCTION _sampleInventory {
    PARAMETER collect.
    PARAMETER lowTag.
    PARAMETER surface.
    LOCAL box IS sampleBox().
    IF box = 0 OR ABORT { RETURN FALSE. }
    LOCAL inventory IS _sampleBoxCounts(box).
    LOCAL observed IS stateGet("science_flight_samples",LEXICON()).
    LOCAL pending IS stateGet("science_flight_pending",LEXICON()).
    LOCAL lowOk IS TRUE.
    LOCAL reserved IS 0.
    LOCAL loose IS FALSE.
    FOR part IN SHIP:PARTS {
        LOCAL index IS 0.
        UNTIL index >= part:MODULES:LENGTH {
            LOCAL instrument IS part:GETMODULEBYINDEX(index).
            IF instrument:ISTYPE("ScienceExperimentModule") {
                LOCAL key IS part:UID+":"+index.
                IF lowTag <> "" AND part:TAG = lowTag {
                    SET reserved TO reserved+1.
                    IF NOT observed:HASKEY(key) OR NOT observed[key]:CONTAINS(":SPACE_LOW") {
                        SET lowOk TO FALSE.
                    }
                }
                IF instrument:HASDATA {
                    // Let the shared pulse acknowledge the deployment first.
                    IF pending:HASKEY(key) OR instrument:DATA:LENGTH = 0 { RETURN FALSE. }
                    SET loose TO TRUE.
                    FOR datum IN instrument:DATA {
                        // Identical landed Goo readings share one stock container slot.
                        IF NOT surface OR NOT inventory:HASKEY(datum:TITLE) {
                            _sampleCount(inventory,datum:TITLE).
                        }
                    }
                }
            }
            SET index TO index+1.
        }
    }
    IF (loose OR surface) AND collect AND NOT ABORT AND TIME:SECONDS >= _sampleRetryAfter {
        LOCAL expected IS stateGet("sample_manifest",LEXICON()):COPY.
        FOR key IN inventory:KEYS {
            IF NOT expected:HASKEY(key) OR expected[key] < inventory[key] {
                SET expected[key] TO inventory[key].
            }
        }
        stateSet("sample_manifest",expected).
        IF loose {
            SET _sampleRetryAfter TO TIME:SECONDS+3.
            box:COLLECTALL().
        }
        mLog("STATS sample collection records="+box:DATA:LENGTH+" verified="+sampleStored()).
    }
    IF surface {
        // A later Collect All can add orbital science to a verified surface
        // load. Never replace missing records or credit data still on an
        // experiment. Re-read after collection before protecting additions.
        LOCAL stored IS _sampleBoxCounts(box).
        LOCAL prior IS stateGet("sample_manifest",LEXICON()).
        IF ABORT OR NOT _sampleContains(stored,prior) OR NOT _sampleContains(stored,inventory) {
            RETURN FALSE.
        }
        IF NOT _sampleContains(prior,stored) {
            stateSet("sample_manifest",stored).
            mLog("STATS sample manifest extended titles="+stored:LENGTH+" records="+box:DATA:LENGTH).
        }
        RETURN TRUE.
    }
    RETURN NOT loose AND pending:LENGTH = 0 AND reserved > 0 AND lowOk AND sampleStored().
}

GLOBAL FUNCTION sampleInventory {
    PARAMETER collect.
    PARAMETER lowTag.
    RETURN _sampleInventory(collect,lowTag,FALSE).
}

GLOBAL FUNCTION sampleSurfaceStored {
    PARAMETER collect.
    RETURN _sampleInventory(collect,"",TRUE).
}

GLOBAL FUNCTION sampleSeparator {
    PARAMETER tag_.
    IF tag_ = "" { RETURN 0. }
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
    RETURN sampleCapsuleEquipped() AND sampleStored().
}

GLOBAL FUNCTION sampleIdle {
    RETURN NOT ABORT AND SHIP = KUNIVERSE:ACTIVEVESSEL AND WARP = 0
        AND KUNIVERSE:TIMEWARP:ISSETTLED AND NOT HASNODE
        AND stateGet("burn_pending","false") <> "true"
        AND stateGet("burn_started","false") <> "true"
        AND SHIP:THRUST >= 0 AND SHIP:THRUST <= 0.001
        AND SHIP:CONTROL:MAINTHROTTLE <= 0 AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0.
}
