// Observe a single expected SOI boundary with the resident mission clock.
@LAZYGLOBAL OFF.

GLOBAL FUNCTION flybyCross {
    PARAMETER dest, label.
    IF NOT SHIP:ORBIT:HASNEXTPATCH OR SHIP:ORBIT:NEXTPATCH:BODY <> dest
            OR NOT sampleIdle() OR phaseShouldYield { RETURN FALSE. }
    LOCAL boundary IS TIME:SECONDS+SHIP:ORBIT:NEXTPATCHETA.
    IF NOT (boundary > TIME:SECONDS AND boundary < 1e30) { RETURN FALSE. }
    LOCAL alarm IS ensureSoiAlarm(dest,boundary,label+". Keep the coast running through the flyby.").
    LOCAL ref IS -1.
    IF boundary > TIME:SECONDS+60 { SET ref TO enterSolarCoast(label,TRUE,TRUE,boundary). }
    waitUntilOrSOI(dest,boundary+5,1,alarm,ref,FALSE).
    IF SHIP:BODY <> dest OR NOT sampleIdle() OR phaseShouldYield { RETURN FALSE. }
    IF alarm <> "" AND ADDONS:KAC:AVAILABLE { DELETEALARM(alarm). }
    FOR key IN LIST("soi_alarm_id","soi_alarm_target","soi_alarm_ut") { stateRemove(key). }
    RETURN TRUE.
}
