// Archive-only terrain sampling for landsite and hop. Callers load landing_math.
@LAZYGLOBAL OFF.

// Sample concentric rings on the sphere. Prefer the nearest qualifying
// ring, then the flattest sample on it. No dependency on SCANsat coverage.
GLOBAL FUNCTION landingNearby {
    PARAMETER lat.
    PARAMETER lng.
    PARAMETER radiusM.
    PARAMETER maxLat.
    // Hops can use the near side of a search area at the range boundary.
    PARAMETER maxRangeM IS 0.
    LOCAL best IS LEXICON("FOUND",FALSE,"GRADE",1e30).
    LOCAL limit IS TAN(LANDING_TERRAIN_MAX_SLOPE).
    LOCAL distanceM IS 0.
    LOCAL samples IS 0.
    UNTIL ABORT OR HASNODE OR SHIP <> KUNIVERSE:ACTIVEVESSEL {
        LOCAL arc IS distanceM * 180 / (CONSTANT:PI * SHIP:BODY:RADIUS).
        LOCAL count IS MAX(8,CEILING(2*CONSTANT:PI*distanceM/MAX(30,radiusM/16))).
        IF distanceM = 0 { SET count TO 1. }
        LOCAL idx IS 0.
        UNTIL idx >= count OR ABORT OR HASNODE OR SHIP <> KUNIVERSE:ACTIVEVESSEL {
            LOCAL bearingDeg IS idx * 360 / count.
            LOCAL sampleLat IS lat.
            LOCAL sampleLng IS lng.
            IF distanceM > 0 {
                LOCAL northArc IS COS(bearingDeg)*SIN(arc).
                LOCAL eastArc IS SIN(bearingDeg)*SIN(arc).
                SET sampleLat TO ARCSIN(MAX(-1,MIN(1,SIN(lat)*COS(arc)+COS(lat)*northArc))).
                SET sampleLng TO lng+ARCTAN2(eastArc,COS(lat)*COS(arc)-SIN(lat)*northArc).
                IF sampleLng > 180 { SET sampleLng TO sampleLng-360. }
                IF sampleLng < -180 { SET sampleLng TO sampleLng+360. }
            }
            IF ABS(sampleLat) <= maxLat AND (maxRangeM = 0 OR
                    geoDistance(SHIP:LATITUDE,SHIP:LONGITUDE,sampleLat,sampleLng) <= maxRangeM) {
                LOCAL grade IS landingTerrainGrade(sampleLat,sampleLng,20).
                SET samples TO samples+1.
                IF grade >= 0 AND grade <= limit AND grade < best["GRADE"] {
                    SET best TO LEXICON("FOUND",TRUE,"LAT",sampleLat,"LNG",sampleLng,
                        "GRADE",grade,"DIST",distanceM).
                }
            }
            SET idx TO idx+1.
        }
        IF best["FOUND"] OR distanceM >= radiusM { BREAK. }
        // Start at 25 and 50 m even for a wide search. Bound work farther out.
        LOCAL stepM IS MIN(MAX(25,distanceM),MAX(50,radiusM/16)).
        SET distanceM TO MIN(radiusM,distanceM+stepM).
        WAIT 0.
    }
    SET best["SAMPLES"] TO samples.
    RETURN best.
}
