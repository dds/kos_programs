// One approved pass from a bound orbit, entirely inside CAPTURE.
// This provider loads only on the Duna leg. Never stages or deploys chutes.
@LAZYGLOBAL OFF.
GLOBAL DUNA_HAS_TRIAL IS TRUE.

GLOBAL FUNCTION dunaTrialIdle {
    RETURN SHIP = KUNIVERSE:ACTIVEVESSEL AND NOT ABORT AND WARP = 0 AND NOT HASNODE
        AND NOT maneuverBurnInterrupted() AND stateGet("burn_pending","false") <> "true"
        AND SHIP:THRUST <= 0.001 AND SHIP:CONTROL:MAINTHROTTLE <= 0
        AND SHIP:CONTROL:PILOTMAINTHROTTLE <= 0.
}

GLOBAL FUNCTION dunaTrialBound {
    PARAMETER record.
    RETURN record:HASKEY("step") AND record["mission"] = stateGet("mission_id","")
        AND record["launch"] = stateGetNum("launch_time",0)
        AND record["name"] = SHIP:NAME AND record["goal"] = TARGET_AP
        AND record["parking"] = CAPTURE_PE AND record["reserve"] = CAPTURE_RESERVE_DV
        AND record["top"] = SHIP:BODY:ATM:HEIGHT AND SHIP:BODY:NAME = "Duna"
        AND stateGet("phase","") = "CAPTURE" AND stateGet("vehicle","") = "Espoir".
}

// Price the no-drag case too. Lower Pe from Ap, restore it at the
// next Ap, then leave Duna SHAPE enough fuel to finish polar parking.
LOCAL FUNCTION _dunaApSpeed {
    PARAMETER planet, apo, peri.
    LOCAL ra IS planet:RADIUS+apo.
    RETURN SQRT(2*planet:MU*(1/ra-1/(ra+planet:RADIUS+peri))).
}

// Keep the powered reference usable even without atmospheric data.
GLOBAL FUNCTION dunaDirectCaptureDv {
    LOCAL patch IS SHIP:ORBIT.
    LOCAL planet IS SHIP:BODY.
    IF NOT (patch:ECCENTRICITY > 1 AND patch:ECCENTRICITY < 1e6 AND TARGET_AP >= 0)
            OR NOT capturePeriapsisOk(patch:PERIAPSIS) OR patch:PERIAPSIS <= planet:ATM:HEIGHT { RETURN -1. }
    LOCAL incoming IS SQRT(planet:MU*(1+patch:ECCENTRICITY)/(planet:RADIUS+patch:PERIAPSIS)).
    RETURN incoming-_dunaApSpeed(planet,patch:PERIAPSIS,MAX(TARGET_AP,patch:PERIAPSIS)).
}

