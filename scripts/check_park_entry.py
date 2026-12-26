"""Replay C1.13's inbound ellipse against the parking command and KAC handoff."""
import math
from types import SimpleNamespace as NS

from check_aerobrake_reentry import execute, alarm_fixture, Map
from check_boot_install import Items
from check_codebase import ROOT, function_body
from check_reentry_pe_repair import fixture, run
from check_return_mcc import recovery_fixture

CMD=(ROOT/'cmd/parkentry.ks').read_text()
BODY=function_body(CMD,'_cmdParkEntry')


def simulate(fault='', before=10827.33):
    env,_,events=fixture()
    ship=env['SHIP']
    world=ship.BODY
    world.MU=mu=3.5316e12
    world.RADIUS=600000
    world.SOIRADIUS=84159286
    a,e=24111491.635,.973196237
    ship.PERIAPSIS=a*(1-e)-world.RADIUS
    ship.APOAPSIS=a*(1+e)-world.RADIUS
    ship.ORBIT.ECCENTRICITY=e
    ship.VERTICALSPEED=-500
    ship.AVAILABLETHRUST=25
    ship.MASS=1.1
    ship.DELTAV.VACUUM=1400
    ship.ALTITUDE=10444896
    ship.FACING=NS(FOREVECTOR=0)
    env['STAGE'].NUMBER=1
    env['STAGE'].DELTAV.VACUUM=10 if fault=='fuel' else 1400
    alarms,_=alarm_fixture(env)
    ship.NAME='C1.13'
    env['TIME'].SECONDS=7700871.29
    env['ETA'].PERIAPSIS=before
    env['ETA'].APOAPSIS=200000
    other=env['ADDALARM']('Raw',7711287,'C1.15: Aerobrake coast wake','other')
    old=env['ADDALARM']('Raw',7711322,'C1.13: Aerobrake coast wake','old')
    dc=NS(STAGE=0,UID=42)
    saved=env['saved']
    saved.update(phase='SAMPLE_ENTRY',mission_id='kerbin_return',
                 sample_plan=Map(firstPass=True,capsule=42,core=123,launch=1234))
    if fault=='core':saved['sample_plan']['core']=456
    if fault=='outbound':ship.VERTICALSPEED=100
    if fault=='busy':env['HASNODE']=True
    if fault=='abort':env['ABORT']=True
    if fault=='alarm':env['ADDONS'].KAC.AVAILABLE=False

    class Node:
        def __init__(self,ut,rad,nor,pro):
            self.TIME=ut
            self.ETA=120
            self.RADIALOUT,self.NORMAL,self.PROGRADE=rad,nor,pro
            self.BURNVECTOR=0
            mean=(before-120)*math.sqrt(mu/a**3)
            lo,hi=0,math.pi
            for _ in range(60):
                E=(lo+hi)/2
                if E-e*math.sin(E)<mean:lo=E
                else:hi=E
            self.r=a*(1-e*math.cos(E))
        @property
        def DELTAV(self):return NS(MAG=abs(self.RADIALOUT))
        @property
        def ORBIT(self):
            # Radial-out is perpendicular to the orbital velocity.
            r,d=self.r,self.RADIALOUT
            v=math.sqrt(mu*(2/r-1/a))
            vt=math.sqrt(mu*a*(1-e**2))/r
            vr=-math.sqrt(v*v-vt*vt)
            b=1/(1/a-d*d/mu)
            h=r*(vt-d*vr/v)
            ecc=math.sqrt(1-h*h/(mu*b))
            return NS(BODY=world,HASNEXTPATCH=fault=='moon',ECCENTRICITY=ecc,
                      PERIAPSIS=b*(1-ecc)-600000,APOAPSIS=b*(1+ecc)-600000,INCLINATION=42.56)
    def burn(_,guard):
        nd=env['nd']
        if fault=='edit':nd.NORMAL=3
        if not guard(nd):return False
        events.append('park')
        ship.ORBIT=nd.ORBIT
        ship.PERIAPSIS=ship.ORBIT.PERIAPSIS
        ship.APOAPSIS=ship.ORBIT.APOAPSIS
        env['HASNODE']=False
        if fault=='miss':ship.ORBIT.PERIAPSIS=69000
        return True
    ensure=env['kacEnsureAlarm']
    env.update(BOOT_LIB_RAN=Items(['maneuver','sample_storage']),CORE=NS(PART=NS(UID=123)),
               fixture_wait=lambda _:None,RUNPATH=lambda *_:None,bootPreamble=lambda:None,bootLibLoadList=lambda _:None,
               LIST=lambda *xs:Items(xs),sampleSeparator=lambda _:dc,
               sampleIdle=lambda:not env['ABORT'] and not env['HASNODE'],
               ALLNODES=NS(LENGTH=1),KUNIVERSE=NS(ACTIVEVESSEL=ship),NODE=Node,
               VANG=lambda *_:10 if fault=='alignment' else 0,executeManeuver=burn,
               kacEnsureAlarm=lambda name,ut,note,tol:ensure(name,ut,note),
               _parkEntryOrbit=lambda p:execute(function_body(CMD,'_parkEntryOrbit'),dict(env,path_=p)))
    source=BODY
    for name in ('inbound','owned','valid','ignition'):
        block=function_body(BODY,name)
        def call(*args,code=block):
            return execute(code,dict(env,candidate=args[0] if args else None))
        env[name]=call
        source=source.replace('LOCAL FUNCTION '+name+' {'+block+'}','')
    source=source.replace('ignition@','ignition').replace('REMOVE nd.','remove(nd).')
    execute(source,env)
    assert other.ID in alarms and saved['phase']=='SAMPLE_ENTRY'
    if fault:
        assert old.ID in alarms
        assert ('park' in events)==(fault=='miss'),fault
        return
    assert events==['park','cutoff'] and old.ID not in alarms and len(alarms)==2
    assert abs(ship.PERIAPSIS-100000)<10
    if before>10000:assert abs(env['radial']-8.08)<.02
    print('PASS: C1.13 parking at T-',before,'s costs',round(env['radial'],2),'m/s and moves only its wake')
    return ship.APOAPSIS


def run_repair(ship,nodes):
    ship.PERIAPSIS=nodes[-1].ORBIT.PERIAPSIS
    ship.APOAPSIS=nodes[-1].ORBIT.APOAPSIS
    return True


if __name__=='__main__':
    for case in ('fuel','core','outbound','busy','abort','alarm','moon','edit','alignment','miss'):
        simulate(case)
    simulate(before=3600)
    ap=simulate()
    env,nodes,events=fixture()
    ship=env['SHIP']
    env['NODE']=recovery_fixture(rp=700000,ra=ap+600000)[0]['NODE']
    ship.APOAPSIS=ap
    ship.PERIAPSIS=100000
    ship.ORBIT.ECCENTRICITY=(ap-100000)/(ap+1300000)
    ship.ORBIT.SEMIMAJORAXIS=(ap+1300000)/2
    env.update(targetPe=46000,peLow=45500,peHigh=46500)
    env['saved']['phase']='SAMPLE_ENTRY'
    env['ETA'].APOAPSIS=900
    env['executeManeuver']=lambda: run_repair(ship,nodes)
    result=run(env)

    assert result['OK'] and abs(nodes[-1].DELTAV.MAG-1.802)<.01
    print('PASS: outbound Pe repair restores 46 km with 1.8 m/s')
