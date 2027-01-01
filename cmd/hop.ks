// One-site route using the same guarded configuration as programmed hops.
// RUNPATH("0:/cmd/hop.ks"). // selected waypoint; first hop arms, then REBOOT.
// RUNPATH("0:/cmd/hop.ks",1000). // search within 1000 m of the selected waypoint, then review
// RUNPATH("0:/cmd/hop.ks",lat,lng[,tolerance,pitch,maxBurn,maxApKm,verticalTwr]).
@LAZYGLOBAL OFF.
PARAMETER targetLat IS "waypoint".
PARAMETER targetLng IS "".
PARAMETER toleranceM IS -1.
PARAMETER pitchDeg IS 45.
PARAMETER maxBurnSeconds IS 90.
PARAMETER maxApKm IS 6.5.
PARAMETER hopTwr IS 2.5.

LOCAL FUNCTION _cmdHop {
    LOCAL numeric IS targetLng <> "".
    LOCAL nearby IS NOT numeric AND targetLat <> "waypoint".
    IF nearby AND NOT (targetLat:ISTYPE("Scalar") AND targetLat > 0 AND targetLat <= 2000) {
        PRINT "Use a search radius above zero and at most 2000 m.". RETURN.
    }
    IF numeric AND NOT (targetLat:ISTYPE("Scalar") AND targetLng:ISTYPE("Scalar")
            AND ABS(targetLat) <= 90 AND ABS(targetLng) <= 180) {
        PRINT "Provide a valid latitude and longitude in degrees.". RETURN.
    }
    IF ABORT OR HASNODE OR SHIP:STATUS <> "LANDED" OR SHIP:BODY:ATM:EXISTS
            OR SHIP:VELOCITY:SURFACE:MAG > 0.5 OR SHIP:THRUST > 0.001
            OR SHIP:CONTROL:MAINTHROTTLE > 0 OR SHIP:CONTROL:PILOTMAINTHROTTLE > 0 {
        PRINT "Hop requires a settled airless landing with idle controls, no node and Abort clear.".
        RETURN.
    }
    RUNPATH("1:/lib/boot_lib").
    bootPreamble().
    bootLibLoad("hop").
    LOCAL vehicle IS stateGet("vehicle","").
    LOCAL mid IS stateGet("mission_id","").
    IF vehicle = "" OR mid = "" { PRINT "No selected mission; nothing changed.". RETURN. }
    bootLibLoad("craft/"+vehicle).
    IF NOT bootApplyMissionConfig(vehicle,mid,HOMECONNECTION:ISCONNECTED) { RETURN. }
    LOCAL active IS stateGet("hop_route_active",FALSE).
    IF numeric AND active {
        IF toleranceM <> -1 OR pitchDeg <> 45 OR maxBurnSeconds <> 90 OR maxApKm <> 6.5 OR hopTwr <> 2.5 {
            PRINT "Active route retains its limits. Supply only latitude and longitude.". RETURN.
        }
        hopWaypoint(LIST(targetLat,targetLng)). RETURN.
    }
    IF NOT numeric {
        IF active AND NOT nearby { hopWaypoint(). RETURN. }
        LOCAL wp IS selectedWaypoint().
        IF wp = 0 { PRINT "Select a navigation waypoint on this body first.". RETURN. }
        LOCAL lat IS wp:GEOPOSITION:LAT.
        LOCAL lng IS wp:GEOPOSITION:LNG.
        IF nearby {
            IF WARP <> 0 OR SHIP <> KUNIVERSE:ACTIVEVESSEL {
                PRINT "Select this landed craft and return to 1x for terrain search.". RETURN.
            }
            IF NOT active { SET HOP_MAX_AP_KM TO maxApKm. }
            LOCAL startPhase IS stateGet("phase","").
            LOCAL startBody IS SHIP:BODY:NAME.
            LOCAL radiusM IS targetLat.
            RUNONCEPATH("0:/lib/landing_nearby.ks").
            PRINT "Searching within "+radiusM+" m of "+lat+","+lng+".".
            LOCAL site IS landingNearby(lat,lng,radiusM,90,hopRangeLimitM()).
            LOCAL currentWp IS selectedWaypoint().
            IF ABORT OR HASNODE OR WARP <> 0 OR SHIP <> KUNIVERSE:ACTIVEVESSEL
                    OR SHIP:BODY:NAME <> startBody OR SHIP:STATUS <> "LANDED"
                    OR SHIP:VELOCITY:SURFACE:MAG > 0.5 OR SHIP:THRUST > 0.001
                    OR SHIP:CONTROL:MAINTHROTTLE > 0 OR SHIP:CONTROL:PILOTMAINTHROTTLE > 0
                    OR stateGet("phase","") <> startPhase OR stateGet("hop_route_active",FALSE) <> active
                    OR currentWp = 0 OR currentWp:GEOPOSITION:LAT <> lat OR currentWp:GEOPOSITION:LNG <> lng {
                PRINT "Vehicle or waypoint changed during search. Route unchanged.". RETURN.
            }
            IF NOT site["FOUND"] {
                PRINT "No in-range site within "+LANDING_TERRAIN_MAX_SLOPE+" deg in "+site["SAMPLES"]
                    +" checks. Hop limit "+hopRangeLimitM()+" m. Route unchanged.". RETURN.
            }
            SET lat TO site["LAT"]. SET lng TO site["LNG"].
            PRINT "Hop site "+ROUND(lat,6)+","+ROUND(lng,6)+" offset "+ROUND(site["DIST"],1)
                +" m slope "+ROUND(ARCTAN2(site["GRADE"],1),2)+" deg range "
                +ROUND(geoDistance(SHIP:LATITUDE,SHIP:LONGITUDE,lat,lng),1)+" m.".
            IF active { hopWaypoint(LIST(lat,lng)). RETURN. }
        }
        SET targetLat TO lat.
        SET targetLng TO lng.
    }
    RUNPATH("0:/cmd/hoproute.ks",LIST(LIST(targetLat,targetLng)),-1,
        toleranceM,pitchDeg,maxBurnSeconds,maxApKm,hopTwr).
}

_cmdHop().
