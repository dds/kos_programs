// cmd/scan.ks — SCANsat/science operator actions (0:/cmd/scan.ks)
// Replaces scanstart.ks / scanstatus.ks / scantransmit.ks.
// Usage:
//   RUNPATH("0:/cmd/scan.ks").              // status
//   RUNPATH("0:/cmd/scan.ks", "start").     // start all scanners
//   RUNPATH("0:/cmd/scan.ks", "transmit").  // transmit stored science

PARAMETER action IS "status".

LOCAL FUNCTION _cmdScan {
    RUNPATH("1:/lib/boot_lib").
    bootPreamble().
    bootLibLoad("science").

    IF action = "start" {
        IF NOT ADDONS:SCANSAT:AVAILABLE {
            PRINT "SCANsat unavailable. Check the sensors in the part menus.".
            RETURN.
        }
        LOCAL started IS 0.
        FOR p IN SHIP:PARTS {
            IF p:HASMODULE("SCANsat") {
                LOCAL scannerModule IS p:GETMODULE("SCANsat").
                FOR ev IN scannerModule:ALLEVENTNAMES {
                    IF ev:TOLOWER:CONTAINS("start") AND ev:TOLOWER:CONTAINS("scan") AND scannerModule:HASEVENT(ev) {
                        scannerModule:DOEVENT(ev).
                        SET started TO started+1.
                        BREAK.
                    }
                }
            }
        }
        PRINT "SCANsat start events sent = " + started + ". Verify active sensors in SCANsat.".
    } ELSE IF action = "transmit" {
        scienceTransmitAll().
    } ELSE IF action = "status" {
        scienceScanStatus().
    } ELSE {
        PRINT "Unknown action '" + action + "'. Use: start | status | transmit.".
    }
}

_cmdScan().
