// Direct by default. An explicitly approved Eve itinerary uses the same
// science and release guards. Revalidate after every change of vessel mass.
@LAZYGLOBAL OFF.
GLOBAL CAPTURE_PE IS -1.

LOCAL FUNCTION _solarLeg {
    PARAMETER home, depart, duration, offset IS 0.
    RETURN solarReturnLeg(home,depart,duration,CAPTURE_PE,TARGET_AP,offset).
}

LOCAL FUNCTION _solarSearch {
    PARAMETER home.
    LOCAL firstUt IS TIME:SECONDS+3600.
    LOCAL yearSeconds IS home:ORBIT:PERIOD.
    LOCAL lastUt IS firstUt+MIN(3*yearSeconds,MAX(yearSeconds*2,4*SHIP:ORBIT:PERIOD)).
    IF SHIP:ORBIT:HASNEXTPATCH { SET lastUt TO MIN(lastUt,TIME:SECONDS+SHIP:ORBIT:NEXTPATCHETA-600). }
    IF NOT (lastUt > firstUt AND yearSeconds > 0 AND yearSeconds < 1e30) { RETURN 0. }
    LOCAL dt IS (lastUt-firstUt)/128.
    LOCAL df IS yearSeconds/24.
    LOCAL best IS LEXICON("cost",1e30).
    LOCAL i IS 0.
    mLog("Searching solar return dates. Keep this vessel active at 1x.").
    UNTIL i > 128 {
        IF NOT _solarIdle() { RETURN 0. }
        LOCAL j IS 3.
        UNTIL j > 22 OR ABORT {
            LOCAL trial IS _solarLeg(home,firstUt+i*dt,j*df).
            IF trial["cost"] < best["cost"] { SET best TO trial. }
            SET j TO j+1.
        }
        IF MOD(i,32) = 0 { mLog("STATS solar-return search row="+i+"/128 bestDv="+ROUND(best["cost"],1)). }
        SET i TO i+1.
    }
    RETURN solarRefineDates(home,best,firstUt,lastUt,dt,df,CAPTURE_PE,TARGET_AP,24,0).
}

// Verify a direct Kerbin encounter through Pe. Reject intervening bodies,
// a truncated arrival, an atmospheric first pass or unaffordable capture.
LOCAL FUNCTION _solarNative {
    PARAMETER home, plan, available, retain.
    IF plan:HASKEY("via") { RETURN eveVerify(plan,available,retain). }
    LOCAL craftRef IS SHIP.
    LOCAL depart IS plan["depart"].
    FOR sign_ IN LIST(1,-1) {
        LOCAL offset IS sign_.
        LOCAL i IS 0.
        UNTIL i >= 6 {
            IF NOT _solarIdle() OR depart < TIME:SECONDS+300
                    OR (SHIP:ORBIT:HASNEXTPATCH AND SHIP:ORBIT:NEXTPATCHETA <= depart-TIME:SECONDS) { RETURN FALSE. }
            LOCAL leg IS _solarLeg(home,depart,plan["duration"],offset).
            IF NOT (leg["cost"]+SAMPLE_RETURN_RESERVE <= available) { BREAK. }
            LOCAL nd IS nativeVectorNode(depart,leg["vector"]).
            IF nd = 0 { RETURN FALSE. }
            LOCAL stamp IS rendezvousStamp(nd).
            LOCAL accepted IS FALSE.
            LOCAL ratio IS 0.
            LOCAL post IS nd:ORBIT.
            IF post:HASNEXTPATCH AND post:NEXTPATCH:BODY = home AND post:PERIAPSIS > 0 {
                LOCAL hit IS post:NEXTPATCH.
                LOCAL pe IS hit:PERIAPSIS.
                LOCAL rp IS home:RADIUS+pe.
                IF rp > 0 AND hit:ECCENTRICITY > 1 AND hit:ETA:PERIAPSIS > post:NEXTPATCHETA+60
                        AND (NOT hit:HASNEXTPATCH OR hit:NEXTPATCHETA > hit:ETA:PERIAPSIS)
                        AND post:NEXTPATCHETA > depart-TIME:SECONDS {
                    LOCAL excess2 IS home:MU*(hit:ECCENTRICITY-1)/rp.
                    LOCAL capture IS solarCaptureCost(home,pe,TARGET_AP,excess2).
                    LOCAL desired IS home:RADIUS+CAPTURE_PE.
                    SET ratio TO SQRT(desired*(desired*excess2+2*home:MU)/(rp*(rp*excess2+2*home:MU))).
                    SET accepted TO ABS(pe-CAPTURE_PE) <= 5000 AND pe > home:ATM:HEIGHT
                        AND nd:DELTAV:MAG+capture+SAMPLE_RETURN_RESERVE <= available.
                    mLog("STATS solar-return native pe="+ROUND(pe,0)+" dv="+ROUND(nd:DELTAV:MAG,2)
                        +" capture="+ROUND(capture,2)+" reserve="+SAMPLE_RETURN_RESERVE+" available="+ROUND(available,1)
                        +" accepted="+accepted).
                }
            }
            IF accepted AND retain AND NOT ABORT AND rendezvousOwned(craftRef,nd,stamp) {
                SET plan["approvedNode"] TO stamp.
                RETURN TRUE.
            }
            IF NOT rendezvousRelease(craftRef,nd,stamp) OR NOT _solarIdle() { RETURN FALSE. }
            IF accepted { RETURN TRUE. }
            IF NOT (ratio > 0.25 AND ratio < 4) { BREAK. }
            SET offset TO offset*ratio.
            SET i TO i+1.
        }
    }
    RETURN FALSE.
}