GLOBAL FUNCTION dunaTrialQuote {
    PARAMETER pe.
    LOCAL planet IS SHIP:BODY.
    LOCAL patch IS SHIP:ORBIT.
    IF NOT dunaTrialIdle() OR planet:NAME <> "Duna" OR NOT planet:ATM:EXISTS
            OR NOT (pe >= 30000 AND pe <= 45000 AND pe+3000 < planet:ATM:HEIGHT)
            OR NOT (patch:ECCENTRICITY > 1 AND patch:ECCENTRICITY < 1e6)
            OR NOT capturePeriapsisOk(patch:PERIAPSIS) OR patch:PERIAPSIS < planet:ATM:HEIGHT+10000
            OR NOT (CAPTURE_PE > planet:ATM:HEIGHT AND TARGET_AP >= CAPTURE_PE AND CAPTURE_RESERVE_DV >= 0)
            OR arrivalPatchPeUt(patch,TIME:SECONDS) < TIME:SECONDS+600 { RETURN LEXICON(). }
    LOCAL ikeLeg IS SEQUENCE:CONTAINS("IKE_SETUP").
    IF NOT ikeLeg AND NOT (ABS(patch:INCLINATION-90) <= BPLANE_ANG_TOL) { RETURN LEXICON(). }
    LOCAL apo IS 600000.
    IF ikeLeg { SET apo TO 4000000. }
    LOCAL radius_ IS planet:RADIUS+patch:PERIAPSIS.
    LOCAL incoming IS SQRT(planet:MU*(1+patch:ECCENTRICITY)/radius_).
    LOCAL capture IS incoming-_dunaApSpeed(planet,patch:PERIAPSIS,apo).
    LOCAL direct IS dunaDirectCaptureDv().
    LOCAL lower IS _dunaApSpeed(planet,apo,patch:PERIAPSIS)-_dunaApSpeed(planet,apo,pe).
    LOCAL lift IS _dunaApSpeed(planet,apo,CAPTURE_PE)-_dunaApSpeed(planet,apo,pe).
    LOCAL trim IS _dunaApSpeed(planet,CAPTURE_PE,apo)-_dunaApSpeed(planet,CAPTURE_PE,TARGET_AP).
    LOCAL cost IS capture+lower+lift+trim.
    LOCAL maxLift IS _dunaApSpeed(planet,CAPTURE_PE,CAPTURE_PE)-_dunaApSpeed(planet,CAPTURE_PE,pe).
    LOCAL budget IS capture+lower+MAX(maxLift,lift+trim)+20.
    IF NOT (capture > 0 AND lower > 0 AND lift > 0 AND trim >= 0 AND cost < 1e6) { RETURN LEXICON(). }
    LOCAL ecc IS (apo-pe)/(2*planet:RADIUS+apo+pe).
    LOCAL column IS dunaPassColumn(planet:ATM,planet:RADIUS+pe,pe,ecc).
    IF NOT (column > 0 AND SHIP:MASS > 0) { RETURN LEXICON(). }
    LOCAL goalSpeed IS _dunaApSpeed(planet,pe,TARGET_AP).
    LOCAL passSpeed IS _dunaApSpeed(planet,pe,apo).
    LOCAL kelvin IS planet:ATM:ALTITUDETEMPERATURE(pe).
    IF NOT (kelvin > 0 AND passSpeed > goalSpeed AND goalSpeed > 0) { RETURN LEXICON(). }
    LOCAL pressure IS 101325*planet:ATM:ALTITUDEPRESSURE(pe).
    LOCAL qPa IS 0.5*pressure*planet:ATM:MOLARMASS*passSpeed^2/(8.31446*kelvin).
    // Reprice the post-pass lift and trim at successively lower Ap.
    // This is a break-even energy threshold, not an assumed drag model.
    LOCAL lowAp IS TARGET_AP.
    LOCAL highAp IS apo.
    FOR i IN LIST(0,1,2,3,4,5,6,7,8,9,10,11) {
        LOCAL testAp IS (lowAp+highAp)/2.
        LOCAL recovery IS _dunaApSpeed(planet,testAp,CAPTURE_PE)-_dunaApSpeed(planet,testAp,pe)
            +_dunaApSpeed(planet,CAPTURE_PE,testAp)-_dunaApSpeed(planet,CAPTURE_PE,TARGET_AP).
        IF capture+lower+recovery > direct { SET highAp TO testAp. }
        ELSE { SET lowAp TO testAp. }
    }
    RETURN LEXICON("step","review","mission",stateGet("mission_id",""),"launch",stateGetNum("launch_time",0),
        "name",SHIP:NAME,"goal",TARGET_AP,"parking",CAPTURE_PE,"reserve",CAPTURE_RESERVE_DV,
        "top",planet:ATM:HEIGHT,"pe",pe,"ap",apo,"ut",TIME:SECONDS,"peUt",TIME:SECONDS+ETA:PERIAPSIS,
        "breakEvenLoss",passSpeed-_dunaApSpeed(planet,pe,lowAp),"breakEvenAp",lowAp,
        "budget",budget,"mass",SHIP:MASS,"passSpeed",passSpeed,"column",column,"passPa",pressure,"qEstimatePa",qPa,
        "direct",direct,"capture",capture,"lower",lower,"lift",lift,"trim",trim,"noDrag",cost,
        "targetLoss",passSpeed-goalSpeed,"betaTarget",column/(2*LN(passSpeed/goalSpeed)),
        "shipDv",SHIP:DELTAV:VACUUM,"stageDv",STAGE:DELTAV:VACUUM,"stage",STAGE:NUMBER).
}

// Optional calibration from a comparable pass. It cannot grant fuel credit.
GLOBAL FUNCTION dunaTrialLoss {
    PARAMETER quote, beta.
    IF NOT (beta > 0 AND beta < 1e9) { RETURN -1. }
    RETURN quote["passSpeed"]*(1-CONSTANT:E^(-quote["column"]/(2*beta))).
}

GLOBAL FUNCTION dunaTrialFunded {
    PARAMETER quote.
    LOCAL need IS quote["budget"].
    RETURN quote["stageDv"] >= need AND quote["stageDv"] < 1e30
        AND quote["shipDv"] >= need+quote["reserve"] AND quote["shipDv"] < 1e30.
}

