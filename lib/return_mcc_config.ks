// Shared setup/runtime policy for acquiring Kerbin's entry corridor.
@LAZYGLOBAL OFF.

// Negative cap opts into the live available-fuel budget. Ordinary returns
// retain the historical150m/s per-correction cap unless explicitly selected.
GLOBAL MCC_RETURN_DV_CAP IS 150.
GLOBAL MCC_RETURN_RESERVE_DV IS 50.
GLOBAL MCC_RETURN_AT_APOAPSIS IS 0.
GLOBAL MCC_AEROBRAKE_SAFE_PE_MIN IS 20000.
GLOBAL MCC_AEROBRAKE_SAFE_PE_MAX IS -1.

GLOBAL FUNCTION returnMccBudget {
    LOCAL available IS SHIP:DELTAV:VACUUM.
    IF NOT (available >= 0 AND available < 1e30
            AND MCC_RETURN_RESERVE_DV >= 0 AND MCC_RETURN_RESERVE_DV < 1e30
            AND ABS(MCC_RETURN_DV_CAP) < 1e30) { RETURN 0. }
    LOCAL budget IS MAX(0,available-MCC_RETURN_RESERVE_DV).
    IF MCC_RETURN_DV_CAP >= 0 { SET budget TO MIN(budget,MCC_RETURN_DV_CAP). }
    RETURN budget.
}
