"""Fixed read-only Deck collectors; sent over SSH, never installed remotely."""
import base64
import json
import re
import subprocess
import time
import zlib
from pathlib import Path, PurePosixPath

TEXT_LIMIT = 8 * 1024 * 1024
LOG_LIMIT = 2 * 1024 * 1024
SAVE_LIMIT = 128 * 1024 * 1024
CORE_FILE_LIMIT = 256 * 1024


def validate(request):
    if not isinstance(request, dict) or set(request) - {'action', 'boot', 'count', 'craft', 'path', 'part'}:
        raise ValueError('Unknown diagnostic request fields')
    if request.get('action') not in ('status', 'crash', 'logs', 'fetch', 'vessel', 'entries', 'save', 'craft', 'flights', 'part'):
        raise ValueError('Unknown diagnostic action')
    if request['action'] == 'part' and not re.fullmatch(r'[A-Za-z0-9_.-]{1,120}', request.get('part','')):
        raise ValueError('Expected an internal part name')
    if request.get('boot', 'previous') not in ('previous', 'current'):
        raise ValueError('Boot must be previous or current')
    count = request.get('count', 12)
    if type(count) is not int or not 1 <= count <= 50:
        raise ValueError('Log count must be between 1 and 50')
    craft = request.get('craft', '')
    if request['action'] == 'craft':
        if len(craft) > 160 or any(c in '/\\' or not c.isprintable() for c in craft):
            raise ValueError('Expected an editor design name')
    elif not re.fullmatch(r'[A-Za-z0-9_.-]{0,80}', craft):
        raise ValueError('Craft filter must be a filename slug')
    if request['action'] == 'flights' and (not craft or request.get('count', 3) > 10):
        raise ValueError('Expected a flight prefix and up to 10 logs per flight')
    if request['action'] == 'vessel' and not request.get('craft'):
        raise ValueError('Vessel diagnostics require an exact craft name')
    path = request.get('path', '')
    if request['action'] == 'fetch':
        parts = path.split('/')
        if (len(parts) != 2 or any(part in ('', '.', '..') for part in parts)
                or not all(re.fullmatch(r'[A-Za-z0-9_.-]{1,180}', part) for part in parts)
                or not path.endswith('.log')):
            raise ValueError('Fetch requires flight/file.log or _diagnostics/file.log')
    elif path:
        raise ValueError('Only fetch accepts a log path')
    return request


def run_command(command):
    try:
        result = subprocess.run(command, capture_output=True, text=True, errors='replace', timeout=25)
        return dict(command=command, returncode=result.returncode,
                    stdout=result.stdout[:TEXT_LIMIT], stderr=result.stderr[:4000],
                    truncated=len(result.stdout) > TEXT_LIMIT)
    except (OSError, subprocess.TimeoutExpired) as error:
        return dict(command=command, error=str(error))


def read_tail(path, limit):
    try:
        size = path.stat().st_size
        with path.open('rb') as stream:
            data = stream.read(limit + 1)
            truncated = len(data) > limit
            if truncated:
                stream.seek(-limit, 2)
                data = stream.read(limit)
        return dict(bytes=max(size, len(data)), truncated=truncated,
                    text=data.decode('utf-8', errors='replace'))
    except OSError as error:
        return dict(error=str(error))


def archive_log(root, relative):
    path = (root / PurePosixPath(relative)).resolve(strict=True)
    if not path.is_relative_to(root.resolve()) or not path.is_file():
        raise ValueError('Log path must stay within the flight archive')
    return path


def _core_file(encoded):
    """kOS persists gzip/base64, with commas replacing slashes. Never execute it."""
    if len(encoded) > 2 * CORE_FILE_LIMIT:
        raise ValueError('encoded core file exceeds diagnostic limit')
    packed = base64.b64decode(encoded.replace(',', '/'), validate=True)
    reader = zlib.decompressobj(16 + zlib.MAX_WBITS)
    decoded = reader.decompress(packed, CORE_FILE_LIMIT + 1)
    if len(decoded) > CORE_FILE_LIMIT or not reader.eof or reader.unused_data:
        raise ValueError('oversized, incomplete or concatenated core file')
    return decoded.decode('utf-8-sig')


def _walk(node):
    yield node
    for child in node['children']:
        yield from _walk(child)


