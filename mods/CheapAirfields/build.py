"""Build Cheap Airfields with stock Python 3.9+. No KSP files are needed."""
from math import asin, atan2, cos, degrees, radians, sin, tan
from pathlib import Path
from uuid import uuid5, NAMESPACE_URL
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parent
# Identifier, name, latitude, longitude and pavement centre ASL in metres.
# Keep identifiers stable across releases. Both KK and Waypoint Manager save UUIDs.
FIELDS = [
    ("ORM", "Orme",     -3.07617,  -80.06836, 500),
    ("PIN", "Pinson",    9.75586,  -79.36523, 470),
    ("VAL", "Valmont",  28.56445,  -58.97461, 405),
    ("BRU", "Brume",    49.13086,  -80.94727, 565),
    ("AUB", "Aube",     18.89648, -151.08398, 660),
    ("BOR", "Boreal",   58.44727, -155.12695, 500),
    ("ROC", "Rocaille",-52.99805, -135.96680, 660),
    ("CAP", "Cap Sud", -53.17383,  -23.11523, 440),
    ("MER", "Merle",   -28.74023,  -28.91602, 565),
    ("SOL", "Soleil",  -12.39258,   -2.02148, 530),
    ("LYS", "Lys",       9.22852,   20.47852, 845),
    ("VNT", "Ventoux",  41.57227,   63.54492, 660),
    ("AIG", "Aigle",    57.91992,   97.29492, 785),
    ("EST", "Estuaire", 36.29883,  148.97461, 470),
    ("LAC", "Lac Bleu",-15.73242,   99.40430, 625),
    ("DUN", "Dune",    -41.04492,   76.37695, 315),
]
RADIUS = 600000
THRESHOLD = 1100  # distance from centre to approach reference, inside the pavement
ICON = "KerbalKonstructs/Assets/kscRunwayIcon"


def node(kind, *children, **values):
    """Write KSP ConfigNodes with one value or brace per line."""
    body = [f"{k} = {v}" for k, v in values.items()]
    for child in children:
        body.extend(child.splitlines())
    return kind + "\n{\n" + "".join("\t" + line + "\n" for line in body) + "}\n"


def guid(code, purpose):
    return uuid5(NAMESPACE_URL, f"urn:cheapairfields:kerbin:{code}:{purpose}")


def field_configs(code, name, lat, lon, asl):
    group = "CheapAirfields_" + code
    yield "Center", node("KK_GroupCenter", Group=group, CelestialBody="Kerbin",
        Orientation="0,1,0", RadiusOffset=asl, Heading=90, ModelScale=1,
        SeaLevelAsReference=True, RefLatitude=lat, RefLongitude=lon)
    # KK uses the spelling Absolut. Seat the stock embankment in the level pad.
    yield "Pad", node("KK_MapDecal", Name=group, CelestialBody="Kerbin",
        Latitude=lat, Longitude=lon, Radius=3200, HeightMapName="height_KSC2",
        ColorMapName="None", RemoveScatter=True, UseAlphaHeightSmoothing=True,
        UseAbsolut=True, AbsolutOffset=asl-5, CullBlack=False, HeightMapDeformity=0,
        SmoothColor=0, SmoothHeight=0.2, Angle=90, Order=100000, Group=group)
    launch = node("LaunchSite", FacilityType="KKLaunchSite", OpenCost=0, CloseValue=0,
        FacilityName=name, LaunchPadTransform="End09/SpawnPoint",
        LaunchSiteName=f"{code} {name}", LaunchSiteAuthor="Cheap Airfields",
        LaunchSiteType="SPH", LaunchSiteIcon=ICON,
        LaunchSiteDescription=f"Runway 09/27 at {asl} m ASL. Depart east.",
        LaunchSiteLength=0, LaunchSiteWidth=0, LaunchSiteHeight=0,
        MaxCraftMass=0, MaxCraftParts=0, InitialCameraRotation=90,
        ILSIsActive=False, ToggleLaunchPositioning=False, OpenCloseState="Open",
        LaunchSiteIsHidden=False, Category="Runway")
    # The stock level 3 runway's collider centre is offset from the prefab origin.
    instance = node("Instances", launch, UUID=guid(code, "runway"), CelestialBody="Kerbin",
        RelativePosition="6.13249,0,-61.5", Orientation="0,0,0", isScanable=False,
        ModelScale=1, VisibilityRange=30000, Group=group)
    yield "Runway", node("STATIC", instance, pointername="KSC_Runway_level_3")


