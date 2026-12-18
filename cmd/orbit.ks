// Local orbit excursion. No arguments selects 70 km polar for review.
// RUNPATH("0:/cmd/orbit.ks","low"). then REBOOT. for 15 km polar review.
// after=scan selects70x90km polar to vary mapping altitude/ground tracks.
// RUNPATH("0:/cmd/orbit.ks",LEXICON("after","scan")). then REBOOT.
@LAZYGLOBAL OFF.
PARAMETER opts IS LEXICON().

LOCAL FUNCTION _cmdOrbit {
    IF opts:ISTYPE("String") AND opts = "low" {
        SET opts TO LEXICON("ap",15000,"pe",15000,"inc",90).
    }
    IF NOT opts:ISTYPE("Lexicon") { PRINT "Use low for 15 km polar, an orbit options lexicon, or no arguments for 70 km polar.". RETURN. }
    RUNPATH("1:/lib/boot_lib").
    bootPreamble().
    bootLibLoad("excursion").
    LOCAL vehicle IS stateGet("vehicle","").
    LOCAL mid IS stateGet("mission_id","").
    IF vehicle = "" OR mid = "" { RETURN. }
    IF NOT bootApplyMissionConfig(vehicle,mid,HOMECONNECTION:ISCONNECTED) { RETURN. }
    excursionSelect(opts,FALSE).
}

_cmdOrbit().
