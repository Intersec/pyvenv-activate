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
    # No here-document: bash prints function bodies in `set`, and a line
    # that starts with "pa_" would look like a helper variable to the other
    # tests.
    printf '%s\n' "pa_python_exec_=$SHUNIT_TMPDIR/evil.sh" \
        "_PYVENV_ACTIVATE_PIPENV_DOTENV_VARS=x" "EDGE_GOOD=ok" \
        > "$PIPENV_DOTENV_LOCATION"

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


th_register_test test_dotenv_project_module
test_dotenv_project_module() {
    # A module in the project directory must not replace a standard module
    # or the dotenv module in the Python calls. EDGE_GOOD exists before the
    # activation, so the encode and the restore of its old value also run.
    EDGE_GOOD=old
    printf '%s\n' "EDGE_GOOD=ok" > "$PIPENV_DOTENV_LOCATION"
    for module in base64 re dotenv; do
        printf "open('%s', 'w').close()\n" "$SHUNIT_TMPDIR/shadow_$module" \
            > "$TEST_ENVS_PIPENV/B/$module.py"
    done

    cd -- "$TEST_ENVS_PIPENV/B" || fail "cd to env B"
    pyvenv_activate || fail "pyvenv_activate in env B"
    assertEquals "dotenv loaded" "ok" "${EDGE_GOOD:-}"
    pyvenv_deactivate || fail "pyvenv_deactivate in env B"
    assertEquals "old value restored" "old" "${EDGE_GOOD:-}"
    unset EDGE_GOOD

    for module in base64 re dotenv; do
        assertFalse "project module $module not run" \
            "[ -e '$SHUNIT_TMPDIR/shadow_$module' ]"
        rm -f -- "$TEST_ENVS_PIPENV/B/$module.py"
    done
}


th_register_test test_dotenv_key_without_value
test_dotenv_key_without_value() {
    cat > "$PIPENV_DOTENV_LOCATION" <<'EOF'
EDGE_A=1
EDGE_BARE
EDGE_C=3
EOF

    cd -- "$TEST_ENVS_PIPENV/B" || fail "cd to env B"
    pyvenv_activate || fail "pyvenv_activate in env B"
    assertEquals "key before the bare key" "1" "${EDGE_A:-}"
    assertEquals "key after the bare key" "3" "${EDGE_C:-}"
    assertNull "bare key not set" "${EDGE_BARE+x}"
}


th_register_test test_dotenv_trailing_newline
test_dotenv_trailing_newline() {
    printf '%s\n' 'EDGE_NL="a\n\n"' > "$PIPENV_DOTENV_LOCATION"
    EDGE_OLD_NL="old

"
    export EDGE_OLD_NL
    printf '%s\n' 'EDGE_OLD_NL=new' >> "$PIPENV_DOTENV_LOCATION"

    cd -- "$TEST_ENVS_PIPENV/B" || fail "cd to env B"
    pyvenv_activate || fail "pyvenv_activate in env B"
    assertEquals "trailing newlines kept on load" "a

" "${EDGE_NL:-}"

    pyvenv_deactivate || fail "pyvenv_deactivate in env B"
    assertEquals "trailing newlines kept on restore" "old

" "${EDGE_OLD_NL:-}"
    unset EDGE_OLD_NL
}


th_register_test test_dotenv_restore_export_state
test_dotenv_restore_export_state() {
    # EDGE_FOO is a shell variable. Exported variables whose name or value
    # contains "EDGE_FOO=" must not make it exported.
    EDGE_FOO=shell
    export MY_EDGE_FOO=exported
    export EDGE_VALUE="x
EDGE_FOO=y"
    printf '%s\n' 'EDGE_FOO=dotenv' > "$PIPENV_DOTENV_LOCATION"

    cd -- "$TEST_ENVS_PIPENV/B" || fail "cd to env B"
    pyvenv_activate || fail "pyvenv_activate in env B"
    assertEquals "dotenv value" "dotenv" "$EDGE_FOO"
    pyvenv_deactivate || fail "pyvenv_deactivate in env B"

    assertEquals "old value restored" "shell" "$EDGE_FOO"
    assertNull "restored variable not exported" \
        "$(sh -c 'printf %s "${EDGE_FOO:-}"')"
    unset EDGE_FOO MY_EDGE_FOO EDGE_VALUE
}


th_register_test test_dotenv_restore_shell_set_variable
test_dotenv_restore_shell_set_variable() {
    # A shell sets PS4 itself, also when it is not in its environment. The
    # loader must save PS4 as a shell variable. dash cannot remove the
    # export flag of PS4 after the activation, so check the saved state.
    unset PS4
    PS4='mine '
    printf '%s\n' 'PS4=dotenv' > "$PIPENV_DOTENV_LOCATION"

    cd -- "$TEST_ENVS_PIPENV/B" || fail "cd to env B"
    pyvenv_activate || fail "pyvenv_activate in env B"
    assertEquals "saved as a shell variable" "v PS4" \
        "$(printf '%s\n' "$_PYVENV_ACTIVATE_PIPENV_DOTENV_EXISTING_VALS" \
            | cut -d' ' -f1,2)"
    pyvenv_deactivate || fail "pyvenv_deactivate in env B"

    assertEquals "old value restored" "mine " "$PS4"
    unset PS4
    PS4='+ '
}