LOCAL FUNCTION _dunaTrialSave {
    PARAMETER record, step.
    SET record["step"] TO step.
    stateSet("duna_trial",record:COPY).
    mLogSummary("STATS duna-trial step=" + step + " pe=" + SHIP:PERIAPSIS
        + " ap=" + SHIP:APOAPSIS + " stageDv=" + STAGE:DELTAV:VACUUM + " shipDv=" + SHIP:DELTAV:VACUUM).
}

LOCAL FUNCTION _dunaTrialOrbit {
    PARAMETER record.
    RETURN dunaTrialBound(record) AND dunaTrialIdle() AND SHIP:ORBIT:ECCENTRICITY < 1
        AND NOT SHIP:ORBIT:HASNEXTPATCH AND SHIP:PERIAPSIS > 0
        AND SHIP:APOAPSIS > CAPTURE_PE+1000 AND SHIP:APOAPSIS+SHIP:BODY:RADIUS < SHIP:BODY:SOIRADIUS
        AND STAGE:NUMBER = record["stage"] AND SHIP:DELTAV:VACUUM >= CAPTURE_RESERVE_DV.
}

// Use the existing vis-viva node maker at Ap in both directions.
LOCAL FUNCTION _dunaTrialBurn {
    PARAMETER record, kind, targetAlt.
    IF phaseShouldYield OR NOT dunaTrialBound(record) OR NOT dunaTrialIdle() OR NOT (shipPowerFraction() >= 0.15)
            OR STAGE:NUMBER <> record["stage"] { RETURN FALSE. }
    LOCAL nd IS 0.
    IF kind = "capture" { SET nd TO planCapture(SHIP:BODY,targetAlt). }
    ELSE {
        IF NOT _dunaTrialOrbit(record) OR ETA:APOAPSIS < 90 { RETURN FALSE. }
        SET nd TO planLowerPe(targetAlt).
    }
    IF nd = 0 { RETURN FALSE. }
    WAIT 0.1.
    IF SHIP <> KUNIVERSE:ACTIVEVESSEL OR NOT HASNODE OR ALLNODES:LENGTH <> 1 OR NEXTNODE <> nd { RETURN FALSE. }
    LOCAL dv IS nd:DELTAV:MAG.
    LOCAL duration IS arrivalBurnSeconds(dv).
    LOCAL conic IS nd:ORBIT.
    LOCAL required IS dv+5.
    IF kind = "lower" {
        // Leave room even for a larger lift after stronger than expected drag.
        LOCAL worstLift IS _dunaApSpeed(SHIP:BODY,CAPTURE_PE,CAPTURE_PE)-_dunaApSpeed(SHIP:BODY,CAPTURE_PE,targetAlt).
        SET required TO required+MAX(worstLift,record["lift"]+record["trim"])+15.
    }
    LOCAL predicted IS ABS(conic:PERIAPSIS-targetAlt) <= 250.
    IF kind = "capture" {
        SET predicted TO capturePeriapsisOk(conic:PERIAPSIS) AND ABS(conic:APOAPSIS-targetAlt) <= targetAlt*0.01.
    }
    IF kind = "raise" {
        SET predicted TO capturePeriapsisOk(conic:PERIAPSIS) AND conic:PERIAPSIS > record["top"].
    }
    IF kind = "capture" { SET required TO MAX(required,record["budget"]-5). }
    IF NOT (predicted AND conic:BODY = SHIP:BODY AND NOT conic:HASNEXTPATCH
            AND conic:ECCENTRICITY >= 0 AND conic:ECCENTRICITY < 1
            AND conic:APOAPSIS+SHIP:BODY:RADIUS < SHIP:BODY:SOIRADIUS
            AND dv > 0.3 AND duration > 0 AND nd:ETA > 60+duration/2
            AND STAGE:DELTAV:VACUUM > required AND SHIP:DELTAV:VACUUM > required+CAPTURE_RESERVE_DV) {
        REMOVE nd. RETURN FALSE.
    }
    IF ABORT OR WARP <> 0 OR NOT dunaTrialBound(record) OR maneuverBurnInterrupted() { RETURN FALSE. }
    LOCAL oldLimit IS BURN_STAGE_MAX_EVENTS.
    LOCAL oldWait IS BURN_STAGE_MANUAL_WAIT.
    SET BURN_STAGE_MAX_EVENTS TO 0. SET BURN_STAGE_MANUAL_WAIT TO 0.
    LOCAL ok IS executeManeuver().
    SET BURN_STAGE_MAX_EVENTS TO oldLimit. SET BURN_STAGE_MANUAL_WAIT TO oldWait.
    IF NOT ok {
        LOCAL floorAlt IS CAPTURE_MIN_PE. LOCAL ceilingAlt IS CAPTURE_MAX_PE.
        IF kind = "lower" { SET floorAlt TO targetAlt-250. SET ceilingAlt TO targetAlt+250. }
        SET ok TO orbitBurnRecover("CAPTURE",floorAlt,ceilingAlt).
    }
    RETURN ok AND NOT phaseShouldYield AND _dunaTrialOrbit(record).
}

