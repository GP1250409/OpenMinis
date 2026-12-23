#pragma once
#include <stdint.h>
#include <stdbool.h>

// XNU cs_blobs.h / codesign.h. Never infer authority from a profile file,
// a saved toggle, a mapping probe or a debugger flag alone.
enum { MMStatus = 0, MMValidationCategory = 17, MMDevelopment = 3 };
enum { MMUnarmed, MMAOTOnly, MMAutomatic };
static inline const char *mmJITPolicy(int preference, int major, bool categoryOK,
                                     uint32_t category, bool statusOK, uint32_t flags) {
    const uint32_t valid = 1, taskAllow = 4, validated = 0x4000, signedCode = 0x20000000;
    const uint32_t hard = 0x100, kill = 0x200, killed = 0x1000000, debugged = 0x10000000;
    if (preference == MMAOTOnly) return "manual";
    if (preference != MMAutomatic || !statusOK) return "unknown";
    if (!(flags & taskAllow)) return "restricted";
    if (!categoryOK || category != MMDevelopment) return "unknown";
    if (major != 16 && major != 17 && major != 18) return "unsupported";
    if (!(flags & debugged)) return "debug";
    const uint32_t required = valid | validated | signedCode;
    if ((flags & required) != required || (flags & (hard | kill | killed))) return "unknown";
    return "authorized";
}
