"""Exercise 4A mission selection, offline reuse and the surface departure guard."""
from types import SimpleNamespace as NS

from check_boot_install import Items, Text, fixture
from check_codebase import ROOT, function_body
from check_surface_return import read_settings

GATE = function_body((ROOT / "lib/crew_lander.ks").read_text(), "crewLanderCheck")


def profiles(vehicle):
    settings = {}
    names = ["kerbin_checkout", "minmus_orbit", "minmus_lander"]
    if vehicle == "4A1":
        names.extend(["mun_lander_return", "kerbin_tundra_north"])
    for name in names:
        env, files, events, state = fixture()
        for path in (f"craft/{vehicle}.ks", f"missions/{vehicle}/{name}.ks"):
            files["0:/" + path] = (ROOT / path).read_text()
        cfg = read_settings(files["0:/" + path], {})
        assert cfg.pop("MISSION_ID") == name and vehicle in cfg.pop("MISSION_NAME")
        settings[name] = cfg
        state.update(phase="PRELAUNCH",vehicle=vehicle)
        for linked in (True, False):
            events.clear()
            env["HOMECONNECTION"].ISCONNECTED = linked
            env["bootLibLoad"](Text("craft/" + vehicle))
            assert "crewLanderCheck(flightPhase)" in env.pop("loaded_main")
            assert env["bootApplyMissionConfig"](Text(vehicle), Text(name), linked)
            assert env["TARGET_"] == name.split("_")[0].upper()
            assert env["SEQUENCE"] == cfg["SEQUENCE"] and state["phase"] == "PRELAUNCH"
            if not linked:
                assert all(e[0] == "run" and e[1].startswith("1:/") for e in events)
        extras = ["crew_lander"]
        if vehicle == "4A1" and "ALTITUDE_CHECK" in cfg["SEQUENCE"]:
            extras.append("sample_storage")
        if vehicle == "4A1" and name in ("mun_lander_return","minmus_lander"):
            extras.append("sample_storage")
            state["phase"] = "SURFACE_RETURN_SETUP"
            assert env["missionExtraLibs"]() == ["crew_lander"]
            state["phase"] = "PRELAUNCH"
        assert env["missionExtraLibs"]() == extras
        state["phase"] = "PARK"
        assert not env["missionExtraLibs"]()
        env["SEQUENCE"] = Items(["HOP", "LAND_ASSIST", "HOP_REVIEW"])
        state["phase"] = "HOP"
        assert env["missionExtraLibs"]() == extras
        assert cfg["LAUNCH_STAGE_LIMIT"] == cfg["BURN_STAGE_LIMIT"] == (3 if vehicle == "4A1" else 2)
        assert cfg["PARKING_ALT"] == (105000 if vehicle == "4A1" else 85000)
        if cfg["TARGET_"] != "KERBIN":
            target = 12000 if vehicle == "4A1" else 15000
            assert cfg["CAPTURE_PE"] == cfg["TARGET_AP"] == cfg["TARGET_PE"] == target
            assert cfg["SHAPE_AP"] == cfg["SHAPE_PE"] == target
            assert cfg["CAPTURE_MIN_PE"] == target - cfg["BPLANE_PE_TOL"] == target - 2000
            assert cfg["SHAPE_MIN_PE"] == 10000 and cfg["CAPTURE_MAX_PE"] == 20000
            if "LAND_PREP" in cfg["SEQUENCE"]:
                assert cfg["LAND_PREP_AP"] == cfg["LAND_PREP_PE"] == target
                assert cfg["LAND_PREP_MIN_PE"] == cfg["SHAPE_MIN_PE"]
        assert cfg["AUTO_TRANSMIT"] == cfg["COAST_AUTO_WARP"] == 0
    local = settings["kerbin_checkout"]["SEQUENCE"]
    orbit = settings["minmus_orbit"]["SEQUENCE"]
    land = settings["minmus_lander"]
    start = ["PRELAUNCH","LAUNCH","FAIR","ANTS","PARK"]
    checkout = ["DEPARTURE_SHAPE","ALTITUDE_CHECK","KSC_DEORBIT","DESCENT"]
    assert local == start + (checkout if vehicle == "4A1" else []) + ["DONE"]
    assert orbit == start + ["XING", "BPLANE", "COAST_1HALF", "REFINE_BPLANE",
                                 "COAST_2HALF", "CAPTURE", "SHAPE", "DONE"]
    ending = ["SURFACE_SCIENCE","SURFACE_REVIEW","SURFACE_RETURN_SETUP"] if vehicle=="4A1" else ["DONE"]
    assert land["SEQUENCE"] == orbit[:-1] + ["LANDING_REVIEW", "LAND_DEORBIT", "LAND_ASSIST"] + ending
    assert land["LANDING_STAGE_LIMIT"] == land["LAUNCH_STAGE_LIMIT"] - 1 and land["LANDING_TARGET_REVIEW_REQUIRED"]
    assert land["LANDING_RELEASE_DECOUPLER_TAG"] == "lander_decoupler"
    assert all(land[k] == v for k, v in settings["minmus_orbit"].items() if k not in ("SEQUENCE","LIBS_EXTRA"))
    return settings


