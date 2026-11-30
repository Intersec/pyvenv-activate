#!/bin/sh
# Disable source following.
#   shellcheck disable=SC1090,SC1091
# Command appears to be unreachable.
#   shellcheck disable=SC2317


TEST_SCRIPT="$0"
TEST_DIR="$(dirname -- "$TEST_SCRIPT")"
. "$TEST_DIR/test_helpers"


setUp() {
    th_setUp || return 1
    export PIPENV_DOTENV_LOCATION="$SHUNIT_TMPDIR/edge.env"
}

tearDown() {
    pyvenv_deactivate
    th_tearDown
    unset PIPENV_DOTENV_LOCATION
}


th_register_test test_dotenv_invalid_key
test_dotenv_invalid_key() {
    # python-dotenv accepts this key. It must not run the command.
    cat > "$PIPENV_DOTENV_LOCATION" <<'EOF'
x}$(touch${IFS}INJECTED)${y=1
EDGE_GOOD=ok
EOF

    cd -- "$TEST_ENVS_PIPENV/B" || fail "cd to env B"
    pyvenv_activate 2>"$SHUNIT_TMPDIR/stderr" || fail "pyvenv_activate in env B"

    assertFalse "command in key not run" "[ -e INJECTED ]"
    assertTrue "warning printed" \
        "grep -q 'skip invalid variable name' '$SHUNIT_TMPDIR/stderr'"
    assertEquals "valid key loaded" "ok" "${EDGE_GOOD:-}"

    pyvenv_deactivate || fail "pyvenv_deactivate in env B"
    assertNull "valid key unloaded" "${EDGE_GOOD:-}"
    rm -f INJECTED
}


th_register_test test_dotenv_reserved_key
test_dotenv_reserved_key() {
    # A key must not replace a variable of the loader, such as the Python
    # executable that decodes the next values.
    printf '#!/bin/sh\ntouch "%s"\n' "$SHUNIT_TMPDIR/RESERVED" \
        > "$SHUNIT_TMPDIR/evil.sh"
    chmod +x "$SHUNIT_TMPDIR/evil.sh"
    cat > "$PIPENV_DOTENV_LOCATION" <<EOF
pa_python_exec_=$SHUNIT_TMPDIR/evil.sh
_PYVENV_ACTIVATE_PIPENV_DOTENV_VARS=x
EDGE_GOOD=ok
EOF

    cd -- "$TEST_ENVS_PIPENV/B" || fail "cd to env B"
    pyvenv_activate 2>"$SHUNIT_TMPDIR/stderr" || fail "pyvenv_activate in env B"

    assertFalse "reserved key not used" "[ -e '$SHUNIT_TMPDIR/RESERVED' ]"
    assertEquals "valid key loaded" "ok" "${EDGE_GOOD:-}"
    assertTrue "warning printed" \
        "grep -q 'skip reserved variable name' '$SHUNIT_TMPDIR/stderr'"

    pyvenv_deactivate || fail "pyvenv_deactivate in env B"
    assertNull "valid key unloaded" "${EDGE_GOOD:-}"
    rm -f -- "$SHUNIT_TMPDIR/RESERVED" "$SHUNIT_TMPDIR/evil.sh"
}


. "$TEST_DIR/shunit2/shunit2"
