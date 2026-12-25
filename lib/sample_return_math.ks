// Shared estimates only. No node, throttle or separator authority.
@LAZYGLOBAL OFF.
GLOBAL SAMPLE_RETURN_RESERVE IS 60.

GLOBAL FUNCTION _solarIdle {
    RETURN sampleIdle() AND SHIP:BODY = SUN AND SHIP:ORBIT:ECCENTRICITY < 1
        AND SHIP:PERIAPSIS > 0 AND NOT phaseShouldYield.
}

GLOBAL FUNCTION solarCaptureCost {
    PARAMETER home, peAlt, apAlt, excessSquared.
    LOCAL rp IS home:RADIUS+peAlt.
    LOCAL ra IS home:RADIUS+apAlt.
    RETURN SQRT(excessSquared+2*home:MU/rp)-SQRT(home:MU*(2/rp-2/(rp+ra))).
}

GLOBAL FUNCTION solarTransferLeg {
    PARAMETER start, finish, duration, centralMu IS 0.
    IF centralMu = 0 { SET centralMu TO SUN:MU. }
    IF (finish["p"]-start["p"]):MAG < 1000 { RETURN 0. }
    LOCAL flip IS VCRS(start["p"],start["v"]):Y < 0.
    LOCAL sol IS lambertSolve(start["p"],finish["p"],duration,centralMu,flip).
    RETURN LEXICON("departure",sol["v1"]-start["v"],"arrival",sol["v2"]-finish["v"]).
}

GLOBAL FUNCTION solarReturnLeg {
    PARAMETER home, depart, duration, peAlt, apAlt, offset IS 0.
    LOCAL start IS orbitalStateVectors(SHIP,depart,SUN).
    LOCAL finish IS orbitalStateVectors(home,depart+duration,SUN).
    LOCAL invalid IS LEXICON("cost",1e30).
    LOCAL leg IS solarTransferLeg(start,finish,duration).
    IF leg = 0 { RETURN invalid. }
    LOCAL incoming IS leg["arrival"].
    IF offset <> 0 {
        // Offset the solar aim point perpendicular to the asymptote, then
        // measure the *native* periapsis. A centre hit is never flight-ready.
        LOCAL side IS VCRS(incoming,finish["v"]).
        IF incoming:MAG < 1 OR side:MAG < 1 { RETURN invalid. }
        LOCAL rp IS home:RADIUS+peAlt.
        LOCAL b IS rp*SQRT(1+2*home:MU/(rp*incoming:MAG^2)).
        SET finish["p"] TO finish["p"]+side:NORMALIZED*b*offset.
        SET leg TO solarTransferLeg(start,finish,duration).
        IF leg = 0 { RETURN invalid. }
        SET incoming TO leg["arrival"].
    }
    LOCAL impulse IS leg["departure"].
    LOCAL capture IS solarCaptureCost(home,peAlt,apAlt,incoming:MAG^2).
    RETURN LEXICON("cost",impulse:MAG+capture,"dv",impulse:MAG,"capture",capture,
        "depart",depart,"duration",duration,"vector",impulse).
}

// Count fuel once for identical parallel engines. The disposable motor,
// its propellant and the experiment rack cannot fund the return leg.
GLOBAL FUNCTION samplePropulsion {
    PARAMETER attached, tag_.
    LOCAL dc IS sampleSeparator("return_decoupler").
    IF dc = 0 { RETURN 0. }
    LOCAL release IS sampleSeparator(tag_).
    LOCAL group IS dc:STAGE.
    LOCAL motors IS LIST().
    LOCAL massAfter IS SHIP:MASS.
    IF attached {
        IF release = 0 OR release:STAGE <= group {
            RETURN 0.
        }
        IF dc:PARTSTAGGED(tag_):LENGTH <> 1 { RETURN 0. }
        LOCAL counted IS 0.
        LOCAL retained IS 0.
        FOR part IN SHIP:PARTS {
            SET counted TO counted+part:MASS.
            IF part:DECOUPLEDIN < release:STAGE { SET retained TO retained+part:MASS. }
        }
        SET massAfter TO retained+MAX(0,SHIP:MASS-counted).
    } ELSE IF tag_ = "" OR SHIP:PARTSTAGGED(tag_):LENGTH <> 0 { RETURN 0. }
    FOR eng IN SHIP:ENGINES {
        IF eng:DECOUPLEDIN = group {
            IF eng:DECOUPLER:UID <> dc:UID OR eng:STAGE <= group OR NOT eng:ALLOWRESTART
                    OR eng:THROTTLELOCK OR eng:MULTIMODE OR NOT (eng:POSSIBLETHRUST > 0) OR eng:THRUSTLIMIT <= 0
                    OR (attached AND (eng:STAGE >= release:STAGE OR eng:IGNITION))
                    OR (motors:LENGTH > 0 AND eng:NAME <> motors[0]:NAME) { RETURN 0. }
            motors:ADD(eng).
        } ELSE IF NOT attached OR eng:DECOUPLEDIN < release:STAGE { RETURN 0. }
    }
    IF motors:LENGTH = 0 { RETURN 0. }
    LOCAL fuel IS _aeroStageFuelDv(motors[0],group,massAfter).
    IF NOT (fuel > 0 AND fuel < 1e6) { RETURN 0. }
    LOCAL result IS LEXICON("fuel",fuel,"engines",motors,"capsule",dc:UID).
    IF attached { SET result["release"] TO release:UID. }
    RETURN result.
}

// Reprice each step using the current trajectory. The pre-flyby pass
// has a trial node and a deadline, the post-flyby search requires idle.
GLOBAL FUNCTION solarRefineDates {
    PARAMETER home, best, firstUt, lastUt, dt, df, peAlt, apAlt, iterations, context.
    LOCAL yearSeconds IS home:ORBIT:PERIOD.
    IF best["cost"] >= 1e30 { RETURN 0. }
    LOCAL i IS 0.
    UNTIL i >= iterations {
        IF context = 0 {
            IF NOT _solarIdle() { RETURN 0. }
        } ELSE {
            IF ABORT OR WARP <> 0 OR TIME:SECONDS >= context["deadline"] OR SHIP <> context["ship"] { RETURN 0. }
            IF context["node"] = 0 {
                IF NOT sampleIdle() OR NOT HOMECONNECTION:ISCONNECTED { RETURN 0. }
            } ELSE IF NOT rendezvousOwned(context["ship"],context["node"],context["stamp"]) { RETURN 0. }
        }
        LOCAL center IS best.
        FOR dx IN LIST(-1,0,1) {
            FOR dy IN LIST(-1,0,1) {
                LOCAL depart IS center["depart"]+dx*dt.
                LOCAL duration IS center["duration"]+dy*df.
                IF (dx <> 0 OR dy <> 0) AND depart >= firstUt AND depart <= lastUt
                        AND duration >= yearSeconds/12 AND duration <= yearSeconds {
                    LOCAL trial IS solarReturnLeg(home,depart,duration,peAlt,apAlt).
                    IF trial["cost"] < best["cost"] { SET best TO trial. }
                }
            }
        }
        IF best["cost"] = center["cost"] { SET dt TO dt/2. SET df TO df/2. }
        SET i TO i+1.
    }
    RETURN best.
}