GLOBAL FUNCTION dunaTrialMatches {
    PARAMETER record, quote.
    IF quote:LENGTH = 0 OR NOT dunaTrialBound(record) { RETURN FALSE. }
    RETURN dunaTrialFunded(quote) AND quote["pe"] = record["pe"] AND quote["ap"] = record["ap"]
        AND quote["stage"] = record["stage"] AND ABS(quote["peUt"]-record["peUt"]) < 2
        AND ABS(quote["noDrag"]-record["noDrag"]) < 1 AND ABS(record["mass"]-quote["mass"]) < 0.001.
}

GLOBAL FUNCTION dunaTrialReport {
    LOCAL data IS stateGet("duna_last_pass",LEXICON()).
    IF data:LENGTH = 0 { PRINT "No Duna pass measured.". RETURN. }
    LOCAL row IS "STATS duna-trial result " + configLiteral(data).
    mLogSummary(row).
    IF HOMECONNECTION:ISCONNECTED {
        LOCAL dest IS diagnosticArchiveOpen("dunapass").
        diagnosticArchiveLine(dest,row).
        diagnosticArchiveClose(dest,"DUNA PASS").
    }
}

LOCAL FUNCTION _dunaTrialStow {
    LOCAL folded IS LIST().
    FOR spec IN LIST(LIST("ModuleDeployableSolarPanel","Solar Panel"),LIST("ModuleDeployableAntenna","Antenna")) {
        FOR part_ IN SHIP:PARTS {
            IF part_:HASMODULE(spec[0]) {
                LOCAL mod_ IS part_:GETMODULE(spec[0]).
                IF mod_:HASEVENT("Retract "+spec[1]) {
                    mod_:DOEVENT("Retract "+spec[1]).
                    folded:ADD(LIST(mod_,"Extend "+spec[1])).
                }
            }
        }
    }
    RETURN folded.
}

