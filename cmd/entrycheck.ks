// Read-only Kerbin capsule preview. Distances in km, positive cross is right.
// No arguments prints the ballistic reference. With a measured offset it
// projects touchdown and samples for open water at the same latitude.
@LAZYGLOBAL OFF.
PARAMETER alongKm IS -9999.
PARAMETER rightKm IS 0.
PARAMETER marginKm IS 100.

LOCAL FUNCTION _entryWrap {
    PARAMETER angle.
    RETURN ARCTAN2(SIN(angle),COS(angle)).
}

LOCAL FUNCTION _entryPoint {
    PARAMETER la, lo, az, arc.
    LOCAL outLat IS ARCSIN(MAX(-1,MIN(1,SIN(la)*COS(arc)+COS(la)*SIN(arc)*COS(az)))).
    LOCAL dl IS ARCTAN2(SIN(az)*SIN(arc)*COS(la),COS(arc)-SIN(la)*SIN(outLat)).
    RETURN LATLNG(outLat,_entryWrap(lo+dl)).
}

LOCAL FUNCTION _entryProject {
    PARAMETER ref, along, across.
    // Components on the start frame's forward, right and up axes.
    LOCAL bearing IS ARCTAN2(SIN(across),SIN(along)*COS(across)).
    LOCAL arc IS ARCCOS(MAX(-1,MIN(1,COS(along)*COS(across)))).
    RETURN _entryPoint(ref["lat"],ref["lng"],ref["course"]+bearing,arc).
}

// POSITIONAT follows the planned node. Use that patch's Pe epoch even if
// the current orbit would reach the atmosphere at a different time.
LOCAL FUNCTION _entryTrialEta {
    PARAMETER nd, unburnedEta.
    LOCAL patch IS nd:ORBIT.
    LOCAL world IS SHIP:BODY.
    IF patch:BODY <> world OR patch:HASNEXTPATCH OR NOT (patch:ECCENTRICITY > 0
            AND patch:ECCENTRICITY < 1 AND patch:PERIAPSIS >= 43500 AND patch:PERIAPSIS <= 44500
            AND patch:APOAPSIS > world:ATM:HEIGHT AND nd:ETA > 60 AND nd:ETA < unburnedEta) {
        RETURN -1.
    }
    LOCAL p IS (world:RADIUS+patch:PERIAPSIS)*(1+patch:ECCENTRICITY).
    LOCAL cosine IS (p/(world:RADIUS+world:ATM:HEIGHT)-1)/patch:ECCENTRICITY.
    IF ABS(cosine) >= 1 { RETURN -1. }
    LOCAL dt IS patch:ETA:PERIAPSIS-conicTimeFromPe(patch:ECCENTRICITY,p,
        world:MU,cosine,SQRT(1-cosine^2)).
    IF dt <= nd:ETA+60 { RETURN -1. }
    RETURN dt.
}

