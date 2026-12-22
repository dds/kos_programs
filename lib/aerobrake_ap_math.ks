// Finite, planar vacuum prediction. Real drag/pressure remain live guards.
// Numeric vectors use a frozen orbital plane; no RAW vector crosses a WAIT.
@LAZYGLOBAL OFF.

GLOBAL FUNCTION aeroApOrbit {
    PARAMETER pos.
    PARAMETER vel.
    PARAMETER mu.
    LOCAL radiusMag IS pos:MAG.
    LOCAL h2 IS VCRS(pos,vel):MAG^2.
    LOCAL energy IS vel:MAG^2/2-mu/radiusMag.
    LOCAL ecc IS SQRT(MAX(0,1+2*energy*h2/mu^2)).
    LOCAL apo IS 1e30.
    IF energy < 0 { SET apo TO -mu/energy-h2/(mu*(1+ecc)). }
    RETURN LEXICON("PE",h2/(mu*(1+ecc)),"AP",apo,"E",energy,"ECC",ecc,"H2",h2).
}

LOCAL FUNCTION _aeroPeGradient {
    PARAMETER pos.
    PARAMETER vel.
    PARAMETER mu.
    PARAMETER info.
    LOCAL rp IS info["PE"].
    RETURN rp^3/(mu*rp-info["H2"])*(vel-(pos:MAG/rp)^2*VXCL(pos,vel)).
}

// Project the energy-reducing direction onto the constant-periapsis plane.
// A small gradient component corrects Pe drift toward the entry target.
GLOBAL FUNCTION aeroApDirection {
    PARAMETER pos.
    PARAMETER vel.
    PARAMETER mu.
    PARAMETER targetRadius.
    PARAMETER acceleration.
    LOCAL orbitInfo IS aeroApOrbit(pos,vel,mu).
    LOCAL transverse IS VXCL(pos,vel).
    LOCAL rp IS orbitInfo["PE"].
    IF ABS(mu*rp-orbitInfo["H2"]) < 1 OR transverse:MAG < 1 { RETURN -vel:NORMALIZED. }
    LOCAL gradient IS _aeroPeGradient(pos,vel,mu,orbitInfo).
    IF gradient:MAG < 0.05 { RETURN -transverse:NORMALIZED. }
    LOCAL normal IS gradient:NORMALIZED.
    LOCAL along IS -vel+normal*VDOT(vel,normal).
    IF along:MAG < 0.01*vel:MAG { RETURN V(0,0,0). }
    // Pe is insensitive to thrust at Pe itself. Do not demand a large
    // radial correction there just to remove a few metres of conic drift.
    LOCAL peError IS targetRadius-rp.
    SET peError TO MAX(0,peError-100)+MIN(0,peError+100).
    LOCAL correction IS MAX(-0.25,MIN(0.25,
        peError/(30*MAX(0.01,acceleration)*gradient:MAG))).
    RETURN along:NORMALIZED*SQRT(1-correction^2)+normal*correction.
}

// Reserve time for steering, physical cutoff verification and release.
// Estimate the last turn at 3 deg/s, with six seconds for handoff.
// Use at least 500 m of clearance even at low vertical speed.
GLOBAL FUNCTION aeroCapsuleClearance {
    PARAMETER down.
    PARAMETER angle.
    LOCAL secondsLeft IS 6+angle/3.
    RETURN MAX(500,MAX(0,down)*secondsLeft+5*secondsLeft^2).
}

// Return a thrust vector whose magnitude is the permitted throttle.
// Follow the Pe-preserving direction until the final turn to retrograde.
// The live controller uses surface velocity. The planar forecast uses
// orbital velocity with a conservative margin for body rotation.
GLOBAL FUNCTION aeroCapsuleThrust {
    PARAMETER pos.
    PARAMETER vel.
    PARAMETER mu.
    PARAMETER direction.
    PARAMETER retro.
    PARAMETER interfaceRadius.
    PARAMETER lowRadius.
    PARAMETER acceleration.
    IF direction:MAG < 0.5 { RETURN V(0,0,0). }
    LOCAL down IS MAX(1,-VDOT(pos,vel)/pos:MAG).
    LOCAL turn IS VANG(direction,retro).
    LOCAL lead IS (pos:MAG-interfaceRadius)/down.
    IF lead >= 2+turn/3 { RETURN direction. }
    LOCAL blend IS MAX(0,(lead-2)*3/MAX(0.01,turn)).
    LOCAL aim IS (direction*blend+retro*(1-blend)):NORMALIZED.
    // Limit the rate at which turning consumes the remaining Pe margin.
    // Use the same osculating Pe derivative as aeroApDirection.
    LOCAL info IS aeroApOrbit(pos,vel,mu).
    LOCAL rp IS info["PE"].
    LOCAL denom IS mu*rp-info["H2"].
    IF ABS(denom) < 1 { RETURN V(0,0,0). }
    LOCAL gradient IS _aeroPeGradient(pos,vel,mu,info).
    LOCAL loss IS -VDOT(gradient,aim)*acceleration.
    IF loss <= 0 { RETURN aim. }
    RETURN aim*MAX(0,MIN(1,(rp-lowRadius-120)/(5*loss))).
}

