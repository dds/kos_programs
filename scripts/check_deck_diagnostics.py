"""Read-only wrapper admission, fixed remote collectors and bounded local reports."""
import json
import runpy
import tempfile
import base64
import gzip
from pathlib import Path
from unittest.mock import patch

import deck_diagnostics_remote as remote

ROOT = Path(__file__).resolve().parents[1]
WRAPPER = runpy.run_path(str(ROOT / 'scripts/deck-diagnostics'))


def check_rejected_requests():
    invalid = [dict(action='shell'), dict(action='reboot'), dict(action='status', command='id'),
               dict(action='crash', boot='-1; reboot'), dict(action='logs', count=0),
               dict(action='logs', count=51), dict(action='logs', count=True),
               dict(action='logs', craft='$(reboot)'), dict(action='vessel'),
               dict(action='flights', craft=''), dict(action='flights', craft='A', count=11),
               dict(action='craft', craft='../elsewhere'), dict(action='part', part='../elsewhere'),
               dict(action='save', path='elsewhere'),
               dict(action='vessel', craft='RO9', path='career/persistent.sfs')]
    for path in ('../../etc/passwd', '/etc/passwd', 'flight/../../etc/passwd',
                 'flight/state.json', 'flight/file.log;reboot', 'flight/../a.log', 'file.log'):
        invalid.append(dict(action='fetch', path=path))
    for request in invalid:
        try:
            remote.collect(request, run=lambda _: (_ for _ in ()).throw(AssertionError('executed')))
        except ValueError:
            pass
        else:
            raise AssertionError(request)
    print('PASS: unknown actions, arbitrary commands, shell payloads, invalid limits and archive traversal reject before remote execution')


def check_archive_reads():
    with tempfile.TemporaryDirectory() as folder:
        home = Path(folder)
        root = home / 'code/kos_programs/logs/archive'
        flight = root / 'RO9_123'
        flight.mkdir(parents=True)
        log = flight / 'boot_001_core.log'
        log.write_text('first\nlast\n')
        (flight / 'state.json').write_text('not a flight log')
        outside = home / 'secret.log'
        outside.write_text('outside archive')
        (flight / 'escape.log').symlink_to(outside)
        listing = remote.collect(dict(action='logs', craft='RO9'), home)
        assert [item['path'] for item in listing['logs']] == ['RO9_123/boot_001_core.log']
        report = remote.collect(dict(action='fetch', path='RO9_123/boot_001_core.log'), home)
        assert report['files']['logs/RO9_123/boot_001_core.log']['text'] == 'first\nlast\n'
        try:
            remote.collect(dict(action='fetch', path='RO9_123/escape.log'), home)
        except ValueError:
            pass
        else:
            raise AssertionError('symlink escaped archive')
        tail = remote.read_tail(log, 5)
        assert tail['text'] == 'last\n' and tail['truncated']
        mirror = home / 'Kerbal Space Program/KSP.log'
        mirror.parent.mkdir()
        mirror.write_text('unrelated\n[LOG] ENTRY ship S7.1 STATS sample-entry reference flight=4 core=X\n')
        log.write_text('I7.2 STATS aerobrake-assist result appliedDv=541 flight=4 core=X\n'
                       'S9.0 STATS sample-entry touchdown flight=4 core=X\n')
        (flight / 'boot_002_core.log').symlink_to(outside)
        outside.write_text('STATS sample-entry reference flight=5 core=Z\n')
        report = remote.collect(WRAPPER['arguments'](['entries']), home)
        rows = report['files']['entries.log']['text'].splitlines()
        assert len(rows) == 3 and all('flight=4 core=X' in line for line in rows)
        second = root / 'RO9_456'
        second.mkdir()
        (second / 'boot_001_core.log').write_text('first')
        (second / 'boot_002_core.log').write_text('second')
        (second / 'boot_001_core.log').touch()
        (second / 'other.log').write_text('skip')
        report = remote.collect(WRAPPER['arguments'](['flights','--craft','ro9','--count','1']),home)
        assert len(report['files'])==2 and 'logs/RO9_123/boot_001_core.log' in report['files']
        assert all('/boot_' in key for key in report['files'])
        # sysfs/procfs report zero or page-sized stat lengths for tiny values.
        class Virtual:
            def stat(self):
                return type('Stat', (), dict(st_size=4096))()
            def open(self, mode):
                from io import BytesIO
                return BytesIO(b'1234\n')
        assert remote.read_tail(Virtual(), 1000)['text'] == '1234\n'
    print('PASS: only archive logs are listed/fetched, symlink escapes reject, oversized logs return marked tails and virtual GPU counters read correctly')


