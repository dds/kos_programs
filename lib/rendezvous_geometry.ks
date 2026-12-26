// Same-body relative geometry shared by planning and docking rehearsals.
@LAZYGLOBAL OFF.

// Archive-only diagnostics are supplied by manual callers; flight phases
// keep their existing boot log. Never call this while publishing thrust.
GLOBAL FUNCTION rendezvousLog {
    PARAMETER report, row.
    IF report <> 0 { diagnosticArchiveLine(report,row). }
    ELSE { mLog(row). }
}

GLOBAL FUNCTION rendezvousTarget {
    PARAMETER name IS "".
    IF name = "" {
        IF HASTARGET AND TARGET:ISTYPE("Vessel") { SET name TO TARGET:NAME. }
    }
    IF name = "" { RETURN 0. }
    LOCAL candidates IS LIST(). LIST TARGETS IN candidates.
    LOCAL found IS 0. LOCAL count IS 0.
    FOR candidate IN candidates {
        IF candidate:NAME = name AND candidate <> SHIP {
            SET found TO candidate. SET count TO count + 1.
        }
    }
    IF count <> 1 { RETURN 0. }
    RETURN found.
}

GLOBAL FUNCTION rendezvousFloor {
    LOCAL floor_ IS 10000.
    IF SHIP:BODY:ATM:EXISTS { SET floor_ TO SHIP:BODY:ATM:HEIGHT + 10000. }
    RETURN floor_.
}

// Surface chasers keep the docking stack intact through both burns.
GLOBAL FUNCTION rendezvousFuel {
    IF MISSION_TYPE = "surface_rdv" { RETURN MIN(SHIP:DELTAV:VACUUM,STAGE:DELTAV:VACUUM). }
    RETURN SHIP:DELTAV:VACUUM.
}

GLOBAL FUNCTION rendezvousSafeOrbit {
    PARAMETER obt_.
    RETURN obt_:BODY = SHIP:BODY AND NOT obt_:HASNEXTPATCH
        AND obt_:ECCENTRICITY >= 0 AND obt_:ECCENTRICITY < 1
        AND obt_:PERIAPSIS >= rendezvousFloor()
        AND obt_:PERIOD > 0 AND obt_:PERIOD < 1e30.
}

GLOBAL FUNCTION rendezvousContext {
    PARAMETER craftRef, other, occupied IS FALSE, background IS FALSE.
    IF SHIP <> craftRef OR other:ISDEAD OR other = SHIP OR other:BODY <> SHIP:BODY { RETURN FALSE. }
    IF NOT background AND SHIP <> KUNIVERSE:ACTIVEVESSEL { RETURN FALSE. }
    // Maneuver suffixes are only accessible on the active vessel.
    IF SHIP = KUNIVERSE:ACTIVEVESSEL {
        IF HASNODE <> occupied OR (occupied AND ALLNODES:LENGTH <> 1) { RETURN FALSE. }
    } ELSE IF occupied { RETURN FALSE. }
    RETURN NOT ABORT AND WARP = 0 AND KUNIVERSE:TIMEWARP:ISSETTLED
        AND stateGet("burn_pending","false") <> "true"
        AND stateGet("burn_started","false") <> "true"
        AND NOT stateGet("rendezvous_active",FALSE)
        AND rendezvousSafeOrbit(SHIP:ORBIT) AND rendezvousSafeOrbit(other:ORBIT)
        AND SHIP:THRUST >= 0 AND SHIP:THRUST <= 0.001
        AND SHIP:CONTROL:MAINTHROTTLE <= 0 AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0.
}

// Differentiate positions relative to the SAME body at each sample epoch.
// Never subtract VELOCITYAT values from different moving frames.
GLOBAL FUNCTION rendezvousVelocity {
    PARAMETER ves, epoch.
    LOCAL after_ IS POSITIONAT(ves,epoch+0.5) - POSITIONAT(ves:BODY,epoch+0.5).
    LOCAL before_ IS POSITIONAT(ves,epoch-0.5) - POSITIONAT(ves:BODY,epoch-0.5).
    RETURN after_ - before_.
}

GLOBAL FUNCTION rendezvousStamp {
    PARAMETER nd.
    RETURN LIST(nd:TIME,nd:RADIALOUT,nd:NORMAL,nd:PROGRADE).
}