def along(lat, lon, asl, east):
    """Great circle through the runway centre, tangent to due east there."""
    phi = radians(lat)
    arc = east / (RADIUS + asl)
    return (round(degrees(asin(sin(phi)*cos(arc))), 8),
            round(lon + degrees(atan2(sin(arc), cos(phi)*cos(arc))), 8))


def approach(code, name, lat, lon, asl, direction):
    number, opposite = ("09", "27") if direction == 1 else ("27", "09")
    waypoints = []
    for dist, flag, label in ((23000, "IAF", "IAF"), (13000, "FAF", "FAF"),
                              (0, "RW", "FLARE"), (-2*THRESHOLD, "Stop", "STOP")):
        y, x = along(lat, lon, asl, -direction*(THRESHOLD+dist))
        alt = asl if dist < 0 else asl + 25 + round(dist*tan(radians(4)))
        waypoints.append(node("WayPoint", Vertical="true", lat=y, lon=x, alt=alt,
                              name=label, **{flag: "true"}))
    plan = node("FlightPlan", node("WayPoints", *waypoints), planet="Kerbin",
                name=f"{code} {name} ILS {number}", description=f"{name} RWY {number} 4 deg")
    start = along(lat, lon, asl, -direction*THRESHOLD)
    end = along(lat, lon, asl, direction*THRESHOLD)
    # Great circle bearing at the threshold, including meridian convergence.
    turn = degrees(atan2(sin(radians(end[0]))*sin(radians(end[1]-start[1])/2),
                         cos(radians(end[1]-start[1])/2)))
    nav = node("Runway:NEEDS[NavInstruments]", ident=f"{code} {name} {number}",
               custom=False, shortID=code+number, hdg=round(int(number)*10-turn, 6),
               identOfOpposite=f"{code} {name} {opposite}", body="Kerbin", altMSL=asl,
               gsLatitude=start[0], gsLongitude=start[1], locLatitude=end[0],
               locLongitude=end[1], outerMarkerDist=10000, middleMarkerDist=2200,
               innerMarkerDist=200)
    return plan, nav


def package():
    plans, radios, pins, rows = [], [], [], []
    base = "GameData/CheapAirfields"
    files = {}
    for i, field in enumerate(FIELDS):
        code, name, lat, lon, asl = field
        for part, cfg in field_configs(*field):
            files[f"{base}/{code}/{code}_{part}.cfg"] = cfg
        for direction in (1, -1):
            plan, nav = approach(*field, direction)
            plans.append(plan)
            radios.append(nav)
        pins.append(node("WAYPOINT", name=f"{code} {name}", celestialName="Kerbin",
                         latitude=lat, longitude=lon, navigationId=guid(code, "pin"),
                         icon=ICON, altitude=5, index=i, seed=5447))
        rows.append(f'LIST("{code}", "{name}", {lat}, {lon}, {asl})')
    files[f"{base}/Kramax.cfg"] = node("@KramaxAutoPilotPlansDefault:NEEDS[KramaxAutoPilot]",
                                         node("@Kerbin", *plans))
    files[f"{base}/NavInstruments.cfg"] = "".join(radios)
    files["Optional/CustomWaypoints.CheapAirfields.cfg"] = "".join(pins)
    template = (ROOT / "airfields.ks.in").read_text()
    files["Ships/Script/cmd/airfields.ks"] = template.replace("@FIELDS@", ",\n        ".join(rows))
    files["CheapAirfields.md"] = (ROOT / "README.md").read_text() + """
| Code | Field | Latitude | Longitude | ASL (m) |
|---|---|---:|---:|---:|
""" + "\n".join(
        f"| {c} | {n} | {lat:.5f} | {lon:.5f} | {h} |" for c,n,lat,lon,h in FIELDS) + "\n"
    return files


if __name__ == "__main__":
    target = ROOT / "CheapAirfields.zip"
    with ZipFile(target, "w") as archive:
        for path, data in sorted(package().items()):
            info = ZipInfo(path, (2026, 1, 1, 0, 0, 0))
            info.external_attr = 0o100644 << 16
            archive.writestr(info, data, compress_type=ZIP_DEFLATED)
    print(f"{target} ({target.stat().st_size:,} bytes)")