def check_fixed_collectors_and_transport():
    commands = []
    def run(command):
        commands.append(command)
        return dict(command=command, returncode=0, stdout='fixture\n', stderr='')
    with tempfile.TemporaryDirectory() as home:
        report = remote.collect(dict(action='crash', boot='previous'), home, run)
        assert ['journalctl', '-k', '-b', '-1', '--no-pager', '-n', '20000'] in commands
        assert all(command[0] in ('uname', 'uptime', 'journalctl') for command in commands)
        commands.clear()
        remote.collect(dict(action='status'), home, run)
        assert ['ps', '-eo', 'pid,ppid,comm,state,rss,vsz,wchan:32'] in commands
    ssh = WRAPPER['ssh_command']()
    assert ssh[-2:] == ['deck@steamdeck.typo.army', 'python3 -']
    assert 'StrictHostKeyChecking=yes' in ssh and 'BatchMode=yes' in ssh
    assert 'HostKeyAlias=steamdeck' in ssh
    assert 'UserKnownHostsFile=' + str(Path.home()/'.ssh/known_hosts') in ssh
    assert not any('/tmp/' in argument for argument in ssh)
    # Exercise actual CLI transport/report creation without SSH or filesystem
    # changes on the Deck; the remote shell receives no interpolated request.
    done = type('Result', (), dict(returncode=0, stdout=json.dumps(report), stderr=''))()
    with tempfile.TemporaryDirectory() as directory:
        destination = Path(directory) / 'report'
        destination.mkdir()
        with patch('subprocess.run', return_value=done) as invoked, patch('tempfile.mkdtemp', return_value=str(destination)):
            assert WRAPPER['main'](['crash']) == 0
        assert invoked.call_args.args[0] == ssh
        payload = invoked.call_args.kwargs['input']
        assert 'collect(json.loads(' in payload
        assert (destination / 'report.json').exists() and (destination / 'kernel.log').read_text() == 'fixture\n'
    print('PASS: collectors use fixed read-only argv, strict pinned SSH, data on stdin and bounded locally saved reports; no settings, sudo, reboot or flight actions')


def core_file(text):
    return base64.b64encode(gzip.compress(text.encode())).decode().replace('/', ',')


def saved_craft(name='Espoir-Minmus-Lander2', damaged=False):
    fields = dict(vehicle='Espoir', mission_id='minmus_lander', phase='LAND_DEORBIT',
                  lander_launch_crew='1', landing_state='COAST', last_burn_report='cutoff', last_burn_handoff='accepted', irrelevant='omit this')
    entries = [{'$type': 'kOS.Safe.Encapsulation.StringValue', 'value': x}
               for pair in fields.items() for x in pair]
    entries.extend([{'value': 'sample_manifest'}, {'entries': [{'value': 'surface goo'}, {'value': 1}]}])
    entries.extend([{'value': 'reload_reason'}, {'value': 'HOP_ALREADY_AT_SITE'},
                    {'value': 'hop_route_index'}, {'value': 2},
                    {'value': 'hop_route_sites'}, {'items': [
                        {'items': [{'value': 10.85}, {'value': -52.75}]}]*3 + [None]}])
    entries.extend([{'value': 'science_flight_samples'}, {'entries': [
        {'value': '42:1'}, {'value': 'moho_flyby:Moho:SPACE_LOW'}]}])
    entries.extend([{'value': 'reentry_pe_intent'}, {'entries': [{'value': 'targetPe'}, {'value': 46000},
                                                              {'value': 'ignore'}, {'value': 'other'}]},
                    {'value': 'sample_plan'}, {'entries': [{'value': 'firstPass'}, {'value': True}]}])
    state = core_file(json.dumps({'$type': 'kOS.Safe.Encapsulation.Lexicon', 'entries': entries}))
    overrides = core_file('SET LANDING_LIGHT_MODE TO "SUNLIT".\nSET LANDING_STAGE_LIMIT TO 0.\nRUNPATH("never execute").\n')
    if damaged:
        overrides = 'bad base64'
    return f'''VESSEL
{{
name = {name}
pid = vessel-id
sit = ORBITING
stg = 1
ACTIONGROUPS
{{
Abort = True, 6495450
}}
ORBIT
{{
SMA = 75142
INC = 90.25
}}
PART
{{
name = probeCore
uid = 42
istg = -1
parent = 0
MODULE
{{
name = ModuleScienceContainer
ScienceData
{{
subjectID = mysteryGoo@MunInSpaceLow
}}
}}
MODULE
{{
name = kOSProcessor
harddisk
{{
directory
{{
name = /
directory
{{
dirname = run
file
{{
filename = state.json
binary = {state}
}}
file
{{
filename = mission_overrides.ks
binary = {overrides}
}}
}}
directory
{{
name = unrelated
file
{{
filename = state.json
binary = must-not-decode
}}
}}
}}
}}
}}
}}
PART
{{
name = decoupler
uid = 43
istg = 0
parent = 0
MODULE
{{
name = KOSNameTag
nameTag = lander_decoupler
}}
MODULE
{{
name = ModuleDecouple
isDecoupled = False
stagingEnabled = True
}}
}}
}}'''