def _mission_state(text):
    state = json.loads(text)
    if not isinstance(state, dict):
        raise ValueError('state is not a JSON object')
    # kOS serializes a Lexicon as alternating wrapped keys and values.
    # Read scalars and selected bounded records only. Never instantiate $type.
    if '$type' in state or 'entries' in state:
        entries = state.get('entries')
        if (state.get('$type') != 'kOS.Safe.Encapsulation.Lexicon'
                or not isinstance(entries, list) or len(entries) % 2):
            raise ValueError('invalid kOS state lexicon')
        state = {}
        for key, value in zip(entries[::2], entries[1::2]):
            if not isinstance(key, dict) or not isinstance(key.get('value'), str) or not isinstance(value, dict):
                raise ValueError('invalid kOS state entry')
            field = key['value']
            if field == 'hop_route_sites' and isinstance(value.get('items'), list):
                sites = value['items']
                state['hop_site_count'] = len(sites)
                points = []
                for site in sites[-16:]:
                    pair = site.get('items') if isinstance(site, dict) else None
                    if isinstance(pair, list) and len(pair) == 2 and all(
                            isinstance(x, dict) and type(x.get('value')) in (int, float)
                            and abs(x['value']) <= bound for x, bound in zip(pair, (90, 180))):
                        points.append(','.join(str(x['value']) for x in pair))
                    else:
                        points.append('?')
                state['hop_last_sites'] = ' | '.join(points)
            elif field in ('reentry_pe_intent', 'sample_plan') and 'entries' in value:
                pairs = value['entries']
                if isinstance(pairs, list) and len(pairs) % 2 == 0:
                    for k, v in zip(pairs[:64:2], pairs[1:64:2]):
                        if isinstance(k, dict) and isinstance(v, dict) and k.get('value') in (
                                'mission', 'launch', 'phase', 'body', 'nodeUt', 'targetPe', 'peLow', 'peHigh',
                                'startAp', 'startInc', 'core', 'capsule', 'firstPass', 'releaseAlt', 'vacuumBrake'):
                            state[field + '_' + k['value']] = v.get('value')
            elif field in ('sample_manifest', 'science_flight_pending', 'science_flight_samples') and 'entries' in value:
                pairs = value['entries']
                if isinstance(pairs, list) and len(pairs) % 2 == 0:
                    state[field + '_count'] = len(pairs)//2
                    if field == 'sample_manifest':
                        state['sample_titles'] = ' | '.join(str(k.get('value'))[:160]
                            for k in pairs[:64:2] if isinstance(k, dict))
                    if field == 'science_flight_samples':
                        state['sample_observations'] = ' | '.join(
                            f"{k.get('value')}={v.get('value')}"[:180] for k,v in zip(pairs[:64:2], pairs[1:64:2])
                            if isinstance(k,dict) and isinstance(v,dict))
            else:
                state[field] = value.get('value')
    return {key: val for key, val in state.items() if isinstance(val, (str, int, float))
            and (key in ('vehicle', 'vessel_name', 'mission_id', 'mission_name', 'phase', 'target', 'lib_band', 'launch_time',
                         'last_burn_report', 'last_burn_handoff', 'sample_capsule_attempt',
                         'soi_alarm_id', 'soi_alarm_target', 'soi_alarm_ut', 'arrival_review_alarm', 'bplane_budget_spent',
                         'sample_manifest_count', 'sample_titles', 'science_flight_pending_count', 'lander_launch_crew',
                         'sample_observations', 'flyby_pass_id', 'flyby_pe_ut', 'sample_return',
                         'reload_reason', 'surface_visit')
                 or key.startswith(('landing_', 'deorbit_', 'prelaunch_', 'burn_', 'reentry_pe_intent_', 'sample_plan_', 'hop_')))}


