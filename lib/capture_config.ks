// Shared capture intent; no flight controller or node creation.
@LAZYGLOBAL OFF.
GLOBAL TARGET_AP IS -1.
GLOBAL CAPTURE_RESERVE_DV IS -1.
GLOBAL CAPTURE_MIN_PE IS -1.
GLOBAL CAPTURE_MAX_PE IS -1.
GLOBAL CAPTURE_ACCEPT_BOUND IS 0.
// Only an unflown, explicitly optional capture may hand to a following FLYBY.
GLOBAL CAPTURE_OPTIONAL_FLYBY IS 0.

GLOBAL FUNCTION capturePeriapsisOk {
    PARAMETER pe.
    RETURN pe > 0 AND pe < 1e30
        AND (CAPTURE_MIN_PE < 0 OR pe >= CAPTURE_MIN_PE)
        AND (CAPTURE_MAX_PE < 0 OR pe <= CAPTURE_MAX_PE).
}

// Negative two-body energy can still lead to an SOI exit after Pe.
// Validate that the incoming ellipse crosses the SOI and ends at the parent.
GLOBAL FUNCTION captureTemporaryEllipse {
    PARAMETER path_.
    PARAMETER targetBody.
    LOCAL ecc IS path_:ECCENTRICITY.
    LOCAL sma IS path_:SEMIMAJORAXIS.
    LOCAL rp IS targetBody:RADIUS+path_:PERIAPSIS.
    RETURN path_:BODY = targetBody AND targetBody:HASBODY AND NOT targetBody:ATM:EXISTS
        AND ecc > 0 AND ecc < 1 AND sma > 0 AND sma < 1e30
        AND ABS(sma*(1-ecc)-rp) < 1 AND rp < targetBody:SOIRADIUS
        AND sma*(1+ecc) > targetBody:SOIRADIUS
        AND path_:HASNEXTPATCH AND path_:NEXTPATCH:BODY = targetBody:BODY
        AND path_:NEXTPATCHETA > 0 AND path_:NEXTPATCHETA < 1e30.
}
