// Optional pause at XING and a read-only Kerbin -> Mun -> Minmus survey.
// Default survey has no nodes. Explicit trace uses temporary nodes only.
@LAZYGLOBAL OFF.
PARAMETER action IS "preview".
PARAMETER departUt IS 0, munUt IS 0, arrivalUt IS 0.

LOCAL FUNCTION _maActive {
    PARAMETER ctx.
    RETURN SHIP = ctx["ship"] AND SHIP:BODY = ctx["center"] AND sampleIdle()
        AND HOMECONNECTION:ISCONNECTED AND TIME:SECONDS < ctx["deadline"]
        AND NOT SHIP:ORBIT:HASNEXTPATCH AND SHIP:PERIAPSIS > SHIP:BODY:ATM:HEIGHT.
}

// Seed a tangential departure whose apoapsis is just beyond the moon.
// Match the projected sweep every parking revolution, then solve the
// actual 3-D leg so an out-of-plane approach is charged to departure.
LOCAL FUNCTION _maSeed {
    PARAMETER ctx, dest, factor.
    LOCAL r IS dest:ORBIT:SEMIMAJORAXIS.
    LOCAL rp IS SHIP:ORBIT:SEMIMAJORAXIS.
    LOCAL a IS (rp+factor*r)/2.
    LOCAL ecc IS 1-rp/a.
    LOCAL sweep IS ARCCOS((a*(1-ecc^2)/r-1)/ecc).
    LOCAL anomaly IS ARCCOS((1-r/a)/ecc).
    LOCAL dt IS (anomaly*CONSTANT:DEGTORAD-ecc*SIN(anomaly))*SQRT(a^3/ctx["center"]:MU).
    RETURN LEXICON("dest",dest,"dt",dt,"sweep",sweep).
}

LOCAL FUNCTION _maLeg {
    PARAMETER ctx, seed, epoch.
    LOCAL center IS ctx["center"].
    LOCAL dt IS seed["dt"].
    LOCAL depart IS epoch.
    FOR i IN LIST(1,2,3) {
        LOCAL start IS orbitalStateVectors(SHIP,depart,center).
        LOCAL aim IS POSITIONAT(seed["dest"],depart+dt)-center:POSITION.
        LOCAL pole IS VCRS(start["p"],start["v"]):NORMALIZED.
        LOCAL angle IS ARCTAN2(VDOT(pole,VCRS(start["p"],aim)),VDOT(start["p"],aim)).
        SET depart TO depart+(MOD(angle-seed["sweep"]+540,360)-180)*ctx["period"]/360.
    }
    IF depart < ctx["first"] OR depart > ctx["last"] { RETURN 0. }
    LOCAL via IS orbitalStateVectors(seed["dest"],depart+dt,center).
    LOCAL origin IS orbitalStateVectors(SHIP,depart,center).
    LOCAL leg IS solarTransferLeg(origin,via,dt,center:MU).
    IF leg = 0 { RETURN 0. }
    LOCAL pathInfo IS aeroApOrbit(origin["p"],origin["v"]+leg["departure"],center:MU).
    IF pathInfo["PE"] <= center:RADIUS+center:ATM:HEIGHT
            OR pathInfo["AP"] >= center:SOIRADIUS { RETURN 0. }
    SET leg["depart"] TO depart.
    SET leg["end"] TO depart+dt.
    SET leg["via"] TO via.
    RETURN leg.
}

LOCAL FUNCTION _maTrial {
    PARAMETER ctx, leg, duration.
    LOCAL dest IS ctx["dest"].
    LOCAL arrival IS leg["end"]+duration.
    LOCAL finish IS orbitalStateVectors(dest,arrival,ctx["center"]).
    LOCAL onward IS solarTransferLeg(leg["via"],finish,duration,ctx["center"]:MU).
    IF onward = 0 { RETURN 0. }
    SET ctx["trials"] TO ctx["trials"]+1.
    LOCAL trial IS _viaMatch(leg["arrival"],onward["departure"],ctx["via"],25000).
    IF trial = 0 { RETURN 0. }
    SET trial["error"] TO onward["departure"]:MAG-leg["arrival"]:MAG.
    // Keep the sign for bisection even when this conic is unusable.
    IF trial["fits"] {
        LOCAL via IS leg["via"].
        LOCAL center IS ctx["center"].
        LOCAL pathInfo IS aeroApOrbit(via["p"],via["v"]+onward["departure"],center:MU).
        IF pathInfo["PE"] <= center:RADIUS+center:ATM:HEIGHT
                OR pathInfo["AP"] >= center:SOIRADIUS { RETURN trial. }
    }
    SET trial["depart"] TO leg["depart"].
    SET trial["viaUt"] TO leg["end"].
    SET trial["arrival"] TO arrival.
    SET trial["dv"] TO leg["departure"]:MAG.
    SET trial["capture"] TO solarCaptureCost(dest,15000,15000,onward["arrival"]:MAG^2).
    SET trial["cost"] TO trial["dv"]+trial["capture"].
    IF trial["fits"] {
        IF ctx["fit"] = 0 OR trial["cost"] < ctx["fit"]["cost"] { SET ctx["fit"] TO trial. }
    } ELSE IF ctx["near"] = 0 OR trial["miss"] < ctx["near"]["miss"] {
        SET ctx["near"] TO trial.
    }
    RETURN trial.
}

