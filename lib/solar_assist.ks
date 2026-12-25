// Two heliocentric Lambert legs joined by an unpowered flyby.
// Advisory only. A small residual still needs an actual patched-conic trace.
@LAZYGLOBAL OFF.

LOCAL FUNCTION _viaActive {
    PARAMETER ctx.
    IF TIME:SECONDS >= ctx["deadline"] OR SHIP <> ctx["ship"] OR SHIP:BODY <> SUN
            OR ABORT OR WARP <> 0 OR SHIP:THRUST > 0.001
            OR SHIP:CONTROL:MAINTHROTTLE > 0 OR SHIP:CONTROL:PILOTMAINTHROTTLE > 0 { RETURN FALSE. }
    // A stopped manual command may inherit the phase's yield flag.
    IF ctx["node"] = 0 { RETURN sampleIdle() AND HOMECONNECTION:ISCONNECTED. }
    IF phaseShouldYield { RETURN FALSE. }
    RETURN rendezvousOwned(ctx["ship"],ctx["node"],ctx["stamp"]).
}

GLOBAL FUNCTION solarDirectPreview {
    PARAMETER ctx, home, firstUt, lastUt.
    LOCAL yr IS home:ORBIT:PERIOD.
    LOCAL dt IS (lastUt-firstUt)/32.
    LOCAL df IS yr/24.
    LOCAL best IS LEXICON("cost",1e30).
    LOCAL i IS 0.
    UNTIL i > 32 {
        IF NOT _viaActive(ctx) { RETURN 0. }
        FOR j IN LIST(3,6,9,12,15,18,21) {
            LOCAL trial IS solarReturnLeg(home,firstUt+i*dt,j*df,100000,9500000).
            IF trial["cost"] < best["cost"] { SET best TO trial. }
        }
        SET i TO i+1.
    }
    RETURN solarRefineDates(home,best,firstUt,lastUt,dt,df,100000,9500000,16,ctx).
}

GLOBAL FUNCTION _viaMatch {
    PARAMETER incoming, outgoing, viaBody, minAlt.
    LOCAL speed IS incoming:MAG.
    LOCAL radius IS viaBody:RADIUS+minAlt.
    IF NOT (speed >= 1 AND outgoing:MAG >= 1 AND viaBody:MU > 0
            AND radius > 0 AND radius < viaBody:SOIRADIUS) { RETURN 0. }
    LOCAL scale IS viaBody:MU/speed^2.
    LOCAL bend IS VANG(incoming,outgoing).
    LOCAL maxTurn IS 2*ARCSIN(scale/(scale+radius)).
    LOCAL minTurn IS 2*ARCSIN(scale/(scale+viaBody:SOIRADIUS)).
    LOCAL excess IS MAX(0,MAX(bend-maxTurn,minTurn-bend)).
    LOCAL gap IS ABS(speed-outgoing:MAG).
    LOCAL pe IS scale*(1/MAX(1e-12,SIN(bend/2))-1)-viaBody:RADIUS.
    LOCAL miss IS SQRT(MAX(0,gap^2+2*speed*outgoing:MAG*(1-COS(excess)))).
    RETURN LEXICON("pe",pe,"bend",bend,"limit",maxTurn,"gap",gap,"miss",miss,
        "fits",gap <= 1 AND pe >= minAlt AND pe+viaBody:RADIUS < viaBody:SOIRADIUS).
}

LOCAL FUNCTION _viaTrial {
    PARAMETER cfg, leg, via, depart, viaUt, homeUt.
    LOCAL home IS cfg["home"].
    LOCAL finish IS orbitalStateVectors(home,homeUt,SUN).
    LOCAL onward IS solarTransferLeg(via,finish,homeUt-viaUt).
    IF onward = 0 { RETURN. }
    LOCAL trial IS _viaMatch(leg["arrival"],onward["departure"],cfg["body"],cfg["minAlt"]).
    IF trial = 0 { RETURN. }
    LOCAL capture IS solarCaptureCost(home,100000,9500000,onward["arrival"]:MAG^2).
    LOCAL cost IS leg["departure"]:MAG+capture.
    // A penalty steers the optimizer. Never bill it as a real maneuver.
    LOCAL loss IS cost+cfg["weight"]*trial["miss"].
    IF NOT (loss >= 0 AND loss < 1e29) { RETURN. }
    SET trial["cost"] TO cost. SET trial["capture"] TO capture.
    SET trial["depart"] TO depart. SET trial["viaUt"] TO viaUt. SET trial["homeUt"] TO homeUt.
    SET trial["out"] TO onward["departure"].
    IF loss < cfg["loss"] { SET cfg["best"] TO trial. SET cfg["loss"] TO loss. }
    IF trial["fits"] AND (cfg["fit"] = 0 OR cost < cfg["fit"]["cost"]) { SET cfg["fit"] TO trial. }
}

