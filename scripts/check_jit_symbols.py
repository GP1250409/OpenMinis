"""Check Darwin nm -g output before cache publication and app linking."""
from pathlib import Path
import sys


def check(lines, flavor):
    symbols = {(fields[-2], fields[-1]) for line in lines
               if len(fields := line.split()) >= 2}
    if flavor not in ('sideload', 'original'):
        raise ValueError('Unknown iSH flavor')
    for name in ('_jit_describe', '_jit_control', '_jit_units_begin'):
        if ('T', name) not in symbols:
            raise ValueError('Missing engine symbol ' + name)
    for kind, name in [('T', '_minis_sideload_guard_version'),
                       ('U', '_minis_sideload_jit_authorization')]:
        matches = {k for k, n in symbols if n == name}
        if matches != ({kind} if flavor == 'sideload' else set()):
            raise ValueError('Mismatched iSH policy: ' + name)


if __name__ == '__main__':
    check(Path(sys.argv[1]).read_text().splitlines(), sys.argv[2])
    print('ISH_FLAVOR_PASS', sys.argv[2])
