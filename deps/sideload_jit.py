"""Prepare a disposable iSH source tree for the single-app build only."""
import hashlib
from pathlib import Path
import shutil
import sys

SOURCE = Path('asbestos/guest-arm64/jit.c')
DIGEST = 'be2c737e4ecdc9e1e1548af30a93a63296d88972c930bacad50e0430c6fea4e5'


def guarded(data):
    if hashlib.sha256(data).hexdigest() != DIGEST:
        raise ValueError('Review the iSH init path before changing the pinned JIT source')
    text = data.decode()
    # The app supplies a mandatory symbol. A mismatched library must not link.
    text = text.replace('size_t jit_describe(char *buf, size_t size) {', '''
extern const char *minis_sideload_jit_authorization(void);
static const char *minis_reason;
static _Atomic bool minis_ready;
const char *minis_sideload_guard_version(void) { return "MinisPreMapGuardV1"; }
size_t jit_describe(char *buf, size_t size) {
    if (!atomic_load(&minis_ready))
        return snprintf(buf, size, "mode: pending\\n");''')
    text = text.replace('OUT("mode: %s\\n", mode);', '''OUT("mode: %s\\n", mode);
    OUT("policy: %s\\n", minis_reason);''')
    text = text.replace('static void jit_init(void) {', '''static void minis_init_engine(void) {
    minis_reason = minis_sideload_jit_authorization();
    if (!minis_reason) minis_reason = "unknown";''')
    text = text.replace('    have_region = dual ? map_dual() : map_jit();', '''    if (!strcmp(minis_reason, "authorized")) {
        have_region = dual ? map_dual() : map_jit();
        if (!have_region) minis_reason = "mapping";
    }''')
    # A missing region already forces PIC and disables translation upstream.
    # Publish after ALL early returns too (no images / ISH_JIT=0).
    return text.replace('// Per-thread scratch:', '''static void jit_init(void) {
    minis_init_engine();
    atomic_store(&minis_ready, true);
}

// Per-thread scratch:''')


if __name__ == '__main__':
    src, dst = map(Path, sys.argv[1:])
    code = guarded((src / SOURCE).read_bytes())
    shutil.copytree(src, dst, symlinks=True,
                    ignore=shutil.ignore_patterns('.git', 'build-ios', 'build-ios-sim'))
    if (dst / SOURCE).resolve() != dst.resolve() / SOURCE:
        raise ValueError('Unexpected symlink in JIT source')
    (dst / SOURCE).write_text(code)