def _vessel_summary(node):
    values = node['values']
    result = {key: values[key] for key in ('name', 'pid', 'persistentId', 'sit', 'lat', 'lon', 'alt', 'stg')
              if key in values}
    result.update(orbit={}, parts=[], cores=[])
    for child in node['children']:
        if child['kind'] == 'ORBIT':
            result['orbit'] = child['values']
        if child['kind'] == 'ACTIONGROUPS':
            for key, value in child['values'].items():
                if key.lower() == 'abort':
                    result['abort_group'] = value[:80]
        if child['kind'] != 'PART':
            continue
        part = child['values']
        item = {key: part[key] for key in ('name', 'uid', 'istg', 'parent', 'mass', 'fuelCrossFeed') if key in part}
        item['index'] = len(result['parts'])
        item.update(tags=[], modules=[], resources=[])
        for module in child['children']:
            fields = module['values']
            if module['kind'] == 'MODULE':
                data = [n['values'].get('subjectID', '?')[:160] for n in module['children']
                        if n['kind'].lower() == 'sciencedata']
                if data:
                    item.setdefault('science', []).extend(data[:32])
            if module['kind'] == 'RESOURCE':
                item['resources'].append({key: fields[key] for key in ('name', 'amount', 'maxAmount', 'flowState') if key in fields})
            if module['kind'] != 'MODULE':
                continue
            item['modules'].append({key: fields[key] for key in
                ('name', 'EngineIgnited', 'flameout', 'thrustPercentage', 'engineID', 'isDecoupled', 'stagingEnabled') if key in fields})
            if fields.get('name', '').lower() == 'kosnametag':
                item['tags'].append({key: fields[key] for key in ('nameTag', 'tag') if key in fields})
            if fields.get('name') != 'kOSProcessor':
                continue
            core = dict(part_uid=part.get('uid', '?'), state={}, overrides={}, errors=[])
            result['cores'].append(core)
            for record in _walk(module):
                entry = record['values']
                # Only the run directory owns these two files. Library/source
                # caches and similarly named files in other dirs stay opaque.
                if (record['kind'].lower() != 'file' or record.get('parent_kind', '').lower() != 'directory'
                        or record.get('parent_name') != 'run'
                        or entry.get('filename') not in ('state.json', 'mission_overrides.ks')):
                    continue
                try:
                    text = _core_file(entry['binary'])
                    if entry['filename'] == 'state.json':
                        core['state'] = _mission_state(text)
                    else:
                        for name, value in re.findall(r'^\s*SET\s+([A-Z0-9_]+)\s+TO\s+([^\n]+)\.\s*$', text, re.I | re.M):
                            core['overrides'][name.upper()] = value
                except (ValueError, KeyError, UnicodeError, zlib.error, RecursionError) as error:
                    core['errors'].append(entry['filename'] + ': ' + str(error))
        result['parts'].append(item)
    return result


def _saved_vessels(path, craft, deadline):
    """Stream one save; keep only exact matching FLIGHTSTATE vessels in memory."""
    kinds, pending, selected, nodes = [], '', None, []
    ut, kept_bytes, read_bytes, records = '?', 0, 0, []
    with path.open('r', errors='replace') as source:
        for number, raw in enumerate(iter(lambda: source.readline(2 * 1024 * 1024 + 1), '')):
            if number % 256 == 0 and time.monotonic() >= deadline:
                raise ValueError('saved-vessel diagnostic time limit')
            if len(raw) > 2 * 1024 * 1024:
                raise ValueError('save line exceeds diagnostic limit')
            read_bytes += len(raw)
            if read_bytes > SAVE_LIMIT:
                raise ValueError('save exceeds diagnostic byte limit')
            line = raw.strip()
            if not line or line.startswith('//'):
                continue
            if line == '{':
                kind = pending
                if kind == 'VESSEL' and kinds[-1:] == ['FLIGHTSTATE']:
                    selected, nodes, kept_bytes = True, [], 0
                if selected:
                    parent = nodes[-1] if nodes else dict(kind='', values={})
                    child = dict(kind=kind, values={}, children=[], parent_kind=parent['kind'],
                        parent_name=parent['values'].get('dirname', parent['values'].get('name', '')))
                    if nodes:
                        nodes[-1]['children'].append(child)
                    nodes.append(child)
                kinds.append(kind)
                if len(kinds) > 64:
                    raise ValueError('save nesting exceeds diagnostic limit')
                pending = ''
            elif line == '}':
                if not kinds:
                    raise ValueError('unbalanced save')
                kind = kinds.pop()
                if selected:
                    item = nodes.pop()
                    if kind == 'VESSEL' and kinds[-1:] == ['FLIGHTSTATE']:
                        if item['values'].get('name', '').casefold() == craft.casefold() and len(records) < 8:
                            records.append(dict(_vessel_summary(item), ut=ut))
                if kind == 'VESSEL' and kinds[-1:] == ['FLIGHTSTATE']:
                    selected, nodes = None, []
            elif '=' in line:
                key, value = (piece.strip() for piece in line.split('=', 1))
                if kinds[-1:] == ['FLIGHTSTATE'] and key == 'UT':
                    ut = value
                if selected:
                    if kinds[-1:] == ['VESSEL'] and key == 'name' and value.casefold() != craft.casefold():
                        selected, nodes = False, []
                        continue
                    kept_bytes += len(raw)
                    if kept_bytes > 8 * 1024 * 1024:
                        raise ValueError('vessel exceeds diagnostic limit')
                    nodes[-1]['values'][key] = value
            else:
                pending = line
    if kinds:
        raise ValueError('save is incomplete')
    return records


