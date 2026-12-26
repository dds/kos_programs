// ============================================================
// Print the most recent maneuver cutoff report after a phase reboot.
// Usage: RUNPATH("0:/cmd/burnreport.ks").
// ============================================================

LOCAL FUNCTION _cmdBurnreport {
    RUNPATH("1:/lib/boot_lib").
    bootPreamble().
    PRINT "Latest shared thrust cutoff:".
    PRINT stateGet("last_thrust_cutoff", "No shared cutoff report yet.").
    PRINT "Latest completed cutoff (may be from an earlier maneuver):".
    PRINT stateGet("last_burn_report", "No saved cutoff report; the last attempt may not have reached cutoff.").
    PRINT "Subsequent mission handoff (separate from strict cutoff result):".
    PRINT stateGet("last_burn_handoff", "No accepted handoff recorded for this cutoff.").
    PRINT "Saved attempt: phase=" + stateGet("phase", "")
        + " burnPhase=" + stateGet("burn_phase", "")
        + " pending=" + stateGet("burn_pending", "false")
        + " status=" + stateGet("burn_status", "")
        + " started=" + stateGet("burn_started", "false")
        + " reason=" + stateGet("burn_abort_reason", "").
    PRINT "Map node present=" + HASNODE + " savedNodeUT=" + stateGetNum("burn_node_time", -1)
        + " savedDv=" + ROUND(stateGetNum("burn_dv", 0), 3).
    PRINT "Current hardware: stage=" + STAGE:NUMBER + " ready=" + STAGE:READY
        + " thrust=" + ROUND(SHIP:THRUST,3).
    FOR eng IN SHIP:ENGINES {
        PRINT eng:NAME + " stage=" + eng:STAGE + " decoupledIn=" + eng:DECOUPLEDIN
            + " ignition=" + eng:IGNITION + " flameout=" + eng:FLAMEOUT
            + " limit=" + ROUND(eng:THRUSTLIMIT,1)
            + " available=" + ROUND(eng:AVAILABLETHRUST,3)
            + " possible=" + ROUND(eng:POSSIBLETHRUST,3).
    }
}

_cmdBurnreport().