def departures(profile):
    env, _, _, state = fixture()
    env.update(profile)
    slot = profile["LANDING_STAGE_LIMIT"]
    engine = NS(STAGE=slot, DECOUPLEDIN=slot-1, THROTTLELOCK=False)
    release = NS(STAGE=slot, STAGED=True, HASMODULE=lambda m: m == "ModuleDecouple")
    tagged, crew = Items(), Items()
    # No pod name, title or separator is needed for the control check.
    parts = Items([NS(HASMODULE=lambda m: m == "ModuleCommand")])
    env.update(flightPhase="PRELAUNCH", SEQUENCE=Items(["PARK", "DONE"]),
               SHIP=NS(BODY=NS(NAME="Kerbin"), PARTS=parts, ENGINES=Items([engine]), CREW=lambda: crew,
                       PARTSTAGGED=lambda tag: tagged if tag == "lander_decoupler" else Items()))
    check = lambda: env["run_body"](GATE)
    assert "command module" in check()
    parts.append(NS(HASMODULE=lambda m: m == "ModuleCommand"))
    assert check() == "" and state["lander_launch_crew"] == 0
    env["SEQUENCE"].append("LAND_DEORBIT")
    assert "Tag" in check()
    tagged.append(release)
    release.STAGE = slot-1
    assert f"expected stage {slot}, found {slot-1}" in check()
    release.STAGE = slot
    release.STAGED = False
    assert "Enable staging" in check()
    release.STAGED = True
    for key in ("LAUNCH_STAGE_LIMIT", "BURN_STAGE_LIMIT"):
        env[key] = slot
        assert "stop above" in check()
        env[key] = slot+1
    engine.DECOUPLEDIN = slot
    assert "No retained" in check()
    engine.DECOUPLEDIN = slot-1
    engine.STAGE = slot+1
    assert "No retained" in check()
    engine.STAGE = slot
    assert check() == "" and state["lander_launch_crew"] == 0
    env["flightPhase"] = "LAUNCH"
    crew.append("Scientist")
    assert check() == ""
    tagged.clear()
    env.update(flightPhase="HOP")
    env["SHIP"].BODY.NAME = "Minmus"
    assert check() == ""
    crew.clear()
    assert "EVA" in check()
    state.clear()
    assert "unavailable" in check()


