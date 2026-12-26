// Solve a measured three-axis response. Empty means rank deficient.
@LAZYGLOBAL OFF.

GLOBAL FUNCTION flybyResponse {
    PARAMETER cols.
    PARAMETER rhs.
    LOCAL a IS cols[0]. LOCAL b IS cols[1]. LOCAL c IS cols[2].
    // Eliminate the best resolved (transverse) directions first.
    // The along-track response can be much smaller than either one.
    IF NOT (ABS(VDOT(a,VCRS(b,c))) > 1e-9*a:MAG*b:MAG*c:MAG) { RETURN LIST(). }
    IF a:MAG < 1e-10 { RETURN LIST(). }
    LOCAL bPerp IS VXCL(a,b).
    IF bPerp:MAG <= MAX(1e-10,1e-9*b:MAG) { RETURN LIST(). }
    LOCAL cPerp IS VXCL(bPerp,VXCL(a,c)).
    IF cPerp:MAG <= MAX(1e-10,1e-9*c:MAG) { RETURN LIST(). }
    LOCAL dz IS VDOT(cPerp,rhs)/cPerp:MAG^2.
    LOCAL dy IS VDOT(bPerp,rhs-dz*c)/bPerp:MAG^2.
    LOCAL dx IS VDOT(a,rhs-dz*c-dy*b)/a:MAG^2.
    RETURN LIST(dx,dy,dz).
}
