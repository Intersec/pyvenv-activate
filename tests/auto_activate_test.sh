#!/bin/sh
# Disable source following.
#   shellcheck disable=SC1090,SC1091
# Command appears to be unreachable.
#   shellcheck disable=SC2317


TEST_SCRIPT="$0"
TEST_DIR="$(dirname -- "$TEST_SCRIPT")"
. "$TEST_DIR/test_helpers"


th_register_test test_enable_bad_mode
test_enable_bad_mode() {
    pyvenv_auto_activate_enable badmode 2>/dev/null \
        && fail "enable with a bad mode should fail"
    assertNull "no helper variable left" \
        "$(set | grep -E '^pa_[a-z_]*_=' | cut -d= -f1)"
}


. "$TEST_DIR/shunit2/shunit2"