def checkout(cfg, tundra):
    import math
    from check_shape_floor_handoff import fixture as shape_fixture, execute, Zero
    from check_sample_return import solar_fixture, bind, Record, V
    from check_relay_constellation import invoke

    source = (ROOT / "lib/onion_checkout.ks").read_text()
    env, saved, kerbin = solar_fixture()
    kerbin.NAME, kerbin.ATM.EXISTS = "Kerbin", True
    ship = env["SHIP"]
    crew = Items([NS(NAME="Val")])
    pod = NS(UID="pod", ISDECOUPLED=False, ISTYPE=lambda name:name=="Separator")
    ship.CREW, ship.ROOTPART = lambda:crew, pod
    parking = cfg["PARKING_ALT"]
    assert cfg["DEPART_PE"] == parking
    ship.ORBIT = NS(BODY=kerbin,HASNEXTPATCH=False,ECCENTRICITY=0,SEMIMAJORAXIS=kerbin.RADIUS+parking)
    ship.STATUS = "ORBITING"
    ship.PERIAPSIS = ship.APOAPSIS = ship.ALTITUDE = cfg["PARKING_ALT"]
    saved.update(vehicle="4A1", mission_id="kerbin_checkout", launch_time=500)
    events = []
    env.update(cfg, stateGetNum=saved.get, SEQUENCE=Items(cfg["SEQUENCE"]), flightPhase="PRELAUNCH",
               BOOT_LIB_RAN=Items(["sample_storage"]), sampleOnionReady=lambda require: not require,
               ADDONS=NS(TR=NS(AVAILABLE=True,ISVERTWOTWO=True)),
               mLogError=lambda *_:None, mLogSummary=lambda *_:None, yieldToPrompt=lambda:events.append("hold"),
               xferSeq=Items(cfg["SEQUENCE"]), nextPhase=lambda _:events.append("advance"),
               ETA=NS(APOAPSIS=2800), kacEnsureAlarm=lambda *args:events.append("alarm") or "ap",
               enterSolarCoast=lambda *args:events.append("solar") or 1, DELETEALARM=lambda key:events.append(key))
    bind(env,source,invoke)
    gate = (ROOT / "lib/crew_lander.ks").read_text()
    crew.clear()
    assert "one Kerbal" in invoke(gate,"crewLanderCheck",env,"PRELAUNCH")
    crew.append(NS(NAME="Val"))
    assert invoke(gate,"crewLanderCheck",env,"PRELAUNCH") == ""
    rp, ra = kerbin.RADIUS + parking, kerbin.RADIUS + cfg["DEPART_AP"]
    boost = math.sqrt(kerbin.MU / rp) * (math.sqrt(2 * ra / (rp + ra)) - 1)
    required = boost + cfg["SHAPE_RESERVE_DV"]
    env["STAGE"].DELTAV.VACUUM = required - 1
    assert not env["checkoutShapeReady"]()
    env["STAGE"].DELTAV.VACUUM = required + 1
    assert env["checkoutShapeReady"]()
    env["ADDONS"].TR.AVAILABLE = False
    assert not env["checkoutShapeReady"]()
    env["ADDONS"].TR.AVAILABLE = True
    # Replay each flight leg with real tangent nodes and two-body propagation.
    sim, goals, steps, burns, call = shape_fixture(kerbin,parking,parking)
    sim.update(cfg,xferSeq=Items(cfg["SEQUENCE"]),LIST=env["LIST"],LEXICON=env["LEXICON"],SHAPE_INC=-1,SHAPE_LAN=-1,SHAPE_AOP=-1,SHAPE_BURN_TOLERANCE=-1)
    sim["SHIP"].DELTAV.VACUUM=1700
    goals.update(call("shapeTargetsWithPrefix",prefix="DEPART_"))
    sim.update(phaseLabel="DEPARTURE_SHAPE",prefix="DEPART_")
    execute("_runShapePhase",sim)
    assert steps[-1]=="advance" and abs(sim["SHIP"].PERIAPSIS-parking)<2000
    ship.APOAPSIS = sim["SHIP"].APOAPSIS
    assert ship.APOAPSIS > 1500000 and len(burns)==1 and abs(burns[0]-boost)<0.1
    ship.ORBIT.SEMIMAJORAXIS = 600000+(ship.APOAPSIS+ship.PERIAPSIS)/2
    def wait(body, wake, poll, alarm, flow, health, stay):
        assert body==kerbin and stay and health and alarm=="ap"
        events.append("wait")
    env["waitUntilOrSOI"]=wait
    env["phaseAltitudeCheck"]()
    assert events==["alarm","solar","wait","ap","hold"] and "checkout_crossing" not in saved
    assert not env["checkoutReturnReady"]()
    ship.ALTITUDE=1500000
    env["phaseAltitudeCheck"]()
    assert events[-1]=="advance" and env["checkoutReturnReady"]()
    ship.APOAPSIS=parking
    assert not env["checkoutReturnReady"]()
    ship.APOAPSIS=sim["SHIP"].APOAPSIS
    saved["launch_time"]=501
    assert not env["checkoutReturnReady"]()
    saved["launch_time"]=500
    crew[0].NAME="Bill"
    assert not env["checkoutReturnReady"]()
    crew[0].NAME="Val"
    saved.update(phase="DESCENT", atmo_deorbit_plan=Record(phase="KSC_DEORBIT",mission="kerbin_checkout",launch=500))
    ship.ALTITUDE=parking
    assert not env["checkoutRelease"]()  # still in orbit
    ship.PERIAPSIS=cfg["REENTRY_PE"]
    env.update(aerobrakeApEntryEta=lambda height:2500,
               scienceEntryWait=lambda wake,label:events.append(wake))
    env["checkoutEntryCoast"]()
    assert events[-1]==env['TIME'].SECONDS+2200
    before=list(events)
    env["aerobrakeApEntryEta"]=lambda height:90
    env["checkoutEntryCoast"]()
    assert events==before
    checkout_separation(env,saved,ship,pod)
    ship.ALTITUDE=parking
    print("PASS: 4A1 crew, active fuel, checkout boost, measured altitude, direct entry coast and one-shot Onion release")

    # Tundra first, then lower Pe and Ap in that order.
    assert tundra["SEQUENCE"][5:] == ["SHAPE","ALTITUDE_CHECK","SCIENCE_OPS","DEPARTURE_SHAPE",
                                      "KSC_DEORBIT","DESCENT","DONE"]
    assert tundra["SCIENCE_OPS_HOLD"] and tundra["LAUNCH_INCLINATION"] == tundra["SHAPE_INC"]
    for sign in (-1, 1):
        assert 63 <= tundra["SHAPE_INC"] + sign*tundra["SHAPE_ANG_TOL"] <= 64
        assert 260 <= tundra["SHAPE_AOP"] + sign*tundra["SHAPE_AOP_TOL"] <= 280
        axis = kerbin.RADIUS + (tundra["SHAPE_AP"]+tundra["SHAPE_PE"])/2 + sign*tundra["SHAPE_ALT_TOL"]
        assert 21118 <= 2*math.pi*math.sqrt(axis**3/kerbin.MU) <= 21980
    saved.clear()
    saved.update(vehicle="4A1",mission_id="kerbin_tundra_north",launch_time=600)
    env.update(tundra, SEQUENCE=Items(tundra["SEQUENCE"]), xferSeq=Items(tundra["SEQUENCE"]))
    pod.ISDECOUPLED=False
    crew.clear()
    ship.PARTS=Items([NS(HASMODULE=lambda name:name=="ModuleCommand")])
    assert "command module" in invoke(gate,"crewLanderCheck",env,"PRELAUNCH")
    ship.PARTS.append(ship.PARTS[0])
    assert not invoke(gate,"crewLanderCheck",env,"PRELAUNCH") and env["_checkoutCrew"]()
    crew.append(NS(NAME="Val"))
    assert not env["_checkoutCrew"]()
    assert not invoke(gate,"crewLanderCheck",env,"PRELAUNCH")
    crew.clear()
    assert not env["_checkoutCrew"]()
    crew.append(NS(NAME="Val"))
    ship.APOAPSIS,ship.PERIAPSIS=tundra["SHAPE_AP"],tundra["SHAPE_PE"]
    ship.ALTITUDE=ship.PERIAPSIS
    ship.ORBIT.SEMIMAJORAXIS=kerbin.RADIUS+(ship.APOAPSIS+ship.PERIAPSIS)/2
    env.update(shapeTargets=lambda:tundra,shapeConverged=lambda _:False)
    env["STAGE"].DELTAV.VACUUM=1200
    env["phaseAltitudeCheck"]()
    assert events[-1]=="hold" and not env["checkoutShapeReady"]()
    env["shapeConverged"]=lambda _:True
    env["phaseAltitudeCheck"]()
    assert events[-1]=="advance" and not env["checkoutReturnReady"]()
    env["STAGE"].DELTAV.VACUUM=1050
    assert not env["checkoutShapeReady"]()
    env["STAGE"].DELTAV.VACUUM=1110
    assert env["checkoutShapeReady"]()
    assert env["SHAPE_RESERVE_DV"] == 120
    # Reboot in the transfer ellipse. Only the circularization remains.
    ship.PERIAPSIS=tundra["DEPART_PE"]
    ship.ORBIT.SEMIMAJORAXIS=kerbin.RADIUS+(ship.APOAPSIS+ship.PERIAPSIS)/2
    env["STAGE"].DELTAV.VACUUM=850
    assert env["checkoutShapeReady"]()
    ship.PERIAPSIS=tundra["SHAPE_PE"]
    sim,goals,steps,burns,call=shape_fixture(kerbin,ship.PERIAPSIS,ship.APOAPSIS)
    sim.update(tundra,xferSeq=Items(tundra["SEQUENCE"]),LIST=env["LIST"],LEXICON=env["LEXICON"],SHAPE_RESERVE_DV=env["SHAPE_RESERVE_DV"],SHAPE_BURN_TOLERANCE=-1,
               phaseLabel="DEPARTURE_SHAPE",prefix="DEPART_",_shapeCombinedApsides=lambda _:Zero(0))
    sim["SHIP"].DELTAV.VACUUM=1500
    goals.update(call("shapeTargetsWithPrefix",prefix="DEPART_"))
    assert goals==dict(AP=110000,PE=110000)
    execute("_runShapePhase",sim)
    assert steps[-1]=="advance" and len(burns)==2 and 975<sum(burns)<985, (steps,burns)
    ship.PERIAPSIS,ship.APOAPSIS=sim["SHIP"].PERIAPSIS,sim["SHIP"].APOAPSIS
    assert env["checkoutReturnReady"]()
    saved.update(phase="DESCENT",atmo_deorbit_plan=Record(phase="KSC_DEORBIT",mission="kerbin_checkout",launch=600))
    ship.PERIAPSIS=tundra["REENTRY_PE"]
    ship.ALTITUDE=110000
    assert not env["_checkoutEntryOwned"]()
    saved["atmo_deorbit_plan"]["mission"]="kerbin_tundra_north"
    assert env["_checkoutEntryOwned"]() and not env["_checkoutCanRelease"](53000,False)
    checkout_separation(env,saved,ship,pod)
    print("PASS: Tundra crew continuity, visit, two-burn return, active fuel reserve and release ownership")