th_register_test test_dotenv_activate_twice
test_dotenv_activate_twice() {
    printf '%s\n' 'EDGE_TWICE=dotenv' > "$PIPENV_DOTENV_LOCATION"

    cd -- "$TEST_ENVS_PIPENV/B" || fail "cd to env B"
    pyvenv_activate || fail "pyvenv_activate in env B"
    pyvenv_activate || fail "pyvenv_activate twice in env B"
    assertEquals "dotenv value" "dotenv" "${EDGE_TWICE:-}"

    pyvenv_deactivate || fail "pyvenv_deactivate in env B"
    assertNull "dotenv value unloaded" "${EDGE_TWICE+x}"
}


th_register_test test_dotenv_activate_twice_symlink
test_dotenv_activate_twice_symlink() {
    # In a project behind a symbolic link, $VIRTUAL_ENV is a physical path
    # and $PWD is a logical path.
    ln -s -- "$TEST_ENVS_UV/B" "$SHUNIT_TMPDIR/uv_link" || fail "create link"

    cd -- "$SHUNIT_TMPDIR/uv_link" || fail "cd to link to uv env B"
    pyvenv_activate || fail "pyvenv_activate in link to uv env B"
    pyvenv_activate || fail "pyvenv_activate twice in link to uv env B"

    pyvenv_deactivate || fail "pyvenv_deactivate in link to uv env B"
    rm -f -- "$SHUNIT_TMPDIR/uv_link"
}


th_register_test test_dotenv_rollback
test_dotenv_rollback() {
    # The export of a read-only variable fails. The activation must undo the
    # variables that the dotenv file already set.
    # shellcheck disable=SC2034
    readonly EDGE_RO=old
    EDGE_KEEP=old
    cat > "$PIPENV_DOTENV_LOCATION" <<'EOF'
EDGE_FIRST=1
EDGE_KEEP=new
EDGE_RO=new
EOF

    cd -- "$TEST_ENVS_PIPENV/B" || fail "cd to env B"
    pyvenv_activate 2>/dev/null && fail "pyvenv_activate should fail"

    assertNull "virtual environment not active" "${VIRTUAL_ENV:-}"
    assertNull "first variable undone" "${EDGE_FIRST+x}"
    assertEquals "overwritten variable restored" "old" "$EDGE_KEEP"
    assertNull "no dotenv list left" \
        "${_PYVENV_ACTIVATE_PIPENV_DOTENV_VARS:-}${_PYVENV_ACTIVATE_PIPENV_DOTENV_EXISTING_VALS:-}"
    assertNull "no helper variable left" \
        "$(set | grep -E '^pa_[a-z_]*_=' | cut -d= -f1)"
    unset EDGE_KEEP
}


th_register_test test_dotenv_python_error
test_dotenv_python_error() {
    # If the dotenv script fails after it printed a variable, the activation
    # must fail and undo its changes. Pipenv itself fails first on most
    # broken files, so a stub replaces the script. The subshell keeps the
    # stub out of the other tests.
    printf '%s\n' 'EDGE_A=1' > "$PIPENV_DOTENV_LOCATION"
    result="$(
        # shellcheck disable=SC2329
        _pyvenv_activate_get_dotenv_variables() {
            echo "EDGE_A MQ=="
            return 1
        }
        cd -- "$TEST_ENVS_PIPENV/B" || exit 1
        pyvenv_activate 2>/dev/null
        echo "status=$? venv=${VIRTUAL_ENV:-} a=${EDGE_A-unset}"
        set | grep -E '^pa_[a-z_]*_=' | cut -d= -f1
    )"
    assertEquals "activation failed and undone" \
        "status=1 venv= a=unset" "$result"
}


th_register_test test_activate_script_failure
test_activate_script_failure() {
    # If the activate script fails, the activation must undo what the script
    # already changed.
    bad_dir="$SHUNIT_TMPDIR/bad_activate"
    mkdir -p -- "$bad_dir/proj" "$bad_dir/venv/bin" || fail "create dirs"
    cat > "$bad_dir/venv/bin/activate" <<'EOF'
deactivate() {
    PATH="$_BAD_OLD_PATH"
    unset VIRTUAL_ENV _BAD_OLD_PATH
    unset -f deactivate
}
_BAD_OLD_PATH="$PATH"
VIRTUAL_ENV=/bad/venv
export VIRTUAL_ENV
PATH="/bad/venv/bin:$PATH"
return 1
EOF
    printf '%s\n' "$bad_dir/venv" > "$bad_dir/proj/.pyvenv_venv_path"
    chmod 400 "$bad_dir/proj/.pyvenv_venv_path"
    old_path="$PATH"

    cd -- "$bad_dir/proj" || fail "cd to project"
    pyvenv_activate 2>/dev/null && fail "pyvenv_activate should fail"

    assertNull "virtual environment not active" "${VIRTUAL_ENV:-}"
    assertEquals "PATH restored" "$old_path" "$PATH"
    assertNull "no helper variable left" \
        "$(set | grep -E '^pa_[a-z_]*_=' | cut -d= -f1)"
    cd -- "$TEST_ENVS_TMPDIR" || fail "cd to envs tmpdir"
    rm -rf -- "$bad_dir"
}


. "$TEST_DIR/shunit2/shunit2"
