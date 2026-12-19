"""Stalled ballistic response versus measured powered response.

Runs the real outer planner, fallback and shared pre-burn refitter. The
response curve is synthetic, anchored at boot018's reported state; no
claim that it reconstructs native TR/terrain or the actual derivative.
"""
import math
from types import SimpleNamespace as NS

import check_deorbit_solver as solver
from check_codebase import function_body
from check_landing_range import powered_source
from check_runtime_contracts import run


class Flag:
    def __init__(self,value=False):self.value=value
    def __bool__(self):return self.value


def context(case='ok',used=43,legacy=False,setup_only=False):
    retro0,normal0=18.9307594727723,-.872702194955142
    ut=170. if case=='late' else 5039859.86456794
    def oracle(ut,retro,normal):
        # A frozen-goal Newton step has no useful response. Ignition and
        # powered travel may still respond to retro dV independently.
        return solver.impact(ut,retro,normal,29529-15000,227)
    env,count,trials=solver.environment(oracle)
    count.value=used
    measured=env['_evalGeometricDeorbitNode']
    def evaluate(ut,retro,lat,lng,lead,aim,normal=0):
        row=measured(ut,retro,lat,lng,lead,aim,normal)
        if row['VALID']:row['ERR']=row['DOWNFIELD']-aim
        return row
    nodes,models,checks=[],[],solver.Lex(VALID=False)
    present,abort=Flag(),Flag()
    home=NS(NAME='Mun')
    env.update(LANDING_POWERED_LEAD=1,HASNODE=present,ABORT=abort,
               _deorbitLastCheck=checks,
               SHIP=NS(BODY=home,STATUS='ORBITING',PERIAPSIS=14000.,THRUST=0.,
                       CONTROL=NS(MAINTHROTTLE=0.,PILOTMAINTHROTTLE=0.),DELTAV=NS(VACUUM=1000)),
               stateGet=lambda key,default='':('true' if case=='committed' and key=='deorbit_burn_started' else default),
               solved=oracle(ut,retro0,normal0),geometry=dict(UT=ut),
               targetLat=-10.590,targetLng=99.490,minLead=120,minRetroDv=2,maxRetroDv=120,
               desiredDownfield=15000,minDownfield=10000,maxDownfield=20000,
               _evalGeometricDeorbitNode=evaluate,
               _targetDeorbitTerrainAccepted=lambda *args:case!='terrain',
               landingLightNodeAllowed=lambda *args:case!='light')
    if case=='thrust':env['SHIP'].THRUST=.1
    if case=='main':env['SHIP'].CONTROL.MAINTHROTTLE=.1
    if case=='pilot':env['SHIP'].CONTROL.PILOTMAINTHROTTLE=.1
    if case=='suborbital':env['SHIP'].STATUS='SUB_ORBITAL'
    def plan(ut,retro,normal):
        node=NS(TIME=ut,ETA=ut-env['TIME'].SECONDS,PROGRADE=-retro,NORMAL=normal,
                RADIALOUT=0,DELTAV=NS(MAG=(retro**2+normal**2)**.5))
        nodes.append(node);present.value=True;return node
    def remove(node):
        nodes.remove(node);present.value=bool(nodes)
    def policy(node,*args):
        retro=-node.PROGRADE
        error=-18841-(12000 if case!='reverse' else -12000)*(retro-retro0)
        if case=='flat':error=-18841
        if case=='nan' and len(models)>=2:error=float('nan')
        models.append((retro,error))
        if case=='preview' and len(models)<3:
            assert args[-1]==29529 and abs(error)>10000
            return solver.Lex(VALID=False,REASON='range-preview',LIMIT_SEC=40,
                              AIM=29529-error,MIN=29529-error-500,MAX=29529-error+500)
        env['TIME'].SECONDS+=61 if case=='late' and len(models)==3 else 10
        if len(models)==3 and case=='abort':abort.value=True
        if len(models)==3 and case=='body':env['SHIP'].BODY=NS(NAME='Kerbin')
        return solver.Lex(VALID=case!='invalid' or len(models)<3,REASON='bad-model',LIMIT_SEC=20,
                          AIM=29529-error,MIN=29529-error-500,MAX=29529-error+500,CAPTURE_DIST=0,CAPTURE_CROSS=0,CAPTURE_TOLERANCE=500,DIAGNOSTIC='fresh fixture')
    def read(node,lat,lng,aim):
        row=oracle(node.TIME,-node.PROGRADE,node.NORMAL)
        row['ERR']=row['DOWNFIELD']-aim
        if len(models)>=3:
            if case=='cross':row['CROSS']=900
            if case=='fuel':row['DV']=2000
            if case=='normal':row['NORMAL']=11
        return row
    admission=function_body(solver.SOURCE,'landingDeorbitNodeAccepted')
    ready=function_body(solver.SOURCE,'landingDeorbitNodeReady')
    fallback=function_body(solver.SOURCE,'_targetDeorbitPoweredFallback').replace('REMOVE nd.','remove_probe(nd).')
    def admit(node,lat,lng,emit=True,preview=False):
        assert emit is False # Compact intermediate rows; retain final model once.
        scope=dict(env,nd=node,targetLat=lat,targetLng=lng,emitModelDiagnostic=emit,preview=preview)
        result=run(admission,scope)
        checks.clear();checks.update(scope['_deorbitLastCheck'])
        return result
    def fit(row,lat,lng,lead,seed=None):
        if seed is None:seed=solver.Lex(VALID=False)
        if case=='foreign':nodes.append('foreign');present.value=True
        return run(fallback,dict(env,solved=row,targetLat=lat,targetLng=lng,minLead=lead,seed=seed))
    def refit(node,lat,lng,emit=True,planning=False,seed=None):
        if seed is None:seed=solver.Lex(VALID=False)
        # Share the file-scope last-check variable across translated functions.
        return run(ready.replace('SET _deorbitLastCheck TO seed.','load_seed(seed).'),
                   dict(env,nd=node,targetLat=lat,targetLng=lng,seed=seed,load_seed=checks.update,
                        emitModelDiagnostic=emit,planning=planning))
    env.update(_planRetroNode=plan,remove_probe=remove,landingDeorbitLeadPolicy=policy,
               _readGeometricDeorbitNode=read,landingDeorbitNodeAccepted=admit,
               landingDeorbitNodeReady=refit,
               _targetDeorbitPoweredFallback=fit,
               charge_forecast=lambda:setattr(count,'value',count.value+1),
               reserve_fit=lambda:setattr(count,'value',count.value+7))
    if setup_only:return env,nodes
    source=powered_source().replace('SET _deorbitEvaluations TO _deorbitEvaluations+1.','charge_forecast().')
    source=source.replace('SET _deorbitEvaluations TO _deorbitEvaluations+7.','reserve_fit().')
    if legacy:
        source=source[:source.index('    // Frozen ballistic goals')]+source[source.index('    IF ABORT OR NOT poweredAccepted {'):]
    result=run(source,env)
    return env,count,trials,models,nodes,result,checks