def checkout_separation(env,saved,ship,pod):
    """Replay 3.11's wake height and a high-speed pass with simulated wheel response."""
    import math
    from check_sample_return import V
    ship.SRFRETROGRADE,ship.UP=NS(FOREVECTOR=V((1,0,0))),NS(VECTOR=V((0,1,0)))
    ship.FACING=NS(FOREVECTOR=ship.SRFRETROGRADE.FOREVECTOR)
    env.update(fixture_unlock=lambda:None,COS=lambda x:math.cos(math.radians(x)),
               SIN=lambda x:math.sin(math.radians(x)),AEROBRAKE_AP_MAX_Q=.1)
    env['KUNIVERSE'].DEBUGLOG=lambda *_:None
    for fault in ('slow','fast','boundary','late','late-align','below-floor','ascending','pressure','off-axis',
                  'abort','node','cutoff','changed','unconfirmed','wrong-crew'):
        saved.pop("checkout_release",None)
        ship.ALTITUDE={'late':49900,'late-align':49900,'below-floor':34999}.get(fault,100447)
        ship.VERTICALSPEED=100 if fault=='ascending' else -100
        ship.AIRSPEED={'fast':2701,'boundary':2700}.get(fault,2218.7)
        ship.Q=.15 if fault=='pressure' else .01
        pod.ISDECOUPLED=False
        locks,fired=[],[]
        def steer(lock):
            locks.append(lock)
            ship.FACING.FOREVECTOR=(env["_sampleSideAim"]() if "_sampleSideAim" in lock
                                    else ship.SRFRETROGRADE.FOREVECTOR)
            if fault in ('off-axis','late-align'):ship.FACING.FOREVECTOR=ship.UP.VECTOR
        def step(dt):
            env['TIME'].SECONDS+=dt
            if fired:return
            if fault=='late-align':ship.FACING.FOREVECTOR=ship.SRFRETROGRADE.FOREVECTOR
            if ship.ALTITUDE>70000:ship.ALTITUDE=70000
            elif ship.ALTITUDE>55000:ship.ALTITUDE=55000
            else:ship.ALTITUDE-=100*dt
            if ship.ALTITUDE<53000 and fault=='boundary':ship.AIRSPEED=2800
            if ship.ALTITUDE<=53100:
                if fault=='abort':env['ABORT']=True
                if fault=='node':env['HASNODE']=True
                if fault=='wrong-crew':saved['checkout_crew']='stranger'
        def persist(key,value):
            saved[key]=value
            if fault=='changed' and key=='checkout_release':env['HASNODE']=True
        def fire(event):
            assert event=="Decouple" and saved["checkout_release"]==saved["launch_time"]
            fired.append(ship.ALTITUDE)
            if fault!="unconfirmed":pod.ISDECOUPLED=True
        pod.GETMODULE=lambda _:NS(DOEVENT=fire)
        env.update(stateSet=persist,fixture_wait=step,fixture_lock=steer,thrustCutoffOk=lambda:fault!='cutoff')
        crew=saved['checkout_crew']
        ok=fault in ('slow','fast','boundary','late','late-align')
        assert env['checkoutRelease']()==ok,(fault,fired,locks)
        if ok or fault=='unconfirmed':
            assert fired==[{'fast':53000,'late':49900,'late-align':49890}.get(fault,50500)],(fault,fired)
            assert 'SRFRETROGRADE' in locks[-1]
            if not fault.startswith('late'):assert any('_sampleSideAim' in lock for lock in locks)
            assert env['checkoutRelease']()==ok and len(fired)==1
        else:
            assert not fired,(fault,fired)
        env.update(ABORT=False,HASNODE=False,stateSet=saved.__setitem__)
        saved['checkout_crew']=crew
    pod.ISDECOUPLED=False
    saved.pop('checkout_release',None)


