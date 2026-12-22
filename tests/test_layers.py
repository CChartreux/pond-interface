import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]


@unittest.skipUnless(shutil.which('qs'), 'needs Quickshell')
class Layers(unittest.TestCase):
    def test_state(self):
        with tempfile.TemporaryDirectory() as folder:
            config = Path(folder) / 'config'
            shutil.copytree(ROOT / 'tests/layers', config)
            (config / 'layers').mkdir()
            shutil.copy(ROOT / 'shell/layers/State.qml', config / 'layers')
            env = dict(os.environ, QT_QPA_PLATFORM='offscreen', XDG_RUNTIME_DIR=folder, NIRI_SOCKET='test')
            env.pop('WAYLAND_DISPLAY', None)
            result = subprocess.run(['qs', '--no-color', '-p', str(config)], env=env, text=True, timeout=40,
                                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        failed = re.findall(r'FAIL.*', result.stdout)
        self.assertFalse(failed, '\n' + '\n'.join(failed[:10]))
        self.assertRegex(result.stdout, r'DONE \d+ tests, 0 failures')

    def test_no_screen_capture(self):
        # Capturing the screen for each switch crashed Quickshell. See tests/stress-layers.
        for path in (ROOT / 'shell/layers').glob('*.qml'):
            self.assertNotIn('ScreencopyView', path.read_text(), path.name)
