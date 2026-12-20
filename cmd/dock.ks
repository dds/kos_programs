// Explicit dock attempt after MATCH. Run receive on the passive vessel first.
@LAZYGLOBAL OFF.
PARAMETER action IS "check", targetName IS "", portTag IS "docking_port".

LOCAL FUNCTION _cmdDock {
    IF NOT LIST("check","receive","approach"):CONTAINS(action) OR NOT HOMECONNECTION:ISCONNECTED
            OR NOT targetName:ISTYPE("String") OR NOT portTag:ISTYPE("String") OR portTag = "" {
        PRINT "Use check/receive/approach, peer vessel name, optional port tag, with an archive link.". RETURN.
    }
    RUNPATH("1:/lib/boot_lib"). bootPreamble(). bootLibLoad("thrust_cutoff").
    RUNPATH("0:/lib/rendezvous_geometry.ks").
    RUNPATH("0:/lib/docking_geometry.ks").
    RUNPATH("0:/lib/dock_rcs.ks").
    RUNONCEPATH("0:/lib/diagnostic_log.ks").
    LOCAL other IS rendezvousTarget(targetName).
    IF other = 0 OR NOT LIST("DONE","SCIENCE_OPS","SCANSAT_OPS"):CONTAINS(stateGet("phase",""))
            OR NOT rendezvousContext(SHIP,other) OR other:THRUST > 0.001 OR RCS
            OR SHIP:CONTROL:PILOTTRANSLATION:MAG > 0.01 OR SHIP:CONTROL:TRANSLATION:MAG > 0.01 {
        PRINT "Require one peer, idle review, 1x, Abort and RCS off, no node or pending maneuver.". RETURN.
    }
    LOCAL ownEnd IS rendezvousEndpoint(SHIP,portTag).
    LOCAL peerEnd IS rendezvousEndpoint(other,portTag).
    IF NOT ownEnd["OK"] OR NOT peerEnd["OK"] OR ownEnd["KIND"] <> "PORT" OR peerEnd["KIND"] <> "PORT"
            OR ownEnd["PART"]:NODETYPE <> peerEnd["PART"]:NODETYPE
            OR ownEnd["PART"]:STATE <> "Ready" OR peerEnd["PART"]:STATE <> "Ready" {
        PRINT "Both vessels need one ready, compatible tagged docking port. Check tags, shields and physics range.". RETURN.
    }
    LOCAL offset_ IS peerEnd["POINT"]-ownEnd["POINT"].
    LOCAL relSpeed IS (SHIP:VELOCITY:ORBIT-other:VELOCITY:ORBIT):MAG.
    LOCAL aimError IS VANG(-peerEnd["AXIS"],offset_).
    PRINT "Dock "+other:NAME+" range="+ROUND(offset_:MAG,2)+"m relV="+ROUND(relSpeed,3)+" peerAngle="+ROUND(aimError,2).
    IF action = "check" { RETURN. }
    IF NOT (offset_:MAG >= 40 AND offset_:MAG <= 240 AND relSpeed <= 0.2) {
        PRINT "Begin at a matched stand-off, ports 40-240m apart, speed <=0.2m/s.". RETURN.
    }
    IF action = "approach" AND (aimError > 10 OR other:ANGULARVEL:MAG*CONSTANT:RADTODEG > 0.2
            OR NOT dockRcsAvailable()) {
        PRINT "Settle receiver facing chaser within 10 degrees. Check enabled three-axis RCS jets.". RETURN.
    }
    LOCAL report IS diagnosticArchiveOpen("dock").
    IF NOT report["READY"] { RETURN. }
    diagnosticArchiveLine(report,"STATS dock action="+action+" peer="+other:NAME+" tag="+portTag).
    LOCAL reason IS dockRcsRun(other,ownEnd,peerEnd,action = "receive",report).
    diagnosticArchiveLine(report,"STATS dock result="+reason).
    diagnosticArchiveClose(report,"Docking").
    IF reason <> "docked" { PRINT "Docking unconfirmed. Monitor drift and take manual control.". }
}
_cmdDock().
