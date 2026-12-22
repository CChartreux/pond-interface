import json
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT / 'shell/settings'), str(ROOT / 'shell/settings/system')]
import control
import keybinds
import reader
import session
from gi.repository import GLib

CONFIG = ROOT / 'config/niri/cfg'


def validate(text):
    """What niri says about a config, or None if it is fine."""
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder) / 'config.kdl'
        path.write_text(text)
        result = subprocess.run(['niri', 'validate', '-c', str(path)], capture_output=True, text=True)
        return result.stderr if result.returncode else None


class DisableWhileTyping(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.input = Path(folder.name) / 'input.kdl'
        shutil.copy(CONFIG / 'input.kdl', self.input)
        for name, value in (('INPUT', self.input), ('run', mock.Mock()), ('status', mock.Mock())):
            patch = mock.patch.object(control, name, value)
            patch.start()
            self.addCleanup(patch.stop)

    def settings(self):
        return {device: control.pointer_settings(self.input.read_text(), device) for device in ('mouse', 'touchpad')}

    def save(self, typing):
        settings = self.settings()
        for device in settings: settings[device]['typing'] = typing
        control.set_mouse(json.dumps(settings))

    def test_on_and_off(self):
        self.assertFalse(self.settings()['touchpad']['typing'])
        for typing in (True, True, False, True):
            self.save(typing)
            self.assertEqual(self.settings()['touchpad']['typing'], typing)
            self.assertEqual(len(re.findall(r'^\s*dwt$', self.input.read_text(), re.M)), int(typing))

    def test_never_for_a_mouse(self):
        self.save(True)
        self.assertFalse(self.settings()['mouse']['typing'])

    def test_reads_a_value(self):
        text = 'input {\n    touchpad {\n        dwt false\n    }\n}\n'
        self.assertFalse(control.pointer_settings(text, 'touchpad')['typing'])

    def test_keeps_the_rest(self):
        self.save(True)
        text = self.input.read_text()
        for line in ('tap // Enable tap-to-click', 'numlock // Enable numlock on startup', 'workspace-auto-back-and-forth'):
            self.assertIn(line, text)

    @unittest.skipUnless(shutil.which('niri'), 'needs niri')
    def test_niri_accepts_it(self):
        self.save(True)
        self.assertIsNone(validate(self.input.read_text()))


class LayerKeybinds(unittest.TestCase):
    text = (CONFIG / 'keybinds.kdl').read_text()
    pairs = re.findall(r"layers run '([^']+)'\) = ok \] \|\| niri msg action ([^\"]+)\"", text)

    def test_fallback_is_the_same_action(self):
        self.assertEqual(len(self.pairs), self.text.count('layers run'))
        for wanted, fallback in self.pairs: self.assertEqual(wanted, fallback)

    def test_no_workspace_key_leaves_the_layer(self):
        direct = re.findall(r'^\s*Mod\S+[^{\n]*\{ ((?:focus|move)-\S*workspace(?!-previous)\S*[^;]*);', self.text, re.M)
        self.assertEqual(direct, [])

    def test_settings_list_only_the_layer_keys(self):
        listed = [b for b in keybinds.parse(self.text)[2] if b['listed'] and 'layers' in ' '.join(b['action'])]
        self.assertEqual([b['label'] for b in listed], ['Go One Layer Deeper', 'Go One Layer Forward',
                                                        'Move Column One Layer Deeper', 'Move Column One Layer Forward'])

    @unittest.skipUnless(shutil.which('niri'), 'needs niri')
    def test_niri_accepts_them(self):
        self.assertIsNone(validate(self.text))
        # The fallbacks too, which niri would otherwise only reject once pressed.
        binds = ''.join(f'    Mod+F{i} {{ {action}; }}\n' for i, action in enumerate(sorted({b for _, b in self.pairs}), 1))
        self.assertIsNone(validate('binds {\n' + binds + '}\n'))


class FakeReader(reader.Reader):
    """A reader that gets a new path each time it reconnects, like the real one."""
    def __init__(self):
        self.path, self.number, self.connected, self.claimed, self.calls = None, 1, True, False, []
        self.find()

    def call(self, name, path, interface, method, args=None, timeout=-1):
        if method == 'GetDefaultDevice':
            if not self.connected: raise GLib.Error('no device')
            return [f'/Device/{self.number}']
        if not self.connected or path != f'/Device/{self.number}': raise GLib.Error('Object does not exist')
        self.calls.append(method)
        return [21] if method == 'Get' else [['right-thumb']] if method == 'ListEnrolledFingers' else []

    def authorized(self, interactive): return True


class FingerprintReader(unittest.TestCase):
    def setUp(self):
        self.messages = []
        patch = mock.patch.object(reader, 'emit', lambda **message: self.messages.append(message))
        patch.start()
        self.addCleanup(patch.stop)
        self.reader = FakeReader()

    def removed(self, path):
        self.reader.removed(None, None, None, None, None, GLib.Variant('(oas)', (path, [])))

    def test_enrolls_after_a_reconnect(self):
        self.reader.number = 2
        self.reader.enroll('right-thumb')
        self.assertEqual(self.reader.calls, ['Claim', 'Get', 'EnrollStart'])
        self.assertEqual(self.messages, [{'started': True}, {'stages': 21}])

    def test_removes_and_lists_after_a_reconnect(self):
        self.reader.number = 2
        self.reader.delete('right-thumb')
        self.assertEqual(self.reader.calls, ['Claim', 'DeleteEnrolledFinger', 'Release'])
        self.reader.number = 3
        self.reader.list()
        self.assertEqual(self.messages, [{'fingers': ['right-thumb']}])

    def test_says_so_when_the_reader_is_gone(self):
        self.reader.connected = False
        self.reader.enroll('right-thumb')
        self.assertEqual(self.messages, [{'started': True}, {'result': 'enroll-failed', 'done': True}])

    def test_says_so_when_it_disconnects_during_a_scan(self):
        self.reader.enroll('right-thumb')
        self.messages.clear()
        self.removed('/Device/9')
        self.assertEqual(self.messages, [])
        self.reader.connected = False
        self.removed('/Device/1')
        self.assertEqual(self.messages, [{'result': 'enroll-disconnected', 'done': True}])
        self.assertFalse(self.reader.claimed)

    def test_the_page_has_words_for_a_disconnect(self):
        self.assertIn('"enroll-disconnected":', (ROOT / 'shell/settings/system/Enroll.qml').read_text())


class Lock(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.local, self.installed = Path(folder.name) / 'local', Path(folder.name) / 'installed'
        self.local.mkdir(); self.installed.mkdir()
        self.running, self.broken, self.calls, self.secure_after = set(), set(), [], 0
        for target, name, value in ((session, 'LOCAL', self.local), (session, 'INSTALLED', self.installed),
                                    (session.subprocess, 'run', self.run_qs), (session.time, 'sleep', lambda _: None)):
            patch = mock.patch.object(target, name, value)
            patch.start()
            self.addCleanup(patch.stop)

    def run_qs(self, command, **options):
        path = Path(command[command.index('-p') + 1])
        if '-d' in command:
            self.calls.append(('start', path))
            if path not in self.broken: self.running.add(path)
            return subprocess.CompletedProcess(command, 0)  # Quickshell says so even for a broken config.
        self.calls.append((command[-1], path))
        output = ''
        if command[-1] == 'isSecure':
            self.secure_after -= 1
            output = 'false\n' if self.secure_after >= 0 else 'true\n'
        return subprocess.CompletedProcess(command, 0 if path in self.running else 255, output)

    def started(self): return [path for what, path in self.calls if what == 'start']

    def test_starts_the_one_next_to_the_shell(self):
        session.run('lock')
        self.assertEqual(self.started(), [self.local])

    def test_falls_back_when_it_is_broken(self):
        self.broken.add(self.local)
        session.run('lock')
        self.assertEqual(self.started(), [self.local, self.installed])
        self.assertEqual(self.calls[-1], ('lock', self.installed))

    def test_reuses_one_that_runs(self):
        self.running.add(self.installed)
        session.run('lock')
        self.assertEqual(self.started(), [])

    def test_never_suspends_unlocked(self):
        self.broken |= {self.local, self.installed}
        with self.assertRaises(RuntimeError): session.run('suspend')

    def test_suspends_through_the_lockscreen(self):
        session.run('suspend')
        self.assertEqual(self.calls[-1], ('lockAndSuspend', self.local))

    def test_waits_until_the_screen_is_covered(self):
        self.secure_after = 3
        session.run('lock-wait')
        self.assertEqual([what for what, _ in self.calls].count('isSecure'), 4)

    def test_packaged_shell_uses_the_packaged_lockscreen(self):
        source = (ROOT / 'shell/settings/session.py').read_text()
        self.assertIn("parents[2] / 'lockscreen'", source)
        self.assertEqual(Path('/usr/share/pond-interface/shell/settings/session.py').parents[2] / 'lockscreen',
                         Path('/usr/share/pond-interface/lockscreen'))


if __name__ == '__main__':
    unittest.main()