def checkout_reboot(tundra):
    """Replay 3.11's two saved orbits through the real phase entry and pre-ignition gate."""
    import math
    from check_sample_return import solar_fixture, bind
    from check_survey_orbit import Orbit, Node
    from check_relay_constellation import invoke
    from check_shape_precision import execute

    checkout_source = (ROOT/"lib/onion_checkout.ks").read_text()
    shape = (ROOT/"lib/orbit_shape.ks").read_text()
    executor = (ROOT/"lib/maneuver.ks").read_text()
    for fault in ("set-pe","set-ap","vector","edit","time","late","unpaid","cap","total","reserve",
                  "foreign","started","extra","wrong-way","abort","other-target","late-edit","late-abort"):
        env,saved,body=solar_fixture()
        body.NAME,body.ATM.EXISTS,body.SOIRADIUS=Text("Kerbin"),True,84159286
        ship=env["SHIP"]
        if fault=="set-ap":
            a,e,mean,epoch=2607444.196858216,.7276348217942805,3.1782588080568206,9588493.859569468
            ut,dv,lead,spent=9595450.356481941,701.09749596087431,46.37,1715.5881969959723
        else:
            a,e,mean,epoch=2661358.433281623,.6926361126408731,3.489611791723104,9574699.665313717
            ut,dv,lead,spent=9588411.708888996,28.84195392397146,2.03,1014.4907008496165
        rp=a*(1-e)
        ship.ORBIT=Orbit(body,(rp,0,0),(0,math.sqrt(body.MU*(1+e)/rp),0),epoch)
        ship.ORBIT.mean=mean
        ship.STATUS="ORBITING"
        ship.PERIAPSIS,ship.APOAPSIS=ship.ORBIT.PERIAPSIS,ship.ORBIT.APOAPSIS
        ship.CREW,ship.ROOTPART=lambda:Items(),NS(UID="pod")
        env["TIME"].SECONDS=ut-838
        nd=Node(env,ut,0,0,-dv)
        env["fixture_add"](nd)
        launch=9529796.62007066
        saved.update(phase="DEPARTURE_SHAPE",vehicle="4A1",mission_id="kerbin_tundra_north",
                     launch_time=launch,checkout_pod="pod",checkout_crew="",lander_launch_crew=0,
                     checkout_crossing=launch,shape_budget_id="Kerbin:"+str(launch),shape_budget_spent=spent,
                     burn_phase="DEPARTURE_SHAPE",burn_pending="true",burn_started="false",
                     burn_body="Kerbin",burn_mission_id="kerbin_tundra_north",burn_launch_time=launch,
                     burn_node_time=ut,burn_start_time=ut-lead,burn_dv=dv+1e-7)
        events=[]
        bind(env,checkout_source,invoke)
        env["shapeScheduled"]=lambda *args:invoke(shape,"shapeScheduled",env,*args)
        def run_shape(phase,prefix):
            env.update(phaseLabel=phase,prefix=prefix)
            execute("_runShapePhase",env)
        env.update(tundra,xferSeq=Items(tundra["SEQUENCE"]),stateGetNum=saved.get,
                   ADDONS=NS(TR=NS(AVAILABLE=True,ISVERTWOTWO=True)),sampleOnionReady=lambda _:True,
                   mLogError=lambda *_:None,mLogSummary=lambda *_:None,fixture_delegate=lambda f:f,
                   yieldToPrompt=lambda:events.append("hold"),nextPhase=lambda _:events.append("advance"),
                   shapePeFloor=lambda:80000,_peFloor=lambda:80000,_shapePlanningReady=lambda:True,
                   shapeTargetsWithPrefix=lambda _:env["LEXICON"]("AP",110000,"PE",110000),
                   shapeConverged=lambda _:abs(ship.APOAPSIS-110000)<2000,
                   shapeNextBurn=lambda _:events.append("plan") or 0,
                   shapeErrors=lambda _:None,orbitSummary=lambda:None,MAX_SHAPE_BURNS=12,
                   SHAPE_BURN_TOLERANCE=-1,_shapeRecoverResidual=lambda _:False,
                   maneuverBurnInterrupted=lambda:invoke(executor,"maneuverBurnInterrupted",env),
                   _shapeInterruptedHold=lambda phase:invoke(shape,"_shapeInterruptedHold",env,phase),
                   _runShapePhase=run_shape)
        if fault=="vector":saved["burn_checkout_node"]=Items([ut,0,0,-dv])
        if fault=="edit":saved["burn_checkout_node"]=Items([ut,1,0,-dv])
        if fault=="time":nd.TIME+=1
        if fault=="late":env["TIME"].SECONDS=ut-lead-59
        if fault=="unpaid":saved["shape_budget_spent"]=0
        if fault=="cap":env["SHAPE_DV_CAP"]=20
        if fault=="total":env["SHAPE_TOTAL_DV_CAP"]=1000
        if fault=="reserve":env["STAGE"].DELTAV.VACUUM=849
        if fault=="foreign":saved["burn_launch_time"]-=1
        if fault=="started":saved["burn_started"]="true"
        if fault=="extra":env["ALLNODES"].append(nd)
        if fault=="wrong-way":nd.PROGRADE=dv
        if fault=="abort":env["ABORT"]=True
        if fault=="other-target":env.update(DEPART_PE=125000,DEPART_AP=125000)
        def burn(limit,guard,retain):
            assert retain and limit==0 and env["NEXTNODE"] is nd
            env["TIME"].SECONDS=ut-lead
            if fault=="late-edit":nd.NORMAL=1
            if fault=="late-abort":env["ABORT"]=True
            if not guard(nd):return False
            events.append("burn")
            ship.ORBIT=nd.ORBIT
            ship.PERIAPSIS,ship.APOAPSIS=ship.ORBIT.PERIAPSIS,ship.ORBIT.APOAPSIS
            env["fixture_remove"](nd)
            return True
        env["executeManeuver"]=burn
        before=saved.copy()
        invoke(shape,"phaseDepartureShape",env)
        assert saved==before,fault
        if fault=="set-ap":assert events==["burn","advance"],events
        elif fault in ("set-pe","vector"):assert events[:2]==["burn","plan"],events
        else:assert events==["hold"] and nd.alive and env["HASNODE"],(fault,events)
    print("PASS: 3.11 reboot resumes both apsis burns without a second debit, preserves unsafe or edited nodes")


