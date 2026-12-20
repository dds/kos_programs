// Preview first. Release requires the two port UIDs from this joined craft.
// The other CPU must be stopped. No thrust, translation, staging or retry.
@LAZYGLOBAL OFF.
PARAMETER action IS "check", firstUid IS -1, secondUid IS -1, portTag IS "docking_port".

LOCAL FUNCTION _undockPair {
    PARAMETER ports.
    IF ports:LENGTH <> 2 { RETURN FALSE. }
    LOCAL a IS ports[0].
    LOCAL b IS ports[1].
    RETURN a:ISTYPE("DockingPort") AND b:ISTYPE("DockingPort") AND a:UID <> b:UID
        AND a:STATE:STARTSWITH("Docked (") AND b:STATE:STARTSWITH("Docked (")
        AND a:HASPARTNER AND b:HASPARTNER AND a:PARTNER = b AND b:PARTNER = a.
}

LOCAL FUNCTION _undockIdle {
    PARAMETER joined.
    RETURN SHIP = joined AND SHIP = KUNIVERSE:ACTIVEVESSEL AND SHIP:UNPACKED
        AND LIST("DONE","SCIENCE_OPS","SCANSAT_OPS"):CONTAINS(stateGet("phase",""))
        AND HOMECONNECTION:ISCONNECTED AND NOT ABORT AND NOT RCS AND WARP = 0
        AND KUNIVERSE:TIMEWARP:ISSETTLED AND NOT HASNODE AND rendezvousSafeOrbit(SHIP:ORBIT)
        AND NOT stateGet("rendezvous_active",FALSE)
        AND stateGet("burn_pending","false") <> "true" AND stateGet("burn_started","false") <> "true"
        AND SHIP:THRUST >= 0 AND SHIP:THRUST <= 0.001
        AND SHIP:CONTROL:MAINTHROTTLE <= 0 AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0
        AND SHIP:CONTROL:PILOTTRANSLATION:MAG <= 0.01 AND SHIP:CONTROL:TRANSLATION:MAG <= 0.01
        AND SHIP:ANGULARVEL:MAG*CONSTANT:RADTODEG <= 0.2.
}

LOCAL FUNCTION _cmdUndock {
    IF NOT HOMECONNECTION:ISCONNECTED OR NOT LIST("check","release"):CONTAINS(action)
            OR NOT portTag:ISTYPE("String") OR portTag = "" {
        PRINT "Use check or release with a link and a nonempty docking port tag.". RETURN.
    }
    RUNPATH("1:/lib/boot_lib"). bootPreamble().
    RUNPATH("0:/lib/rendezvous_geometry.ks").
    LOCAL joined IS SHIP.
    LOCAL ports IS SHIP:PARTSTAGGED(portTag).
    IF NOT _undockPair(ports) {
        PRINT "Require exactly two reciprocal fully docked ports with tag "+portTag+".". RETURN.
    }
    LOCAL leftId IS ports[0]:UID.
    LOCAL rightId IS ports[1]:UID.
    PRINT "Docked pair on "+SHIP:NAME+" UIDs "+leftId+" and "+rightId+".".
    IF NOT _undockIdle(joined) {
        PRINT "Check review phase, active safe orbit, controls, 1x, RCS off, rotation, Abort and burns.". RETURN.
    }
    IF action = "check" {
        PRINT "Stop the other CPU's scripts. Monitor both vessels after release.".
        PRINT "RUNPATH("+CHAR(34)+"0:/cmd/undock.ks"+CHAR(34)+","+CHAR(34)+"release"+CHAR(34)
            +","+leftId+","+rightId+","+CHAR(34)+portTag+CHAR(34)+").".
        RETURN.
    }
    WAIT 0.5.
    SET ports TO SHIP:PARTSTAGGED(portTag).
    IF NOT _undockPair(ports) OR NOT _undockIdle(joined) OR firstUid = secondUid
            OR NOT LIST(ports[0]:UID,ports[1]:UID):CONTAINS(firstUid)
            OR NOT LIST(ports[0]:UID,ports[1]:UID):CONTAINS(secondUid)
            OR NOT LIST(leftId,rightId):CONTAINS(firstUid) OR NOT LIST(leftId,rightId):CONTAINS(secondUid) {
        PRINT "Port IDs or flight state changed. No release.". RETURN.
    }
    ports[0]:UNDOCK().
    WAIT 2.
    LOCAL remaining IS SHIP:PARTSTAGGED(portTag).
    IF remaining:LENGTH = 1 AND remaining[0]:ISTYPE("DockingPort")
            AND LIST(leftId,rightId):CONTAINS(remaining[0]:UID) AND NOT remaining[0]:HASPARTNER {
        PRINT "Local port free. Monitor separation and drift on both craft.".
    } ELSE {
        PRINT "Undock unconfirmed. Inspect both vessels manually. No retry.".
    }
}
_cmdUndock().
