// Explicitly request a new Eve quote at the stopped Moho return prompt.
// Save approval only. No hardware changes or engine commands here.
@LAZYGLOBAL OFF.

LOCAL FUNCTION _cmdEvereturn {
    LOCAL quote IS LEXICON().
    RUNPATH("0:/cmd/evecheck.ks",quote).
    IF NOT quote:HASKEY("ready") OR NOT quote["ready"] {
        PRINT "No verified affordable Eve itinerary. No approval recorded.". RETURN.
    }
    LOCAL plan IS quote["plan"].
    IF plan["mission"] <> "moho_flyby" OR plan["launch"] <= 0 OR plan["depart"] <= TIME:SECONDS+1200 { RETURN. }
    PRINT "Eve flyby Pe "+ROUND(plan["viaPe"]/1000,1)+" km. Kerbin Pe "+ROUND(plan["homePe"]/1000,1)+" km.".
    PRINT "Depart UT "+ROUND(plan["depart"])+" via Eve UT "+ROUND(plan["viaUt"])+" home UT "+ROUND(plan["arrival"]).
    PRINT "Total "+ROUND(plan["cost"],1)+" m/s including capture "+ROUND(plan["capture"],1)+" m/s.".
    IF plan["direct"] > 0 {
        PRINT "Direct estimate "+ROUND(plan["direct"],1)+" m/s.".
        IF plan["cost"]+25 > plan["direct"] { PRINT "Estimated savings below 25 m/s. No approval.". RETURN. }
    } ELSE { PRINT "Direct return unpriced. Savings unknown.". }
    UNTIL NOT TERMINAL:INPUT:HASCHAR { TERMINAL:INPUT:GETCHAR(). }
    PRINT "E approves science rack release and return via Eve. Any other key holds.".
    LOCAL deadline IS TIME:SECONDS+120.
    UNTIL TERMINAL:INPUT:HASCHAR OR NOT sampleIdle() OR TIME:SECONDS >= deadline { WAIT 0.2. }
    IF NOT TERMINAL:INPUT:HASCHAR OR TIME:SECONDS >= deadline OR TERMINAL:INPUT:GETCHAR() <> "E" { RETURN. }
    IF NOT sampleIdle() OR SHIP:BODY <> SUN OR NOT HOMECONNECTION:ISCONNECTED
            OR stateGet("phase","") <> "SOLAR_RETURN" OR NOT stateGet("sample_return",FALSE)
            OR stateGet("sample_release_attempt",FALSE) OR stateGet("sample_departure_attempt",FALSE)
            OR stateGet("sample_plan",LEXICON()):LENGTH > 0 OR NOT sampleCapsuleOk()
            OR NOT sampleInventory(FALSE,stateGet("sample_low_tag",""))
            OR plan["core"] <> CORE:PART:UID OR stateGet("mission_id","") <> plan["mission"]
            OR stateGetNum("launch_time",0) <> plan["launch"] OR plan["depart"] <= TIME:SECONDS+1200 {
        PRINT "Flight or science inventory changed. No approval.". RETURN.
    }
    stateSet("sample_plan",plan).
    PRINT "Eve return approved. REBOOT. to schedule and revalidate.".
}

_cmdEvereturn().