LOCAL FUNCTION _solarHardware {
    PARAMETER attached.
    IF NOT sampleCapsuleOk() { RETURN 0. }
    IF attached AND NOT sampleInventory(FALSE,stateGet("sample_low_tag","")) { RETURN 0. }
    RETURN samplePropulsion(attached,stateGet("sample_release_tag","")).
}

LOCAL FUNCTION _solarReview {
    PARAMETER home, hardware.
    LOCAL best IS _solarSearch(home).
    IF best = 0 { RETURN 0. }
    mLogSummary("STATS solar-return opportunity departUt="+ROUND(best["depart"],1)
        +" duration="+ROUND(best["duration"],1)+" departDv="+ROUND(best["dv"],1)
        +" captureDv="+ROUND(best["capture"],1)+" reserveDv="+SAMPLE_RETURN_RESERVE
        +" returnStageDv="+ROUND(hardware["fuel"],1)).
    IF best["cost"]+SAMPLE_RETURN_RESERVE > hardware["fuel"]
            OR NOT _solarNative(home,best,hardware["fuel"],FALSE) { RETURN 0. }
    UNTIL NOT TERMINAL:INPUT:HASCHAR { TERMINAL:INPUT:GETCHAR(). }
    PRINT "R approves science release and Kerbin return. Any other key holds.".
    LOCAL deadline IS TIME:SECONDS+120.
    UNTIL TERMINAL:INPUT:HASCHAR OR NOT _solarIdle() OR TIME:SECONDS >= deadline { WAIT 0.2. }
    IF NOT _solarIdle() OR NOT TERMINAL:INPUT:HASCHAR OR TERMINAL:INPUT:GETCHAR() <> "R" { RETURN 0. }
    LOCAL plan IS LEXICON("depart",best["depart"],"duration",best["duration"],
        "release",hardware["release"],"capsule",hardware["capsule"],"core",CORE:PART:UID,
        "launch",stateGetNum("launch_time",0),"mission",stateGet("mission_id","")).
    stateSet("sample_plan",plan).
    RETURN plan.
}

LOCAL FUNCTION _solarLaunch {
    PARAMETER home, plan.
    LOCAL tag_ IS stateGet("sample_release_tag","").
    LOCAL attached IS NOT stateGet("sample_released",FALSE).
    LOCAL hardware IS _solarHardware(attached).
    IF hardware = 0 OR hardware["capsule"] <> plan["capsule"] { RETURN "return-hardware". }
    IF attached {
        IF hardware["release"] <> plan["release"] OR stateGet("sample_release_attempt",FALSE)
                OR NOT _solarNative(home,plan,hardware["fuel"],FALSE) { RETURN "release-revalidation". }
        LOCAL dc IS sampleSeparator(tag_).
        IF dc = 0 OR dc:UID <> plan["release"] OR NOT sampleInventory(FALSE,stateGet("sample_low_tag",""))
                OR NOT _solarIdle() OR NOT thrustCutoffOk() { RETURN "release-context". }
        stateSet("sample_release_attempt",TRUE).
        IF NOT _solarIdle() OR NOT sampleCapsuleOk()
                OR sampleSeparator(tag_) <> dc { RETURN "release-interrupted". }
        dc:GETMODULE("ModuleDecouple"):DOEVENT("Decouple").
        WAIT 2.
        IF NOT _solarIdle() OR CORE:PART:UID <> plan["core"] { RETURN "separation-context". }
        SET hardware TO _solarHardware(FALSE).
        IF hardware = 0 OR hardware["capsule"] <> plan["capsule"] { RETURN "separation-unverified". }
        stateSet("sample_released",TRUE).
    }
    FOR eng IN hardware["engines"] {
        IF NOT _solarIdle() { RETURN "ignition-context". }
        IF NOT eng:IGNITION { eng:ACTIVATE. }
    }
    WAIT 2.
    FOR eng IN hardware["engines"] {
        IF NOT eng:IGNITION OR eng:FLAMEOUT OR NOT (eng:AVAILABLETHRUST > 0) { RETURN "engines". }
    }
    LOCAL available IS MIN(hardware["fuel"],SHIP:DELTAV:VACUUM).
    IF NOT _solarNative(home,plan,available,TRUE) { RETURN "post-release-trajectory". }
    IF ABORT OR phaseShouldYield OR NOT HASNODE OR WARP <> 0 OR ALLNODES:LENGTH <> 1
            OR NOT sampleStored() OR SHIP:BODY <> SUN { RETURN "execution-context". }
    stateSet("sample_departure_attempt",TRUE).
    IF ABORT OR phaseShouldYield OR WARP <> 0 OR NOT HASNODE OR NOT rendezvousOwned(SHIP,NEXTNODE,plan["approvedNode"]) {
        RETURN "node-changed".
    }
    IF plan:HASKEY("via") {
        IF NOT executeManeuver(0,eveIgnition@) { RETURN "burn-review". }
    } ELSE IF NOT executeManeuver() { RETURN "burn-review". }
    IF NOT thrustCutoffOk() OR NOT _solarIdle() { RETURN "burn-cutoff". }
    IF plan:HASKEY("via") {
        SET plan["coast"] TO "inbound".
        stateSet("sample_plan",plan).
        RETURN "".
    }
    IF NOT SHIP:ORBIT:HASNEXTPATCH OR SHIP:ORBIT:NEXTPATCH:BODY <> home {
        RETURN "encounter-lost-after-burn".
    }
    RETURN "".
}

