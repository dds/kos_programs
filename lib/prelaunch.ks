// Shared PRELAUNCH confirmation. Generated returns need no window solver.
GLOBAL PARKING_ALT IS 80000.
GLOBAL LAUNCH_INCLINATION IS 0.

LOCAL FUNCTION _prelaunchNextPhaseIs {
    PARAMETER phaseName.

    LOCAL current IS stateGet("phase", "PRELAUNCH").
    LOCAL i IS 0.
    UNTIL i >= launchSeq:LENGTH {
        IF launchSeq[i] = current {
            IF i + 1 >= launchSeq:LENGTH { RETURN FALSE. }
            RETURN launchSeq[i + 1] = phaseName.
        }
        SET i TO i + 1.
    }
    RETURN FALSE.
}

LOCAL FUNCTION _prelaunchToSuborbital {
    mLog("PRELAUNCH: suborbital hop; launch-plane timing skipped.").
    nextPhase(launchSeq).
}

GLOBAL FUNCTION _prelaunchClearPlanState {
    FOR key IN LIST(
        "launch_window", "prelaunch_plane_ut", "prelaunch_plane_target",
        "prelaunch_plane_inc", "prelaunch_plane_lan"
    ) {
        stateRemove(key).
    }
}

GLOBAL FUNCTION confirmLaunch {
    IF stateGet("phase", "") <> "PRELAUNCH" {
        RETURN TRUE.
    }

    IF MISSION_TYPE = "surface_return" {
        PRINT "Surface return from " + SHIP:BODY:NAME + " to " + ROUND(PARKING_ALT/1000,1)
            + " km, inclination " + LAUNCH_INCLINATION + " deg.".
        PRINT "  " + launchSeq:JOIN(" -> ").
        PRINT "SPACE to arm / H to hold / 30s auto-arm".
    } ELSE {
        _prelaunchPrintConfig().
        uiPrompt("SPACE to arm / H to hold / 30s auto-arm").
        uiPrompt("Edit globals in terminal to override").
    }
    PRINT " ".
    LOCAL deadline IS TIME:SECONDS + 30.
    LOCAL confirmed IS FALSE.
    LOCAL aborted IS FALSE.
    UNTIL TIME:SECONDS >= deadline OR confirmed OR aborted {
        LOCAL remaining IS ROUND(deadline - TIME:SECONDS, 0).
        LOCAL bar IS "".
        LOCAL filled IS ROUND(30 - remaining, 0).
        LOCAL j IS 0.
        UNTIL j >= 30 {
            IF j < filled { SET bar TO bar + "=". }
            ELSE { SET bar TO bar + ".". }
            SET j TO j + 1.
        }
        PRINT "  [" + bar + "] T-" + ("" + remaining):PADLEFT(2) + "s   " AT (0, TERMINAL:HEIGHT - 1).
        IF TERMINAL:INPUT:HASCHAR {
            LOCAL code IS UNCHAR(TERMINAL:INPUT:GETCHAR()).
            // 'H'/'h' is the reliable hold key — KSP eats Escape (27)
            // for its pause menu, so it rarely reaches the terminal;
            // we still honor 27 if a setup does deliver it.
            IF code = 72 OR code = 104 OR code = 27 {
                SET aborted TO TRUE.
            } ELSE IF code = 32 OR code = 0 {
                SET confirmed TO TRUE.
            }
        }
        WAIT 0.2.
    }
    IF aborted {
        PRINT "  [==============================] HOLD     " AT (0, TERMINAL:HEIGHT - 1).
        mLog("Prelaunch held by operator.").
        RETURN FALSE.
    }
    PRINT "  [==============================] ARMED    " AT (0, TERMINAL:HEIGHT - 1).
    RETURN TRUE.
}

GLOBAL FUNCTION phasePrelaunch {
    IF NOT launchSeq:CONTAINS("RDV") AND RENDEZVOUS_TARGET <> "" {
        // Older PRELAUNCH wrote the map selection before validating it.
        // Preserve the rest of the mission, including its return settings.
        IF stateGet("prelaunch_plane_ut",0) > 0 {
            // The old planner also replaced the launch inclination. Reload
            // the original profile before arming with a different plane.
            missionOverrideUpdate(LEXICON("RENDEZVOUS_TARGET",""),"LAUNCH_INCLINATION").
            _prelaunchClearPlanState().
            mLogWarn("Obsolete rendezvous window removed. REBOOT. to reload the mission launch inclination.").
            yieldToPrompt(). RETURN.
        }
        missionOverrideUpdate(LEXICON("RENDEZVOUS_TARGET","")).
        SET RENDEZVOUS_TARGET TO "".
        mLogWarn("PRELAUNCH cleared a saved vessel target outside a rendezvous mission.").
    }
    IF MISSION_TYPE = "surface_rdv" AND NOT surfaceRdvReady() {
        yieldToPrompt(). RETURN.
    }
    IF NOT confirmLaunch() {
        yieldToPrompt().
        RETURN.
    }
    _prelaunchClearPlanState().

    LOCAL planeMode IS "".
    IF LAUNCH_PLANE_MODE <> "" {
        SET planeMode TO LAUNCH_PLANE_MODE:TOUPPER.
    }
    IF planeMode = "SUBORBITAL" OR _prelaunchNextPhaseIs("HOP") {
        _prelaunchToSuborbital().
        RETURN.
    }
    // A map target must not redirect an explicit local ascent into a
    // rendezvous and overwrite its saved orbit, waypoint and return leg.
    IF planeMode = "DIRECT" OR (planeMode = "" AND launchSeq:CONTAINS("EXCURSION_READY")) {
        mLog("PRELAUNCH: direct ascent to the selected parking plane.").
        nextPhase(launchSeq).
        RETURN.
    }
    IF planeMode = "" AND NOT launchSeq:CONTAINS("RDV") AND CAPTURE_LAN < 0 {
        mLog("PRELAUNCH: no CAPTURE_LAN configured; launching immediately.").
        nextPhase(launchSeq).
        RETURN.
    }
    prelaunchPlanWindow(planeMode).
}