def check_reported_stall():
    old,count,_,models,nodes,result,_=context(legacy=True)
    assert result is False and not old['poweredAccepted'] and count.value==48 and len(models)==1 and not nodes
    for case in ('ok','reverse','preview'):
        env,count,trials,models,nodes,result,last=context(case)
        assert result is None and env['poweredAccepted'] and not nodes
        assert count.value==55 and len(trials)==4 and len(models)==3
        assert len(set(models))==3
        assert abs(env['solved']['ERR'])<1 and env['solved']['CROSS']==227
        assert env['solved']['UT']==5039859.86456794 and env['solved']['NORMAL']==-.872702194955142
        assert env['desiredDownfield']==last['POLICY']['AIM']
        assert env['minDownfield']==last['POLICY']['MIN'] and env['maxDownfield']==last['POLICY']['MAX']
        assert len(models)-1<=7 and 2<=env['solved']['RETRO']<=120
    print('PASS: actual frozen-goal planner holds at48/64 on a synthetic flat-ballistic response anchored at the native18.8km miss; shared direct-powered refitter solves both derivative signs at55/64, preserving epoch/normal/500m corridor and fresh policy/terrain/light checks')


def check_seed_scope():
    env,nodes=context(setup_only=True)
    node=env['_planRetroNode'](5039859,18.93,-.87)
    calls=[]
    def reject(nd,lat,lng,legacy,down):
        calls.append(down)
        return solver.Lex(VALID=False,REASON='bad-model')
    env['landingDeorbitLeadPolicy']=reject
    seed=solver.Lex(VALID=True,UT=node.TIME,RETRO=-node.PROGRADE,NORMAL=node.NORMAL,
                    REASON='insufficient-braking-lead',ERR=-18841,POLICY=solver.Lex(LIMIT_SEC=40))
    for key in ('UT','RETRO','NORMAL','RADIALOUT',None):
        current=solver.Lex(seed)
        node.RADIALOUT=.1 if key=='RADIALOUT' else 0
        if key in current:current[key]+=.1
        assert not env['landingDeorbitNodeReady'](node,0,0,False,bool(key),current)
        assert calls==[-1] and nodes==[node]
        calls.clear()
    env['landingDeorbitLeadPolicy']=lambda *args:solver.Lex(VALID=False,REASON='range-preview',
        LIMIT_SEC=40,AIM=29529,MIN=28779,MAX=30279)
    assert not env['landingDeorbitNodeAccepted'](node,0,0,False,True)
    print('PASS: changed maneuvers and retained nodes require a fresh forecast, even an in-band preview cannot pass')