LOCAL FUNCTION _solarHandoff {
    PARAMETER plan, home.
    IF plan:HASKEY("via") AND (NOT plan:HASKEY("coast") OR NOT eveCoast(plan,home)) {
        mLogError("Eve return held. Check live flyby clearance, Kerbin encounter and capture fuel. No departure replay.").
        yieldToPrompt(). RETURN.
    }
    stateSet("xing_arrival_ut",TIME:SECONDS+SHIP:ORBIT:NEXTPATCHETA).
    stateSet("xing_arrival_target",home:NAME).
    nextPhase(xferSeq).
}

GLOBAL FUNCTION phaseSolarReturn {
    LOCAL home IS missionTargetBody().
    LOCAL plan IS stateGet("sample_plan",LEXICON()).
    IF plan:HASKEY("via") AND plan:HASKEY("coast") AND home:NAME = "Kerbin" {
        _solarHandoff(plan,home). RETURN.
    }
    IF NOT _solarIdle() OR home:NAME <> "Kerbin" OR NOT stateGet("sample_return",FALSE)
            OR stateGet("sample_departure_attempt",FALSE) OR NOT sampleStored()
            OR CAPTURE_PE <= home:ATM:HEIGHT OR TARGET_AP <= CAPTURE_PE {
        mLogError("Solar return requires an idle sample carrier in solar orbit with no previous burn attempt.").
        yieldToPrompt(). RETURN.
    }
    IF plan:LENGTH > 0 AND plan["depart"] <= TIME:SECONDS+300
            AND NOT stateGet("sample_release_attempt",FALSE) {
        mLogWarn("Unflown sample return expired. A new plan needs approval.").
        stateRemove("sample_plan").
        SET plan TO LEXICON().
    }
    IF plan:LENGTH = 0 {
        LOCAL hardware IS _solarHardware(TRUE).
        IF hardware = 0 {
            mLogError("Check science and return separators, samples, shield, chute and return engines.").
            yieldToPrompt(). RETURN.
        }
        SET plan TO _solarReview(home,hardware).
        IF plan = 0 {
            mLogWarn("No approved, affordable native return. Keeping science stage attached.").
            yieldToPrompt(). RETURN.
        }
    }
    IF plan["core"] <> CORE:PART:UID OR plan["launch"] <> stateGetNum("launch_time",0)
            OR plan["mission"] <> stateGet("mission_id","") OR NOT _solarIdle() {
        mLogError("Saved return no longer matches this flight.").
        yieldToPrompt(). RETURN.
    }
    LOCAL wakeUt IS plan["depart"]-1200.
    IF wakeUt > TIME:SECONDS {
        LOCAL clockId IS kacEnsureAlarm("Sample return departure",wakeUt,"Verify science and Kerbin encounter before separation.",1).
        LOCAL solarRef IS enterSolarCoast("SOLAR_RETURN",TRUE,TRUE,wakeUt).
        waitUntilOrSOI(home,wakeUt,10,clockId,solarRef).
        IF clockId <> "" { DELETEALARM(clockId). }
    }
    IF NOT _solarIdle() OR TIME:SECONDS < wakeUt OR plan["depart"] <= TIME:SECONDS+300 {
        mLogError("Return window interrupted or missed. Check the saved plan.").
        yieldToPrompt(). RETURN.
    }
    LOCAL reason IS _solarLaunch(home,plan:COPY).
    IF reason <> "" {
        mLogError("STATS solar-return hold reason="+reason).
        yieldToPrompt(). RETURN.
    }
    _solarHandoff(stateGet("sample_plan",LEXICON()),home).
}
