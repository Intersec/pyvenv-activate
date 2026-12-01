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


th_register_test test_redefine_cd_status
test_redefine_cd_status() {
    # A uv project whose activate script fails: the activation fails.
    mkdir -p -- "$SHUNIT_TMPDIR/badenv/.venv/bin" || fail "create directory"
    touch -- "$SHUNIT_TMPDIR/badenv/uv.lock" || fail "create uv.lock"
    printf '%s\n' 'return 1' > "$SHUNIT_TMPDIR/badenv/.venv/bin/activate"

    th_auto_activate_redefine_cd_enable || fail "enable auto activate"

    cd_status=0
    cd -- "$SHUNIT_TMPDIR/badenv" 2>/dev/null || cd_status=$?
    assertEquals "cd returns 0 when the activation fails" 0 "$cd_status"
    assertEquals "directory changed" \
        "$(_pyvenv_activate_get_dir_abs_path "$SHUNIT_TMPDIR/badenv")" \
        "$(pwd -P)"

    cd_status=0
    cd -- "$SHUNIT_TMPDIR/nonexistent" 2>/dev/null || cd_status=$?
    assertNotEquals "cd returns the error of cd" 0 "$cd_status"

    cd -- "$TEST_ENVS_TMPDIR" || fail "cd to envs tmpdir"
    th_auto_activate_redefine_cd_disable || fail "disable auto activate"
    rm -rf -- "$SHUNIT_TMPDIR/badenv"
}


. "$TEST_DIR/shunit2/shunit2"