def check_limits_and_failures():
    for case in ('flat','nan','cross','fuel','normal','terrain','light','invalid','abort','body',
                 'late','committed','thrust','main','pilot','suborbital','foreign'):
        env,count,_,models,nodes,result,_=context(case)
        assert result is False and not env['poweredAccepted'],case
        assert count.value<=64 and len(models)-1<=7,case
        assert nodes==(['foreign'] if case=='foreign' else []),(case,nodes)
        if case in ('flat','nan','cross','fuel','normal','terrain','light','invalid'):
            assert len(models)>1,case
        if case in ('committed','thrust','main','pilot','suborbital','foreign'):
            assert len(models)==1,case
    exact,count,_,_,nodes,result,_=context(used=56)
    assert exact['poweredAccepted'] and count.value==64 and not nodes and result is None
    short,count,_,models,nodes,result,_=context(used=57)
    assert not short['poweredAccepted'] and count.value==62 and len(models)==1 and not nodes and result is False
    print('PASS: full seven-forecast reservation is required even at the64 limit; invalid/flat/NaN response, terrain/light/cross/normal/fuel, Abort/body/deadline, interrupted/throttled/descent craft and foreign nodes remain unapproved; all owned temporary nodes removed')


def check_lander3_powered_cross():
    # Boot 016 measured three retrograde forecasts at normal=-2.5. Only
    # the normal response is synthetic. Try both possible handednesses.
    retro0=24.4880549153933
    for case in ('reported','mirror','cross-first','distance','retained','flat','capped',
                 'terrain','light','abort','invalid','late','fuel','coupled'):
        env,nodes=context(setup_only=True)
        env['TIME'].SECONDS=6008061.9
        env.update(TARGET_DEORBIT_NORMAL_DV_CAP=2.6 if case=='capped' else 110,
                   _targetDeorbitCrossAuthority=lambda _:3065,
                   _targetDeorbitTerrainAccepted=lambda *_:case!='terrain',
                   landingLightNodeAllowed=lambda *_:case!='light')
        start=retro0+5 if case in ('cross-first','distance') else retro0
        epoch=6070266.88379
        samples=[]
        def policy(nd,lat,lng,*args):
            assert (lat,lng)==(1.460223,-42.637998) and nd.TIME==epoch and nd.RADIALOUT==0
            r=-nd.PROGRADE-retro0
            n=nd.NORMAL+2.5
            samples.append((r,n))
            env['TIME'].SECONDS+=8
            if n and case=='abort':env['ABORT'].value=True
            if n and case=='late':env['TIME'].SECONDS+=160
            if n and case=='fuel':env['SHIP'].DELTAV.VACUUM=10
            down,err,cross=(14190.979,862.856,942) if r<.01 else (9452.664,784.503,962)
            if r>1:
                down,err,cross=6007.819,325.671,1088
                if case=='distance':err,cross=600,580
                if case=='coupled':err+=-225*n-300*(r-5)
            slope={'flat':0,'mirror':-350}.get(case,350)
            cross+=slope*n
            if n and case=='invalid':cross=math.nan
            return solver.Lex(VALID=True,AIM=down-err,MIN=down-err-750,MAX=down-err+750,
                              CAPTURE_DIST=math.hypot(err,cross),CAPTURE_CROSS=cross,
                              CAPTURE_TOLERANCE=750,LIMIT_SEC=40)
        def read(nd,lat,lng,aim):
            r=-nd.PROGRADE-retro0
            down=14190.979 if r<.01 else (9452.664 if r<1 else 6007.819)
            row=solver.impact(nd.TIME,-nd.PROGRADE,nd.NORMAL,down-15000,1619)
            row['ERR']=down-aim
            return row
        env.update(landingDeorbitLeadPolicy=policy,_readGeometricDeorbitNode=read)
        removed=[]
        remove=env['remove_probe']
        def cleanup(nd):
            removed.append(nd)
            remove(nd)
        env['remove_probe']=cleanup
        if case=='retained':
            node=env['_planRetroNode'](epoch,start,-2.5)
            ok=env['landingDeorbitNodeReady'](node,1.460223,-42.637998,False)
            assert nodes==[node] and not removed
        else:
            row=solver.impact(epoch,start,-2.5,-809,1654)
            fit=env['_targetDeorbitPoweredFallback'](row,1.460223,-42.637998,120)
            ok=fit['VALID']
            assert not nodes and len(removed)==1
            node=removed[0]
        assert ok==(case in ('reported','mirror','cross-first','distance','coupled')),(case,samples)
        assert len(samples)<=7 and node.TIME==epoch and node.RADIALOUT==0
        if ok:
            assert env['_deorbitLastCheck']['POLICY']['CAPTURE_DIST']<=750
            assert env['_deorbitLastCheck']['SOLUTION']['NORMAL']==node.NORMAL
            if case=='reported':assert len(samples)==5 and -5.7<node.NORMAL<-5.5
            if case=='coupled':assert len(samples)==7
        else:
            assert node.NORMAL==-2.5 and node.PROGRADE==-start,case
        if case=='retained':assert all(n==0 for _,n in samples)
        if case=='capped':assert all(abs(n-2.5)<=2.6 for _,n in samples)
    print('PASS: Lander3 powered miss switches from retrograde to measured normal and back within seven forecasts, both signs, fixed waypoint and retained-node isolation')


if __name__=='__main__':
    check_seed_scope()
    check_reported_stall()
    check_limits_and_failures()
    check_lander3_powered_cross()
