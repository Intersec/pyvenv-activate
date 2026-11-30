#!/bin/sh
# Disable source following.
#   shellcheck disable=SC1090,SC1091
# Command appears to be unreachable.
#   shellcheck disable=SC2317


TEST_SCRIPT="$0"
TEST_DIR="$(dirname -- "$TEST_SCRIPT")"
. "$TEST_DIR/test_helpers"


# Change directory and give a reply to the question of the auto activation.
#
# Args:
#   reply: string: The reply of the user.
#   dir:   string: The directory to go to.
th_cd_with_reply() {
    $cd_cmd -- "$2" 2>/dev/null <<EOF
$1
EOF
}

th_reset_lists() {
    rm -rf -- "${PYVENV_ACTIVATE_ALLOWED_LIST%/*}" \
        "${PYVENV_ACTIVATE_DISALLOWED_LIST%/*}"
}

th_is_host_python() {
    [ "$HOST_PYTHON_PATH" = "$(th_get_python_path)" ]
}

setUp() {
    th_setUp || return 1
    th_reset_lists
    export PYVENV_ACTIVATE_AUTO_PROMPT=1
    # The replies come from a here-document, not from a terminal.
    _PYVENV_AUTO_ACTIVATE_ASK_WITHOUT_TTY=1
}

tearDown() {
    th_tearDown
    export PYVENV_ACTIVATE_AUTO_PROMPT=0
    unset _PYVENV_AUTO_ACTIVATE_ASK_WITHOUT_TTY
}


th_register_auto_activate_tests test_pyvenv_auto_activate_prompt_once
test_pyvenv_auto_activate_prompt_once() {
    enable_cmd="$1"
    disable_cmd="$2"
    cd_cmd="$3"

    $enable_cmd || fail "enable auto activate"

    # Reply no: the project is not activated.
    th_cd_with_reply "n" "$TEST_ENVS_UV/A" || fail "cd to env A"
    assertTrue "env A not activated after no" th_is_host_python

    # The answer stays valid in the project, so a new reply is not read.
    th_cd_with_reply "y" "$TEST_ENVS_UV/A/1" || fail "cd to env A/1"
    assertTrue "env A not activated after no in A/1" th_is_host_python

    # An empty reply means no.
    $cd_cmd -- "$TEST_ENVS_TMPDIR" || fail "cd to envs tmpdir"
    th_cd_with_reply "" "$TEST_ENVS_UV/A" || fail "cd to env A"
    assertTrue "env A not activated after empty reply" th_is_host_python

    # A closed input means no.
    $cd_cmd -- "$TEST_ENVS_TMPDIR" || fail "cd to envs tmpdir"
    $cd_cmd -- "$TEST_ENVS_UV/A" 2>/dev/null </dev/null || fail "cd to env A"
    assertTrue "env A not activated after closed input" th_is_host_python

    # The question is asked again after we leave the project.
    $cd_cmd -- "$TEST_ENVS_TMPDIR" || fail "cd to envs tmpdir"
    th_cd_with_reply "y" "$TEST_ENVS_UV/A" || fail "cd to env A"
    assertFalse "env A activated after yes" th_is_host_python

    # Reply yes adds nothing to the lists.
    assertFalse "allowed list not created after yes" \
        "[ -e '$PYVENV_ACTIVATE_ALLOWED_LIST' ]"

    $cd_cmd -- "$TEST_ENVS_TMPDIR" || fail "cd to envs tmpdir"
    assertTrue "env A deactivated after leaving it" th_is_host_python

    $disable_cmd || fail "disable auto activate"
}


