// No argument inspects both payloads on main_core. Index authorizes only that release.
@LAZYGLOBAL OFF.
PARAMETER releaseIndex IS 0.
LOCAL FUNCTION _cmdScanPair {
    IF CORE:TAG <> "main_core" { PRINT "Run on main_core.". RETURN. }
    RUNPATH("1:/lib/boot_lib").
    bootPreamble().
    bootLibLoad("scan_pair").
    IF releaseIndex = 0 {
        SET RELAY_TAG_PREFIX TO "scansat_decoupler".
        SET RELAY_VERIFY_HARDWARE TO 1.
        SET RELAY_MIN_PANELS TO 1.
        SET RELAY_MIN_EC TO 200.
        IF scanPairInventory() { PRINT "Both survey branches verified. No release.". }
        RETURN.
    }
    LOCAL mid IS stateGet("mission_id","").
    IF NOT LIST("mun_scan_pair","minmus_scan_pair","kerbin_scan_pair"):CONTAINS(mid)
            OR stateGet("vehicle","") <> "Espoir" OR stateGet("phase","") <> "SCAN_PAIR"
            OR NOT (releaseIndex = 1 OR releaseIndex = 2 OR releaseIndex = "verify") {
        PRINT "Use verify, 1 or 2 at the matching Espoir SCAN_PAIR review.". RETURN.
    }
    IF NOT bootApplyMissionConfig("Espoir",mid,HOMECONNECTION:ISCONNECTED) { RETURN. }
    scanPairReview(releaseIndex).
}
_cmdScanPair().