LOCAL FUNCTION _dunaTrialPass {
    PARAMETER record.
    LOCAL top IS record["top"].
    LOCAL entryUt IS arrivalPatchRadiusUt(SHIP:ORBIT,top,TIME:SECONDS).
    IF entryUt <= TIME:SECONDS { RETURN FALSE. }
    IF entryUt > TIME:SECONDS+180 { scienceEntryWait(entryUt-180,"Duna pass"). }
    IF NOT _dunaTrialOrbit(record) OR SHIP:ALTITUDE <= top OR SHIP:VERTICALSPEED >= 0
            OR ABS(TIME:SECONDS+ETA:PERIAPSIS-record["passUt"]) > 5 { RETURN FALSE. }
    LOCAL folded IS _dunaTrialStow().
    SAS OFF.
    LOCK STEERING TO SHIP:SRFRETROGRADE.
    LOCAL data IS record:COPY.
    LOCAL low IS top.
    LOCAL peak IS 0.
    LOCAL peakError IS 0.
    LOCAL entered IS FALSE.
    LOCAL exited IS FALSE.
    LOCAL tick IS 0.
    UNTIL ABORT OR SHIP <> KUNIVERSE:ACTIVEVESSEL OR HASNODE OR SHIP:BODY:NAME <> "Duna"
            OR TIME:SECONDS > record["passUt"]+900 OR SHIP:THRUST > 0.001
            OR STAGE:NUMBER <> record["stage"] OR SHIP:CONTROL:PILOTMAINTHROTTLE > 0 {
        IF WARP > 0 { SET WARP TO 0. }
        IF SHIP:ALTITUDE <= top {
            IF NOT entered {
                SET entered TO TRUE.
                SET data["entryV"] TO SHIP:VELOCITY:ORBIT:MAG.
                SET data["entryAlt"] TO SHIP:ALTITUDE.
                SET data["entryAp"] TO SHIP:APOAPSIS.
                SET data["entryMass"] TO SHIP:MASS.
            }
            SET low TO MIN(low,SHIP:ALTITUDE).
            SET peak TO MAX(peak,SHIP:Q).
            SET peakError TO MAX(peakError,VANG(SHIP:FACING:FOREVECTOR,SHIP:SRFRETROGRADE:FOREVECTOR)).
            IF TIME:SECONDS >= tick {
                SET tick TO TIME:SECONDS+10.
                KUNIVERSE:DEBUGLOG("DUNA PASS "+SHIP:NAME+" ut="+TIME:SECONDS+" asl="+SHIP:ALTITUDE
                    +" air="+SHIP:AIRSPEED+" qAtm="+SHIP:Q+" ap="+SHIP:APOAPSIS+" ec="+shipPowerFraction()).
            }
        } ELSE IF SHIP:VERTICALSPEED > 0 {
            SET exited TO entered. BREAK.
        }
        WAIT 0.2.
    }
    UNLOCK STEERING.
    IF SHIP = KUNIVERSE:ACTIVEVESSEL AND NOT ABORT {
        SAS ON.
        IF SHIP:ALTITUDE > top {
            FOR pair IN folded {
                IF pair[0]:HASEVENT(pair[1]) { pair[0]:DOEVENT(pair[1]). }
            }
        }
    }
    SET data["exited"] TO exited. SET data["minAlt"] TO low. SET data["peakQAtm"] TO peak.
    SET data["peakQPa"] TO peak*101325.
    SET data["peakRetroError"] TO peakError. SET data["exitAltitude"] TO SHIP:ALTITUDE.
    SET data["exitV"] TO SHIP:VELOCITY:ORBIT:MAG. SET data["exitAp"] TO SHIP:APOAPSIS.
    SET data["exitPe"] TO SHIP:PERIAPSIS. SET data["exitStageDv"] TO STAGE:DELTAV:VACUUM.
    IF exited {
        // Compare speeds at equal potential, even if the samples straddle the boundary.
        LOCAL speed2 IS data["exitV"]^2+2*SHIP:BODY:MU*(1/(SHIP:BODY:RADIUS+data["entryAlt"])
            -1/(SHIP:BODY:RADIUS+SHIP:ALTITUDE)).
        SET data["lossDv"] TO data["entryV"]-SQRT(MAX(0,speed2)).
        // Infer an equivalent impulse at Pe for comparison with the quote.
        LOCAL vp IS record["passSpeed"].
        LOCAL energyLoss2 IS data["entryV"]^2-speed2.
        LOCAL lossPe IS vp-SQRT(MAX(0,vp^2-energyLoss2)).
        SET data["lossAtPe"] TO lossPe.
        IF lossPe > 0.1 AND lossPe < vp {
            SET data["effectiveBeta"] TO record["column"]/(2*LN(vp/(vp-lossPe))).
        }
    }
    stateSet("duna_last_pass",data).
    mLogSummary("STATS duna-trial exited="+exited+" minM="+low+" peakQAtm="+peak+" ap="+SHIP:APOAPSIS).
    RETURN exited AND _dunaTrialOrbit(record).
}