th_register_auto_activate_tests test_pyvenv_auto_activate_prompt_lists
test_pyvenv_auto_activate_prompt_lists() {
    enable_cmd="$1"
    disable_cmd="$2"
    cd_cmd="$3"

    $enable_cmd || fail "enable auto activate"

    env_a_dir="$(_pyvenv_activate_get_dir_abs_path "$TEST_ENVS_UV/A")"
    env_b_dir="$(_pyvenv_activate_get_dir_abs_path "$TEST_ENVS_UV/B")"

    # Reply always: the project is activated and added to the allowed list.
    th_cd_with_reply "a" "$TEST_ENVS_UV/A" || fail "cd to env A"
    assertFalse "env A activated after always" th_is_host_python
    assertEquals "env A in allowed list" \
        "$env_a_dir" "$(cat "$PYVENV_ACTIVATE_ALLOWED_LIST")"

    # An allowed project is activated without a question, also from a
    # subdirectory.
    $cd_cmd -- "$TEST_ENVS_TMPDIR" || fail "cd to envs tmpdir"
    $cd_cmd -- "$TEST_ENVS_UV/A/1/2" 2>/dev/null </dev/null \
        || fail "cd to env A/1/2"
    assertFalse "allowed env A activated in A/1/2" th_is_host_python

    # Reply never: the project is not activated and added to the disallowed
    # list.
    $cd_cmd -- "$TEST_ENVS_TMPDIR" || fail "cd to envs tmpdir"
    th_cd_with_reply "e" "$TEST_ENVS_UV/B" || fail "cd to env B"
    assertTrue "env B not activated after never" th_is_host_python
    assertEquals "env B in disallowed list" \
        "$env_b_dir" "$(cat "$PYVENV_ACTIVATE_DISALLOWED_LIST")"

    # A disallowed project is not activated, and no reply is read.
    $cd_cmd -- "$TEST_ENVS_TMPDIR" || fail "cd to envs tmpdir"
    th_cd_with_reply "y" "$TEST_ENVS_UV/B" || fail "cd to env B"
    assertTrue "disallowed env B not activated" th_is_host_python

    # The disallowed list has priority over the allowed list.
    _pyvenv_activate_safe_echo "$env_a_dir" \
        >> "$PYVENV_ACTIVATE_DISALLOWED_LIST"
    $cd_cmd -- "$TEST_ENVS_TMPDIR" || fail "cd to envs tmpdir"
    th_cd_with_reply "y" "$TEST_ENVS_UV/A" || fail "cd to env A"
    assertTrue "env A in both lists not activated" th_is_host_python

    $cd_cmd -- "$TEST_ENVS_TMPDIR" || fail "cd to envs tmpdir"

    $disable_cmd || fail "disable auto activate"
}


th_register_auto_activate_tests test_pyvenv_auto_activate_prompt_disabled
test_pyvenv_auto_activate_prompt_disabled() {
    enable_cmd="$1"
    disable_cmd="$2"
    cd_cmd="$3"

    export PYVENV_ACTIVATE_AUTO_PROMPT=0
    $enable_cmd || fail "enable auto activate"

    # Without the question, the project is activated and no reply is read.
    th_cd_with_reply "n" "$TEST_ENVS_UV/A" || fail "cd to env A"
    assertFalse "env A activated without question" th_is_host_python

    $cd_cmd -- "$TEST_ENVS_TMPDIR" || fail "cd to envs tmpdir"

    $disable_cmd || fail "disable auto activate"
}


th_register_auto_activate_tests test_pyvenv_auto_activate_prompt_no_tty
test_pyvenv_auto_activate_prompt_no_tty() {
    enable_cmd="$1"
    disable_cmd="$2"
    cd_cmd="$3"

    $enable_cmd || fail "enable auto activate"
    unset _PYVENV_AUTO_ACTIVATE_ASK_WITHOUT_TTY

    # Without a terminal, the project is not activated, and the input is
    # left to the next command.
    {
        $cd_cmd -- "$TEST_ENVS_UV/A" 2>/dev/null || fail "cd to env A"
        IFS= read -r next_line
    } <<EOF
y
EOF
    assertTrue "env A not activated without a terminal" th_is_host_python
    assertEquals "input not read without a terminal" "y" "$next_line"

    # No answer is kept, so the question comes at the next check.
    _PYVENV_AUTO_ACTIVATE_ASK_WITHOUT_TTY=1
    th_cd_with_reply "y" "$TEST_ENVS_UV/A/1" || fail "cd to env A/1"
    assertFalse "env A activated after yes in A/1" th_is_host_python

    $cd_cmd -- "$TEST_ENVS_TMPDIR" || fail "cd to envs tmpdir"

    $disable_cmd || fail "disable auto activate"
}