def _persistent_saves(root):
    # Persistent saves only: don't accidentally diagnose an old quicksave as
    # the current flight. No user-provided remote path is accepted.
    candidates = []
    for path in root.glob('*/persistent.sfs'):
        try:
            if path.resolve() == path and path.is_file():
                candidates.append((path.stat().st_mtime, path))
        except OSError:
            continue
    return [path for _, path in sorted(candidates, reverse=True)]


def _snapshot(home, request, result):
    saves = _persistent_saves((home / 'Kerbal Space Program/saves').resolve())
    if not saves:
        raise ValueError('No persistent save found')
    path = saves[0]
    result['career'] = path.parent.name
    if request['action'] == 'craft':
        designs = {}
        for editor in ('VAB', 'SPH'):
            for design in (path.parent / 'Ships' / editor).glob('*.craft'):
                if design.resolve() == design and design.is_file():
                    designs[editor+'/'+design.name] = design
        result['designs'] = sorted(designs)
        name = request.get('craft', '')
        if name:
            for relative, design in designs.items():
                if design.stem.casefold() == name.casefold():
                    if design.stat().st_size > TEXT_LIMIT:
                        raise ValueError('Design exceeds diagnostic byte limit')
                    result['files'][relative] = read_tail(design, TEXT_LIMIT)
            if not result['files']:
                raise ValueError('Design not found in newest career')
        return
    before = path.stat()
    if before.st_size > SAVE_LIMIT:
        raise ValueError('Save exceeds diagnostic byte limit')
    with path.open('rb') as stream:
        data = stream.read(SAVE_LIMIT+1)
    after = path.stat()
    if (before.st_ino != after.st_ino or before.st_mtime_ns != after.st_mtime_ns
            or before.st_size != after.st_size or len(data) != before.st_size):
        raise ValueError('Save changed during capture, retry after saving finishes')
    if not data.strip().endswith(b'}'):
        raise ValueError('Incomplete save')
    result.update(bytes=len(data), save_mtime=before.st_mtime,
                  save_data=base64.b64encode(zlib.compress(data, 1)).decode('ascii'))


def _part_config(home, name):
    path = (home / 'Kerbal Space Program/GameData').resolve() / 'ModuleManager.ConfigCache'
    if path.is_symlink() or not path.is_file():
        raise ValueError('Missing ModuleManager cache')
    if path.stat().st_size > SAVE_LIMIT:
        raise ValueError('Oversized ModuleManager cache')
    with path.open(errors='replace') as source:
        block, size = [], 0
        for line in source:
            if line.strip() == 'PART' and not block:
                end = line.split('PART')[0] + '}'
                block.append(line)
            elif block:
                size += len(line)
                if size > LOG_LIMIT:
                    raise ValueError('Oversized part definition')
                block.append(line)
                if line.rstrip() == end:
                    text = ''.join(block)
                    match = re.search(r'^\s*name\s*=\s*(\S+)', text, re.M)
                    if match and match[1].replace('_', '.') == name.replace('_', '.'):
                        return dict(text=text)
                    block, size = [], 0
    raise ValueError('Part not found in ModuleManager cache')


def saved_vessel_report(home, craft):
    root = (home / 'Kerbal Space Program/saves').resolve()
    report = dict(vessels=[], warnings=['Saved snapshots only; in-flight changes since the last save are not visible.'])
    deadline = time.monotonic() + 20
    for path in _persistent_saves(root)[:8]:
        try:
            before = path.stat()
            if before.st_size > SAVE_LIMIT:
                raise ValueError('save exceeds diagnostic byte limit')
            records = _saved_vessels(path, craft, deadline)
            after = path.stat()
            if (before.st_size, before.st_mtime_ns) != (after.st_size, after.st_mtime_ns):
                raise ValueError('save changed during capture; retry after saving finishes')
            for record in records:
                record.update(save=str(path.relative_to(root)), save_mtime=before.st_mtime)
            if records:
                report['vessels'] = records
                return report
        except (OSError, ValueError, RecursionError) as error:
            report['warnings'].append(path.name + ': ' + str(error))
    report['warnings'].append('No complete matching vessel snapshot found in recent persistent saves.')
    return report


