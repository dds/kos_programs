// Diagnostic preview: bounded local vector search. No candidate execution.
// Probe(ctx, offsets, budget) returns numeric progress and an admissible cost.
// No nodes, bodies, mission state, engine controls or departure-date search here.
@LAZYGLOBAL OFF.

GLOBAL FUNCTION assistSearchLimits {
    RETURN LEXICON("CHANGE_DV",20,"TRIALS",64,"POSITIONS",1536,
        "GAME_SECONDS",20,"WALL_SECONDS",30,"STOP_UT",0,"RESERVE_DV",100,
        "MIN_GAIN",25,"SCIENCE_EXTRA_DV",0,"MIN_BURN_DV",0.3).
}

GLOBAL FUNCTION assistSearchBudget {
    PARAMETER limits.
    RETURN LEXICON("PROBES",0,"POSITIONS",0,"STOP","","TIERS",LIST(0,0,0,0,0),
        "GAME_END",MIN(TIME:SECONDS+limits["GAME_SECONDS"],limits["STOP_UT"]),
        "WALL_END",KUNIVERSE:REALTIME+limits["WALL_SECONDS"]).
}

GLOBAL FUNCTION assistSearchTimeLeft {
    PARAMETER budget.
    PARAMETER reserve IS 0.
    IF TIME:SECONDS+reserve >= budget["GAME_END"] { SET budget["STOP"] TO "game-deadline". RETURN FALSE. }
    IF KUNIVERSE:REALTIME+reserve >= budget["WALL_END"] { SET budget["STOP"] TO "wall-deadline". RETURN FALSE. }
    RETURN TRUE.
}

GLOBAL FUNCTION assistSearchMagnitude {
    PARAMETER axes.
    RETURN SQRT(axes[0]^2+axes[1]^2+axes[2]^2).
}

LOCAL FUNCTION _assistSearchBetter {
    PARAMETER sample.
    PARAMETER other.
    IF sample["TIER"] <> other["TIER"] { RETURN sample["TIER"] > other["TIER"]. }
    RETURN sample["LOSS"] < other["LOSS"].
}

LOCAL FUNCTION _assistSearchKeep {
    PARAMETER beam.
    PARAMETER sample.
    IF sample["TIER"] < 0 { RETURN. }
    FOR old IN beam {
        IF ABS(old["OFFSETS"][0]-sample["OFFSETS"][0]) < 0.00001
                AND ABS(old["OFFSETS"][1]-sample["OFFSETS"][1]) < 0.00001
                AND ABS(old["OFFSETS"][2]-sample["OFFSETS"][2]) < 0.00001 { RETURN. }
    }
    IF beam:LENGTH < 3 { beam:ADD(sample). RETURN. }
    LOCAL worst IS 0.
    LOCAL index IS 1.
    UNTIL index >= beam:LENGTH {
        IF _assistSearchBetter(beam[worst],beam[index]) { SET worst TO index. }
        SET index TO index+1.
    }
    IF _assistSearchBetter(sample,beam[worst]) { SET beam[worst] TO sample. }
}

LOCAL FUNCTION _assistSearchOrder {
    PARAMETER beam.
    LOCAL ordered IS beam:COPY.
    LOCAL index IS 0.
    UNTIL index >= ordered:LENGTH {
        LOCAL other IS index+1.
        UNTIL other >= ordered:LENGTH {
            IF _assistSearchBetter(ordered[other],ordered[index]) {
                LOCAL saved IS ordered[index]. SET ordered[index] TO ordered[other]. SET ordered[other] TO saved.
            }
            SET other TO other+1.
        }
        SET index TO index+1.
    }
    RETURN ordered.
}

