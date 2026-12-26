"""Measure Kerbin capsule footprints in archived kOS boot logs or KSP.log.

Offsets use the predicted, unpowered atmosphere crossing as the origin.
The measured displacement includes the assist and parachute drift. Keep
separate estimates for different trajectories, hardware and release gates.
"""
import argparse
from collections import defaultdict
import math
from pathlib import Path
import re

PAD = (-0.0972, -74.5577)
ROW = re.compile(r"STATS (?:sample-entry|aerobrake-assist) (reference|interface|released|touchdown|result) (.*)")


def wrap(degrees):
    return (degrees + 180) % 360 - 180


def offsets(start, end, course, radius):
    """Signed great-circle along, right and total surface range in km."""
    a, b, dl, az = map(math.radians, (start[0], end[0], end[1]-start[1], course))
    up = math.sin(a)*math.sin(b) + math.cos(a)*math.cos(b)*math.cos(dl)
    north = math.cos(a)*math.sin(b) - math.sin(a)*math.cos(b)*math.cos(dl)
    east = math.cos(b)*math.sin(dl)
    forward = north*math.cos(az) + east*math.sin(az)
    right = east*math.cos(az) - north*math.sin(az)
    scale = radius/1000
    return (scale*math.atan2(forward, up), scale*math.atan2(right, math.hypot(up, forward)),
            scale*math.atan2(math.hypot(north, east), up))


def number(row, key):
    value = float(row[key])
    if not math.isfinite(value):
        raise ValueError(key)
    return value


def position(row):
    lat, lng = number(row, 'lat'), number(row, 'lng')
    if abs(lat) > 90 or abs(lng) > 360:
        raise ValueError('position')
    return lat, wrap(lng)


def measurements(lines):
    # Archive sweeps and KSP.log may duplicate a row. Different launch stamps
    # can share a craft name. Never pair across launches or processor IDs.
    groups = defaultdict(lambda: defaultdict(list))
    for line in lines:
        match = ROW.search(line)
        if match:
            event, payload = match.groups()
            row = dict(re.findall(r'(\w+)=([^\s]+)', payload))
            if row.get('flight') and row.get('core'):
                rows = groups[row['flight'], row['core']][event]
                if row not in rows:
                    rows.append(row)
    for (flight, core), rows in sorted(groups.items()):
        label = f'{flight}/{core}'
        try:
            yield label + ' ' + describe(rows)
        except (KeyError, ValueError) as exc:
            yield f'{label} skipped ({exc})'


def describe(rows):
    # Refuse ambiguous reverts, repeated passes, or interrupted sequences.
    for name in ('reference', 'released', 'touchdown'):
        if len(rows[name]) != 1:
            raise ValueError(f'{len(rows[name])} {name} rows')
    ref, release, end = (rows[name][0] for name in ('reference', 'released', 'touchdown'))
    if (ref['reference'] != 'ballistic' or end['body'] != 'Kerbin'
            or end['status'] not in ('LANDED', 'SPLASHED') or number(ref,'flight') <= 0):
        raise ValueError('unusable reference or touchdown')
    if len(rows['interface']) > 1 or any(number(r, 'pass') != 1 for r in rows['interface']):
        raise ValueError('multiple passes')
    if len(rows['result']) > 1:
        raise ValueError('multiple assists')
    impulse = f"{number(rows['result'][0], 'appliedDv'):.1f}" if rows['result'] else 'unknown'
    radius = number(ref, 'radius')
    touchdown = position(end)
    if not (radius > 0 and number(ref,'hs') > 0 and number(ref,'vs') < 0
            and number(release,'gate') in (49500,50500,53000,55000,58000) and number(ref,'nominal') in (49500,50500,58000)
            and number(release,'ut') < number(end,'ut') and number(ref,'ut') < number(end,'ut')):
        raise ValueError('invalid track or timestamps')
    along, right, _ = offsets(position(ref), touchdown, number(ref,'course'), radius)
    _, _, miss = offsets(PAD, touchdown, 0, radius)
    target_lng = wrap(number(ref,'lng') + PAD[1] - touchdown[1])
    latitude_miss = radius/1000*math.radians(abs(touchdown[0] - PAD[0]))
    return (f"{ref['origin'].split(':')[0]} Pe={number(ref,'Pe'):.0f}m "
            f"course={number(ref,'course'):.2f} hs={number(ref,'hs'):.1f} vs={number(ref,'vs'):.1f} "
            f"mass={number(ref,'mass'):.4f}t "
            f"assistEnabled={ref['assist']} stageDv={number(ref,'dv'):.1f} appliedDv={impulse} "
            f"gate={number(release,'gate'):.0f}m airspeed={number(release,'airspeed'):.1f} "
            f"{end['status']} {touchdown[0]:.5f},{touchdown[1]:.5f} KSC={miss:.1f}km "
            f"alongKm={along:.3f} rightKm={right:.3f} "
            f"sameTrackKscRefLng={target_lng:.4f} latitudeMissKm={latitude_miss:.1f}")


def read_logs(paths):
    for path in paths:
        with path.open(errors='replace') as stream:
            yield from stream


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('logs', type=Path, nargs='+')
    results = list(measurements(read_logs(parser.parse_args().logs)))
    print('\n'.join(results) or 'No paired-format capsule records found.')
