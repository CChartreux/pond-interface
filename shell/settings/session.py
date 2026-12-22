#!/usr/bin/env python3
"""Run session actions, using Pond's confirmed session lock before suspend."""
from pathlib import Path
import subprocess
import sys
import time


INSTALLED = Path('/usr/share/pond-interface/lockscreen')
# The lockscreen that belongs to this shell: a checkout runs its own, and for the
# packaged shell it is the installed one.
LOCAL = Path(__file__).resolve().parents[2] / 'lockscreen'


def call(path, method):
    return subprocess.run(['qs', '-p', str(path), 'ipc', 'call', 'lockscreen', method],
                          stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)


def wait(path, method, accept, tries):
    for _ in range(tries):
        result = call(path, method)
        if result.returncode == 0 and accept(result.stdout.strip()):
            return True
        time.sleep(0.1)
    return False


def lock(method):
    """Lock, and return the path of the lockscreen in use."""
    paths = [path for path in dict.fromkeys((LOCAL, INSTALLED)) if path.is_dir()]
    # Reuse an existing instance before starting one.
    for path in paths:
        if call(path, method).returncode == 0:
            return path
    # Never leave the session unlocked because a checkout's lockscreen is broken.
    for path in paths:
        if subprocess.run(['qs', '-d', '-p', str(path)]).returncode == 0 \
                and wait(path, method, lambda _: True, 30):
            return path
    raise RuntimeError('Pond lockscreen did not start')


def run(action):
    if action in ('reboot', 'shutdown'):
        subprocess.run(['systemctl', 'reboot' if action == 'reboot' else 'poweroff'], check=True)
    elif action == 'lock':
        lock('lock')
    elif action == 'lock-wait':
        # Return once the screen is covered, so the system can go to sleep.
        wait(lock('lock'), 'isSecure', lambda output: output == 'true', 40)
    elif action == 'suspend':
        lock('lockAndSuspend')
    else:
        raise ValueError('Unsupported session action')


if __name__ == '__main__':
    run(sys.argv[1])