def save_file(home, text):
    path=home/'Kerbal Space Program/saves/career/persistent.sfs'
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text('GAME\n{\nFLIGHTSTATE\n{\nUT = 5826741\n'+text+'\n}\n}\n')
    return path


def check_career_files():
    with tempfile.TemporaryDirectory() as folder:
        home = Path(folder)
        save = save_file(home, saved_craft())
        original = save.read_bytes()
        (save.parent/'quicksave.sfs').write_text('wrong file')
        ships = save.parent/'Ships/VAB'
        ships.mkdir(parents=True)
        (ships/'Probe B.craft').write_text('test design')
        (ships/'leak.craft').symlink_to(save)
        cache = home/'Kerbal Space Program/GameData/ModuleManager.ConfigCache'
        cache.parent.mkdir()
        cache.write_text('PART\n{\n name = other\n}\n\tPART\n\t{\n\t\tname = eng_v2\n\t\tMODULE\n\t\t{\n\t\t}\n\t}\n')
        def get(*args):
            return remote.collect(WRAPPER['arguments'](args), home,
                                  lambda _: (_ for _ in ()).throw(AssertionError('executed')))
        with patch('tempfile.mkdtemp',return_value=folder):
            report = get('save')
            WRAPPER['save_report'](report)
            assert (home/'persistent.sfs').read_bytes() == original == save.read_bytes()
            assert 'save_data' not in report
        assert get('craft')['designs'] == ['VAB/Probe B.craft']
        assert get('craft','--craft','Probe B')['files']['VAB/Probe B.craft']['text']=='test design'
        part = get('part','eng.v2')['files']['part.cfg']['text']
        assert 'name = eng_v2' in part and 'other' not in part and part.endswith('\t}\n')
        with patch.object(remote, 'SAVE_LIMIT', 1):
            try:
                get('save')
            except ValueError:
                pass
            else:
                raise AssertionError('oversized save returned')
        save.unlink()
        save.symlink_to(home/'persistent.sfs')
        cache.unlink()
        cache.symlink_to(home/'persistent.sfs')
        for action in [('save',),('part','eng.v2')]:
            try:
                get(*action)
            except ValueError:
                pass
            else:
                raise AssertionError('symlink followed')
    print('PASS: private save copy, exact editor designs and patched parts stay inside allowed locations')