LOCAL FUNCTION _assistSearchProbe {
    PARAMETER ctx.
    PARAMETER probe.
    PARAMETER offsets.
    PARAMETER limits.
    PARAMETER budget.
    SET budget["PROBES"] TO budget["PROBES"]+1.
    LOCAL sample IS probe:CALL(ctx,offsets,budget).
    SET sample["OFFSETS"] TO offsets:COPY.
    IF NOT (sample["TIER"] >= -1 AND sample["TIER"] <= 3 AND sample["TIER"] = FLOOR(sample["TIER"])
            AND sample["LOSS"] >= 0 AND sample["LOSS"] < 1e30) {
        SET sample["TIER"] TO -1. SET sample["ELIGIBLE"] TO FALSE.
    }
    IF sample["ELIGIBLE"] {
        IF NOT (sample["COST"] >= 0 AND sample["COST"] < 1e30) { SET sample["ELIGIBLE"] TO FALSE. }
    }
    LOCAL tier IS sample["TIER"]+1.
    SET budget["TIERS"][tier] TO budget["TIERS"][tier]+1.
    RETURN sample.
}

// Jointly fit terminal Pe, inclination and flyby clearance when independent.
// For lower rank geometry select the pair with the lowest residual.
// Each probe has its own nearest epoch, so the moon moves during retargeting.
LOCAL FUNCTION _assistSearchFit {
    PARAMETER base.
    PARAMETER samples.
    PARAMETER stepDv.
    PARAMETER cap.
    PARAMETER fraction.
    PARAMETER shift IS 0.
    LOCAL best IS LIST().
    LOCAL loss IS 1e30.
    LOCAL error IS base["ERROR"].
    LOCAL desiredDelta IS -error.
    IF shift <> 0 { SET desiredDelta TO desiredDelta+V(shift,0,0). }
    IF base["TIER"] = 0 AND error:MAG > 0 {
        // Aim inside the SOI, clear of a centre strike. Try both sides.
        SET desiredDelta TO error:NORMALIZED*fraction-error.
    }
    IF base["TIER"] = 2 {
        LOCAL cols IS LIST().
        FOR trial IN samples {
            IF trial["TIER"] = 2 AND trial:HASKEY("ERROR") { cols:ADD(trial["ERROR"]-error). }
        }
        IF cols:LENGTH = 3 {
            LOCAL fit IS flybyResponse(cols,desiredDelta).
            IF fit:LENGTH = 3 {
                LOCAL offsets IS base["OFFSETS"]:COPY.
                FOR i IN LIST(0,1,2) { SET offsets[i] TO offsets[i]+fit[i]*stepDv. }
                LOCAL shrink IS cap/MAX(cap,assistSearchMagnitude(offsets)).
                RETURN LIST(offsets[0]*shrink,offsets[1]*shrink,offsets[2]*shrink).
            }
        }
    }
    FOR pair IN LIST(LIST(0,1),LIST(0,2),LIST(1,2)) {
        LOCAL i IS pair[0]. LOCAL j IS pair[1].
        IF samples[i]:HASKEY("ERROR") AND samples[j]:HASKEY("ERROR")
                AND samples[i]["TIER"] = base["TIER"] AND samples[j]["TIER"] = base["TIER"] {
            LOCAL a IS (samples[i]["ERROR"]-error)/stepDv.
            LOCAL b IS (samples[j]["ERROR"]-error)/stepDv.
            LOCAL aa IS VDOT(a,a). LOCAL ab IS VDOT(a,b). LOCAL bb IS VDOT(b,b).
            LOCAL det IS aa*bb-ab^2.
            IF aa+bb > 1e-14 {
                // Rank one is common for a Pe-only goal.
                LOCAL x IS VDOT(a,desiredDelta)/(aa+bb).
                LOCAL y IS VDOT(b,desiredDelta)/(aa+bb).
                IF det > 1e-8*aa*bb {
                    SET x TO (bb*VDOT(a,desiredDelta)-ab*VDOT(b,desiredDelta))/det.
                    SET y TO (aa*VDOT(b,desiredDelta)-ab*VDOT(a,desiredDelta))/det.
                }
                LOCAL residual IS (a*x+b*y-desiredDelta):MAG+0.00001*SQRT(x^2+y^2).
                IF residual < loss {
                    LOCAL offsets IS base["OFFSETS"]:COPY.
                    SET offsets[i] TO offsets[i]+x. SET offsets[j] TO offsets[j]+y.
                    LOCAL shrink IS cap/MAX(cap,assistSearchMagnitude(offsets)).
                    SET best TO LIST(offsets[0]*shrink,offsets[1]*shrink,offsets[2]*shrink).
                    SET loss TO residual.
                }
            }
        }
    }
    RETURN best.
}

