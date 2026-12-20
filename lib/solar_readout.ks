// Panel readouts and cached peak validation shared with powered descent.
@LAZYGLOBAL OFF.

// Sum of "energy flow" over all solar panels (falls back to
// "sun exposure"); -1 when no readable panel fields exist.
GLOBAL FUNCTION shipSolarFlow {
    LOCAL total IS -1.
    FOR p IN SHIP:PARTS {
        IF p:HASMODULE("ModuleDeployableSolarPanel") {
            LOCAL m IS p:GETMODULE("ModuleDeployableSolarPanel").
            IF m:HASFIELD("energy flow") {
                SET total TO MAX(total, 0) + m:GETFIELD("energy flow").
            } ELSE IF m:HASFIELD("sun exposure") {
                SET total TO MAX(total, 0) + m:GETFIELD("sun exposure").
            }
        }
    }
    RETURN total.
}

GLOBAL FUNCTION shipHasSolarPanels {
    FOR p IN SHIP:PARTS {
        IF p:HASMODULE("ModuleDeployableSolarPanel") { RETURN TRUE. }
    }
    RETURN FALSE.
}

GLOBAL FUNCTION solarPanelInfo {
    LOCAL count_ IS 0.
    LOCAL scaled IS 1.
    FOR part IN SHIP:PARTS {
        IF part:HASMODULE("ModuleDeployableSolarPanel") {
            SET count_ TO count_ + 1.
            IF NOT part:GETMODULE("ModuleDeployableSolarPanel"):HASFIELD("energy flow") {
                SET scaled TO 0.
            }
        }
    }
    RETURN LEXICON("COUNT", count_, "SCALED", scaled).
}

// A measured peak belongs to a panel set and measurement type. Energy
// flow changes with Sun distance; exposure/mixed fallbacks cannot be scaled.
GLOBAL FUNCTION solarCacheReference {
    LOCAL info IS solarPanelInfo().
    LOCAL peak IS stateGetNum("solar_axis_peak", -1).
    LOCAL distance_ IS stateGetNum("solar_axis_distance", 0).
    IF peak <= 0 OR distance_ <= 0 OR SUN:POSITION:MAG <= 0
            OR stateGetNum("solar_axis_panels", -1) <> info["COUNT"]
            OR stateGetNum("solar_axis_scaled", -1) <> info["SCALED"] { RETURN -1. }
    LOCAL distanceRatio IS distance_ / SUN:POSITION:MAG.
    IF info["SCALED"] > 0 { RETURN peak * distanceRatio ^ 2. }
    IF ABS(distanceRatio - 1) > 0.02 { RETURN -1. }
    RETURN peak.
}
