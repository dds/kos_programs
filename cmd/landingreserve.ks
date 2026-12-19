// First Minmus descent only. Change the approach floor on this CPU.
// RUNPATH("0:/cmd/landingreserve.ks",700). Use 900 to restore the campaign floor.
@LAZYGLOBAL OFF.
PARAMETER reserveDv.

LOCAL FUNCTION _cmdLandingReserve {
    IF NOT reserveDv:ISTYPE("Scalar") OR (reserveDv <> 700 AND reserveDv <> 900) {
        PRINT "Use 700 m/s for one landing or 900 m/s for the two-site plan.". RETURN.
    }
    RUNPATH("1:/lib/boot_lib").
    bootPreamble().
    IF stateGet("mission_id","") <> "minmus_contract_lander_return"
            OR stateGet("phase","") <> "LAND_DEORBIT" OR SHIP:BODY:NAME <> "Minmus"
            OR stateGetNum("surface_visit",0) <> 0 {
        PRINT "Use in LAND_DEORBIT before the first Minmus return-lander descent.". RETURN.
    }
    bootLibLoad("landing_review").
    IF NOT landingReviewOrbitSafe() OR HASNODE OR stateGet("burn_pending","false") = "true"
            OR stateGet("burn_started","false") = "true" {
        PRINT "Requires idle parking orbit at 1x, Abort clear, no node or pending burn.". RETURN.
    }
    IF stateGet("landing_site_context","") <> landingOrbitContext() {
        PRINT "No confirmed site for this flight. Select one from LANDING_REVIEW.". RETURN.
    }
    missionOverrideUpdate(LEXICON("TARGET_DEORBIT_RESERVE_DV",reserveDv)).
    PRINT "Saved approach reserve on " + SHIP:NAME + " = " + reserveDv + " m/s.".
    PRINT "REBOOT. to replan the saved site. No burn started.".
}

_cmdLandingReserve().