def collect(request, home=None, run=run_command):
    validate(request)
    home = Path.home() if home is None else Path(home)
    action = request['action']
    result = dict(action=action, commands={}, files={})
    commands = result['commands']
    files = result['files']
    if action in ('status', 'crash'):
        commands['system'] = run(['uname', '-a'])
        commands['uptime'] = run(['uptime'])
        files['boot-id.txt'] = read_tail(Path('/proc/sys/kernel/random/boot_id'), 128)
    if action == 'status':
        commands['memory'] = run(['free', '-m'])
        commands['swap'] = run(['swapon', '--show', '--bytes'])
        commands['processes'] = run(['ps', '-eo', 'pid,ppid,comm,state,rss,vsz,wchan:32'])
        for name in ('meminfo', 'pressure/memory'):
            files[name.replace('/', '-') + '.txt'] = read_tail(Path('/proc') / name, 16000)
        for device in sorted(Path('/sys/class/drm').glob('card[0-9]*/device')):
            if not re.fullmatch(r'card[0-9]+', device.parent.name):
                continue
            for name in ('mem_info_vram_used', 'mem_info_vram_total',
                         'mem_info_gtt_used', 'mem_info_gtt_total', 'gpu_busy_percent'):
                files[device.parent.name + '-' + name + '.txt'] = read_tail(device / name, 1000)
    elif action == 'crash':
        boot = '-1' if request.get('boot', 'previous') == 'previous' else '0'
        commands['kernel'] = run(['journalctl', '-k', '-b', boot, '--no-pager', '-n', '20000'])
        commands['session'] = run(['journalctl', '-b', boot, '--no-pager', '-n', '2000',
            '--grep=amdgpu|ttm_|drm_exec|Out of memory|Killed process|Not enough memory|'
                   'gamescope.*(error|failed|fatal)|segfault|coredump'])
        game = home / 'Kerbal Space Program'
        paths = {
            'KSP.log': game / 'KSP.log',
            'Player-native.log': home / '.config/unity3d/Squad/Kerbal Space Program/Player.log',
            'Player-proton.log': home / '.local/share/Steam/steamapps/compatdata/220200/pfx/'
                'drive_c/users/steamuser/AppData/LocalLow/Squad/Kerbal Space Program/Player.log',
        }
        for name, path in paths.items():
            files[name] = read_tail(path, 256 * 1024)
    elif action == 'part':
        files['part.cfg'] = _part_config(home, request['part'])
    elif action in ('save', 'craft'):
        _snapshot(home, request, result)
    elif action == 'vessel':
        result.update(saved_vessel_report(home, request['craft']))
    else:
        root = home / 'code/kos_programs/logs/archive'
        if action == 'fetch':
            relative = request['path']
            files['logs/' + relative] = read_tail(archive_log(root, relative), LOG_LIMIT)
        else:
            logs = []
            for path in root.glob('*/*.log'):
                if action == 'flights':
                    if (not path.parent.name.casefold().startswith(request['craft'].casefold())
                            or not path.name.startswith('boot_')):
                        continue
                elif request.get('craft', '') not in path.as_posix():
                    continue
                try:
                    checked = archive_log(root, path.relative_to(root).as_posix())
                    stat = checked.stat()
                    logs.append(dict(path=path.relative_to(root).as_posix(),
                                     bytes=stat.st_size, mtime=stat.st_mtime))
                except (OSError, ValueError):
                    continue
            recent = sorted(logs, key=lambda item: item['mtime'], reverse=True)
            if action == 'flights':
                counts = {}
                for item in recent:
                    relative = item['path']
                    flight = relative.split('/')[0]
                    if flight not in counts and len(counts) >= 24:
                        result['warnings'] = ['Only the 24 most recent matching flights are included.']
                        continue
                    if counts.get(flight, 0) < request.get('count', 3):
                        files['logs/'+relative] = read_tail(archive_log(root, relative), 64*1024)
                        counts[flight] = counts.get(flight, 0)+1
            elif action == 'entries':
                # Pull only tagged footprint records from a bounded number
                # of recent boot logs plus the current game's debug mirror.
                boots = [item['path'] for item in recent if '/boot_' in item['path']]
                sources = [read_tail(home / 'Kerbal Space Program/KSP.log', TEXT_LIMIT)]
                for relative in boots[:50]:
                    sources.append(read_tail(archive_log(root, relative), 64 * 1024))
                pattern = re.compile(r'STATS (?:sample-entry (?:reference|interface|released|touchdown)|aerobrake-assist result) .*?\bflight=')
                lines = [line for source in sources for line in source.get('text', '').splitlines()
                         if len(line) <= 2048 and pattern.search(line)]
                files['entries.log'] = dict(text='\n'.join(lines[-500:]), truncated=len(lines) > 500)
                if not any('text' in source for source in sources):
                    result['warnings'] = ['No readable boot logs or KSP.log.']
            else:
                result['logs'] = recent[:request.get('count', 12)]
    return result