// Reserve two probes for validation and leave the original time caps intact. A fit is only
// a seed. All route, timing, cost and restoration checks still apply.
LOCAL FUNCTION _assistSearchGuide {
    PARAMETER ctx.
    PARAMETER probe.
    PARAMETER limits.
    PARAMETER budget.
    PARAMETER beam.
    PARAMETER best.
    FOR iteration IN LIST(0,1,2,3,4,5,6,7) {
        IF beam:LENGTH = 0 OR budget["PROBES"]+5 > limits["TRIALS"]-2
                OR budget["POSITIONS"]+120 > limits["POSITIONS"] OR ctx["CANCELLED"] { BREAK. }
        LOCAL base IS _assistSearchOrder(beam)[0].
        IF NOT base:HASKEY("ERROR") { BREAK. }
        LOCAL stepDv IS 0.001.
        IF base:HASKEY("STEP") { SET stepDv TO base["STEP"]. }
        LOCAL samples IS LIST().
        FOR axis IN LIST(0,1,2) {
            IF NOT assistSearchTimeLeft(budget,1) OR ctx["CANCELLED"] { RETURN best. }
            LOCAL offsets IS base["OFFSETS"]:COPY.
            SET offsets[axis] TO offsets[axis]+stepDv.
            IF assistSearchMagnitude(offsets) > limits["CHANGE_DV"] { RETURN best. }
            LOCAL sample IS _assistSearchProbe(ctx,probe,offsets,limits,budget).
            samples:ADD(sample). _assistSearchKeep(beam,sample).
            IF sample["ELIGIBLE"] { SET sample["OK"] TO TRUE. RETURN sample. }
        }
        // Reuse the measured post-flyby Pe/plane derivatives for one
        // atmospheric comparison. It cannot displace a vacuum beam member.
        IF base["TIER"] = 2 AND limits:HASKEY("PASS_ROUTE") AND NOT ctx:HASKEY("PASS_SAMPLE")
                AND NOT budget:HASKEY("PASS_PROBED") AND assistSearchTimeLeft(budget,2)
                AND NOT ctx["CANCELLED"] AND limits["PASS_ROUTE"]:LENGTH = 2 {
            LOCAL goal IS ctx["GOAL"].
            LOCAL entry IS limits["PASS_ROUTE"][1].
            LOCAL shift IS (entry["MIN_PE"]+entry["MAX_PE"]-goal["MIN_PE"]-goal["MAX_PE"])
                / (2*MAX(1000,goal["MAX_PE"]-goal["MIN_PE"])).
            LOCAL trial IS _assistSearchFit(base,samples,stepDv,limits["CHANGE_DV"],0,shift).
            IF trial:LENGTH > 0 AND assistSearchMagnitude(trial) <= limits["CHANGE_DV"] {
                SET budget["PASS_PROBED"] TO TRUE.
                _assistSearchProbe(ctx,probe,trial,limits,budget).
            }
        }
        FOR fraction IN LIST(0.45,-0.45) {
            LOCAL full IS _assistSearchFit(base,samples,stepDv,limits["CHANGE_DV"],fraction).
            IF full:LENGTH = 0 { BREAK. }
            // At a grazing encounter a full Newton step can lose the moon.
            // Backtrack inside this same budget before abandoning the seed.
            FOR weight IN LIST(1,0.5,0.25,0.125) {
                IF budget["PROBES"] >= limits["TRIALS"]-2 OR NOT assistSearchTimeLeft(budget,1)
                        OR ctx["CANCELLED"] OR budget["POSITIONS"]+24 > limits["POSITIONS"] { RETURN best. }
                LOCAL offsets IS base["OFFSETS"]:COPY.
                FOR i IN LIST(0,1,2) { SET offsets[i] TO offsets[i]+weight*(full[i]-offsets[i]). }
                // A normalized full step can round just above the cap.
                // Skip that probe and let the next smaller weight try.
                IF assistSearchMagnitude(offsets) <= limits["CHANGE_DV"] {
                    LOCAL sample IS _assistSearchProbe(ctx,probe,offsets,limits,budget).
                    SET budget["GUIDED"] TO budget["GUIDED"]+1.
                    _assistSearchKeep(beam,sample).
                    IF sample["ELIGIBLE"] { SET sample["OK"] TO TRUE. RETURN sample. }
                    IF base["TIER"] = 0 OR _assistSearchBetter(sample,base) { BREAK. }
                }
            }
            IF base["TIER"] <> 0 { BREAK. }
        }
        IF NOT _assistSearchBetter(_assistSearchOrder(beam)[0],base) { BREAK. }
    }
    RETURN best.
}