// At an unpowered flyby only the direction of the relative velocity can
// change. Bracket equal speeds in flight time, checking bend at each step.
LOCAL FUNCTION _maOnward {
    PARAMETER ctx, leg.
    LOCAL prev IS 0.
    LOCAL lo IS 0.
    FOR fraction IN LIST(0.32,0.48,0.64,0.8,1,1.2) {
        IF NOT _maActive(ctx) { RETURN FALSE. }
        LOCAL dt IS fraction*ctx["half"].
        LOCAL trial IS _maTrial(ctx,leg,dt).
        IF prev <> 0 AND trial <> 0 AND prev["error"]*trial["error"] < 0 {
            LOCAL hi IS dt.
            LOCAL i IS 0.
            UNTIL i >= 9 {
                IF NOT _maActive(ctx) { RETURN FALSE. }
                LOCAL mid IS (lo+hi)/2.
                LOCAL test IS _maTrial(ctx,leg,mid).
                IF test = 0 OR ABS(test["error"]) < 0.05 { BREAK. }
                IF prev["error"]*test["error"] < 0 { SET hi TO mid. }
                ELSE { SET lo TO mid. }
                SET i TO i+1.
            }
        }
        SET prev TO trial.
        SET lo TO dt.
    }
    RETURN TRUE.
}

LOCAL FUNCTION _maSearch {
    PARAMETER ctx.
    LOCAL dest IS ctx["dest"].
    LOCAL via IS ctx["via"].
    LOCAL firstUt IS ctx["first"].
    LOCAL span IS ctx["last"]-firstUt.
    LOCAL directSeeds IS LIST(_maSeed(ctx,dest,1.005),_maSeed(ctx,dest,1.15)).
    LOCAL i IS 0.
    UNTIL i >= 24 {
        IF NOT _maActive(ctx) { RETURN FALSE. }
        FOR directSeed IN directSeeds {
            LOCAL leg IS _maLeg(ctx,directSeed,firstUt+span*(i+0.5)/24).
            IF leg <> 0 {
                LOCAL cap IS solarCaptureCost(dest,15000,15000,leg["arrival"]:MAG^2).
                LOCAL cost IS leg["departure"]:MAG+cap.
                IF ctx["direct"] = 0 OR cost < ctx["direct"]["cost"] {
                    SET ctx["direct"] TO LEXICON("depart",leg["depart"],"arrival",leg["end"],
                        "dv",leg["departure"]:MAG,"capture",cap,"cost",cost).
                }
            }
        }
        SET i TO i+1.
    }
    LOCAL a IS (via:ORBIT:SEMIMAJORAXIS+dest:ORBIT:SEMIMAJORAXIS)/2.
    SET ctx["half"] TO CONSTANT:PI*SQRT(a^3/ctx["center"]:MU).
    LOCAL seeds IS LIST(_maSeed(ctx,via,1.06),_maSeed(ctx,via,1.16),_maSeed(ctx,via,1.4)).
    // Zero excess speed gives a lower bound on capture cost.
    LOCAL floorDv IS solarCaptureCost(dest,15000,15000,0).
    LOCAL epoch IS firstUt.
    LOCAL progressUt IS firstUt+via:ORBIT:PERIOD.
    UNTIL epoch > ctx["last"]+ctx["period"]/2 {
        FOR seed IN seeds {
            IF NOT _maActive(ctx) { RETURN FALSE. }
            LOCAL leg IS _maLeg(ctx,seed,epoch).
            // Discard expensive plane changes before pricing the second leg.
            IF leg <> 0 AND leg["departure"]:MAG <= 1100
                    AND (ctx["fit"] = 0 OR leg["departure"]:MAG+floorDv < ctx["fit"]["cost"]) {
                IF NOT _maOnward(ctx,leg) { RETURN FALSE. }
            }
        }
        SET epoch TO epoch+ctx["period"].
        IF epoch >= progressUt {
            PRINT "Mun survey through UT "+ROUND(epoch,0)+" trials="+ctx["trials"].
            SET progressUt TO progressUt+via:ORBIT:PERIOD.
        }
    }
    RETURN _maActive(ctx).
}