LOCAL FUNCTION _cmdEntryCheck {
    LOCAL entryTrial IS 0.
    LOCAL trialUt IS 0.
    LOCAL trialVector IS 0.

    LOCAL FUNCTION _entryPreviewLive {
        IF SHIP:BODY:NAME <> "Kerbin" OR SHIP <> KUNIVERSE:ACTIVEVESSEL
                OR ABORT OR WARP <> 0 OR SHIP:THRUST > 0.001
                OR SHIP:ALTITUDE <= SHIP:BODY:ATM:HEIGHT OR ETA:PERIAPSIS <= 600 { RETURN FALSE. }
        IF entryTrial = 0 { RETURN NOT HASNODE. }
        RETURN HASNODE AND ALLNODES:LENGTH = 1 AND NEXTNODE = entryTrial
            AND entryTrial:ETA > 60 AND ABS(entryTrial:TIME-trialUt) < 0.1
            AND (V(entryTrial:RADIALOUT,entryTrial:NORMAL,entryTrial:PROGRADE)-trialVector):MAG < 0.001.
    }

    // Zero can also mean unavailable terrain. Reject it and the shallows.
    // A finite sample grid can miss small islands.
    LOCAL FUNCTION _entryWater {
        PARAMETER center, arc.
        IF NOT (center:TERRAINHEIGHT < -10) { RETURN FALSE. }
        LOCAL ring IS 1.
        UNTIL ring > 5 {
            IF NOT _entryPreviewLive() { RETURN FALSE. }
            LOCAL count_ IS 8*ring.
            LOCAL i IS 0.
            UNTIL i >= count_ {
                LOCAL sample IS _entryPoint(center:LAT,center:LNG,360*i/count_,arc*ring/5).
                IF NOT (sample:TERRAINHEIGHT < -10) { RETURN FALSE. }
                SET i TO i+1.
            }
            SET ring TO ring+1.
        }
        RETURN TRUE.
    }

    LOCAL FUNCTION _entryOceanNearKsc {
        PARAMETER la, padLng, arc.
        // At fixed latitude, increasing absolute longitude difference also
        // increases great-circle distance to KSC. Test both sides of the pad.
        LOCAL stepDeg IS 0.
        UNTIL stepDeg > 180 OR NOT _entryPreviewLive() {
            LOCAL candidate IS LATLNG(la,_entryWrap(padLng+stepDeg)).
            IF _entryWater(candidate,arc) { RETURN candidate. }
            IF stepDeg > 0 AND stepDeg < 180 {
                SET candidate TO LATLNG(la,_entryWrap(padLng-stepDeg)).
                IF _entryWater(candidate,arc) { RETURN candidate. }
            }
            SET stepDeg TO stepDeg+2.
        }
        RETURN 0.
    }

    IF HASNODE AND ALLNODES:LENGTH = 1 {
        SET entryTrial TO NEXTNODE.
        SET trialUt TO entryTrial:TIME.
        SET trialVector TO V(entryTrial:RADIALOUT,entryTrial:NORMAL,entryTrial:PROGRADE).
    }
    IF NOT _entryPreviewLive() OR NOT HOMECONNECTION:ISCONNECTED {
        PRINT "Use in Kerbin space at a linked idle prompt, 1x, Abort off, over 10 min to Pe, at most one future node.".
        RETURN.
    }
    RUNONCEPATH("0:/lib/conic_time.ks").
    RUNONCEPATH("0:/lib/aerobrake_ap_math.ks").
    LOCAL pe IS SHIP:PERIAPSIS.
    LOCAL dt IS aerobrakeApEntryEta(SHIP:BODY:ATM:HEIGHT).
    IF entryTrial <> 0 {
        SET dt TO _entryTrialEta(entryTrial,dt).
        SET pe TO entryTrial:ORBIT:PERIAPSIS.
        PRINT "Using planned node dV="+ROUND(trialVector:MAG,2)+" m/s. Requires C1 Pe 43.5-44.5 km.".
    }
    LOCAL ref IS capsuleEntryReference(dt).
    IF NOT ref["ok"] OR NOT _entryPreviewLive() {
        PRINT "No usable descending Kerbin atmosphere crossing on this patch.". RETURN.
    }
    PRINT "Ballistic interface "+ROUND(ref["lat"],4)+","+ROUND(ref["lng"],4)
        +" course="+ROUND(ref["course"],2)+" hs="+ROUND(ref["hs"],1)+" vs="+ROUND(ref["vs"],1).
    PRINT "Pe="+ROUND(pe)+"m current stageDv="+ROUND(STAGE:DELTAV:VACUUM)
        +" mass="+ROUND(SHIP:MASS,4)+"t. No flight changes.".
    IF alongKm = -9999 {
        PRINT "For touchdown supply measured along km, right km and search radius km.". RETURN.
    }
    IF NOT (ABS(alongKm) <= 1800 AND ABS(rightKm) <= 900 AND marginKm >= 10 AND marginKm <= 300) {
        PRINT "Check offsets in km. Water search radius must be 10 to 300 km.". RETURN.
    }
    LOCAL perDeg IS SHIP:BODY:RADIUS*CONSTANT:PI/180000.
    LOCAL padLat IS -0.0972.
    LOCAL padLng IS -74.5577.
    LOCAL hit IS _entryProject(ref,alongKm/perDeg,rightKm/perDeg).
    LOCAL miss IS ARCCOS(MAX(-1,MIN(1,SIN(padLat)*SIN(hit:LAT)
        +COS(padLat)*COS(hit:LAT)*COS(hit:LNG-padLng))))*perDeg.
    PRINT "Replay estimate "+ROUND(hit:LAT,4)+","+ROUND(hit:LNG,4)+" KSC miss="+ROUND(miss,1)+" km".
    PRINT "KSC reference lng="+ROUND(_entryWrap(ref["lng"]+padLng-hit:LNG),4)
        +" remaining latitude miss="+ROUND(ABS(hit:LAT-padLat)*perDeg,1)+" km".
    LOCAL wet IS _entryWater(hit,marginKm/perDeg).
    IF NOT _entryPreviewLive() { PRINT "Preview interrupted.". RETURN. }
    PRINT "Current estimate water samples pass="+wet+" radius="+marginKm+" km".
    LOCAL ocean IS _entryOceanNearKsc(hit:LAT,padLng,marginKm/perDeg).
    IF NOT _entryPreviewLive() { PRINT "Preview interrupted.". RETURN. }
    IF ocean = 0 { PRINT "No sampled ocean option at this latitude.". RETURN. }
    PRINT "Ocean candidate "+ROUND(ocean:LAT,4)+","+ROUND(ocean:LNG,4)
        +" reference lng="+ROUND(_entryWrap(ref["lng"]+ocean:LNG-hit:LNG),4).
    PRINT "Assumes unchanged track and braking. Reachability and islands unverified.".
}
_cmdEntryCheck().