def moon_return(cfg, body, reserve, parking):
    import check_surface_return as home
    assert cfg["SEQUENCE"][-6:] == ["LANDING_REVIEW","LAND_DEORBIT","LAND_ASSIST",
                                    "SURFACE_SCIENCE","SURFACE_REVIEW","SURFACE_RETURN_SETUP"]
    assert cfg["CAPTURE_INC"] == cfg["SHAPE_INC"] == 90
    assert cfg["SCIENCE_SURFACE_DWELL"] == 600 and cfg["SCIENCE_SURFACE_STORE"] == 1
    assert cfg["TARGET_DEORBIT_RESERVE_DV"] > cfg["HOP_RETURN_RESERVE_DV"] == cfg["SURFACE_RETURN_MIN_DV"] == reserve
    values = home.defaults()
    values.update(cfg,BODY_NAME=body.upper())
    ascent = read_settings(home.emit_profile("phaseSurfaceReturnSetup",values),home.defaults())
    assert ascent["SEQUENCE"] == ["PRELAUNCH","LAUNCH","PARK","RETURN_SETUP"]
    assert ascent["PARKING_ALT"] == parking and ascent["TARGET_"] == body.upper()
    assert ascent["LAUNCH_STAGE_LIMIT"] == ascent["BURN_STAGE_LIMIT"] == 2
    returned = read_settings(home.emit_profile("phaseReturnSetup",dict(ascent,targetPe=ascent["RETURN_PE"])),{})
    assert returned["SEQUENCE"] == ["ESCAPE","COAST","MCC","SAMPLE_ENTRY","SAMPLE_DESCENT","DONE"]
    assert returned["REENTRY_PE"] == 46000 and returned["DESCENT_RELEASE_ALT"] == 50500
    assert cfg["CAPSULE_KSC_DV"] == ascent["CAPSULE_KSC_DV"] == returned["CAPSULE_KSC_DV"] == 20
    assert cfg["AEROBRAKE_AP_BURN"] == 1 and cfg["AEROBRAKE_AP_RESERVE_DV"] == 10
    assert returned["BURN_STAGE_LIMIT"] == 2 and returned["AEROBRAKE_ARM_CHUTES"] == 1
    env, _, _, state = fixture()
    state.update(vehicle="4A1",lander_launch_crew=1)
    crew = Items(["Scientist"])
    env.update(ascent, STAGE=NS(NUMBER=2),LIBS_EXTRA=Items(),SEQUENCE=Items(ascent["SEQUENCE"]),
               SHIP=NS(BODY=NS(NAME=Text(body),ATM=NS(EXISTS=False)),CREW=lambda:crew,
                       PARTS=Items([NS(HASMODULE=lambda _:True)]*2)))
    for phase in ("PRELAUNCH","LAUNCH"):
        state["phase"]=env["flightPhase"]=phase
        assert env["missionExtraLibs"]()==["crew_lander"]
        assert env["run_body"](GATE)==""
        crew.clear()
        assert "EVA" in env["run_body"](GATE) and state["lander_launch_crew"]==1
        crew.append("Scientist")
    env["STAGE"].NUMBER=1
    assert "stage 2" in env["run_body"](GATE)
    print("PASS: 4A1 "+body+" science and hop reserves, ascent crew continuity and protected return profiles")