def check_saved_vessel_capture():
    with tempfile.TemporaryDirectory() as folder:
        home=Path(folder)
        text=saved_craft('Espoir-Minmus-Lander20')+'\n'+saved_craft()
        path=save_file(home,text)
        before=path.read_bytes()
        no_command=lambda _: (_ for _ in ()).throw(AssertionError('remote command executed'))
        report=remote.collect(dict(action='vessel', craft='Espoir-Minmus-Lander2'),home,no_command)
        assert path.read_bytes()==before and len(report['vessels'])==1
        vessel=report['vessels'][0]
        assert vessel['ut']=='5826741' and vessel['orbit']==dict(SMA='75142',INC='90.25')
        assert vessel['abort_group']=='True, 6495450'
        assert vessel['parts'][1]['tags']==[dict(nameTag='lander_decoupler')]
        assert vessel['parts'][0]['science']==['mysteryGoo@MunInSpaceLow']
        assert vessel['cores'][0]['state']==dict(vehicle='Espoir',mission_id='minmus_lander',phase='LAND_DEORBIT',
            lander_launch_crew='1',landing_state='COAST',last_burn_report='cutoff',last_burn_handoff='accepted',
            sample_manifest_count=1,sample_titles='surface goo',sample_plan_firstPass=True,
            reload_reason='HOP_ALREADY_AT_SITE',hop_route_index=2,hop_site_count=4,
            hop_last_sites='10.85,-52.75 | 10.85,-52.75 | 10.85,-52.75 | ?',
            sample_observations='42:1=moho_flyby:Moho:SPACE_LOW',
            reentry_pe_intent_targetPe=46000)
        assert vessel['cores'][0]['overrides']==dict(LANDING_LIGHT_MODE='"SUNLIT"',LANDING_STAGE_LIMIT='0')
        assert not vessel['cores'][0]['errors']
        assert 'Saved snapshots only' in report['warnings'][0]
        path.write_text(path.read_text()[:-3])
        assert not remote.collect(dict(action='vessel',craft='Espoir-Minmus-Lander2'),home)['vessels']
        save_file(home,saved_craft(damaged=True))
        bad=remote.collect(dict(action='vessel',craft='Espoir-Minmus-Lander2'),home)
        assert bad['vessels'][0]['cores'][0]['errors'] and not bad['vessels'][0]['cores'][0]['overrides']
        # Both CLI names must use the same fixed transport, never a new shell.
        done=type('Result',(),dict(returncode=0,stdout=json.dumps(report),stderr=''))()
        with patch('subprocess.run',return_value=done) as invoked:
            assert WRAPPER['main'](['lander','--craft','Espoir-Minmus-Lander2'])==0
        assert invoked.call_args.args[0]==WRAPPER['ssh_command']()
    print('PASS: exact vessel snapshots stream orbit/tags and bounded compressed kOS state, parse overrides without executing code, ignore unrelated files, detect incomplete saves and share the approved transport for vessel/lander aliases')


def check_saved_vessel_limits():
    assert remote._mission_state('{"phase":"SHAPE","burn_info":{}}') == {'phase': 'SHAPE'}
    for entries in ([{}], [1, 2], [{'value': []}, {}]):
        try:
            remote._mission_state(json.dumps({'$type': 'kOS.Safe.Encapsulation.Lexicon', 'entries': entries}))
        except ValueError:
            pass
        else:
            raise AssertionError('malformed kOS state accepted')
    with tempfile.TemporaryDirectory() as folder:
        home=Path(folder);path=save_file(home,saved_craft())
        with patch.object(remote,'SAVE_LIMIT',32):
            assert not remote.saved_vessel_report(home,'Espoir-Minmus-Lander2')['vessels']
        original=remote._saved_vessels
        def changed(*args):
            result=original(*args)
            path.write_text(path.read_text()+'\n')
            return result
        with patch.object(remote,'_saved_vessels',side_effect=changed):
            assert not remote.saved_vessel_report(home,'Espoir-Minmus-Lander2')['vessels']
        with patch.object(remote.time,'monotonic',side_effect=[0,21]):
            assert not remote.saved_vessel_report(home,'Espoir-Minmus-Lander2')['vessels']
        path.unlink()
        # No quicksave fallback or symlink escape may impersonate current state.
        (path.parent/'quicksave.sfs').write_text('not current')
        outside=home/'outside.sfs';outside.write_text('not in the game save tree')
        path.symlink_to(outside)
        assert not remote.saved_vessel_report(home,'Espoir-Minmus-Lander2')['vessels']
    for packed in (core_file('x'*(remote.CORE_FILE_LIMIT+1)),core_file('ok')[:-8]):
        try:remote._core_file(packed)
        except ValueError:pass
        else:raise AssertionError('oversized or incomplete gzip accepted')
    print('PASS: save/decode/time limits, changing saves, quicksave exclusion and symlink boundaries refuse incomplete/stale/unbounded vessel captures')


if __name__ == '__main__':
    check_rejected_requests()
    check_archive_reads()
    check_fixed_collectors_and_transport()
    check_saved_vessel_capture()
    check_saved_vessel_limits()
    check_career_files()
