# Cheap Airfields · 0.1 flight test

Sixteen unstaffed airfields for stock-scale Kerbin in KSP 1.12.5. Each uses one stock level 3 runway, a flattened 3.2 km radius terrain patch and a free SPH launch site. No new models, textures, DLLs, buildings or fuel services. Runways face east/west. The configured visibility range is 30 km.

## Installation

1. Quit KSP. Install [Kerbal Konstructs](https://github.com/KSP-RO/Kerbal-Konstructs/releases) and its dependency Custom PreLaunch Checks through CKAN. Use Module Manager for the optional navigation patches.
2. From the ZIP copy **GameData/CheapAirfields** into your KSP GameData folder. Check that the path ends in `GameData/CheapAirfields/ORM/ORM_Runway.cfg`. There is no dependency on KerbinSide or Making History.
3. Start with a sandbox save. In the SPH open the Kerbal Konstructs launch-site selector and select **ORM Orme**. The fields are configured open. Check KK difficulty settings if alternate sites are disabled. Inspect the ground and try a low-speed taxi before taking off east on 09. For a short flight from KSC, Orme is about 64 km southwest of KSC. For runway 27 the initial fix is about 45 km southwest of KSC at 2,133 m ASL. Allow room to turn west onto final.
4. To uninstall, recover or move any craft parked at these fields first, then quit KSP and remove the folder and any optional files or imported pins.

## Finding a field

* **Kramax Autopilot** gets 32 approaches named like `ORM Orme ILS 09`. Each follows a 4° path with fixes 23 and 13 km from the threshold, 25 m crossing height and a STOP point 2.2 km down the strip. Test a visual approach before trusting the autopilot with your aircraft.
* **NavUtil** supplies both directions for all 16 fields. With a craft at Kerbin, right-click the NavUtil toolbar icon and choose **Runway list**, or Alt-click **Next Runway** on the instrument. Select an approach such as `PIN Pinson 09` and a 4° glide path. Ordinary **Next Runway** skips distant fields by default. With a 100 km limit, Orme is the only new field near KSC. Uncheck **Don't show runways further than** in NavUtil settings to cycle through all fields. If a waypoint is active, deactivate it to leave INS mode before selecting a runway. The list follows the active craft's celestial body.
* **Waypoint Manager** users can copy `Optional/CustomWaypoints.CheapAirfields.cfg` into `GameData/WaypointManager/PluginData/CustomWaypoints/`. Back up the save, then in flight open Waypoint Manager → gear → **Import Custom Waypoints** → **CheapAirfields** → **Import** → **OK** once per save. The 16 pins mark runway centres. Use a pin for en-route guidance and switch to the matching NavUtil approach for final.
* **kOS** users can copy `Ships/Script/cmd/airfields.ks` into their archive's cmd folder. Run `RUNPATH("0:/cmd/airfields.ks").` for bearings and nearest field. Run `RUNPATH("0:/cmd/airfields.ks","ORM").` to sample terrain every 100 m along both approach centrelines and check the pad elevation. Both commands are read-only. They work even without the other navigation mods.

## Limits and field testing

I screened the locations against a [SCANsat-derived Kerbin height map](https://github.com/alonso49noob/koogle-kerbin) at roughly 1.84 km north-south resolution. It can miss small ridges. The terrain decals request scatter removal. Parallax objects, other scenery, physics colliders, runway lighting, launch orientation and actual terrain loading need checking in-game. The kOS terrain samples cannot certify that a strip is clear. Avoid rescaled Kerbin and terrain replacements. Keep a save backup if adding this to an existing career.

## Rebuilding

In the source directory, run `python3 test_pack.py` and `python3 build.py`. Python 3.9+ is sufficient. The generator uses the same coordinates for the runways, approach paths, pins and directory. The ZIP includes a table of all fields below.