def onion_entry():
    from check_sample_return import ENTRY, Record, V, solar_fixture
    from check_relay_constellation import invoke

    for fault in ("ok", "assisted", "late-moon", "changed-patch", "crew-report", "rack-data", "failed-transfer", "pending",
                  "no-rack", "wrong-side", "wrong-core", "no-ablator", "no-chute", "unconfirmed", "transmitted"):
        env, saved, home = solar_fixture()
        ship = env["SHIP"]
        events = []
        def part(uid, parent, *modules):
            return NS(UID=uid, PARENT=parent, HASPARENT=parent is not None, DECOUPLEDIN=1, STAGE=1,
                      MODULES=Items(), HASMODULE=lambda m:m in modules)
        pod = part("pod", None, "ModuleAnchoredDecoupler", "ModuleAblator", "ModuleCommand")
        rack = part("rack", pod, "ModuleScienceExperiment")
        rack.CHILDREN = Items() if fault=="no-rack" else Items([part("tank", rack)])
        top = part("top", pod)
        cpu = part("cpu", rack if fault=="wrong-core" else pod)
        box = part("box", rack if fault=="wrong-side" else top, "ModuleScienceContainer")
        chute = part("chute", box, "ModuleParachute")
        chute.STAGE = 1 if fault=="no-chute" else 0
        data = Items([NS(TITLE="Mun Goo")])
        box.GETMODULE = lambda _:NS(DATA=data)
        pod.CHILDREN = Items([rack,top,cpu])
        pod.ISTYPE = lambda name:name=="Separator"
        pod.STAGED, pod.ISDECOUPLED = True, False
        pod.RESOURCES = Items([NS(NAME="Ablator", AMOUNT=0 if fault=="no-ablator" else 20)])
        def release(event):
            assert event=="Decouple" and saved["sample_capsule_attempt"]
            events.append("release")
            if fault!="unconfirmed":pod.ISDECOUPLED=True
        def module(name):
            assert name=="ModuleAnchoredDecoupler"
            return NS(HASEVENT=lambda e:e=="Decouple", DOEVENT=release)
        pod.GETMODULE = module
        ship.ROOTPART, ship.PARTS = pod, Items([pod,rack,top,cpu,box,chute])
        ship.PARTSNAMED = lambda n:Items([box]) if n=="ScienceBox" else Items()
        ship.PARTSTAGGED = lambda _:Items()
        home.NAME = "Kerbin"
        ship.ORBIT = NS(BODY=home,HASNEXTPATCH=False,ECCENTRICITY=.91)
        ship.PERIAPSIS, ship.ALTITUDE, ship.VERTICALSPEED, ship.Q = 46000,400000,-100,0
        ship.FACING = ship.SRFRETROGRADE = NS(FOREVECTOR=V((1,0,0)))
        saved.update(vehicle="4A1",mission_id="kerbin_return",launch_time=500,phase="SAMPLE_ENTRY",
                     sample_manifest=Record({"Mun Goo":1}),
                     sample_plan=Record(core="cpu",mission="kerbin_return",capsule="pod",
                                        launch=500,releaseAlt=0,firstPass=False))
        def coast(_):
            events.append("wait")
            if fault=="transmitted":data.clear()
            if fault=="changed-patch":ship.ORBIT.NEXTPATCHETA=100
        env.update(CORE=NS(PART=cpu),stateGetNum=saved.get,REENTRY_PE=46000,CAPSULE_KSC_DV=0,
                   AEROBRAKE_AP_BURN=0,AEROBRAKE_REENTRY_DIR="RETROGRADE",AEROBRAKE_AP_MAX_Q=.1,
                   AEROBRAKE_CORRECTION_PE_MIN=45500,AEROBRAKE_CORRECTION_PE_MAX=46500,
                   _aerobrakeSolarWait=coast,_aerobrakeOrient=lambda:events.append("aim"),
                   aerobrakeApEntryEta=lambda _:300,thrustCutoffOk=lambda:True,
                   aerobrakeEntryOnly=lambda:False,phaseAerobrake=lambda:events.append("entry"),
                   mLogError=lambda *_:None,yieldToPrompt=lambda:events.append("hold"))
        assert bool(env["sampleOnionReady"]()) == (fault not in ("no-rack","wrong-side","wrong-core","no-ablator","no-chute")),fault
        if fault=="transmitted":
            # 3.2 had 15 boxed titles and one previously transmitted EVA report.
            from check_surface_return import SETUP
            saved.update(phase="RETURN_SETUP",sample_manifest=Record({"EVA Report from Minmus' Midlands":1}))
            data[:]=[NS(TITLE="title "+str(i)) for i in range(15)]
            env.update(RETURN_SEQUENCE=Items(["SAMPLE_ENTRY","SAMPLE_DESCENT"]),
                       RETURN_DESCENT_RELEASE_ALT=50500,RETURN_PE_MIN=45500,RETURN_PE=46000,
                       RETURN_PE_TOLERANCE=500,RETURN_BURN_STAGE_LIMIT=2,STAGE=NS(NUMBER=2),
                       RETURN_REENTRY_DIR="RETROGRADE")
            assert invoke(SETUP,"_returnCapsuleReady",env)
            assert env["sampleSurfaceStored"](False)
            saved["phase"]="SAMPLE_ENTRY"
        if fault in ("crew-report","rack-data","failed-transfer","pending"):
            def experiment(part,title):
                part.MODULES=Items(["ModuleScienceExperiment"])
                exp=NS(ISTYPE=lambda kind:kind=="ScienceExperimentModule",HASDATA=True,DATA=Items([NS(TITLE=title)]))
                part.GETMODULEBYINDEX=lambda _:exp
            experiment(pod,"Mun high crew report")
            experiment(rack,"Mun Goo" if fault in ("crew-report","pending") else "Mun orbital materials")
            if fault=="pending":
                saved["science_flight_pending"]=Record({"pod:0":"deploying"})
            def collect():
                events.append("collect")
                if fault=="rack-data":
                    data.append(NS(TITLE="Mun orbital materials"))
            box.GETMODULE=lambda _:NS(DATA=data,COLLECTALL=collect)
            assert not env["sampleSurfaceStored"](False) and not events
        if fault=="ok":
            lookup = ship.PARTSNAMED
            ship.PARTSNAMED = lambda _:Items()
            assert env["sampleOnionReady"](False) and not env["sampleOnionReady"]()
            ship.PARTSNAMED = lookup
        if fault in ("late-moon","changed-patch"):
            ship.ORBIT.HASNEXTPATCH=True
            ship.ORBIT.NEXTPATCH=NS(BODY=NS(NAME="Mun",HASBODY=True,BODY=home))
            ship.ORBIT.NEXTPATCHETA=200000
            env["ETA"]=NS(PERIAPSIS=379)
        if fault in ("assisted","late-moon","changed-patch","crew-report","rack-data","failed-transfer","pending","transmitted"):
            saved["sample_plan"].update(releaseAlt=50500,firstPass=True)
            ship.NAME="4A1"
            ship.AIRSPEED=2780
            def assist(*args):
                assert args==(70000,45500,46500,46000,55000)
                events.append("assist")
                ship.ALTITUDE=53000
                return Record(OK=True,REASON="forecast")
            env["KUNIVERSE"].DEBUGLOG=lambda *_:None
            env.update(STAGE=NS(NUMBER=2), BURN_STAGE_LIMIT=2, LOG_ARCHIVE_DEFERRED=0,
                       AEROBRAKE_AP_BURN=1,AEROBRAKE_AP_STAGE_TAGS=Items(),
                       aerobrakeApRecover=lambda:True,aerobrakeStow=lambda:None,
                       aerobrakeApAssist=assist,_sampleGate=0,_sampleTurning=False,
                       _sampleReleaseOnDescent=lambda:invoke(ENTRY,"_sampleReleaseOnDescent",env))
        env["phaseSampleEntry"]()
        if fault in ("ok","assisted","late-moon","crew-report","rack-data","transmitted"):
            if fault!="ok":
                expected={"Mun Goo":1}
                if fault=="rack-data":
                    assert events.pop(2)=="collect"
                    assert data[-1].TITLE=="Mun orbital materials"
                if fault=="transmitted":
                    assert not data and not env["sampleStored"]()
                    expected={"EVA Report from Minmus' Midlands":1}
                assert events.pop(2)=="assist" and saved["sample_manifest"]==expected

            assert events==["wait","aim","release","entry"],events
            env["phaseSampleEntry"]()
            assert events==["wait","aim","release","entry","entry"]
        else:
            if fault=="changed-patch":assert events==["wait","hold"]
            if fault in ("pending","failed-transfer"):
                assert events.count("collect")==int(fault=="failed-transfer") and "assist" not in events
                assert saved["sample_manifest"]=={"Mun Goo":1}
            if fault=="unconfirmed":env["phaseSampleEntry"]()
            assert "entry" not in events and events[-1]=="hold" and events.count("release")==int(fault=="unconfirmed"),(fault,events)
    print("PASS: Onion returns after manual transmission, retains hardware, fresh collection, separation and reboot interlocks")


