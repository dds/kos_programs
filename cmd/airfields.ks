// Cheap Airfields. Run without arguments for the directory, or pass a code.
// Read-only. Does not change the target or touch flight controls.
@LAZYGLOBAL OFF.
PARAMETER fieldCode IS "".

LOCAL FUNCTION _caSurvey {
    PARAMETER f.
    LOCAL phi IS f[2].
    LOCAL lng0 IS f[3].
    LOCAL elev IS f[4].
    LOCAL scaleDeg IS 180 / (CONSTANT:PI * (SHIP:BODY:RADIUS + elev)).
    PRINT f[0] + " " + f[1] + "  " + phi + ", " + lng0.
    PRINT "Runway " + elev + "m ASL. Sampling terrain only.".
    LOCAL worstPad IS 0.
    FOR side IN LIST(1, -1) {
        LOCAL rwy IS "09".
        IF side < 0 { SET rwy TO "27". }
        LOCAL least IS 999999.
        LOCAL whereM IS 0.
        FOR i IN RANGE(0, 242) {
            LOCAL metres IS i * 100.
            LOCAL arc IS -side * metres * scaleDeg.
            LOCAL y IS ARCSIN(SIN(phi) * COS(arc)).
            LOCAL x IS lng0 + ARCTAN2(SIN(arc), COS(phi)*COS(arc)).
            LOCAL hill IS LATLNG(y,x):TERRAINHEIGHT.
            IF metres <= 1200 {
                SET worstPad TO MAX(worstPad, ABS(hill - (elev - 5))).
            }
            IF metres >= 1100 {
                LOCAL gap IS elev + 25 + TAN(4)*(metres - 1100) - MAX(0,hill).
                IF gap < least { SET least TO gap. SET whereM TO metres - 1100. }
            }
            IF i = 241 {
                PRINT rwy + " IAF " + ROUND(y,5) + ", " + ROUND(x,5) + " at " + (elev+25+ROUND(23000*TAN(4))) + "m".
            }
            IF MOD(i, 20) = 0 { WAIT 0. }
        }
        PRINT rwy + " min clearance " + ROUND(least,1) + "m at " + whereM + "m out".
        IF least < 20 { PRINT "CAUTION - low clearance. Avoid this approach.". }
    }
    PRINT "Max pad height error " + ROUND(worstPad,1) + "m".
    IF worstPad > 3 { PRINT "CAUTION - check terrain pad before use.". }
}

LOCAL FUNCTION _caDirectory {
    IF SHIP:BODY:NAME <> "Kerbin" { PRINT "Kerbin only.". RETURN. }
    LOCAL fields IS LIST(
        LIST("ORM", "Orme", -3.07617, -80.06836, 500),
        LIST("PIN", "Pinson", 9.75586, -79.36523, 470),
        LIST("VAL", "Valmont", 28.56445, -58.97461, 405),
        LIST("BRU", "Brume", 49.13086, -80.94727, 565),
        LIST("AUB", "Aube", 18.89648, -151.08398, 660),
        LIST("BOR", "Boreal", 58.44727, -155.12695, 500),
        LIST("ROC", "Rocaille", -52.99805, -135.9668, 660),
        LIST("CAP", "Cap Sud", -53.17383, -23.11523, 440),
        LIST("MER", "Merle", -28.74023, -28.91602, 565),
        LIST("SOL", "Soleil", -12.39258, -2.02148, 530),
        LIST("LYS", "Lys", 9.22852, 20.47852, 845),
        LIST("VNT", "Ventoux", 41.57227, 63.54492, 660),
        LIST("AIG", "Aigle", 57.91992, 97.29492, 785),
        LIST("EST", "Estuaire", 36.29883, 148.97461, 470),
        LIST("LAC", "Lac Bleu", -15.73242, 99.4043, 625),
        LIST("DUN", "Dune", -41.04492, 76.37695, 315)).
    IF fieldCode <> "" {
        FOR f IN fields {
            IF f[0] = fieldCode { _caSurvey(f). RETURN. }
        }
        PRINT "Unknown airfield code. Run without arguments for a list.".
        RETURN.
    }
    PRINT "Kerbin 09/27 - bearing / surface km / ASL".
    LOCAL here IS SHIP:GEOPOSITION.
    LOCAL nearestKm IS 1e6.
    LOCAL bestCode IS "".
    FOR f IN fields {
        LOCAL dest IS LATLNG(f[2], f[3]).
        LOCAL sep IS VANG(here:POSITION - SHIP:BODY:POSITION, dest:POSITION - SHIP:BODY:POSITION).
        LOCAL km IS sep * CONSTANT:PI / 180 * SHIP:BODY:RADIUS / 1000.
        PRINT f[0] + " " + f[1] + "  " + ROUND(dest:HEADING) + "deg " + ROUND(km,1) + "km " + f[4] + "m".
        IF km < nearestKm { SET nearestKm TO km. SET bestCode TO f[0]. }
    }
    PRINT "Nearest " + bestCode + "  " + ROUND(nearestKm,1) + "km".
}
_caDirectory().
