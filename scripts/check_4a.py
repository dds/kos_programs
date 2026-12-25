"""Exercise 4A mission selection, offline reuse and the surface departure guard."""
from types import SimpleNamespace as NS

from check_boot_install import Items, Text, fixture
from check_codebase import ROOT, function_body
from check_surface_return import read_settings

GATE = function_body((ROOT / "lib/crew_lander.ks").read_text(), "crewLanderCheck")


def profiles(vehicle, pod):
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
            assert f'crewLanderCheck("{pod}"' in env.pop("loaded_main")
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
        assert cfg["LAUNCH_STAGE_LIMIT"] == cfg["BURN_STAGE_LIMIT"] == 2
        assert cfg["AUTO_TRANSMIT"] == cfg["COAST_AUTO_WARP"] == 0
    local = settings["kerbin_checkout"]["SEQUENCE"]
    orbit = settings["minmus_orbit"]["SEQUENCE"]
    land = settings["minmus_lander"]
    assert local[-2:] == ["PARK", "DONE"] and "XING" not in local
    assert orbit == local[:-1] + ["XING", "BPLANE", "COAST_1HALF", "REFINE_BPLANE",
                                 "COAST_2HALF", "CAPTURE", "SHAPE", "DONE"]
    assert land["SEQUENCE"] == orbit[:-1] + ["LANDING_REVIEW", "LAND_DEORBIT", "LAND_ASSIST", "DONE"]
    assert land["LANDING_STAGE_LIMIT"] == 1 and land["LANDING_TARGET_REVIEW_REQUIRED"]
    assert land["LANDING_RELEASE_DECOUPLER_TAG"] == "lander_decoupler"
    assert all(land[k] == v for k, v in settings["minmus_orbit"].items() if k != "SEQUENCE")
    return settings


def departures():
    env, _, _, state = fixture()
    release = NS(STAGE=1, STAGED=True, HASMODULE=lambda m: m == "ModuleDecouple")
    tagged, crew = Items(), Items()
    onion = NS(NAME="kv1Pod", TITLE=Text("KV-1 'Onion' Reentry Module"),
               HASMODULE=lambda m: m in ("ModuleCommand", "ModuleAnchoredDecoupler"))
    ar202 = NS(NAME="mumech.MJ2.AR202", TITLE=Text("AR202"), HASMODULE=lambda m: m == "ModuleCommand")
    parts = Items([onion])
    env.update(podName="kv1Pod", flightPhase="PRELAUNCH", SEQUENCE=Items(["PARK", "DONE"]),
               SHIP=NS(BODY=NS(NAME="Kerbin"), PARTS=parts, ROOTPART=onion, CREW=lambda: crew,
                       PARTSTAGGED=lambda tag: tagged if tag == "lander_decoupler" else Items()))
    check = lambda: env["run_body"](GATE)
    assert "command module" in check()
    parts.append(ar202)
    assert check() == "" and state["lander_launch_crew"] == 0
    onion.NAME = "kv1Pod(Clone)"
    assert check() == ""
    env["podName"] = "kv2Pod"
    assert "found 0" in check()
    env["podName"] = "kv1Pod"
    parts.append(NS(NAME="kv1Pod", TITLE=onion.TITLE, HASMODULE=onion.HASMODULE))
    assert "found 2" in check()
    parts.pop()
    env["SEQUENCE"].append("LAND_DEORBIT")
    assert "Tag" in check()
    tagged.append(release)
    release.STAGE = 0
    assert "stage 1" in check()
    release.STAGE = 1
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
    assert profiles("4A1", "kv1Pod") == profiles("4A2", "kv2Pod")
    departures()
    print("PASS: 4A test routes, offline profiles, stage boundaries and EVA count")