GLOBAL FUNCTION solarAssistPreview {
    PARAMETER ctx, viaBody, home, firstUt, lastUt.
    LOCAL yr IS home:ORBIT:PERIOD.
    IF NOT (lastUt > firstUt AND yr > 0 AND yr < 1e30) { RETURN 0. }
    LOCAL minAlt IS 10000.
    IF viaBody:ATM:EXISTS { SET minAlt TO minAlt+viaBody:ATM:HEIGHT. }
    LOCAL cfg IS LEXICON("body",viaBody,"home",home,"minAlt",minAlt,
        "weight",3,"loss",1e30,"best",0,"fit",0).
    LOCAL dt IS (lastUt-firstUt)/16.
    LOCAL df IS yr/24.
    FOR i IN RANGE(0,17) {
        IF NOT _viaActive(ctx) { RETURN 0. }
        LOCAL depart IS firstUt+dt*i.
        LOCAL start IS orbitalStateVectors(SHIP,depart,SUN).
        FOR j IN LIST(3,6,9,12) {
            IF NOT _viaActive(ctx) { RETURN 0. }
            LOCAL viaUt IS depart+j*df.
            LOCAL via IS orbitalStateVectors(viaBody,viaUt,SUN).
            LOCAL leg IS solarTransferLeg(start,via,viaUt-depart).
            IF leg <> 0 AND leg["departure"]:MAG < cfg["loss"] {
                FOR k IN LIST(4,6,8,10,12,14) {
                    _viaTrial(cfg,leg,via,depart,viaUt,viaUt+k*df).
                }
            }
        }
    }
    IF cfg["best"] = 0 { RETURN 0. }
    // Adjust each absolute epoch independently, first for total cost,
    // then for speed continuity at the intermediate body.
    LOCAL scale IS 1.
    LOCAL steps IS LIST(dt,df,df).
    FOR pass_ IN RANGE(0,21) {
        IF NOT _viaActive(ctx) { RETURN 0. }
        LOCAL base IS cfg["best"].
        IF pass_ = 7 {
            SET cfg["weight"] TO 100.
            SET cfg["loss"] TO base["cost"]+cfg["weight"]*base["miss"].
        }
        FOR axis IN LIST(0,1,2) {
            FOR sign_ IN LIST(-1,1) {
                LOCAL dates IS LIST(base["depart"],base["viaUt"],base["homeUt"]).
                SET dates[axis] TO dates[axis]+sign_*scale*steps[axis].
                LOCAL t1 IS dates[1]-dates[0].
                LOCAL t2 IS dates[2]-dates[1].
                IF dates[0] >= firstUt AND dates[0] <= lastUt AND t1 >= df AND t1 <= yr
                        AND t2 >= df AND t2 <= yr {
                    LOCAL via IS orbitalStateVectors(viaBody,dates[1],SUN).
                    LOCAL leg IS solarTransferLeg(orbitalStateVectors(SHIP,dates[0],SUN),via,t1).
                    IF leg <> 0 { _viaTrial(cfg,leg,via,dates[0],dates[1],dates[2]). }
                }
            }
        }
        SET scale TO scale*0.67.
    }
    IF NOT _viaActive(ctx) { RETURN 0. }
    IF cfg["fit"] <> 0 { RETURN cfg["fit"]. }
    RETURN cfg["best"].
}

GLOBAL FUNCTION solarAssistRow {
    PARAMETER trial, fuel, direct.
    IF trial = 0 { RETURN " result=unpriced". }
    LOCAL row IS " fits="+trial["fits"]+" speedGap="+ROUND(trial["gap"],2)
        +" turn="+ROUND(trial["bend"],3)+" maxTurn="+ROUND(trial["limit"],3)
        +" requiredPe="+ROUND(trial["pe"],0)+" mismatchDv="+ROUND(trial["miss"],2)
        +" departUt="+ROUND(trial["depart"],0)+" eveUt="+ROUND(trial["viaUt"],0)
        +" homeUt="+ROUND(trial["homeUt"],0)+" captureDv="+ROUND(trial["capture"],1).
    IF NOT trial["fits"] { RETURN row+" result=unmatched". }
    SET row TO row+" estimatedDv="+ROUND(trial["cost"],1)
        +" reserveDv="+SAMPLE_RETURN_RESERVE+" marginDv="+ROUND(fuel-trial["cost"]-SAMPLE_RETURN_RESERVE,1).
    IF direct = 0 { RETURN row+" direct=unpriced". }
    RETURN row+" directDv="+ROUND(direct["cost"],1)+" estimatedGainDv="+ROUND(direct["cost"]-trial["cost"],1).
}
