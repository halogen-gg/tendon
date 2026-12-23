/* Calls the abi_probe shared library the way a C host would. */
#include "abi_probe.h"

#include <stddef.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>

/* Independent copy of the layout, so a wrong generated header cannot agree with itself. */
struct expected_init {
    int32_t level;
    uint64_t userdata;
    int32_t (*on_event)(uint64_t, int32_t);
};

_Static_assert(sizeof(void *) == 8, "64-bit only");
_Static_assert(sizeof(abi_probe_Init) == sizeof(struct expected_init), "size");
_Static_assert(_Alignof(abi_probe_Init) == _Alignof(struct expected_init), "alignment");
#define SAME_FIELD(f)                                                                    \
    _Static_assert(offsetof(abi_probe_Init, f) == offsetof(struct expected_init, f), #f); \
    _Static_assert(sizeof(((abi_probe_Init *)0)->f) == sizeof(((struct expected_init *)0)->f), #f)
SAME_FIELD(level);
SAME_FIELD(userdata);
SAME_FIELD(on_event);

static int failures;

static void check(bool ok, const char *name) {
    printf("%s %s\n", ok ? "PASS" : "FAIL", name);
    failures += !ok;
}

int main(void) {
    abi_probe_Init init = {0};
    check(!tendon_probe_init(NULL, 7), "null struct pointer refused");
    check(tendon_probe_init(&init, 7), "entry point returns true");
    check(init.level == 2 && init.userdata == 7, "struct filled through pointer");
    check(init.on_event != NULL && init.on_event(init.userdata, 20) == 47, "C calls a Blood callback");

    check(tendon_probe_trap(1) == 20 && blood_cdylib_last_trap() == 0, "valid call leaves no trap");
    check(tendon_probe_trap(9) == 0 && blood_cdylib_last_trap() == 1, "trap is contained and reported");
    check(tendon_probe_trap(0) == 10 && blood_cdylib_last_trap() == 0, "library usable after a trap");

    printf("abi_probe: %d failure(s)\n", failures);
    return failures != 0;
}