LOCAL FUNCTION _maRow {
    PARAMETER plan.
    RETURN " departUt="+ROUND(plan["depart"],1)+" arrivalUt="+ROUND(plan["arrival"],1)
        +" departDv="+ROUND(plan["dv"],1)+" captureDv="+ROUND(plan["capture"],1)
        +" totalDv="+ROUND(plan["cost"],1).
}

LOCAL FUNCTION _maReport {
    PARAMETER ctx, report.
    LOCAL direct IS ctx["direct"].
    IF direct <> 0 { diagnosticArchiveLine(report,"STATS munassist direct"+_maRow(direct)). }
    ELSE { diagnosticArchiveLine(report,"STATS munassist direct=unpriced"). }
    LOCAL plan IS ctx["fit"].
    IF plan = 0 {
        diagnosticArchiveLine(report,"No unpowered match in sampled windows.").
        SET plan TO ctx["near"].
        IF plan = 0 { RETURN. }
    }
    LOCAL row IS "STATS munassist fits="+plan["fits"]+" munUt="+ROUND(plan["viaUt"],1)
        +" munPeM="+ROUND(plan["pe"],0)+" bendDeg="+ROUND(plan["bend"],2)
        +" speedGap="+ROUND(plan["gap"],3)+" mismatchDv="+ROUND(plan["miss"],2).
    IF plan["fits"] {
        SET row TO row+_maRow(plan).
        IF direct <> 0 { SET row TO row+" estimatedGainDv="+ROUND(direct["cost"]-plan["cost"],1). }
    }
    diagnosticArchiveLine(report,row).
}

// Removing a map node does not remove the maneuver executor's saved wait.
// Explain the interlock without changing the attempt or creating probe nodes.
LOCAL FUNCTION _maBlocked {
    IF SHIP <> KUNIVERSE:ACTIVEVESSEL { PRINT "Select this craft before running Mun assist.". RETURN. }
    LOCAL pending IS stateGet("burn_pending","false").
    LOCAL started IS stateGet("burn_started","").
    LOCAL phase IS stateGet("burn_phase","").
    LOCAL report IS diagnosticArchiveOpen("munassist").
    diagnosticArchiveLine(report,"STATS munassist blocked action="+action+" node="+HASNODE
        +" pending="+pending+" started="+started+" burnPhase="+phase
        +" savedNodeUT="+stateGetNum("burn_node_time",-1)+" dv="+ROUND(stateGetNum("burn_dv",0),2)).
    diagnosticArchiveLine(report,"Abort="+ABORT+" warp="+WARP+" settled="+KUNIVERSE:TIMEWARP:ISSETTLED
        +" thrust="+SHIP:THRUST+" throttle="+SHIP:CONTROL:MAINTHROTTLE
        +" pilot="+SHIP:CONTROL:PILOTMAINTHROTTLE).
    IF NOT sampleControlsIdle() {
        diagnosticArchiveLine(report,"Wait at 1x with Abort clear, thrust and both throttles zero.").
    } ELSE IF HASNODE {
        diagnosticArchiveLine(report,"Inspect the existing map node before tracing. No node removed.").
    } ELSE IF pending = "true" AND started = "false" AND phase = "XING" AND stateGet("phase","") = "XING"
            AND stateGet("burn_body","") = "Kerbin" AND stateGet("burn_mission_id","") = stateGet("mission_id","")
            AND stateGetNum("burn_launch_time",-1) = stateGetNum("launch_time",0) {
        diagnosticArchiveLine(report,"Saved XING wait without a node. ONLY if no departure thrust was applied:").
        diagnosticArchiveLine(report,"RUNPATH("+CHAR(34)+"0:/cmd/transferretry.ks"+CHAR(34)+").").
        diagnosticArchiveLine(report,"Then retry Mun assist here without rebooting.").
    } ELSE {
        diagnosticArchiveLine(report,"Inspect the saved burn with cmd/burnreport.ks before proceeding.").
    }
    diagnosticArchiveClose(report,"MUN ASSIST").
}

