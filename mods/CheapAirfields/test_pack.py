"""Offline consistency checks for the generated files. Run with python3 test_pack.py."""
from math import asin, atan2, cos, degrees, radians, sin, sqrt
import re
import unittest
from uuid import UUID

from build import FIELDS, RADIUS, ROOT, package


def leg(a, b, radius):
    """Independently measure surface distance and initial bearing."""
    lat, lon = map(radians, a)
    dest, lng = map(radians, b)
    dl = lng - lon
    h = sin((dest-lat)/2)**2 + cos(lat)*cos(dest)*sin(dl/2)**2
    hdg = atan2(sin(dl)*cos(dest), cos(lat)*sin(dest)-sin(lat)*cos(dest)*cos(dl))
    return 2*radius*asin(sqrt(h)), degrees(hdg) % 360


def values(block):
    return dict(re.findall(r"^\s*(\w+) = (.+)$", block, re.M))


class TestPack(unittest.TestCase):
    files = package()
    base = "GameData/CheapAirfields/"

    def test_archive_directory_matches_runways(self):
        command = ROOT.parents[1] / "cmd" / "airfields.ks"
        self.assertEqual(command.read_text(), self.files["Ships/Script/cmd/airfields.ks"])

    def test_structure(self):
        self.assertEqual(len(FIELDS), len({f[0] for f in FIELDS}))
        ids = set()
        for path, data in self.files.items():
            if not path.endswith(".cfg"):
                continue
            depth = 0
            for line in data.splitlines():
                depth += (line.strip() == "{") - (line.strip() == "}")
                self.assertGreaterEqual(depth, 0, path)
            self.assertEqual(depth, 0, path)
            for uid in re.findall(r"(?:UUID|navigationId) = (.+)", data):
                self.assertNotIn(UUID(uid), ids)
                ids.add(UUID(uid))
        self.assertEqual(len(ids), 2*len(FIELDS))
        self.assertNotIn("@FIELDS@", self.files["Ships/Script/cmd/airfields.ks"])

    def test_launch_sites(self):
        for i, (code, name, lat, lon, alt) in enumerate(FIELDS):
            prefix = f"{self.base}{code}/{code}_"
            centre, pad, runway = [values(self.files[prefix+k+".cfg"])
                                   for k in ("Center", "Pad", "Runway")]
            self.assertEqual(centre["Group"], pad["Group"])
            self.assertEqual(centre["Group"], runway["Group"])
            self.assertEqual(centre["RefLatitude"], pad["Latitude"])
            self.assertEqual(centre["RefLongitude"], pad["Longitude"])
            self.assertEqual(int(centre["RadiusOffset"])-5, int(pad["AbsolutOffset"]))
            self.assertEqual(runway["LaunchPadTransform"], "End09/SpawnPoint")
            self.assertEqual(runway["LaunchSiteName"], f"{code} {name}")
            for other in FIELDS[:i]:
                self.assertGreater(leg((lat,lon), other[2:4], RADIUS)[0], 60000)

    def test_approaches(self):
        plans = self.files[self.base+"Kramax.cfg"].split("FlightPlan\n")[1:]
        nav = self.files[self.base+"NavInstruments.cfg"].split("Runway:NEEDS")[1:]
        self.assertEqual(len(plans), len(FIELDS)*2)
        self.assertEqual(len(nav), len(plans))
        radios = {values(s)["ident"]: values(s) for s in nav}
        for index, plan in enumerate(plans):
            code, name, lat, lon, alt = FIELDS[index//2]
            number = ("09", "27")[index%2]
            radio = radios[f"{code} {name} {number}"]
            reciprocal = radios[radio["identOfOpposite"]]
            pts = [values(p) for p in plan.split("WayPoint\n")[1:]]
            self.assertEqual([p["name"] for p in pts], ["IAF","FAF","FLARE","STOP"])
            self.assertEqual([int(p["alt"])-alt for p in pts], [1633,934,25,0])
            for p, dist in zip(pts, [24100,14100,1100,-1100]):
                coords = float(p["lat"]), float(p["lon"])
                length, hdg = leg((lat,lon), coords, RADIUS+alt)
                self.assertAlmostEqual(length, abs(dist), delta=.01)
                expected = (int(number)*10 + (180 if dist>0 else 0))%360
                self.assertAlmostEqual(hdg, expected, delta=.001)
            for k, key in (("lat","Latitude"), ("lon","Longitude")):
                self.assertEqual(pts[2][k], radio["gs"+key])
                self.assertEqual(pts[3][k], radio["loc"+key])
                self.assertEqual(pts[3][k], reciprocal["gs"+key])
            self.assertAlmostEqual(leg((float(pts[2]["lat"]),float(pts[2]["lon"])),
                                       coords, RADIUS+alt)[1], float(radio["hdg"]), delta=.001)


if __name__ == "__main__":
    unittest.main()
