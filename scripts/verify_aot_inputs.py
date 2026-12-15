#!/usr/bin/env python3
"""Fail before linking stale, partial or absent 1.16 AOJIT inputs."""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
ABI = 0xBD14AA62


def catalog():
    text = (ROOT / 'src/ios/Agent/ISH/AOJITCatalog.swift').read_text()
    rows = {}
    for block in text.split('        AOJITImage(\n')[1:]:
        def required(pattern):
            found = re.search(pattern, block)
            if not found:
                raise ValueError(f'Missing catalog field: {pattern}')
            return found[1]
        name = required(r'build: AOJITBuild\(file: "([^"/]+\.S)"')
        bid = required(r'buildId: "([a-f0-9]{40})"')
        family = required(r'family: "([^"]+)"')
        real_path = re.search(r'build: AOJITBuild\([^\n]+path: "([^"]+)"', block)
        module = real_path[1] if real_path else required(r'module: "([^"]+)"')
        if name in rows:
            raise ValueError(f'Duplicate image {name}')
        rows[name] = (bid, family, module)
    if len(rows) != 25:
        raise ValueError(f'Expected 25 modules, got {len(rows)}')
    return rows


def verify(folder):
    expected = catalog()
    actual = {p.name for p in folder.glob('*.S')}
    if actual != set(expected):
        raise ValueError(f'Wrong AOT files: missing={sorted(expected.keys()-actual)} extra={sorted(actual-expected.keys())}')
    symbols = set()
    for name, (bid, family, module) in expected.items():
        p = folder / name
        with p.open('rb') as f:
            f.seek(max(0, p.stat().st_size - 8192))
            tail = f.read().decode(errors='replace')
        symbol = re.search(r'_ish_aot_module_\w+', tail)
        checks = [f'.asciz "{module}"', f'Lfamily:\n    .asciz "{family}"',
                  '.byte ' + ', '.join(map(str, bytes.fromhex(bid))), f', {ABI}\n']
        if not all(x in tail for x in checks) or not symbol or symbol[0] in symbols:
            raise ValueError(f'Invalid AOJIT module, ABI, build-id, family or symbol: {name}')
        symbols.add(symbol[0])
    print(f'AOJIT_INPUTS_OK count={len(symbols)} abi={ABI:08x}')


if __name__ == '__main__':
    verify(ROOT / 'deps/aot')