GLOBAL FUNCTION rendezvousOwned {
    PARAMETER craftRef, nd, stamp.
    IF SHIP <> craftRef OR SHIP <> KUNIVERSE:ACTIVEVESSEL { RETURN FALSE. }
    RETURN HASNODE AND ALLNODES:LENGTH = 1 AND NEXTNODE = nd
        AND ABS(nd:TIME-stamp[0]) < 0.000001
        AND ABS(nd:RADIALOUT-stamp[1]) < 0.000001
        AND ABS(nd:NORMAL-stamp[2]) < 0.000001
        AND ABS(nd:PROGRADE-stamp[3]) < 0.000001.
}

GLOBAL FUNCTION rendezvousRelease {
    PARAMETER craftRef, nd, stamp.
    IF NOT rendezvousOwned(craftRef,nd,stamp) { RETURN FALSE. }
    REMOVE nd. WAIT 0.02.
    RETURN SHIP = craftRef AND SHIP = KUNIVERSE:ACTIVEVESSEL AND NOT HASNODE.
}

// Ask the native node for its three unit axes: no guessed cross-product
// signs, and no reliance on the normal convention of another orbit.
// Requires a stopped, active, node-free vessel on entry. Returns attached node.
GLOBAL FUNCTION rendezvousNode {
    PARAMETER burnUt, dvVec, other.
    LOCAL craftRef IS SHIP.
    IF NOT rendezvousContext(craftRef,other) OR NOT (dvVec:MAG > 0 AND dvVec:MAG < 1e6)
            OR NOT (burnUt > TIME:SECONDS + 60 AND burnUt < 1e30) { RETURN 0. }
    LOCAL nd IS nativeVectorNode(burnUt,dvVec).
    IF nd <> 0 AND NOT rendezvousContext(craftRef,other,TRUE) {
        rendezvousRelease(craftRef,nd,rendezvousStamp(nd)). RETURN 0.
    }
    RETURN nd.
}

LOCAL FUNCTION _nativePreviewIdle {
    PARAMETER trace.
    RETURN NOT ABORT AND WARP = 0 AND KUNIVERSE:TIMEWARP:ISSETTLED
        AND SHIP:THRUST >= 0 AND SHIP:THRUST <= 0.001
        AND SHIP:CONTROL:MAINTHROTTLE <= 0 AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0
        AND HOMECONNECTION:ISCONNECTED AND TIME:SECONDS < trace["deadline"]
        AND KUNIVERSE:REALTIME < trace["wallEnd"].
}

// Re-express a vector between two orientations of the equatorial frame.
// The Mun preview measures the direction of the same fixed-UT Mun radius
// at both instants. No assumption about the game's rotation rate or sign.
GLOBAL FUNCTION previewReframe {
    PARAMETER vec, fromAxis, toAxis.
    LOCAL spin IS VCRS(fromAxis,toAxis).
    RETURN vec+VCRS(spin,vec)+VCRS(spin,VCRS(spin,vec))/(1+VDOT(fromAxis,toAxis)).
}