// Positive time from Pe to an outbound radius; inbound is its negative.
LOCAL FUNCTION _aeroApConicTime {
    PARAMETER ecc.
    PARAMETER p.
    PARAMETER mu.
    PARAMETER cosine.
    PARAMETER sine.
    RETURN conicTimeFromPe(ecc,p,mu,cosine,sine).
}

GLOBAL FUNCTION aerobrakeApEntryEta {
    PARAMETER atmHeight.
    IF SHIP:ALTITUDE <= atmHeight { RETURN 0. }
    LOCAL pos IS SHIP:POSITION-SHIP:BODY:POSITION.
    LOCAL vel IS SHIP:VELOCITY:ORBIT.
    LOCAL mu IS SHIP:BODY:MU.
    LOCAL info IS aeroApOrbit(pos,vel,mu).
    IF info["PE"] >= SHIP:BODY:RADIUS+atmHeight OR info["ECC"] < 0.000001 { RETURN -1. }
    IF info["E"] >= 0 AND VDOT(pos,vel) >= 0 { RETURN -1. }
    LOCAL p IS info["H2"]/mu.
    LOCAL cosine IS MAX(-1,MIN(1,(p/(SHIP:BODY:RADIUS+atmHeight)-1)/info["ECC"])).
    LOCAL beforePe IS _aeroApConicTime(info["ECC"],p,mu,cosine,SQRT(MAX(0,1-cosine^2))).
    RETURN MAX(0,ETA:PERIAPSIS-beforePe).
}

// Reference before the optional energy burn. GEOPOSITIONOF sees current
// axes. Rotate to crossing UT and differentiate the rotating ground track.
GLOBAL FUNCTION capsuleEntryReference {
    PARAMETER dt.
    LOCAL world IS SHIP:BODY.
    LOCAL invalid IS LEXICON("ok",FALSE).
    IF world:NAME <> "Kerbin" OR SHIP:ORBIT:HASNEXTPATCH
            OR NOT CAREER():CANMAKENODES OR world:ROTATIONPERIOD <= 0 {
        RETURN invalid.
    }
    LOCAL h IS world:ATM:HEIGHT.
    IF NOT (dt > 5 AND dt < 1e9) { RETURN invalid. }
    LOCAL ut IS TIME:SECONDS+dt.
    LOCAL point IS POSITIONAT(SHIP,ut).
    LOCAL here IS world:GEOPOSITIONOF(point).
    LOCAL before IS POSITIONAT(SHIP,ut-0.5).
    LOCAL after IS POSITIONAT(SHIP,ut+0.5).
    LOCAL g0 IS world:GEOPOSITIONOF(before).
    LOCAL g1 IS world:GEOPOSITIONOF(after).
    LOCAL rate IS 360/world:ROTATIONPERIOD.
    LOCAL scale IS (world:RADIUS+h)*CONSTANT:PI/180.
    LOCAL dl IS g1:LNG-g0:LNG-rate.
    LOCAL eastSpeed IS scale*COS(here:LAT)*ARCTAN2(SIN(dl),COS(dl)).
    LOCAL northSpeed IS scale*(g1:LAT-g0:LAT).
    LOCAL vs IS world:ALTITUDEOF(after)-world:ALTITUDEOF(before).
    IF NOT (ABS(world:ALTITUDEOF(point)-h) < 200 AND ABS(here:LAT) < 89.5 AND vs < 0
            AND northSpeed^2+eastSpeed^2 > 1) { RETURN invalid. }
    LOCAL lon IS here:LNG-rate*(ut-TIME:SECONDS).
    RETURN LEXICON("ok",TRUE,"ut",ut,"lat",here:LAT,"lng",ARCTAN2(SIN(lon),COS(lon)),
        "course",ARCTAN2(eastSpeed,northSpeed),"hs",SQRT(northSpeed^2+eastSpeed^2),"vs",vs).
}

