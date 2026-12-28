// Orbit status and logging shared with launch and landing.

// isOrbitCircular — check if the current orbit is nearly circular.
//
// Eccentricity measures how elongated an orbit is:
//   e = 0    → perfect circle
//   0 < e < 1 → ellipse
//   e = 1    → parabolic escape
//   e > 1    → hyperbolic escape
//
// The default threshold of 0.01 means "within 1% of circular",
// which is typical for a parking orbit after circularization.
GLOBAL FUNCTION isOrbitCircular {
    PARAMETER threshold IS 0.01.
    RETURN SHIP:ORBIT:ECCENTRICITY < threshold.
}

// isOrbitStable — check if the orbit is safe from atmospheric drag and decay.
//
// An orbit is considered stable when:
//   1. Periapsis is above the minimum safe altitude (default 70km for Kerbin,
//      which is just above the atmosphere at 69.1km)
//   2. Apoapsis is positive (negative apoapsis means escape trajectory)
//   3. Eccentricity is below 0.05 (reasonably circular — a highly eccentric
//      orbit with low Pe could dip into atmosphere at periapsis)
//
// Note: the minAlt default of 70000m is Kerbin-specific. For other bodies,
// pass the appropriate atmosphere height + margin.
GLOBAL FUNCTION isOrbitStable {
    PARAMETER minAlt IS 70000.
    RETURN SHIP:PERIAPSIS > minAlt AND SHIP:APOAPSIS > 0 AND SHIP:ORBIT:ECCENTRICITY < 0.05.
}

// orbitSummary — log the current orbital parameters.
//
// Logs periapsis (km), apoapsis (km), eccentricity, inclination (degrees),
// and the parent body name. Called at phase transitions and after maneuvers
// so the flight log has a record of the orbit at each stage.
GLOBAL FUNCTION orbitSummary {
    mLog("Orbit: Pe=" + ROUND(SHIP:PERIAPSIS/1000,1) + "km  Ap=" + ROUND(SHIP:APOAPSIS/1000,1)
        + "km  ecc=" + ROUND(SHIP:ORBIT:ECCENTRICITY,4)
        + "  inc=" + ROUND(SHIP:ORBIT:INCLINATION,2) + "deg"
        + "  body=" + SHIP:ORBIT:BODY:NAME).
}
