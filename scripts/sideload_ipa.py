#!/usr/bin/env python3
"""Transform an identity-checked unsigned Sideload build, never a signed IPA."""
import argparse
import copy
import os
from pathlib import Path
import plistlib
import re
import stat
import zipfile

BASE = 'Payload/MinisMod.app/'
INFO = BASE + 'Info.plist'
MAIN = BASE + 'MinisMod'
PLUGINS = BASE + 'PlugIns/'
ORIGINAL = 'com.minismod'

def require(ok, message):
    if not ok:
        raise ValueError(message)

def validate_id(bundle):
    require(len(bundle) <= 255 and re.fullmatch(r'[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+', bundle),
            'Supply an explicit Bundle ID without team prefix or wildcard')
    require(not bundle.lower().startswith(('com.apple.', 'com.openminis.', 'app.openminis.')),
            'Reserved or conflicting Bundle ID')
    require(not re.match(r'^[A-Z0-9]{10}\.', bundle), 'Do not include the Team ID prefix')
    require(bundle not in ('com.minismod.AgentWidget','com.minismod.FileProvider','com.minismod.ShareExtension'),
            'Cannot use an extension ID')

def tasks(bundle):
    return [bundle + '.liveactivity-refresh', bundle + '.continued.*']

def check_main(z):
    entry = z.getinfo(MAIN)
    require((entry.external_attr >> 16) & 0o111, 'Missing executable bit')
    markers = [b'AppGroupFallback', b'MinisSideloadAutoV1', b'MinisPreMapGuardV1']
    used = set()
    with z.open(entry) as src:
        last = b''
        while True:
            block = src.read(1024*1024)
            if not block: break
            buf = last + block
            used.update(m for m in markers if m in buf)
            require(b'MinisModGroupFix' not in buf, 'Unexpected injected fix')
            require(b'MinisSideloadAOTOnly' not in buf, 'Stale AOT-only build')
            last = buf[-64:]
    require(len(used) == len(markers), 'Not a native Sideload build (Swift/ObjC flags missing)')

def convert(source, output, bundle):
    validate_id(bundle)
    require(not output.exists(), 'Output already exists')
    with zipfile.ZipFile(source) as z:
        require(len(z.namelist()) == len(set(z.namelist())), 'Duplicate paths')
        require(sum(x.endswith('.appex/Info.plist') for x in z.namelist()) == 3, 'Expected three original extensions')
        require(not any(n.endswith('embedded.mobileprovision') or 'MinisModGroupFix' in n for n in z.namelist()), 'Use the CI unsigned package')
        check_main(z)
        meta = plistlib.loads(z.read(INFO))
        require(meta['CFBundleIdentifier'] == ORIGINAL and meta['CFBundleExecutable'] == 'MinisMod', 'Wrong source bundle')
        require(meta['BGTaskSchedulerPermittedIdentifiers'] == tasks(ORIGINAL), 'Unexpected original BG tasks')
        meta.update(CFBundleIdentifier=bundle, BGTaskSchedulerPermittedIdentifiers=tasks(bundle), MinisSideload=True)
        kept = {}
        with zipfile.ZipFile(output,'x') as out:
            for item in z.infolist():
                name = item.filename
                if name.startswith(PLUGINS): continue
                require('.appex/' not in name and not name.startswith(BASE + '_CodeSignature/'), 'Unexpected extension or signature')
                if name == INFO:
                    out.writestr(copy.copy(item), plistlib.dumps(meta, fmt=plistlib.FMT_BINARY))
                    continue
                kept[name] = (item.CRC, item.file_size, item.external_attr)
                with z.open(item) as src, out.open(copy.copy(item),'w') as dst:
                    while True:
                        buf = src.read(1024*1024)
                        if not buf: break
                        dst.write(buf)
    with zipfile.ZipFile(output) as z:
        require(z.testzip() is None, 'Output CRC error')
        require(plistlib.loads(z.read(INFO)) == meta, 'Identity or metadata drift')
        require(not any(n.startswith(PLUGINS) or '.appex/' in n for n in z.namelist()), 'Extensions remain')
        require(kept == {x.filename:(x.CRC,x.file_size,x.external_attr) for x in z.infolist() if x.filename!=INFO},'Resource, Mach-O or mode mismatch')
        check_main(z)
    print('SIDELOAD_IPA_PASS targets=1 extensions=0 metadata=OK resources=OK')

if __name__ == '__main__':
    ap=argparse.ArgumentParser()
    ap.add_argument('source',type=Path)
    ap.add_argument('output',type=Path)
    ap.add_argument('--bundle-id',default=os.environ.get('SIDELOAD_BUNDLE_ID') or ORIGINAL)
    args=ap.parse_args()
    convert(args.source,args.output,args.bundle_id)