GLOBAL FUNCTION aeroApPredict {
    PARAMETER ctx.
    PARAMETER delay.
    PARAMETER stepSec IS 2.
    LOCAL pos IS ctx["POS"].
    LOCAL vel IS ctx["VEL"].
    LOCAL elapsed IS 0.
    // RK2 coast to ignition, then variable-mass RK2 powered guidance.
    UNTIL elapsed >= delay OR ABORT {
        LOCAL dt IS MIN(5,delay-elapsed).
        LOCAL acc1 IS -ctx["MU"]*pos/pos:MAG^3.
        LOCAL midpoint IS pos+vel*dt/2.
        SET pos TO pos+(vel+acc1*dt/2)*dt.
        SET vel TO vel-ctx["MU"]*midpoint/midpoint:MAG^3*dt.
        SET elapsed TO elapsed+dt.
    }
    LOCAL burnTime IS 0.
    // Only full-throttle-equivalent seconds consume mass during taper.
    LOCAL fullSeconds IS 0.
    LOCAL capsule IS ctx["RELEASE_RADIUS"] > 0.
    LOCAL duration IS ctx["VE"]/ctx["ACC"]*(1-CONSTANT:E^(-ctx["BUDGET"]/ctx["VE"])).
    LOCAL info IS aeroApOrbit(pos,vel,ctx["MU"]).
    LOCAL reason IS "available-fuel".
    UNTIL fullSeconds >= duration OR ABORT {
        IF capsule AND burnTime >= 600 { SET reason TO "prediction-time-limit". BREAK. }
        IF info["PE"] < ctx["LOW"]+100 OR info["PE"] > ctx["HIGH"]-100 {
            SET reason TO "periapsis-corridor". BREAK.
        }
        IF info["AP"] <= ctx["TARGET_AP"] { SET reason TO "apoapsis-target". BREAK. }
        LOCAL acc IS ctx["ACC"]/(1-ctx["ACC"]*fullSeconds/ctx["VE"]).
        LOCAL direction IS aeroApDirection(pos,vel,ctx["MU"],ctx["TARGET_PE"],acc).
        IF direction:MAG < 0.5 OR VDOT(direction,vel) >= -0.01*vel:MAG {
            SET reason TO "no-useful-direction". BREAK.
        }
        LOCAL fraction IS 1.
        IF capsule {
            LOCAL request IS aeroCapsuleThrust(pos,vel,ctx["MU"],direction,-vel:NORMALIZED,
                ctx["ATMO"],ctx["LOW"],acc).
            SET fraction TO request:MAG.
            IF fraction < 0.01 { SET reason TO "capsule-pe-margin". BREAK. }
            SET direction TO request:NORMALIZED.
            IF pos:MAG-ctx["RELEASE_RADIUS"] <= aeroCapsuleClearance(-VDOT(pos,vel)/pos:MAG,VANG(direction,-vel)) {
                SET reason TO "capsule-cutoff". BREAK.
            }
        }
        IF pos:MAG <= ctx["ATMO"] AND VANG(direction,-vel) > ctx["ANGLE"] {
            SET reason TO "entry-attitude-window". BREAK.
        }
        LOCAL energyLeft IS info["E"]+ctx["MU"]/(ctx["TARGET_PE"]+ctx["TARGET_AP"]).
        IF energyLeft <= 1 { SET reason TO "apoapsis-target". BREAK. }
        LOCAL dt IS MIN(stepSec,(duration-fullSeconds)/fraction).
        IF capsule AND pos:MAG < ctx["ATMO"]+20000 { SET dt TO MIN(dt,0.5). }
        SET acc TO acc*fraction.
        SET dt TO MIN(dt,0.8*energyLeft/(acc*MAX(1,-VDOT(direction,vel)))).
        IF dt < 0.001 { SET reason TO "apoapsis-target". BREAK. }
        LOCAL acc1 IS acc*direction-ctx["MU"]*pos/pos:MAG^3.
        LOCAL midpoint IS pos+vel*dt/2.
        LOCAL midvel IS vel+acc1*dt/2.
        LOCAL midacc IS ctx["ACC"]/(1-ctx["ACC"]*(fullSeconds+fraction*dt/2)/ctx["VE"]).
        LOCAL middir IS aeroApDirection(midpoint,midvel,ctx["MU"],ctx["TARGET_PE"],midacc).
        IF middir:MAG < 0.5 { SET reason TO "no-useful-direction". BREAK. }
        IF capsule {
            LOCAL midRequest IS aeroCapsuleThrust(midpoint,midvel,ctx["MU"],middir,-midvel:NORMALIZED,
                ctx["ATMO"],ctx["LOW"],midacc).
            IF midRequest:MAG < 0.01 { SET reason TO "capsule-pe-margin". BREAK. }
            SET middir TO midRequest:NORMALIZED.
            SET fraction TO MIN(fraction,midRequest:MAG).
            SET midacc TO midacc*fraction.
        }
        LOCAL nextPos IS pos+midvel*dt.
        LOCAL nextVel IS vel+(midacc*middir-ctx["MU"]*midpoint/midpoint:MAG^3)*dt.
        LOCAL projected IS aeroApOrbit(nextPos,nextVel,ctx["MU"]).
        IF capsule AND (projected["PE"] < ctx["LOW"]+100 OR projected["PE"] > ctx["HIGH"]-100) {
            SET reason TO "capsule-pe-margin". BREAK.
        }
        SET info TO projected.
        SET pos TO nextPos.
        SET vel TO nextVel.
        SET fullSeconds TO fullSeconds+dt*fraction.
        SET burnTime TO burnTime+dt.
    }
    LOCAL applied IS -ctx["VE"]*LN(1-ctx["ACC"]*fullSeconds/ctx["VE"]).
    LOCAL valid IS NOT ABORT AND applied > 0.1
        AND info["PE"] >= ctx["LOW"]+100 AND info["PE"] <= ctx["HIGH"]-100
        AND info["E"] < ctx["ENERGY"].
    RETURN LEXICON("OK",valid,"REASON",reason,"DV",applied,"DURATION",burnTime,
        "DELAY",delay,"PE",info["PE"],"AP",info["AP"],"ENERGY",info["E"]).
}
