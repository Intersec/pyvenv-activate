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


th_register_auto_activate_tests test_auto_activate_venv_created_later
test_auto_activate_venv_created_later() {
    enable_cmd="$1"
    disable_cmd="$2"
    cd_cmd="$3"

    proj="$SHUNIT_TMPDIR/later"
    mkdir -p -- "$proj/sub" || fail "create directories"
    touch -- "$proj/uv.lock" || fail "create uv.lock"

    $enable_cmd || fail "enable auto activate"

    # No virtual environment yet.
    $cd_cmd -- "$proj" 2>/dev/null || fail "cd to project"
    assertNull "no virtual environment yet" "${VIRTUAL_ENV:-}"

    # Create the virtual environment, as `uv sync` does.
    ln -s -- "$TEST_ENVS_UV/A/.venv" "$proj/.venv" || fail "create .venv"
    $cd_cmd -- "$proj/sub" 2>/dev/null || fail "cd to project/sub"
    assertEquals "virtual environment active after creation" \
        "$(_pyvenv_activate_get_dir_abs_path "$TEST_ENVS_UV/A/.venv")" \
        "$(_pyvenv_activate_get_dir_abs_path "${VIRTUAL_ENV:-/}")"

    $cd_cmd -- "$TEST_ENVS_TMPDIR" || fail "cd to envs tmpdir"
    assertNull "virtual environment inactive after leaving" "${VIRTUAL_ENV:-}"

    $disable_cmd || fail "disable auto activate"
    rm -rf -- "$proj"
}


th_register_test test_deactivate_without_function
test_deactivate_without_function() {
    host_path="$PATH"

    cd -- "$TEST_ENVS_UV/A" || fail "cd to env A"
    pyvenv_activate || fail "pyvenv_activate in env A"

    # A child shell inherits the environment, but not the function.
    unset -f deactivate
    pyvenv_deactivate || fail "pyvenv_deactivate without function"

    assertNull "VIRTUAL_ENV unset" "${VIRTUAL_ENV:-}"
    assertEquals "PATH restored" "$host_path" "$PATH"
    assertEquals "python path equals to host" \
        "$HOST_PYTHON_PATH" "$(th_get_python_path)"

    # An executable named deactivate in PATH is not the function.
    mkdir -p -- "$SHUNIT_TMPDIR/deact_bin" || fail "create directory"
    printf '%s\n' '#!/bin/sh' 'exit 0' > "$SHUNIT_TMPDIR/deact_bin/deactivate"
    chmod +x "$SHUNIT_TMPDIR/deact_bin/deactivate"
    PATH="$SHUNIT_TMPDIR/deact_bin:$PATH"
    host_path="$PATH"
    # A child shell does not get the variables that activate does not
    # export. Without this unset, activate would restore the old PATH.
    unset _OLD_VIRTUAL_PATH _OLD_VIRTUAL_PS1 _OLD_VIRTUAL_PYTHONHOME
    pyvenv_activate || fail "pyvenv_activate in env A again"
    unset -f deactivate
    pyvenv_deactivate || fail "pyvenv_deactivate with an executable"
    assertNull "VIRTUAL_ENV unset with an executable" "${VIRTUAL_ENV:-}"
    assertEquals "PATH restored with an executable" "$host_path" "$PATH"
    PATH="${PATH#"$SHUNIT_TMPDIR/deact_bin:"}"
    rm -rf -- "$SHUNIT_TMPDIR/deact_bin"
}


th_register_test test_disable_forgets_project
test_disable_forgets_project() {
    th_auto_activate_check_proj_enable
    cd -- "$TEST_ENVS_UV/A" || fail "cd to env A"
    pyvenv_auto_activate_check_proj || fail "check env A"
    assertNotNull "project marked" "${_PYVENV_AUTO_ACTIVATE_PROJ_FILE:-}"

    pyvenv_auto_activate_disable || fail "disable auto activate"
    assertNull "project forgotten" "${_PYVENV_AUTO_ACTIVATE_PROJ_FILE:-}"

    pyvenv_deactivate || fail "pyvenv_deactivate in env A"
}


th_register_test test_enable_in_project
test_enable_in_project() {
    # A shell that starts in a project activates it, also in chpwd mode.
    # The Bash hooks activate it at the first prompt, and the other shells
    # when the auto activation is enabled.
    cd -- "$TEST_ENVS_UV/A" || fail "cd to env A"
    pyvenv_auto_activate_enable chpwd || fail "enable auto activate"
    if [ -n "${BASH_VERSION:-}" ]; then
        assertNull "env A inactive before the first prompt" \
            "${VIRTUAL_ENV:-}"
        th_auto_activate_bash_cd . || fail "first prompt in env A"
    fi
    assertEquals "env A active" \
        "$(_pyvenv_activate_get_dir_abs_path "$TEST_ENVS_UV/A/.venv")" \
        "$(_pyvenv_activate_get_dir_abs_path "${VIRTUAL_ENV:-/}")"

    pyvenv_auto_activate_disable || fail "disable auto activate"
    pyvenv_deactivate || fail "pyvenv_deactivate env A"
}


if [ -n "${BASH_VERSION:-}" ] || [ -n "${ZSH_VERSION:-}" ]; then
    th_register_test test_enable_keeps_startup_path
fi
test_enable_keeps_startup_path() {
    # A startup file can add to PATH after the enable. Leaving the project
    # must keep that entry.
    if [ -n "${BASH_VERSION:-}" ]; then
        prompt_cd=th_auto_activate_bash_cd
    else
        prompt_cd=th_auto_activate_zsh_cd
    fi
    startup_bin="$SHUNIT_TMPDIR/startup_bin"

    cd -- "$TEST_ENVS_UV/A" || fail "cd to env A"
    pyvenv_auto_activate_enable prompt || fail "enable auto activate"
    PATH="$startup_bin:$PATH"

    $prompt_cd . || fail "first prompt in env A"
    assertEquals "env A active at the first prompt" \
        "$(_pyvenv_activate_get_dir_abs_path "$TEST_ENVS_UV/A/.venv")" \
        "$(_pyvenv_activate_get_dir_abs_path "${VIRTUAL_ENV:-/}")"

    $prompt_cd -- "$TEST_ENVS_TMPDIR" || fail "cd to envs tmpdir"
    assertNull "env A inactive after leaving" "${VIRTUAL_ENV:-}"
    case ":$PATH:" in
        *":$startup_bin:"*) ;;
        *) fail "PATH lost the entry of the startup file" ;;
    esac

    pyvenv_auto_activate_disable || fail "disable auto activate"
    PATH="${PATH#"$startup_bin:"}"
}


. "$TEST_DIR/shunit2/shunit2"
