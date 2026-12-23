"""Exercise the production policy and generated init, never executable memory."""
from pathlib import Path
import json
import os
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT/'deps'))
from sideload_jit import SOURCE, guarded

IOS = ROOT/'src/ios'
code = guarded((ROOT/'deps/ish'/SOURCE).read_bytes())
init = code[code.index('static void minis_init_engine('):code.index('// Per-thread scratch:')]
assert code.count('map_dual()') == 1 and 'policy: %s' in code
assert 'minis_sideload_guard_version' in code and 'atomic_load(&minis_ready)' in code
assert 'if (!strcmp(minis_reason, "authorized"))' in init
assert 'pthread_once(&init_once, jit_init);' in code
assert 'MM_FLAVOR' in (ROOT/'deps/build_ish.sh').read_text()

host = (IOS/'iSH/ISHKernel.m').read_text()
callback = host[host.index('const char *minis_sideload_jit_authorization(void) {'):].split('#endif')[0]
harness = r'''
#include "SideloadJITPolicy.h"
#include <string.h>
#include <stdlib.h>
#include <assert.h>
#include <stdatomic.h>
#include <stdio.h>
#define TARGET_OS_OSX 0
static const char *minis_reason, *decision;
static _Atomic bool minis_ready;
static int maps, stubs, images, aot_nimages, aot_nregistered=25, n_pinned=1;
static bool jit_on, pic_on, aot_only, pin_on, link_off, loop_off, simd_on, cm_on, aot_family, success;
static const char *rec_file, *rec_mod;
static _Atomic int minisJITChoice;
static _Atomic(const char *) minisJITDenial;
static const char *minisEvaluateJIT(int choice) { return choice == MMAutomatic ? decision : "unknown"; }
''' + callback + r'''
static bool map_dual(void) { maps++; return success; }
static bool map_jit(void) { abort(); }
static void make_exit_stub(void) { stubs++; }
static void make_stubs(void) { stubs++; }
static void jit_exec_ready(void) { stubs++; }
static void pin_init(bool on) { (void)on; }
static void aot_init(void) { images++; aot_nimages=aot_nregistered; }
static bool env_off(const char *name) { return getenv(name) && !strcmp(getenv(name),"0"); }
''' + init + r'''
int main(void) {
    const uint32_t good = 0x30004005;
    decision="authorized"; success=true;
    jit_init(); assert(!maps && aot_only); // early guest, no boot choice
    minisJITChoice=MMAutomatic; minisJITDenial="restricted";
    jit_init(); assert(!maps && aot_only); // late positive cannot override denial
    minisJITDenial=NULL; decision="debug";
    jit_init(); assert(!maps && aot_only); // debug authorization lost before init
    int cases=0, allowed=0;
    for (int pref=0;pref<3;pref++) for (int major=15;major<=28;major++)
    for (int category=0;category<=10;category++) for (int ok=0;ok<4;ok++)
    for (int change=0;change<9;change++) {
        unsigned bits[]={0,1,4,0x4000,0x10000000,0x20000000,0x100,0x200,0x1000000};
        decision=mmJITPolicy(pref,major,ok&1,category,ok&2,good^bits[change]);
        bool expected=pref==2 && major>=16 && major<=18 && category==3 && ok==3 && !change;
        assert((!strcmp(decision,"authorized"))==expected);
        maps=stubs=images=0; success=true; jit_on=minis_ready=false;
        jit_init();
        assert(minis_ready && maps==expected && stubs==3*expected && jit_on && aot_only!=expected && images==1);
        allowed+=expected; cases++;
    }
    decision="authorized"; success=false; maps=stubs=0; jit_init();
    assert(!strcmp(minis_reason,"mapping") && aot_only && maps==1 && stubs==0);
    decision=NULL; success=true; maps=0; setenv("ISH_JIT_PIC","0",1); jit_init();
    assert(maps==0 && pic_on && aot_only);
    jit_on=false; aot_nregistered=0; minis_ready=false; jit_init();
    assert(minis_ready && !jit_on && !maps);
    printf("JIT_POLICY_PASS cases=%d allowed=%d fallback=3\n",cases,allowed);
}
'''

swift = r'''
func expect(_ report: String, _ automatic: Bool, _ mode: SideloadJITDisplay.Mode, _ reason: String) {
    let d = SideloadJITDisplay(report: report, automatic: automatic, preview: "restricted")
    precondition(d.mode == mode && d.reason == reason, report)
}
let aot = "mode: AOT images only (no executable memory)\nAOT: on (echo on|off)\npolicy: "
let jit = "mode: JIT, position-independent\npolicy: authorized"
expect("", true, .pending, "restricted")
expect("mode: pending", false, .pending, "manual")
for reason in ["restricted", "unknown", "unsupported", "debug", "mapping"] {
    expect(aot + reason, true, .aot, reason)
}
expect(aot + "manual", true, .aot, "restart")
expect(aot + "manual", false, .aot, "manual")
expect(aot + "restricted", false, .aot, "restart")
expect(jit, false, .jit, "restart")
expect(jit, true, .jit, "authorized")
expect("mode: off (gadgets only)\npolicy: authorized", true, .off, "inactive")
expect("mode: AOT images only\nAOT: off\npolicy: restricted", true, .off, "restricted")
expect("mode: AOT images only", true, .pending, "restricted")
print("JIT_DISPLAY_PASS cases=15")
'''

with tempfile.TemporaryDirectory() as td:
    tmp = Path(td)
    (tmp/'test.c').write_text(harness)
    subprocess.run(['cc','-std=gnu11','-I',IOS/'iSH','test.c','-o','check'],cwd=tmp,check=True)
    subprocess.run(['./check'],cwd=tmp,check=True,env={k:v for k,v in os.environ.items() if not k.startswith('ISH_')})
    if '--c-only' not in sys.argv:
        catalog = (IOS/'Agent/ISH/AOJITCatalog.swift').read_text()
        production = catalog[catalog.index('struct AOJITRuntimeStatus {'):]
        (tmp/'main.swift').write_text('''import Foundation
struct AOJITImage {
    let recordedPath: String
    func servesFamily(_ path: String) -> Bool { false }
}
''' + production + swift)
        subprocess.run(['swiftc','-D','MINIS_SIDELOAD','main.swift','-o','display'],cwd=tmp,check=True)
        subprocess.run(['./display'],cwd=tmp,check=True)

view = (IOS/'Views/Rootfs/AOJITSettingsView.swift').read_text().split('#else')[0]
translations = json.loads((IOS/'Localizable.xcstrings').read_text())['strings']
keys = re.findall(r'(?:return |Text\(")"?([^"\n]+)"',view)
for key in keys:
    if key not in ('JIT','Status'):
        for lang in ['zh-Hans','zh-Hant']:
            assert translations[key]['localizations'][lang]['stringUnit']['value']
assert len(keys)>=15
print('JIT_STRINGS_PASS',len(keys))
