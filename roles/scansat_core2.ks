// This processor shares the carrier until the tagged branch separates.
GLOBAL FUNCTION bootVehicleLibs { RETURN bootLibResolve(LIST("scan_station")). }
GLOBAL FUNCTION main {
    SET BOOT_MANUAL_REQUESTED TO TRUE.
    scanStation().
}
