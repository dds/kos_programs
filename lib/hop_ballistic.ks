// Long Minmus hops. Fit the free impact on the rotating surface before
// ignition. Trajectories still measures the live footprint during the burn.
@LAZYGLOBAL OFF.

GLOBAL FUNCTION hopBiasedTrack {
    PARAMETER upVec.
    PARAMETER track.
    PARAMETER biasDeg.
    IF biasDeg = 0 { RETURN track. }
    RETURN track*COS(biasDeg)+VCRS(upVec,track)*SIN(biasDeg).
}

LOCAL FUNCTION _hopAcceleration {
    PARAMETER pos.
    PARAMETER dest.
    PARAMETER launchRadius.
    PARAMETER pitchDeg.
    PARAMETER biasDeg.
    LOCAL upVec IS pos:NORMALIZED.
    LOCAL ramp IS MAX(0,MIN(1,(pos:MAG-launchRadius-5)/50)).
    LOCAL tilt IS (90-pitchDeg)*ramp.
    LOCAL track IS VXCL(upVec,dest):NORMALIZED.
    RETURN (upVec+hopBiasedTrack(upVec,track,biasDeg)*TAN(tilt))*(HOP_TWR*SHIP:BODY:MU/pos:MAG^2).
}

// Midpoint integration, splitting exactly at burnout. An empty path means
// the trial missed the descending radius crossing within the time bound.
LOCAL FUNCTION _hopTrial {
    PARAMETER origin.
    PARAMETER dest.
    PARAMETER omega.
    PARAMETER rise.
    PARAMETER pitchDeg.
    PARAMETER biasDeg.
    PARAMETER burnSec.
    LOCAL pos IS origin.
    LOCAL vel IS origin*0.
    LOCAL peak IS 0.
    LOCAL cost IS 0.
    LOCAL elapsed IS 0.
    LOCAL samples IS LIST().
    LOCAL result IS LEXICON("PATH",LIST(),"SHORT",FALSE).
    UNTIL elapsed >= 1300 OR ABORT OR HASNODE {
        LOCAL dt IS 4.
        LOCAL motor IS pos*0.
        LOCAL powered IS elapsed < burnSec.
        IF powered {
            SET dt TO MIN(2,burnSec-elapsed).
            IF pos:MAG-origin:MAG < 60 { SET dt TO MIN(1,dt). }
            SET motor TO _hopAcceleration(pos,dest,origin:MAG,pitchDeg,biasDeg).
        }
        LOCAL midPos IS pos+vel*(dt/2).
        LOCAL midVel IS vel+(motor+lmSurfaceGravity(pos,vel,omega))*(dt/2).
        IF powered {
            SET motor TO _hopAcceleration(midPos,dest,origin:MAG,pitchDeg,biasDeg).
            SET cost TO cost+motor:MAG*dt.
        }
        LOCAL nextPos IS pos+midVel*dt.
        SET vel TO vel+(motor+lmSurfaceGravity(midPos,midVel,omega))*dt.
        SET elapsed TO elapsed+dt.
        SET peak TO MAX(peak,nextPos:MAG-origin:MAG).
        IF NOT powered AND nextPos:MAG < pos:MAG AND nextPos:MAG <= origin:MAG+rise {
            IF pos:MAG <= origin:MAG+rise {
                SET result["SHORT"] TO TRUE.
                RETURN result.
            }
            LOCAL f IS (pos:MAG-origin:MAG-rise)/(pos:MAG-nextPos:MAG).
            LOCAL hit IS (pos+(nextPos-pos)*f):NORMALIZED.
            // Measure the trial miss before anchoring terrain checks at the pin.
            samples:ADD(dest*(origin:MAG+rise)).
            RETURN LEXICON("PATH",samples,"PEAK",peak,"DV",cost,"SECONDS",burnSec,
                "PITCH",pitchDeg,"BIAS",biasDeg,"RISE",rise,"END",hit).
        }
        SET pos TO nextPos.
        samples:ADD(pos).
    }
    RETURN result.
}

