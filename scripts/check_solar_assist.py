"""Execute Eve comparison and native proof with two-body and synthetic patches."""
import math
import re
from types import SimpleNamespace as NS

from check_codebase import ROOT, mask
from check_sample_return import solar_fixture, bind, V, Record
from check_rendezvous import Node
from check_flyby_aim import fixture, target

COMMAND = (ROOT/'cmd/evecheck.ks').read_text()
MATH = (ROOT/'lib/solar_assist.ks').read_text()


def check_match():
    env, *_ = fixture()
    eve = env['BODY']('Eve')
    v = V((2000,0,0))
    turn = 2*math.asin(1/(1+(eve.RADIUS+120000)*v.MAG**2/eve.MU))

    def match(angle, scale=1):
        return env['_viaMatch'](v, V((math.cos(angle),math.sin(angle),0))*v.MAG*scale,eve,100000)
    good = match(turn)
    assert good['fits'] and abs(good['pe']-120000)<.001 and good['miss']<.001
    assert not match(turn,1.002)['fits'] and not match(turn*1.5)['fits']
    assert not match(0)['fits'] and not match(math.pi)['fits']
    assert not env['_viaMatch'](v,v*0,eve,100000)
    bad=match(turn,1.002)
    bad.update(depart=1,viaUt=2,homeUt=3,capture=40)
    assert 'estimatedGainDv' not in env['solarAssistRow'](bad,5000,Record(cost=500))
    print('PASS: Eve speed continuity and atmospheric/SOI turn bounds reject impossible unpowered assists')


def check_unpriced():
    env,saved,logs,_,holds = fixture()
    env['solarDirectPreview'] = lambda *_:0
    assert not env['flybyReturnAim'](target,25000,50,.3)
    rows=[line for line in logs if 'advisory=Eve' in line]
    assert len(rows)==8 and any('direct=unpriced' in line for line in rows),logs
    assert not env['HASNODE'] and not holds and not saved
    print('PASS: all eight orientations still price Eve when direct estimates fail, without authorizing a steering burn')


def command_fixture(fault):
    env,saved,home=solar_fixture()
    bind(env,MATH)
    bind(env,COMMAND.replace('RUNPATH(','fixture_load(').replace('RUNONCEPATH(','fixture_load('))
    sun=env['SUN']
    sun.NAME='Sun'
    sun.ATM=NS(EXISTS=False)
    sun.HASBODY=False
    home.NAME='Kerbin'
    home.HASBODY=True
    home.SOIRADIUS=84159286
    eve=NS(NAME='Eve',HASBODY=True,BODY=sun,ATM=NS(EXISTS=True,HEIGHT=90000),
           MU=8.17173e12,RADIUS=700000,SOIRADIUS=85109365)
    bind(env,(ROOT/'lib/assist_route.ks').read_text())
    bind(env,(ROOT/'lib/arrival_policy.ks').read_text())
    def patch(body,pe,pe_eta,next_patch=None,exit_eta=0):
        return NS(BODY=body,PERIAPSIS=pe,ECCENTRICITY=1.1,ETA=NS(PERIAPSIS=pe_eta),
                  HASNEXTPATCH=next_patch is not None,NEXTPATCH=next_patch,NEXTPATCHETA=exit_eta)
    arrival=patch(home,100000,800000)
    coast=patch(sun,1e9,600000,arrival,700000)
    flyby=patch(eve,120000,450000,coast,500000)
    post=patch(sun,1e9,300000,flyby,400000)
    class Native(Node):
        ORBIT=property(lambda self:post)
    saved.update(phase='SOLAR_RETURN',sample_return=True,sample_release_tag='science_decoupler')
    rows=[];aims=[];attempts=[]
    def leg(start,via,duration):
        aims.append(via['p'])
        return Record(departure=V((100,0,0)),arrival=V((2000,0,0)))
    def wait(dt):
        if dt!=.1:return
        attempts.append(True)
        if fault=='edit':env['NEXTNODE'].NORMAL+=2
        if fault=='abort':env['ABORT']=True
        if fault=='link':env['HOMECONNECTION'].ISCONNECTED=False
    trial=Record(cost=600,depart=50000,viaUt=450000,homeUt=800000,capture=500,
                 pe=120000,bend=25,limit=40,gap=.1,miss=.1,fits=True,out=V((1800,500,0)))
    env.update(phaseShouldYield=True,HOMECONNECTION=NS(ISCONNECTED=True),fixture_load=lambda *_:None,
               bootLibLoad=lambda *_:None,BODYEXISTS=lambda *_:True,
               BODY=lambda name:eve if name=='Eve' else home,
               NODE=lambda *xs:Native(env,*xs),fixture_wait=wait,
               VXCL=lambda a,b:b-a*(b@a)/(a@a),
               solarTransferLeg=leg,orbitalStateVectors=lambda *_:Record(p=V((1e9,0,0))),
               diagnosticArchiveOpen=lambda _:Record(READY=True,COMPLETE=True),
               diagnosticArchiveLine=lambda _,row:rows.append(row),diagnosticArchiveClose=lambda *_:True,
               samplePropulsion=lambda *_:Record(fuel=1000),solarDirectPreview=lambda *_:0,
               solarAssistPreview=lambda *_:trial)
    if fault=='unsafe':flyby.PERIAPSIS=99999
    if fault=='truncated':coast.HASNEXTPATCH=False
    if fault=='miss':arrival.PERIAPSIS=108000
    if fault=='order':flyby.ETA.PERIAPSIS=500001
    if fault=='unmatched':trial['fits']=False
    if fault=='fuel':trial['cost']=950
    if fault=='approved':saved['sample_plan']=Record(depart=100000)
    if fault=='burn':saved['burn_pending']='true'
    if fault=='released':saved['sample_release_attempt']=True
    if fault=='offline':env['HOMECONNECTION'].ISCONNECTED=False
    if fault=='occupied':env['fixture_add'](env['NODE'](5000,0,1,0))
    return env,saved,rows,aims,attempts


def check_native():
    for fault in ('ok','edit','abort','link','unsafe','truncated','miss','order',
                  'unmatched','fuel','approved','burn','released','offline','occupied'):
        env,saved,rows,aims,attempts=command_fixture(fault)
        before=dict(saved)
        env['_cmdEvecheck']()
        assert env['phaseShouldYield'] and before==saved and env['HASNODE']==(fault in ('edit','occupied')),fault
        assert any('native=True' in row for row in rows)==(fault=='ok'),(fault,rows)
        assert any('interrupted=True' in row for row in rows)==(fault in ('edit','abort','link')),fault
        assert len(attempts)<=5
        if fault=='ok':
            assert len(attempts)==1 and aims[1][1]<0 and any('direct=unpriced' in row for row in rows)
        if fault in ('unmatched','fuel','approved','burn','released','offline','occupied'):
            assert not attempts and not aims
    assert not re.search(r'\b(?:STAGE|LOCK|UNLOCK|REBOOT|executeManeuver|stateSet|stateRemove|missionOverrideUpdate)\b',mask(COMMAND),re.I)
    print('PASS: optional Eve check requires the full Sun/Eve/Sun/Kerbin chain, restores owned probes and preserves edited nodes and mission state')


if __name__=='__main__':
    check_match()
    check_unpriced()
    check_native()