th_register_test test_pyvenv_auto_activate_prompt_newline
test_pyvenv_auto_activate_prompt_newline() {
    env_a_dir="$(_pyvenv_activate_get_dir_abs_path "$TEST_ENVS_UV/A")"

    # The second line of this path is the path of env A.
    evil_dir="$SHUNIT_TMPDIR/evil
$env_a_dir"
    mkdir -p -- "$evil_dir" || fail "create directory with a newline"
    touch -- "$evil_dir/uv.lock" || fail "create uv.lock"

    _pyvenv_auto_activate_add_to_list "$env_a_dir" \
        "$PYVENV_ACTIVATE_ALLOWED_LIST" || fail "allow env A"

    # The allowed line of env A does not match.
    _pyvenv_auto_activate_is_allowed "$evil_dir/uv.lock" uv \
        2>/dev/null </dev/null
    assertFalse "path with a newline not allowed by the list" $?

    # The reply always is refused, and adds nothing to the lists.
    unset _PYVENV_AUTO_ACTIVATE_ASKED_PROJ_FILE
    _pyvenv_auto_activate_is_allowed "$evil_dir/uv.lock" uv \
        2>/dev/null <<EOF
a
EOF
    assertFalse "path with a newline not allowed by always" $?
    assertEquals "allowed list unchanged" \
        "$env_a_dir" "$(cat "$PYVENV_ACTIVATE_ALLOWED_LIST")"
    assertFalse "disallowed list not created" \
        "[ -e '$PYVENV_ACTIVATE_DISALLOWED_LIST' ]"

    # The reply yes is accepted.
    unset _PYVENV_AUTO_ACTIVATE_ASKED_PROJ_FILE
    _pyvenv_auto_activate_is_allowed "$evil_dir/uv.lock" uv \
        2>/dev/null <<EOF
y
EOF
    assertTrue "path with a newline allowed by yes" $?

    # The list never takes a path with a newline.
    _pyvenv_auto_activate_add_to_list "$evil_dir" \
        "$PYVENV_ACTIVATE_ALLOWED_LIST" 2>/dev/null
    assertFalse "add path with a newline fails" $?
    assertEquals "allowed list unchanged after add" \
        "$env_a_dir" "$(cat "$PYVENV_ACTIVATE_ALLOWED_LIST")"

    # A trailing newline does not match the line of the directory without
    # it.
    trail_dir="$SHUNIT_TMPDIR/trail
"
    mkdir -p -- "$trail_dir" "$SHUNIT_TMPDIR/trail" \
        || fail "create directory with a trailing newline"
    touch -- "$trail_dir/uv.lock" || fail "create uv.lock"
    _pyvenv_auto_activate_add_to_list "$SHUNIT_TMPDIR/trail" \
        "$PYVENV_ACTIVATE_ALLOWED_LIST" || fail "allow trail"
    unset _PYVENV_AUTO_ACTIVATE_ASKED_PROJ_FILE
    _pyvenv_auto_activate_is_allowed "$trail_dir/uv.lock" uv \
        2>/dev/null </dev/null
    assertFalse "trailing newline not allowed by the list" $?

    unset _PYVENV_AUTO_ACTIVATE_ASKED_PROJ_FILE \
        _PYVENV_AUTO_ACTIVATE_ASKED_ANSWER
    rm -rf -- "$SHUNIT_TMPDIR/evil
" "$trail_dir" "$SHUNIT_TMPDIR/trail"
}


. "$TEST_DIR/shunit2/shunit2"