// Iterate time against signed downrange and heading against cross-track.
// Keep a duration bracket when a trial falls short of the destination
// elevation or arcs too far to hit within the integration horizon.
LOCAL FUNCTION _hopFit {
    PARAMETER origin.
    PARAMETER dest.
    PARAMETER omega.
    PARAMETER distance.
    PARAMETER rise.
    PARAMETER pitchDeg.
    LOCAL along IS VXCL(origin,dest):NORMALIZED.
    LOCAL side IS VCRS(origin:NORMALIZED,along).
    LOCAL metres IS SHIP:BODY:RADIUS*CONSTANT:PI/180.
    LOCAL net IS (HOP_TWR-1)*SHIP:BODY:MU/origin:MAG^2.
    LOCAL lowSec IS 0.
    LOCAL highSec IS MIN(125,HOP_MAX_BURN_SECONDS).
    LOCAL burnSec IS MIN(highSec,SQRT(0.34*distance/(net*HOP_TWR))).
    LOCAL biasDeg IS 0.
    LOCAL attempts IS 0.
    UNTIL attempts >= 10 OR highSec-lowSec < 0.001 OR ABORT OR HASNODE {
        SET attempts TO attempts+1.
        LOCAL trial IS _hopTrial(origin,dest,omega,rise,pitchDeg,biasDeg,burnSec).
        LOCAL proposal IS 0.
        LOCAL shortLeg IS FALSE.
        IF trial["PATH"]:LENGTH > 0 {
            LOCAL hit IS trial["END"].
            LOCAL downM IS metres*ARCTAN2(VDOT(hit,along),VDOT(hit,origin:NORMALIZED)).
            LOCAL crossM IS metres*ARCSIN(MAX(-1,MIN(1,VDOT(hit,side)))).
            IF ABS(downM-distance) < 20 AND ABS(crossM) < 20 { RETURN trial. }
            IF downM > 0 {
                SET biasDeg TO MAX(-10,MIN(10,biasDeg-ARCTAN2(crossM,downM))).
                SET proposal TO burnSec*(distance/downM)^0.35.
                SET shortLeg TO downM < distance.
            }
        } ELSE { SET shortLeg TO trial["SHORT"]. }
        IF shortLeg { SET lowSec TO burnSec. }
        ELSE { SET highSec TO burnSec. }
        IF proposal <= lowSec OR proposal >= highSec { SET proposal TO (lowSec+highSec)/2. }
        SET burnSec TO proposal.
    }
    RETURN LEXICON("PATH",LIST()).
}

GLOBAL FUNCTION hopBallisticPlan {
    PARAMETER distance.
    PARAMETER rise.
    PARAMETER ceilingM.
    LOCAL origin IS SHIP:UP:VECTOR*(SHIP:BODY:RADIUS+SHIP:ALTITUDE).
    LOCAL dest IS (LATLNG(HOP_TARGET_LAT,HOP_TARGET_LNG):ALTITUDEPOSITION(0)-SHIP:BODY:POSITION):NORMALIZED.
    LOCAL omega IS landingRotationVector().
    LOCAL margin IS MAX(100,TERRAIN_MIN_CLEARANCE).
    LOCAL rejected IS LEXICON("OK",FALSE,"REASON","long hop trajectory not resolved within burn limit").
    LOCAL pitchDeg IS HOP_PITCH.
    UNTIL pitchDeg > MIN(80,HOP_PITCH+9) OR ABORT OR HASNODE {
        IF shipTwr()*SIN(pitchDeg) < HOP_TWR {
            SET rejected["REASON"] TO "insufficient thrust for terrain arc". RETURN rejected.
        }
        LOCAL arc IS _hopFit(origin,dest,omega,distance,rise,pitchDeg).
        IF arc["PATH"]:LENGTH = 0 { RETURN rejected. }
        LOCAL peak IS arc["PEAK"].
        IF peak+margin > ceilingM {
            SET rejected["REASON"] TO "terrain arc exceeds hop ceiling". RETURN rejected.
        }
        // Sample the curved ground track at <=200 m intervals. Straight
        // chords between integration steps slightly understate clearance.
        LOCAL prev IS origin.
        LOCAL stepNum IS 0.
        LOCAL clearArc IS TRUE.
        LOCAL ridge IS MAX(0,rise).
        FOR point IN arc["PATH"] {
            SET stepNum TO stepNum+1.
            LOCAL n IS MAX(1,CEILING((point-prev):MAG/200)).
            LOCAL i IS 1.
            // The pin itself already supplied the terrain datum.
            UNTIL i > n OR (stepNum = arc["PATH"]:LENGTH AND i = n) {
                LOCAL samplePos IS prev+(point-prev)*(i/n).
                LOCAL f IS VANG(origin,samplePos)*CONSTANT:PI/180*SHIP:BODY:RADIUS/distance.
                IF f > 0 {
                    LOCAL ground IS SHIP:BODY:GEOPOSITIONOF(SHIP:BODY:POSITION+samplePos):TERRAINHEIGHT-SHIP:ALTITUDE.
                    IF ABORT OR HASNODE OR NOT (ABS(ground) < SHIP:BODY:RADIUS) {
                        SET rejected["REASON"] TO "terrain unavailable or interrupted". RETURN rejected.
                    }
                    SET ridge TO MAX(ridge,ground).
                    IF samplePos:MAG-origin:MAG < ground+margin*4*f*(1-f) {
                        SET clearArc TO FALSE. BREAK.
                    }
                }
                SET i TO i+1.
            }
            IF NOT clearArc { BREAK. }
            SET prev TO point.
        }
        IF clearArc AND peak >= ridge+margin AND NOT ABORT AND NOT HASNODE {
            SET arc["PATH"] TO LIST().
            SET arc["OK"] TO TRUE.
            SET arc["RIDGE"] TO ridge.
            SET arc["CAP"] TO MIN(ceilingM,peak*1.15).
            SET arc["FLOOR"] TO MAX(ridge+margin,peak*0.9).
            RETURN arc.
        }
        SET rejected["REASON"] TO "terrain obstructs long hop".
        SET pitchDeg TO pitchDeg+3.
    }
    RETURN rejected.
}
