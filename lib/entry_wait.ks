// Shared solar coast to a timed event on the current patch.
@LAZYGLOBAL OFF.
GLOBAL FUNCTION scienceEntryWait {
    PARAMETER wakeUt.
    PARAMETER label IS "Science entry".
    LOCAL coastBody IS SHIP:BODY.
    LOCAL alarm IS kacEnsureAlarm(label+" wake",wakeUt,
        "Flight checkpoint; the running phase resumes automatically.",1).
    mLog("STATS entry wait label=" + label + " wakeUt=" + wakeUt + " alarm=" + alarm + " resident=True").
    // Alarm first, then bounded solar work. The loop is also the no-KAC
    // fallback; without our own live alarm coastAutoWarp declines warp.
    LOCAL solarRef IS enterSolarCoast(label+" coast",TRUE,TRUE,wakeUt).
    IF NOT ABORT AND TIME:SECONDS < wakeUt AND alarm <> ""
            AND solarCoastCanWarp(solarRef,label+" coast") {
        coastAutoWarp(wakeUt,label+" coast",alarm).
    }
    UNTIL ABORT OR TIME:SECONDS >= wakeUt OR SHIP:BODY <> coastBody {
        SET solarRef TO trySolarHoldTick(solarRef,wakeUt).
        IF TIME:SECONDS >= wakeUt { BREAK. }
        WAIT MIN(5,MAX(0.1,wakeUt-TIME:SECONDS)).
    }
    SET WARP TO 0.
    WAIT UNTIL KUNIVERSE:TIMEWARP:ISSETTLED OR ABORT.
    IF alarm <> "" { DELETEALARM(alarm). }
}