GLOBAL FUNCTION nativeVectorNode {
    PARAMETER burnUt, dvVec, trace IS 0.
    LOCAL craftRef IS SHIP.
    IF trace <> 0 { SET trace["reason"] TO "node-precondition". }
    IF ABORT OR SHIP <> KUNIVERSE:ACTIVEVESSEL OR HASNODE OR WARP <> 0
            OR NOT (dvVec:MAG > 0 AND dvVec:MAG < 1e6)
            OR NOT (burnUt > TIME:SECONDS + 60 AND burnUt < 1e30) { RETURN 0. }
    LOCAL nd IS NODE(burnUt,1,0,0). ADD nd.
    LOCAL stamp IS rendezvousStamp(nd). WAIT 0.02.
    IF NOT rendezvousOwned(craftRef,nd,stamp) {
        IF trace <> 0 { SET trace["reason"] TO "node-ownership-axis". }
        RETURN 0.
    }
    LOCAL radialAxis IS nd:DELTAV.
    // Only the first axis has crossed a physics tick. In a trace, sample
    // both signs immediately after edits to cancel a common velocity offset.
    IF trace <> 0 {
        LOCAL datum IS (POSITIONAT(trace["via"],trace["meetUt"])-trace["center"]:POSITION):NORMALIZED.
        IF NOT (VDOT(datum,trace["datum"]) > 0.99) {
            SET trace["reason"] TO "invalid-preview-frame".
            rendezvousRelease(craftRef,nd,stamp). RETURN 0.
        }
        SET dvVec TO previewReframe(dvVec,trace["datum"],datum).
        SET trace["rawRadial"] TO radialAxis:MAG.
        SET nd:RADIALOUT TO -1.
        LOCAL negative IS nd:DELTAV.
        SET nd:RADIALOUT TO 1.
        SET radialAxis TO (nd:DELTAV-negative)/2.
    }
    SET nd:RADIALOUT TO 0. SET nd:NORMAL TO 1.
    LOCAL normalAxis IS nd:DELTAV.
    SET nd:NORMAL TO 0. SET nd:PROGRADE TO 1.
    LOCAL proAxis IS nd:DELTAV.
    LOCAL limit IS MAX(0.001,dvVec:MAG*0.00001).
    LOCAL request IS dvVec.
    // Only the Mun preview can refine the same temporary node. Flight callers
    // retain their single projection and all callers verify the original vector.
    LOCAL previousError IS 1e30.
    FOR attempt IN RANGE(0,3) {
        SET nd:RADIALOUT TO VDOT(request,radialAxis).
        SET nd:NORMAL TO VDOT(request,normalAxis).
        SET nd:PROGRADE TO VDOT(request,proAxis).
        LOCAL written IS 0.
        IF trace <> 0 { SET written TO nd:DELTAV. }
        SET stamp TO rendezvousStamp(nd). WAIT 0.02.
        IF NOT rendezvousOwned(craftRef,nd,stamp) {
            IF trace <> 0 { SET trace["reason"] TO "node-ownership-vector attempt="+attempt. }
            RETURN 0.
        }
        LOCAL measured IS nd:DELTAV.
        LOCAL settledError IS (dvVec-measured):MAG.
        IF ABORT OR WARP <> 0 {
            IF trace <> 0 { SET trace["reason"] TO "node-controls abort="+ABORT+" warp="+WARP. }
            BREAK.
        }
        IF trace = 0 {
            IF settledError <= limit { RETURN nd. }
            BREAK.
        }
        // A trace tests an impulse, never an executable node. Verify its
        // projection at write time. A changing live orbit can move the
        // readback by ~10.5 mm/s per physics tick on a distant LKO node.
        // Never feed that motion back into the requested impulse.
        LOCAL residual IS dvVec-written.
        LOCAL drift IS (measured-written):MAG.
        LOCAL driftLimit IS MIN(0.02,2*limit).
        SET trace["maxDrift"] TO MAX(trace["maxDrift"],drift).
        SET trace["maxAttempts"] TO MAX(trace["maxAttempts"],attempt+1).
        IF attempt = 0 { SET trace["maxInitial"] TO MAX(trace["maxInitial"],residual:MAG). }
        IF NOT _nativePreviewIdle(trace) { SET trace["reason"] TO "context-or-deadline". BREAK. }
        IF NOT (drift <= driftLimit AND settledError >= 0 AND settledError < 1e6)
                OR (residual:MAG <= limit AND settledError > driftLimit) {
            SET trace["reason"] TO "node-readback-drift writeError="+residual:MAG
                +" tickDrift="+drift+" settledError="+settledError+" driftLimit="+driftLimit.
            BREAK.
        }
        IF residual:MAG <= limit {
            SET trace["maxFinal"] TO MAX(trace["maxFinal"],residual:MAG).
            SET trace["maxSettled"] TO MAX(trace["maxSettled"],settledError).
            RETURN nd.
        }
        SET trace["reason"] TO "node-vector-mismatch requested="+dvVec:MAG+" measured="+measured:MAG
            +" writeError="+residual:MAG+" limit="+limit+" tickDrift="+drift+" settledError="+settledError
            +" rawRadial="+trace["rawRadial"]+" axes="+radialAxis:MAG+","+normalAxis:MAG+","+proAxis:MAG.
        IF attempt >= 2 OR NOT (residual:MAG <= MIN(1,dvVec:MAG*0.001)
                AND residual:MAG < previousError) { BREAK. }
        IF NOT rendezvousOwned(craftRef,nd,stamp) { RETURN 0. }
        SET previousError TO residual:MAG.
        SET request TO request+residual.
    }
    rendezvousRelease(craftRef,nd,stamp). RETURN 0.
}