LOCAL FUNCTION _cmdMunassist {
    IF NOT HOMECONNECTION:ISCONNECTED OR SHIP:BODY:NAME <> "Kerbin" {
        PRINT "Requires a link at Kerbin.". RETURN.
    }
    RUNPATH("1:/lib/boot_lib").
    bootLibLoad("core").
    RUNONCEPATH("0:/lib/sample_storage.ks").
    LOCAL mid IS stateGet("mission_id","").
    IF mid = "" OR stateGet("target","") <> "MINMUS" {
        PRINT "Select a Minmus mission. Current target: "+stateGet("target","unset")+".".
        RETURN.
    }
    IF stateGetNum("burn_departure_time",-1) >= 0 {
        PRINT "Departure already recorded. Run the preview before the transfer burn.". RETURN.
    }
    RUNONCEPATH("0:/lib/diagnostic_log.ks").
    IF NOT sampleIdle() { _maBlocked(). RETURN. }
    IF action = "pause" AND SHIP:STATUS = "PRELAUNCH" AND stateGet("phase","") = "PRELAUNCH" {
        stateSet("munassist_pause",mid).
        PRINT "One stop requested before XING. REBOOT. for normal launch.".
        RETURN.
    }
    IF (action <> "preview" AND action <> "trace") OR stateGet("phase","") <> "XING" OR SHIP:STATUS <> "ORBITING"
            OR SHIP:ORBIT:HASNEXTPATCH OR SHIP:PERIAPSIS <= SHIP:BODY:ATM:HEIGHT
            OR SHIP:APOAPSIS > 150000 OR SHIP:ORBIT:ECCENTRICITY > 0.02 OR SHIP:ORBIT:INCLINATION > 10 {
        PRINT "Use pause at held PRELAUNCH, or preview at stopped XING in near-circular low Kerbin orbit.". RETURN.
    }
    RUNONCEPATH("0:/lib/lambert.ks").
    RUNONCEPATH("0:/lib/aerobrake_ap_math.ks").
    RUNONCEPATH("0:/lib/sample_return_math.ks").
    RUNONCEPATH("0:/lib/solar_assist.ks").
    LOCAL nowUt IS TIME:SECONDS.
    LOCAL via IS BODY("Mun").
    LOCAL ctx IS LEXICON("ship",SHIP,"center",SHIP:BODY,"via",via,"dest",BODY("Minmus"),
        "first",nowUt+1200,"last",nowUt+1200+3*via:ORBIT:PERIOD,"deadline",nowUt+240,
        "period",SHIP:ORBIT:PERIOD,"direct",0,"fit",0,"near",0,"trials",0).
    IF action = "trace" {
        IF NOT (departUt > nowUt+600 AND departUt <= ctx["last"]
                AND munUt > departUt+3600 AND munUt < departUt+via:ORBIT:PERIOD
                AND arrivalUt > munUt+12000 AND arrivalUt < munUt+ctx["dest"]:ORBIT:PERIOD) {
            PRINT "Trace needs future departure, Mun and Minmus UTs from a preview. Leave 10 minutes before departure.".
            RETURN.
        }
        RUNONCEPATH("0:/lib/rendezvous_geometry.ks").
        RUNONCEPATH("0:/lib/arrival_policy.ks").
        RUNONCEPATH("0:/lib/assist_route.ks").
        RUNONCEPATH("0:/lib/mun_trace.ks").
        munTrace(ctx,departUt,munUt,arrivalUt).
        RETURN.
    }
    LOCAL report IS diagnosticArchiveOpen("munassist").
    IF NOT report["READY"] { RETURN. }
    diagnosticArchiveLine(report,"STATS munassist advisory=True native=False vehicle="+stateGet("vehicle","")
        +" mission="+mid+" firstUt="+ctx["first"]
        +" lastUt="+ctx["last"]+" parkingPe="+SHIP:PERIAPSIS+" parkingAp="+SHIP:APOAPSIS
        +" ipu="+CONFIG:IPU+" inc="+SHIP:ORBIT:INCLINATION+" lan="+SHIP:ORBIT:LAN+" captureM=15000").
    LOCAL complete IS _maSearch(ctx).
    IF complete {
        _maReport(ctx,report).
    } ELSE {
        diagnosticArchiveLine(report,"Survey interrupted by context or deadline. No comparison.").
    }
    diagnosticArchiveLine(report,"STATS munassist trials="+ctx["trials"]+" elapsed="+ROUND(TIME:SECONDS-nowUt,1)
        +" ideal capture only. No SOI trace, corrections or polar targeting.").
    diagnosticArchiveClose(report,"MUN ASSIST").
    IF complete { PRINT "No node created. REBOOT. resumes ordinary direct XING.". }
}

_cmdMunassist().
