"""Save-only MechJeb repair and opt-in patch regression."""
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

import unlock_mechjeb as mj


def check_repair():
    with TemporaryDirectory() as tmp:
        root = Path(tmp)
        save = root / 'saves/Example career/persistent.sfs'
        save.parent.mkdir(parents=True)
        cfg = root / 'GameData/MechJeb2/Parts/MechJebNoCommandPod.cfg'
        cfg.parent.mkdir(parents=True)
        cfg.write_text(' %MechJebModuleAscentMenu { %unlockTechs = unmannedTech }\n')
        core = b"""MODULE
{
 name = MechJebCore
 MechJebLocalSettings
 {
  MechJebModuleAscentMenu
  {
   unlockTechs = unmannedTech
   unlockParts =
   HeadingHoldEnabled = False
  }
 }
}
""".replace(b'\n', b'\r\n')
        before = b'GAME\r\n{\r\n MechJeb2 old = False\r\n' + core.replace(b'MechJebCore', b'Other') + core*2 + b'}\r\n'
        save.write_bytes(before)
        after = before.replace(core, core.replace(b'unmannedTech', b'start'))
        assert mj.unlocked(before) == (after, 2, 2)
        for invalid in (before[:-3], b'GAME\n{\n}\n'):
            try:
                mj.unlocked(invalid)
            except ValueError:
                continue
            raise AssertionError('invalid input accepted')
        mj.repair(save, False, True)
        assert save.read_bytes() == before and not (root/'GameData/MechJebUnlocked').exists()
        with patch.object(mj, 'require_idle', return_value=None):
            mj.repair(save, True)
            assert not (root/'GameData/MechJebUnlocked').exists()
            mj.repair(save, True, True)
            mj.repair(save, True, True)
        assert save.read_bytes() == after
        assert [p.read_bytes() for p in (save.parent/'Backup').iterdir()] == [before]
        text = (root/'GameData/MechJebUnlocked/ZZZ-LocalUnlock.cfg').read_text()
        assert '@MechJebLocalSettings,*' in text and '@MechJebModuleAscentMenu,*' in text
        assert 'unmannedTech' in cfg.read_text()
    print('PASS: scoped, reversible, repeatable MechJeb repair with opt-in new craft settings')


if __name__ == '__main__':
    check_repair()
