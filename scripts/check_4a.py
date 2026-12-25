"""Exercise 4A mission selection, offline reuse and the surface departure guard."""
from types import SimpleNamespace as NS

from check_boot_install import Items, Text, fixture
from check_codebase import ROOT, function_body
from check_surface_return import read_settings

GATE = function_body((ROOT / "lib/crew_lander.ks").read_text(), "crewLanderCheck")


def profiles(vehicle):
    settings = {}
    for name in ("kerbin_checkout", "minmus_orbit", "minmus_lander"):
        env, files, events, state = fixture()
        for path in (f"craft/{vehicle}.ks", f"missions/{vehicle}/{name}.ks"):
            files["0:/" + path] = (ROOT / path).read_text()
        cfg = read_settings(files["0:/" + path], {})
        assert cfg.pop("MISSION_ID") == name and vehicle in cfg.pop("MISSION_NAME")
        settings[name] = cfg
        state.update(phase="PRELAUNCH")
        for linked in (True, False):
            events.clear()
            env["HOMECONNECTION"].ISCONNECTED = linked
            env["bootLibLoad"](Text("craft/" + vehicle))
            assert "crewLanderCheck(flightPhase)" in env.pop("loaded_main")
            assert env["bootApplyMissionConfig"](Text(vehicle), Text(name), linked)
            assert env["TARGET_"] == ("KERBIN" if name == "kerbin_checkout" else "MINMUS")
            assert env["SEQUENCE"] == cfg["SEQUENCE"] and state["phase"] == "PRELAUNCH"
            if not linked:
                assert all(e[0] == "run" and e[1].startswith("1:/") for e in events)
        assert env["missionExtraLibs"]() == ["crew_lander"]
        state["phase"] = "PARK"
        assert not env["missionExtraLibs"]()
        env["SEQUENCE"] = Items(["HOP", "LAND_ASSIST", "HOP_REVIEW"])
        state["phase"] = "HOP"
        assert env["missionExtraLibs"]() == ["crew_lander"]
        assert cfg["LAUNCH_STAGE_LIMIT"] == cfg["BURN_STAGE_LIMIT"] == (3 if vehicle == "4A1" else 2)
        assert cfg["AUTO_TRANSMIT"] == cfg["COAST_AUTO_WARP"] == 0
    local = settings["kerbin_checkout"]["SEQUENCE"]
    orbit = settings["minmus_orbit"]["SEQUENCE"]
    land = settings["minmus_lander"]
    assert local[-2:] == ["PARK", "DONE"] and "XING" not in local
    assert orbit == local[:-1] + ["XING", "BPLANE", "COAST_1HALF", "REFINE_BPLANE",
                                 "COAST_2HALF", "CAPTURE", "SHAPE", "DONE"]
    assert land["SEQUENCE"] == orbit[:-1] + ["LANDING_REVIEW", "LAND_DEORBIT", "LAND_ASSIST", "DONE"]
    assert land["LANDING_STAGE_LIMIT"] == land["LAUNCH_STAGE_LIMIT"] - 1 and land["LANDING_TARGET_REVIEW_REQUIRED"]
    assert land["LANDING_RELEASE_DECOUPLER_TAG"] == "lander_decoupler"
    assert all(land[k] == v for k, v in settings["minmus_orbit"].items() if k != "SEQUENCE")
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


if __name__ == "__main__":
    onion, pea = profiles("4A1"), profiles("4A2")
    for mission in onion:
        differences = {k for k in onion[mission].keys() | pea[mission].keys()
                       if onion[mission].get(k) != pea[mission].get(k)}
        assert differences <= {"LAUNCH_STAGE_LIMIT", "BURN_STAGE_LIMIT", "LANDING_STAGE_LIMIT"}
    for configs in (onion, pea):
        departures(configs["minmus_lander"])
    print("PASS: 4A test routes, offline profiles, stage boundaries and EVA count")