// Three small basins avoid retaining a full candidate grid. Coarse probes
// include diagonal directions; local refinement changes only PRN components.
GLOBAL FUNCTION assistSearchVectors {
    PARAMETER ctx.
    PARAMETER probe.
    PARAMETER limits.
    PARAMETER budget.
    LOCAL best IS LEXICON("OK",FALSE,"REASON","no-admissible-assist").
    LOCAL beam IS LIST().
    LOCAL directions IS LIST(LIST(1,0,0),LIST(0,1,0),LIST(0,0,1),
        LIST(1,1,1),LIST(1,1,-1),LIST(1,-1,1),LIST(-1,1,1)).
    // The unmodified maneuver participates too: an existing natural assist
    // does not need an artificial steering burn to become a candidate.
    LOCAL zero IS _assistSearchProbe(ctx,probe,LIST(0,0,0),limits,budget).
    _assistSearchKeep(beam,zero).
    IF zero["ELIGIBLE"] { SET best TO zero. SET best["OK"] TO TRUE. }
    SET budget["GUIDED"] TO 0.
    // Seek a moon on either side of its parent's vacuum flyby.
    LOCAL guide IS (ctx["PHASE"] = "REFINE_BPLANE" OR ctx["PHASE"] = "CAPTURE") AND ctx["BODIES"]:LENGTH >= 2
            AND ((ctx["SEEK"] = 0 AND ctx["BODIES"][0]:HASBODY
                AND ctx["BODIES"][0]:BODY = ctx["BODIES"][ctx["BODIES"]:LENGTH-1])
            OR (ctx["BODIES"]:LENGTH = 2 AND ctx["BODIES"][1]:HASBODY
                AND ctx["BODIES"][1]:BODY = ctx["BODIES"][0])).
    IF guide AND NOT best["OK"] {
        SET best TO _assistSearchGuide(ctx,probe,limits,budget,beam,best).
    }
    LOCAL prior IS 0.
    IF beam:LENGTH > 0 { SET prior TO _assistSearchOrder(beam)[0]. }
    FOR fraction IN LIST(0.25,1) {
        IF guide AND best["OK"] { BREAK. }
        FOR direction IN directions {
            FOR sign IN LIST(-1,1) {
                IF budget["PROBES"] >= limits["TRIALS"]-2 OR NOT assistSearchTimeLeft(budget,1) OR ctx["CANCELLED"] { BREAK. }
                LOCAL scale IS sign*fraction*limits["CHANGE_DV"]/assistSearchMagnitude(direction).
                LOCAL offsets IS LIST(scale*direction[0],scale*direction[1],scale*direction[2]).
                LOCAL sample IS _assistSearchProbe(ctx,probe,offsets,limits,budget).
                _assistSearchKeep(beam,sample).
                IF sample["ELIGIBLE"] {
                    IF NOT best["OK"] OR sample["COST"] < best["COST"] { SET best TO sample. SET best["OK"] TO TRUE. }
                }
            }
        }
    }
    LOCAL stepDv IS limits["CHANGE_DV"]/4.
    IF guide AND NOT best["OK"] AND beam:LENGTH > 0 {
        LOCAL top IS _assistSearchOrder(beam)[0].
        IF prior = 0 OR _assistSearchBetter(top,prior) {
            SET best TO _assistSearchGuide(ctx,probe,limits,budget,beam,best).
        }
        IF top["TIER"] = 2 { SET stepDv TO MIN(stepDv,0.05). }
    }
    UNTIL (guide AND best["OK"]) OR stepDv < 0.02 OR beam:LENGTH = 0 OR budget["PROBES"] >= limits["TRIALS"]-2
            OR NOT assistSearchTimeLeft(budget,1) OR ctx["CANCELLED"] {
        LOCAL improved IS FALSE.
        LOCAL starts IS _assistSearchOrder(beam).
        FOR seed IN starts {
            FOR axis IN LIST(0,1,2) {
                FOR sign IN LIST(-1,1) {
                    IF budget["PROBES"] >= limits["TRIALS"]-2 OR NOT assistSearchTimeLeft(budget,1) OR ctx["CANCELLED"] { BREAK. }
                    LOCAL offsets IS seed["OFFSETS"]:COPY.
                    SET offsets[axis] TO offsets[axis]+sign*stepDv.
                    IF assistSearchMagnitude(offsets) <= limits["CHANGE_DV"] {
                        LOCAL sample IS _assistSearchProbe(ctx,probe,offsets,limits,budget).
                        IF _assistSearchBetter(sample,starts[0]) { SET improved TO TRUE. }
                        _assistSearchKeep(beam,sample).
                        IF sample["ELIGIBLE"] {
                            IF NOT best["OK"] OR sample["COST"] < best["COST"] { SET best TO sample. SET best["OK"] TO TRUE. }
                        }
                    }
                }
            }
            IF improved { BREAK. }
        }
        IF NOT improved { SET stepDv TO stepDv/2. }
    }
    // Re-probe a useful result; a cached encounter/goal score is not enough.
    IF best["OK"] AND NOT ctx["CANCELLED"] AND assistSearchTimeLeft(budget) AND budget["PROBES"] < limits["TRIALS"] {
        SET best TO _assistSearchProbe(ctx,probe,best["OFFSETS"],limits,budget).
        SET best["OK"] TO best["ELIGIBLE"].
    } ELSE { SET best["OK"] TO FALSE. }
    SET best["GUIDED"] TO budget["GUIDED"].
    IF zero:HASKEY("NEAR_UT") {
        SET best["NEAR_UT"] TO zero["NEAR_UT"]. SET best["INITIAL_SOI"] TO zero["LOSS"].
    }
    SET best["TRIALS"] TO budget["PROBES"].
    SET best["POSITIONS"] TO budget["POSITIONS"].
    SET best["STOP"] TO budget["STOP"].
    SET best["TIERS"] TO budget["TIERS"]:COPY.
    SET best["BEST_TIER"] TO -1.
    IF beam:LENGTH > 0 {
        LOCAL ranked IS _assistSearchOrder(beam).
        SET best["BEST_TIER"] TO ranked[0]["TIER"].
        IF ranked[0]:HASKEY("DETAIL") { SET best["DETAIL"] TO ranked[0]["DETAIL"]. }
        SET best["BEST_LOSS"] TO ranked[0]["LOSS"].
        SET best["BEST_OFFSETS"] TO ranked[0]["OFFSETS"]:COPY.
    }
    RETURN best.
}