def mun_touchdown(profile):
    # 4A1-Mun-Lander2.2, UT 7834292.4. Replay the final translation and
    # descent on flat ground with ideal attitude. No contact/leg physics.
    from check_landing_braking import fixture as landing_fixture, call, Vec

    def replay(settings):
        gravity, accel, dt = 1.528, 8.04, .16
        env, ctx = landing_fixture(gravity=gravity, twr=accel/gravity, height=14.28)
        env.update(settings)
        env.update(lmGravity=lambda: gravity, _landingFinalTerrainCheck=lambda *_: None,
                   lmHoverSteering=lambda *args: call("lmHoverSteering",env,*args))
        env["SHIP"].UP = NS(VECTOR=ctx["UP_VEC"])
        ctx.update(STATE="HOVER_REFINE", HOVER_HOLD_BOTTOM=14.28, HOVER_REFINED=False,
                   downrange=55., SOLAR_MODE="hold")
        velocity = Vec((.096,0,-2.79))
        for tick in range(400):
            env["TIME"].SECONDS = tick*dt
            ctx.update(POSITION=Vec((0,0,ctx["height"])), H_VEL=Vec((velocity[0],0,0)),
                       H_SPEED=abs(velocity[0]), V_SPEED=velocity[2], DOWN_SPEED=max(0,-velocity[2]))
            hover = ctx["STATE"] == "HOVER_REFINE"
            call("_landingHoverRefineTick" if hover else "_landingVerticalTick",env,ctx)
            if hover and ctx["STATE"] == "VERTICAL_DESCENT":
                assert tick*dt < env["LANDING_HOVER_REFINE_MAX_TIME"]
                assert ctx["H_SPEED"] <= env["LANDING_HOVER_REFINE_ACCEPT_HSPEED"]
            a = ctx["steering"]*(accel*ctx["TARGET_THROTTLE"]) - Vec((0,0,gravity))
            delta = velocity*dt + a*.5*dt**2
            velocity = velocity + a*dt
            ctx["height"] += delta[2]
            ctx["downrange"] -= delta[0]
            if ctx["height"] <= 0:
                assert ctx["STATE"] == "VERTICAL_DESCENT"
                return abs(ctx["downrange"]), abs(velocity[0]), -velocity[2]
        raise AssertionError("terminal descent stalled")

    original = replay({})
    revised = replay(profile)
    assert 20 < original[0] < 23 and 1.9 < original[2] < 2.1, original
    assert revised[0] < 10 and revised[1] < .15 and .95 < revised[2] < 1.05, revised
    print("PASS: 4A1 Mun flat-ground replay, miss %.1f -> %.1f m, descent %.1f -> %.1f m/s"
          % (original[0], revised[0], original[2], revised[2]))


if __name__ == "__main__":
    onion, pea = profiles("4A1"), profiles("4A2")
    checkout(onion["kerbin_checkout"],onion["kerbin_tundra_north"])
    checkout_reboot(onion["kerbin_tundra_north"])
    moon_return(onion["mun_lander_return"], "Mun", 1100, 10000)
    mun_touchdown(onion["mun_lander_return"])
    moon_return(onion["minmus_lander"], "Minmus", 700, 15000)
    onion_entry()
    for mission in pea:
        common = onion[mission].keys() & pea[mission].keys()
        if mission in ("minmus_lander","kerbin_checkout"):
            assert pea[mission].keys() <= common
            common -= {"SEQUENCE","LIBS_EXTRA"}
        else:
            assert onion[mission].keys() == pea[mission].keys()
        differences = {k for k in common
                       if onion[mission].get(k) != pea[mission].get(k)}
        assert differences <= {"PARKING_ALT", "LAUNCH_STAGE_LIMIT", "BURN_STAGE_LIMIT", "LANDING_STAGE_LIMIT",
                               "CAPTURE_PE", "CAPTURE_MIN_PE", "TARGET_AP", "TARGET_PE", "SHAPE_AP", "SHAPE_PE"}
    for configs in (onion, pea):
        departures(configs["minmus_lander"])
    print("PASS: 4A test routes, offline profiles, stage boundaries and EVA count")