// State is durable before each irreversible action. Never replay a pending
// burn or interpret a second inbound crossing as the first approved pass.
LOCAL FUNCTION _dunaTrialRun {
    PARAMETER record.
    IF phaseShouldYield OR NOT dunaTrialBound(record) OR NOT dunaTrialIdle() { RETURN FALSE. }
    IF record["step"] = "approved" {
        IF TIME:SECONDS < record["ut"] OR TIME:SECONDS-record["ut"] > 300
                OR NOT dunaTrialMatches(record,dunaTrialQuote(record["pe"])) { RETURN FALSE. }
        _dunaTrialSave(record,"inbound").
    }
    IF record["step"] = "inbound" {
        IF record["peUt"] > TIME:SECONDS+900 { scienceEntryWait(record["peUt"]-900,"Duna capture"). }
        IF NOT dunaTrialMatches(record,dunaTrialQuote(record["pe"])) { RETURN FALSE. }
        _dunaTrialSave(record,"capturing").
        IF NOT _dunaTrialBurn(record,"capture",record["ap"]) { RETURN FALSE. }
        SET record["lowerUt"] TO TIME:SECONDS+ETA:APOAPSIS.
        _dunaTrialSave(record,"bound").
    }
    IF record["step"] = "bound" {
        IF record["lowerUt"] > TIME:SECONDS+300 { scienceEntryWait(record["lowerUt"]-300,"Duna lower Pe"). }
        IF NOT _dunaTrialOrbit(record) OR NOT capturePeriapsisOk(SHIP:PERIAPSIS)
                OR ABS(SHIP:APOAPSIS-record["ap"]) > 0.02*record["ap"]
                OR ABS(TIME:SECONDS+ETA:APOAPSIS-record["lowerUt"]) > 5
                OR SHIP:STATUS <> "ORBITING" OR shipPowerFraction() < 0.5 { RETURN FALSE. }
        _dunaTrialSave(record,"lowering").
        IF NOT _dunaTrialBurn(record,"lower",record["pe"]) { RETURN FALSE. }
        SET record["passUt"] TO TIME:SECONDS+ETA:PERIAPSIS.
        _dunaTrialSave(record,"approaching").
    }
    IF record["step"] = "approaching" {
        IF NOT _dunaTrialOrbit(record) OR ABS(SHIP:PERIAPSIS-record["pe"]) > 1000
                OR ABS(TIME:SECONDS+ETA:PERIAPSIS-record["passUt"]) > 5 { RETURN FALSE. }
        IF NOT _dunaTrialPass(record) { RETURN FALSE. }
        SET record["raiseUt"] TO TIME:SECONDS+ETA:APOAPSIS.
        _dunaTrialSave(record,"exited").
    }
    IF record["step"] = "exited" {
        IF record["raiseUt"] > TIME:SECONDS+300 { scienceEntryWait(record["raiseUt"]-300,"Duna raise Pe"). }
        IF NOT _dunaTrialOrbit(record) OR ABS(TIME:SECONDS+ETA:APOAPSIS-record["raiseUt"]) > 5 { RETURN FALSE. }
        _dunaTrialSave(record,"raising").
        IF NOT _dunaTrialBurn(record,"raise",CAPTURE_PE) { RETURN FALSE. }
        _dunaTrialSave(record,"done").
    }
    IF record["step"] <> "done" OR NOT _dunaTrialOrbit(record)
            OR SHIP:STATUS <> "ORBITING" OR NOT capturePeriapsisOk(SHIP:PERIAPSIS) { RETURN FALSE. }
    LOCAL data IS stateGet("duna_last_pass",LEXICON()):COPY.
    SET data["finalPe"] TO SHIP:PERIAPSIS. SET data["finalAp"] TO SHIP:APOAPSIS.
    SET data["finalStageDv"] TO STAGE:DELTAV:VACUUM.
    SET data["usedDv"] TO record["shipDv"]-SHIP:DELTAV:VACUUM.
    SET data["trimEstimate"] TO ABS(_dunaApSpeed(SHIP:BODY,SHIP:PERIAPSIS,SHIP:APOAPSIS)
        -_dunaApSpeed(SHIP:BODY,SHIP:PERIAPSIS,TARGET_AP)).
    SET data["savingEstimate"] TO record["direct"]-data["usedDv"]-data["trimEstimate"].
    stateSet("duna_last_pass",data).
    dunaTrialReport().
    RETURN TRUE.
}

GLOBAL FUNCTION dunaTrialHandle {
    LOCAL record IS stateGet("duna_trial",LEXICON()):COPY.
    IF LIST("armed","review"):CONTAINS(record["step"]) {
        dunaPassReview("capture-soi",0).
        SET WARP TO 0.
        PRINT "Duna capture paused at 1x. RUNPATH("+CHAR(34)+"0:/cmd/dunapass.ks"+CHAR(34)+","+CHAR(34)+"review"+CHAR(34)+",40).".
        PRINT "Use cancel then reboot for normal capture. Time to Pe "+ROUND(ETA:PERIAPSIS)+"s.".
        yieldToPrompt(). RETURN.
    }
    IF NOT _dunaTrialRun(record) {
        SET WARP TO 0.
        mLogError("Duna pass held at "+record["step"]+" Pe="+SHIP:PERIAPSIS+" Ap="+SHIP:APOAPSIS
            +". Check orbit and node now. Raise Pe at Ap if still atmospheric.").
        yieldToPrompt(). RETURN.
    }
    nextPhase(xferSeq).
    IF stateGet("phase","") <> "CAPTURE" { stateRemove("duna_trial"). }
}
