#!/bin/sh
#
# pyvenv-activate.sh is a script containing a set of functions to activate
# and deactivate a python virtual environment directly within the current
# shell.

# shellcheck disable=SC2034

# The version of pyvenv-activate.
PYVENV_ACTIVATE_VERSION=4.0

# The file name used to store the path of the virtual environment when using
# venv projects.
PYVENV_ACTIVATE_VENV_PATH_FILE_NAME=.pyvenv_venv_path

# Use top-level environment instead of lowest level by default.
# By default, we choose the lowest level of environment because this is the
# one that should have the correct environment for the current project.
# Set it to '1' to activate using top-level environment.
# Default is '0', which means that we use the lowest level of environment.
# Each value other than '1' means the lowest level.
#
# WARNING: Activating this option can have some unwanted behaviour with
# Pipenv.
# Pipenv commands always use the lowest level of environment even if a top
# level environment is already activated.
# So `pipenv run <command>` will not have the expected behaviour.
# This feature is not available for 'uv'.
PYVENV_ACTIVATE_TOP_LEVEL_ENV=0

# Ask the user before the auto activation activates a project.
# A project can run code when its virtual environment is activated: the
# `activate` script, the dotenv file, `pipenv` and `poetry` commands.
# So the auto activation asks before it activates a project that no list
# contains.
# Set it to '0' to activate each project without a question.
# Default is '1'.
: "${PYVENV_ACTIVATE_AUTO_PROMPT:=1}"

# The file that lists the project directories that the auto activation
# activates without a question, one absolute path per line.
: "${PYVENV_ACTIVATE_ALLOWED_LIST:=${XDG_DATA_HOME:-$HOME/.local/share}/pyvenv-activate/allowed.list}"

# The file that lists the project directories that the auto activation never
# activates, one absolute path per line.
: "${PYVENV_ACTIVATE_DISALLOWED_LIST:=${XDG_DATA_HOME:-$HOME/.local/share}/pyvenv-activate/disallowed.list}"

# {{{ Helpers

# Safe version of echo by using printf.
#
# See
# https://oliviercontant.com/why-is-printf-better-than-echo-in-shell-scripting/
# why echo is not safe with uncontrolled data.
_pyvenv_activate_safe_echo() {
    (
        IFS=" "
        printf '%s\n' "$*"
    )
}

# Call builtin cd command even if cd has been redefined.
#
# Some shells use `builtin` for calling the original cd command, others
# use `command`.
#
# shellcheck disable=SC2039
if (builtin printf "123" >/dev/null 2>&1); then
    _pyvenv_activate_builtin_cd() {
        # shellcheck disable=SC2039,SC2164
        builtin cd "$@"
    }
else
    _pyvenv_activate_builtin_cd() {
        command cd "$@" || return 1
    }
fi

# Get normalized absolute path of given directory.
#
# The internal calls to cd unset CDPATH. With CDPATH, cd can resolve a
# relative path in another directory, and it prints the new directory on
# the standard output.
_pyvenv_activate_get_dir_abs_path() {
    (
        unset CDPATH
        _pyvenv_activate_builtin_cd -P -- "$1" && pwd -P
    )
}

# }}}
# {{{ Pyvenv activate

# The embedded Python scripts start with this code. With "python -", the
# current directory comes first in sys.path, so a module in that directory
# would replace any other module.
_PYVENV_ACTIVATE_PYTHON_PRELUDE="import sys
sys.path[:] = [p for p in sys.path if p not in ('', '.')]"

# Try to find pipenv module for the given python executable.
#
# Args:
#   python_exec: string: the path to the python executable to use.
#
# Returns:
#   0 if found, 1 if not found.
_pyvenv_activate_find_pipenv_module() {
    "$1" - <<EOF
$_PYVENV_ACTIVATE_PYTHON_PRELUDE

try:
    if sys.version_info >= (3, 4):
        import importlib.util
        res = importlib.util.find_spec('pipenv')
    else:
        import pkgutil
        res = pkgutil.find_loader('pipenv')
except Exception:
    res = None

sys.exit(0 if res else 1)
EOF
}

# Get the current Python interpreter of Pipenv by looking at `pipenv`
# executable shebang.
#
# Outputs:
#   The path to Python executable.
_pyvenv_activate_get_pipenv_python_exec_from_shebang() {
    sed -n '1s/^#!\([^[:space:]]*python[23]*\)$/\1/p' \
        "$(command -v pipenv)" 2>/dev/null
}

# Get the current Python interpreter of Pipenv by looking at executables in
# PATH.
#
# Find the first python executable that have the pipenv module.
# We privilege python3 over python2.
#
# Outputs:
#   The path to Python executable.
_pyvenv_activate_get_pipenv_python_exec_from_path() {
    # Iterate through python3, python2 and python in that order to find a
    # valid python executable.
    for pa_python_ver in python3 python2 python; do

        # Iterate through each directories of $PATH.
        while IFS= read -r pa_path; do
            if [ -z "$pa_path" ]; then
                # Skip empty line.
                continue
            fi

            pa_python_exec="$pa_path/$pa_python_ver"

            if [ -r "$pa_python_exec" ] && [ -x "$pa_python_exec" ] \
            && _pyvenv_activate_find_pipenv_module "$pa_python_exec"; then
                # pipenv module has been found for the given python
                # executable, return now.
                _pyvenv_activate_safe_echo "$pa_python_exec"
                break 2
            fi

        done <<EOF
$(printf '%s\n' "$PATH" | tr ':' '\n')
EOF

    done

    unset pa_python_ver pa_path pa_python_exec
}

# Get the current Python interpreter of Pipenv.
#
# Outputs:
#   The path to Python executable.
_pyvenv_activate_get_pipenv_python_exec() {
    # First look at the quick resolution with the shebang.
    pa_python_exec_="$(_pyvenv_activate_get_pipenv_python_exec_from_shebang)"
    if [ -n "$pa_python_exec_" ]; then
        echo "$pa_python_exec_"
        unset pa_python_exec_
        return 0
    fi

    # Else, look at the executables in PATH.
    pa_python_exec_="$(_pyvenv_activate_get_pipenv_python_exec_from_path)"
    if [ -n "$pa_python_exec_" ]; then
        echo "$pa_python_exec_"
        unset pa_python_exec_
        return 0
    fi

    # Not found :(
    unset pa_python_exec_
    return 1
}

# Get dotenv variables by loading dotenv file with Python dotenv module.
#
# Run python code to load the dotenv file using the dotenv module with Pipenv
# python interpreter.
#
# The script will load the variables from the dotenv file overwriting the
# variables already set in the environment the same way as Pipenv.
#
# The variables are output in the format `$key base64($value)`. Since the
# value is encoded in base64, we are sure there are no special characters that
# can cause issues when parsing it back with the shell.
#
# python-dotenv accepts keys that are not valid shell variable names, such as
# `a b` or `x$(cmd)`. The shell code uses the keys in `eval`, so the script
# skips these keys with a warning.
#
# Args:
#   python_exec: string: the path to the python executable to use.
#   dotenv_file: string: the path to the dotenv file.
# Outputs:
#   The dotenv variables.
_pyvenv_activate_get_dotenv_variables() {
    "$1" - "$2" <<EOF
$_PYVENV_ACTIVATE_PYTHON_PRELUDE
from sys import argv as sys_argv, stderr as sys_stderr
from base64 import b64encode
from re import match as re_match

try:
    # Importing dotenv from pipenv is slow.
    # Try first with the regular dotenv package.
    from dotenv import dotenv_values
except ImportError:
    from pipenv.vendor.dotenv import dotenv_values

dotenv_file = sys_argv[1]
values = dotenv_values(dotenv_file)
for k, v in values.items():
    if not re_match(r'[A-Za-z_][A-Za-z0-9_]*\Z', k):
        sys_stderr.write(
            "{}: skip invalid variable name {!r}\n".format(dotenv_file, k))
        continue
    if v is None:
        # A key without "=" has no value. load_dotenv() skips it too.
        continue
    if not isinstance(v, bytes):
        v = v.encode('utf-8')
    v = b64encode(v).decode('utf-8')
    print("{} {}".format(k, v))
EOF
}

# Encode dotenv value in base64 using python.
#
# `base64` command is not POSIX, it is part of GNU coreutils.
# So, the most portable way to do it here is to use python as we are sure that
# it is available for Pipenv.
#
# Args:
#   python_exec: string: the path to the python executable to use.
#   value: string: the value to encode.
# Outputs:
#   The encoded value in base64.
_pyvenv_activate_pipenv_dotenv_encode_value() {
    "$1" - "$2" <<EOF
$_PYVENV_ACTIVATE_PYTHON_PRELUDE
from sys import argv as sys_argv
from base64 import b64encode

v = sys_argv[1]
if not isinstance(v, bytes):
    v = v.encode('utf-8')
print(b64encode(v).decode('utf-8'))
EOF
}

# Decode dotenv value as base64 using python.
#
# `base64` command is not POSIX, it is part of GNU coreutils.
# So, the most portable way to do it here is to use python as we are sure that
# it is available for Pipenv.
#
# Args:
#   python_exec: string: the path to the python executable to use.
#   value: string: the base64 value to decode.
# Outputs:
#   The decoded value, followed by the character "x". Command substitution
#   strips the trailing newlines, so the caller removes the "x" after the
#   substitution to keep them.
_pyvenv_activate_pipenv_dotenv_decode_value() {
    "$1" - "$2" <<EOF
$_PYVENV_ACTIVATE_PYTHON_PRELUDE
from sys import argv as sys_argv
from base64 import b64decode

v = sys_argv[1]
if not isinstance(v, bytes):
    v = v.encode('utf-8')
sys.stdout.write(b64decode(v).decode('utf-8') + 'x')
EOF
}

# Load variables from dotenv file the same way as Pipenv.
#
# Args:
#   proj_dir: string: The path to the Pipenv project.
# Returns:
#   0 on success, 1 on error.
_pyvenv_activate_pipenv_load_dotenv() {
    if [ -n "$PIPENV_DONT_LOAD_ENV" ]; then
        # Do nothing if PIPENV_DONT_LOAD_ENV is set.
        return 0
    fi

    if [ -n "$PIPENV_DOTENV_LOCATION" ]; then
        pa_dotenv_file_="$PIPENV_DOTENV_LOCATION"
    else
        pa_dotenv_file_="$1/.env"
    fi

    if ! [ -r "$pa_dotenv_file_" ]; then
        # Do nothing if file is not available.
        unset pa_dotenv_file_
        return 0
    fi

    # Get the python executable
    pa_python_exec_="$(_pyvenv_activate_get_pipenv_python_exec)"
    if [ -z "$pa_python_exec_" ]; then
        _pyvenv_activate_safe_echo "unable to find python executable" >&2
        unset pa_dotenv_file_ pa_python_exec_
        return 1
    fi

    # Read the output before the loop. In a here-document, the shell would
    # drop the exit status of the script, and a Python error, such as an
    # invalid UTF-8 byte in the file, would load nothing without an error.
    if ! pa_dotenv_out_="$(_pyvenv_activate_get_dotenv_variables \
        "$pa_python_exec_" "$pa_dotenv_file_")"; then
        _pyvenv_activate_safe_echo "unable to read '$pa_dotenv_file_'" >&2
        unset pa_dotenv_file_ pa_python_exec_ pa_dotenv_out_
        return 1
    fi

    # The global lists grow with each variable that changes. So if a step
    # fails, _pyvenv_deactivate_pipenv_unload_dotenv() can undo the variables
    # already set.
    pa_res_=0

    # Read variables line by lines.
    # Since the values are encoded, we are sure that each line corresponds to
    # one and only one variable.
    while IFS= read -r pa_dotenv_line_; do
        if [ -z "$pa_dotenv_line_" ]; then
            # Line is empty, this can happen if the dotenv is empty.
            continue
        fi

        # Split up the key and the value.
        IFS=" " read -r pa_dotenv_key_ pa_dotenv_value_ <<EOF
$pa_dotenv_line_
EOF

        # The key goes into `eval`. The Python script already skips invalid
        # names, so this check is a second barrier.
        # This loop runs in the shell of the user, so a key can also replace
        # a variable of the loop, such as the Python executable. Skip the
        # names of the helper variables and of the global variables.
        case "$pa_dotenv_key_" in
            ''|[0-9]*|*[!A-Za-z0-9_]*)
                _pyvenv_activate_safe_echo "skip invalid variable name '$pa_dotenv_key_'" >&2
                continue
                ;;
            pa_*_|_PYVENV_*)
                _pyvenv_activate_safe_echo "skip reserved variable name '$pa_dotenv_key_'" >&2
                continue
                ;;
        esac

        # Key already exists in shell environment.
        # We will need to store it in order to restore it on unload.
        pa_existing_line_=
        if eval "[ -n \"\${$pa_dotenv_key_+x}\" ]"; then
            # Get the existing value and encode it.
            # Read the value without command substitution, which strips the
            # trailing newlines. The key is a valid name, checked above.
            eval "pa_existing_val_=\"\$$pa_dotenv_key_\""
            if ! pa_existing_val_="$(_pyvenv_activate_pipenv_dotenv_encode_value \
                "$pa_python_exec_" "$pa_existing_val_")"; then
                pa_res_=1
                break
            fi

            # Get type of existing variable, if it is exported or not.
            # `ENVIRON` of awk holds only the exported variables. A child
            # shell would also see the variables that it sets itself, such
            # as `PS4` or `OPTIND`.
            if awk 'BEGIN { exit !(ARGV[1] in ENVIRON) }' "$pa_dotenv_key_"
            then
                pa_existing_kind_='e'
            else
                pa_existing_kind_='v'
            fi

            # Create the line to be inserted in the variable.
            pa_existing_line_="$(printf '%s %s %s' "$pa_existing_kind_" \
                "$pa_dotenv_key_" "$pa_existing_val_")"
        fi

        # Decode the value.
        if ! pa_dotenv_value_="$(_pyvenv_activate_pipenv_dotenv_decode_value \
            "$pa_python_exec_" "$pa_dotenv_value_")"; then
            pa_res_=1
            break
        fi
        pa_dotenv_value_="${pa_dotenv_value_%x}"

        # Export the value in the current environment. A failed export of a
        # read-only variable stops a non-interactive dash, and `command
        # export` finds no external command in zsh. So try the assignment in
        # a subshell first: it fails on a read-only variable.
        if ! ( eval "$pa_dotenv_key_=" ) 2>/dev/null \
        || ! export "$pa_dotenv_key_=$pa_dotenv_value_"; then
            pa_res_=1
            break
        fi

        # Add the variable to the global lists only after the export. A
        # variable that did not change must not be unset or restored: unset
        # on a read-only variable also stops a non-interactive shell.
        if [ -n "$pa_existing_line_" ]; then
            if [ -z "$_PYVENV_ACTIVATE_PIPENV_DOTENV_EXISTING_VALS" ]; then
                _PYVENV_ACTIVATE_PIPENV_DOTENV_EXISTING_VALS="$pa_existing_line_"
            else
                _PYVENV_ACTIVATE_PIPENV_DOTENV_EXISTING_VALS="$_PYVENV_ACTIVATE_PIPENV_DOTENV_EXISTING_VALS
$pa_existing_line_"
            fi
        fi

        if [ -z "$_PYVENV_ACTIVATE_PIPENV_DOTENV_VARS" ]; then
            _PYVENV_ACTIVATE_PIPENV_DOTENV_VARS="${pa_dotenv_key_}"
        else
            _PYVENV_ACTIVATE_PIPENV_DOTENV_VARS="${_PYVENV_ACTIVATE_PIPENV_DOTENV_VARS}
${pa_dotenv_key_}"
        fi

        unset pa_existing_val_ pa_existing_kind_ pa_existing_line_
    done <<EOF
$pa_dotenv_out_
EOF

    unset pa_dotenv_file_ pa_python_exec_ pa_dotenv_out_ pa_dotenv_line_ \
        pa_dotenv_key_ pa_dotenv_value_ pa_existing_val_ pa_existing_kind_ \
        pa_existing_line_

    if [ "$pa_res_" = 0 ]; then
        unset pa_res_
        return 0
    fi
    unset pa_res_
    return 1
}

# Find project directory containing a Python virtual environment file.
#
# For Pipenv, it respects the PIPENV_MAX_DEPTH, PIPENV_NO_INHERIT and
# PIPENV_PIPFILE environment variables.
#
# Outputs:
#   "$proj_type:$proj_dir" with:
#       - proj_type: the project type, either "pipenv", "poetry", "uv" or
#                    "venv".
#       - proj_dir:  the project root directory.
_pyvenv_activate_find_proj() {
    if [ -n "$PIPENV_PIPFILE" ] && [ -r "$PIPENV_PIPFILE" ]; then
        # If PIPENV_PIPFILE is set and the file is present, use it instead.
        _pyvenv_activate_safe_echo "pipenv:$PIPENV_PIPFILE"
        return 0
    fi

    pa_current_dir_="$PWD"

    if [ -n "$PIPENV_NO_INHERIT" ]; then
        # PIPENV_NO_INHERIT is set.
        pa_pipenv_max_depth_=1
    elif [ -z "$PIPENV_MAX_DEPTH" ]; then
        # Default PIPENV_MAX_DEPTH is 3 according to Pipenv documentation.
        pa_pipenv_max_depth_=3
    elif ! [ "$PIPENV_MAX_DEPTH" -ge 1 ] 2>/dev/null; then
        # PIPENV_MAX_DEPTH is not an integer or less than 1.
        pa_pipenv_max_depth_=1
    else
        # PIPENV_MAX_DEPTH is an integer greater or equal to 1.
        pa_pipenv_max_depth_="$PIPENV_MAX_DEPTH"
    fi

    pa_i_=0
    pa_proj_=

    while true; do
        pa_proj_file_="$pa_current_dir_/Pipfile.lock"
        if [ "$pa_i_" -lt "$pa_pipenv_max_depth_" ] \
        && [ -r "$pa_proj_file_" ]; then
            # Pipfile has been found according to the max depth.
            pa_proj_="pipenv:$pa_proj_file_"
            if [ "$PYVENV_ACTIVATE_TOP_LEVEL_ENV" != 1 ]; then
                break
            fi
        fi

        pa_proj_file_="$pa_current_dir_/poetry.lock"
        if [ -r "$pa_proj_file_" ]; then
            # Poetry has been found.
            pa_proj_="poetry:$pa_proj_file_"
            if [ "$PYVENV_ACTIVATE_TOP_LEVEL_ENV" != 1 ]; then
                break
            fi
        fi

        # A uv project always stops the search, also in top-level mode.
        # Print it with the other types below, so that the output has only
        # one project.
        pa_proj_file_="$pa_current_dir_/uv.lock"
        if [ -r "$pa_proj_file_" ]; then
            # UV has been found.
            pa_proj_="uv:$pa_proj_file_"
            break
        fi

        # Assuming uv for pylock.toml
        pa_proj_file_="$pa_current_dir_/pylock.toml"
        if [ -r "$pa_proj_file_" ]; then
            # UV has been found.
            pa_proj_="uv:$pa_proj_file_"
            break
        fi

        pa_proj_file_="$pa_current_dir_/$PYVENV_ACTIVATE_VENV_PATH_FILE_NAME"
        if [ -r "$pa_proj_file_" ]; then
            # Venv path file has been found.
            pa_proj_="venv:$pa_proj_file_"
            if [ "$PYVENV_ACTIVATE_TOP_LEVEL_ENV" != 1 ]; then
                break
            fi
        fi

        if [ -z "$pa_current_dir_" ] || [ "$pa_current_dir_" = "/" ]; then
            # We reached the root directory.
            break
        fi

        pa_i_=$((pa_i_ + 1))

        # Use parameter expansion to get the dirname.
        pa_current_dir_="${pa_current_dir_%/*}"
    done

    if [ -n "$pa_proj_" ]; then
        _pyvenv_activate_safe_echo "$pa_proj_"
    fi

    unset pa_current_dir_ pa_pipenv_max_depth_ pa_i_ pa_proj_ pa_proj_file_
}

# Get python virtual environment directory of the project.
#
# Args:
#   proj_file: string: The path to the project file.
#   proj_type: string: The type of the project to activate, "pipenv",
#                      "poetry", "uv", or "venv".
# Outputs:
#   The virtual environment directory.
#
# Returns:
#   0 on success, 1 on error.
_pyvenv_activate_get_venv_dir() {
    pa_proj_file_="$1"
    pa_proj_type_="$2"
    pa_proj_dir_="${pa_proj_file_%/*}"

    case "$pa_proj_type_" in
        pipenv)
            # Change directory to proj file directory to get the correct
            # environment path
            if ! (
                    unset VIRTUAL_ENV CDPATH;
                    _pyvenv_activate_builtin_cd -- "$pa_proj_dir_" && \
                    pipenv --venv
            ); then
                unset pa_proj_file_ pa_proj_type_
                return 1
            fi
            ;;

        poetry)
            # Change directory to proj file directory to get the correct
            # environment path
            if ! (
                    unset VIRTUAL_ENV CDPATH;
                    _pyvenv_activate_builtin_cd -- "$pa_proj_dir_" && \
                    poetry env info -p
            ); then
                unset pa_proj_file_ pa_proj_type_
                return 1
            fi
            ;;

        uv)
            # Use parameter expansion to get the dirname.
            pa_current_dir_="${pa_proj_file_%/*}"

            # The default uv venv dir is in the current '.venv' directory,
            # unless `UV_PROJECT_ENVIRONMENT` is set.
            if [ -z "$UV_PROJECT_ENVIRONMENT" ]; then
                # Default venv directory
                _pyvenv_activate_safe_echo "$pa_current_dir_/.venv"
            elif [ "${UV_PROJECT_ENVIRONMENT#/}" = "$UV_PROJECT_ENVIRONMENT" ]; then
                # Relative $UV_PROJECT_ENVIRONMENT
                _pyvenv_activate_safe_echo "$pa_current_dir_/$UV_PROJECT_ENVIRONMENT"
            else
                # Absolute $UV_PROJECT_ENVIRONMENT
                _pyvenv_activate_safe_echo "$UV_PROJECT_ENVIRONMENT"
            fi

            unset pa_current_dir_
            ;;

        venv)
            # stat(1) is not in POSIX, the most portable way to get the rights
            # and owner of a file is to use ls and awk.
            # `ls -n` prints the numeric user ID, which exists even when the
            # user has no name, for example in a container.
            # shellcheck disable=SC2012
            pa_proj_file_infos_="$(ls -ldn "$pa_proj_file_" | \
                awk '{print $1,$3;}')"

            if [ "${pa_proj_file_infos_#* }" != "$(id -u)" ]; then
                _pyvenv_activate_safe_echo \
                    "'$pa_proj_file_' is not owned by the current user" >&2
                unset pa_proj_file_ pa_proj_type_ pa_proj_file_infos_
                return 1
            fi

            # GNU ls adds "." for a SELinux context, and macOS adds "@" for
            # extended attributes. A "+" means an ACL, which can give access
            # to other users, so it stays an error.
            case "${pa_proj_file_infos_% *}" in
                -r--------|-r--------.|-r--------@)
                    ;;
                *)
                    _pyvenv_activate_safe_echo \
                        "'$pa_proj_file_' has weak permission, expected read-only by owner (400)" >&2
                    unset pa_proj_file_ pa_proj_type_ pa_proj_file_infos_
                    return 1
                    ;;
            esac

            unset pa_proj_file_infos_

            # Accept a last line without a newline.
            if ! IFS= read -r pa_venv_dir_ < "$pa_proj_file_" \
            && [ -z "$pa_venv_dir_" ]; then
                _pyvenv_activate_safe_echo "unable to read '$pa_proj_file_'" >&2
                unset pa_proj_file_ pa_proj_type_ pa_venv_dir_
                return 1
            fi

            if [ "$pa_venv_dir_" = "${pa_venv_dir_#/}" ]; then
                _pyvenv_activate_safe_echo "'$pa_venv_dir_' is not an absolute path" >&2
                unset pa_proj_file_ pa_proj_type_ pa_venv_dir_
                return 1
            fi

            _pyvenv_activate_safe_echo "$pa_venv_dir_"
            unset pa_venv_dir_
            ;;

        *)
            _pyvenv_activate_safe_echo \
                "invalid python virtual environment project type $pa_proj_type_" >&2
            unset pa_proj_file_ pa_proj_type_
            return 1
            ;;
    esac

    unset pa_proj_file_ pa_proj_type_ pa_proj_dir_
    return 0
}


# Activate python virtual environment project in the current shell.
#
# Unlike `pipenv shell`, this function does not create a sub-shell. It
# activates the python virtual environment directly in the current shell.
#
# Args:
#   [proj_file]: string: The path to the python virtual environment project
#                        file.
#                        Default is to look for the file in the current
#                        directory.
#   [proj_type]: string: The type of the project to activate, "pipenv",
#                        "poetry", "uv", or "venv".
#                        If not set, it will be automatically detected.
#   [venv_dir]:  string: The path to the virtual environment directory to
#                        activate.
#                        Default is to use `pipenv --venv`,
#                        `poetry env info -p`, or manual virtual env path in
#                        the project directory.
# Returns:
#   0 on success, 1 on error.
_pyvenv_activate_proj() {
    pa_proj_file_="$1"
    pa_proj_type_="$2"
    pa_venv_dir_="$3"

    if [ -z "$pa_proj_file_" ]; then
        pa_proj_="$(_pyvenv_activate_find_proj)"
        pa_proj_file_="${pa_proj_#*:}"
        pa_proj_type_="${pa_proj_%%:*}"
        unset pa_proj_

        if [ -z "$pa_proj_file_" ]; then
            _pyvenv_activate_safe_echo "unable to find a valid python virtual environment in $PWD" >&2
            unset pa_proj_file_ pa_proj_type_ pa_venv_dir_
            return 1
        fi
    fi

    if [ -z "$pa_proj_type_" ]; then
        pa_base_proj_file_name_="${pa_proj_file_##*/}"
        if [ "$pa_base_proj_file_name_" = "Pipfile.lock" ]; then
            pa_proj_type_="pipenv"
        elif [ "$pa_base_proj_file_name_" = "poetry.lock" ]; then
            pa_proj_type_="poetry"
        elif [ "$pa_base_proj_file_name_" = "uv.lock" ]; then
            pa_proj_type_="uv"
        elif [ "$pa_base_proj_file_name_" = "pylock.toml" ]; then
            pa_proj_type_="uv"
        elif [ "$pa_base_proj_file_name_" = "$PYVENV_ACTIVATE_VENV_PATH_FILE_NAME" ]; then
            pa_proj_type_="venv"
        else
            _pyvenv_activate_safe_echo "unable to find python virtual environment project type for $pa_proj_file_" >&2
            unset pa_proj_file_ pa_proj_type_ pa_venv_dir_ pa_base_proj_file_name_
            return 1
        fi
        unset pa_base_proj_file_name_
    fi

    if [ -z "$pa_venv_dir_" ]; then
        if ! pa_venv_dir_="$(_pyvenv_activate_get_venv_dir \
            "$pa_proj_file_" "$pa_proj_type_")"; then
            unset pa_proj_file_ pa_proj_type_ pa_venv_dir_
            return 1
        fi
    fi

    if ! [ -f "$pa_venv_dir_/bin/activate" ]; then
        _pyvenv_activate_safe_echo "$pa_venv_dir_ is not a valid virtual environment" >&2
        unset pa_proj_file_ pa_proj_type_ pa_venv_dir_
        return 1
    fi

    if [ -n "$VIRTUAL_ENV" ]; then
        # Compare physical paths: the tools and the activate scripts do not
        # agree on symbolic links in the path.
        if [ "$(_pyvenv_activate_get_dir_abs_path "$VIRTUAL_ENV" 2>/dev/null)" \
            = "$(_pyvenv_activate_get_dir_abs_path "$pa_venv_dir_")" ]; then
            # The virtual environment is already active. Loading the dotenv
            # file again would save its own values as the old values.
            unset pa_proj_file_ pa_proj_type_ pa_venv_dir_
            return 0
        fi
        _pyvenv_activate_safe_echo "another virtual environment is already active" >&2
        unset pa_proj_file_ pa_proj_type_ pa_venv_dir_
        return 1
    fi

    if [ "$pa_proj_type_" = "pipenv" ]; then
        if ! _pyvenv_activate_pipenv_load_dotenv "${pa_proj_file_%/*}"; then
            # Undo the variables that the dotenv file already set.
            _pyvenv_deactivate_pipenv_unload_dotenv
            unset pa_proj_file_ pa_proj_type_ pa_venv_dir_
            return 1
        fi
        export PIPENV_ACTIVE=1
    elif [ "$pa_proj_type_" = "poetry" ]; then
        export POETRY_ACTIVE=1
    fi

    # shellcheck disable=SC1090,SC1091
    if ! . "$pa_venv_dir_/bin/activate"; then
        unset pa_proj_file_ pa_proj_type_ pa_venv_dir_
        pyvenv_deactivate
        return 1
    fi

    unset pa_proj_file_ pa_proj_type_ pa_venv_dir_
    return 0
}

# Activate python virtual environment in the current shell.
#
# Unlike `pipenv shell`, this function does not create a sub-shell. It
# activates the python virtual environment directly in the current shell.
#
# Returns:
#   0 on success, 1 on error.
pyvenv_activate() {
    _pyvenv_activate_proj
}

# }}}
# {{{ Pyvenv deactivate

# Unload the dotenv file previous loaded by pyvenv_activate.
#
# Returns:
#   0 on success, 1 on error.
_pyvenv_deactivate_pipenv_unload_dotenv() {
    # Unset the variables set by the dotenv file.
    if [ -n "$_PYVENV_ACTIVATE_PIPENV_DOTENV_VARS" ]; then
        while IFS= read -r pa_var_; do
            unset "$pa_var_"
        done <<EOF
$_PYVENV_ACTIVATE_PIPENV_DOTENV_VARS
EOF
        unset pa_var_ _PYVENV_ACTIVATE_PIPENV_DOTENV_VARS
    fi

    # Restore the existing variables.
    if [ -n "$_PYVENV_ACTIVATE_PIPENV_DOTENV_EXISTING_VALS" ]; then
        pa_python_exec_="$(_pyvenv_activate_get_pipenv_python_exec)"
        if [ -z "$pa_python_exec_" ]; then
            # Keep the list, so that a later call can restore the values.
            _pyvenv_activate_safe_echo "unable to find python executable" >&2
            unset pa_python_exec_
            return 1
        fi

        pa_res_=0

        # Read $_PYVENV_ACTIVATE_PIPENV_DOTENV_EXISTING_VALS line by line.
        while IFS= read -r pa_existing_line_; do
            # Split the line on spaces: kind, key and encoded value.
            IFS=" " read -r pa_existing_kind_ pa_existing_key_ pa_existing_val_ <<EOF
$pa_existing_line_
EOF

            # Decode the value. If it fails, restore the other variables.
            if ! pa_existing_val_="$(_pyvenv_activate_pipenv_dotenv_decode_value \
                "$pa_python_exec_" "$pa_existing_val_")"; then
                _pyvenv_activate_safe_echo "unable to restore '$pa_existing_key_'" >&2
                pa_res_=1
                continue
            fi
            pa_existing_val_="${pa_existing_val_%x}"

            # Export the variable or set it as a simple shell variable
            # depending on the kind.
            if [ "$pa_existing_kind_" = 'e' ]; then
                export "$pa_existing_key_=$pa_existing_val_"
            else
                eval "$pa_existing_key_=\"\$pa_existing_val_\""
            fi
        done <<EOF
$_PYVENV_ACTIVATE_PIPENV_DOTENV_EXISTING_VALS
EOF

        unset pa_python_exec_ pa_existing_line_ pa_existing_kind_ \
            pa_existing_key_ pa_existing_val_ \
            _PYVENV_ACTIVATE_PIPENV_DOTENV_EXISTING_VALS

        if [ "$pa_res_" != 0 ]; then
            unset pa_res_
            return 1
        fi
        unset pa_res_
    fi
    return 0
}

# Deactivate the virtual environment without the deactivate function.
#
# A child shell inherits $VIRTUAL_ENV and $PATH from an activated shell,
# but not the shell function `deactivate`. Undo the exported changes of the
# activate script.
_pyvenv_deactivate_without_function() {
    pa_new_path_=
    pa_first_=1
    pa_rest_="$PATH:"
    while [ -n "$pa_rest_" ]; do
        pa_entry_="${pa_rest_%%:*}"
        pa_rest_="${pa_rest_#*:}"
        if [ "$pa_entry_" = "$VIRTUAL_ENV/bin" ]; then
            continue
        fi
        if [ -n "$pa_first_" ]; then
            pa_new_path_="$pa_entry_"
            pa_first_=
        else
            pa_new_path_="$pa_new_path_:$pa_entry_"
        fi
    done

    PATH="$pa_new_path_"
    export PATH
    unset VIRTUAL_ENV VIRTUAL_ENV_PROMPT pa_new_path_ pa_first_ pa_rest_ \
        pa_entry_
    # Forget the commands found in the virtual environment.
    hash -r 2>/dev/null
    return 0
}

# Deactivate python virtual environment in the current shell.
#
# Returns:
#   0 on success, 1 on error.
pyvenv_deactivate() {
    if [ -n "$VIRTUAL_ENV" ]; then
        # `command -v` prints the bare name for a function, and a path for
        # an executable, such as the `deactivate` of old conda versions.
        if [ "$(command -v deactivate)" = deactivate ]; then
            deactivate nondestructive
            unset -f deactivate
        else
            _pyvenv_deactivate_without_function
        fi
    fi
    unset PIPENV_ACTIVE
    _pyvenv_deactivate_pipenv_unload_dotenv || return 1
    unset POETRY_ACTIVE
    return 0
}

# }}}
# {{{ Pyvenv reactivate

# Deactivate and activate the python virtual environment in the current shell.
#
# It is equivalent of doing `pyvenv_deactivate && pyvenv_activate`.
#
# Returns:
#   0 on success, 1 on error.
pyvenv_reactivate() {
    pyvenv_deactivate && pyvenv_activate
}

# }}}
# {{{ Pyvenv auto activate
# {{{ Authorization

# Add a project directory to a list file.
#
# Args:
#   proj_dir:  string: The absolute path to the project directory.
#   list_file: string: The path to the list file.
#
# Returns:
#   0 on success, 1 on error.
_pyvenv_auto_activate_add_to_list() {
    case "$1" in
        *"
"*)
            # A list holds one path per line. A newline in the path would
            # add a line for another directory.
            _pyvenv_activate_safe_echo "unable to add a path with a newline to '$2'" >&2
            return 1
            ;;
    esac

    if ! mkdir -p -- "${2%/*}" \
    || ! _pyvenv_activate_safe_echo "$1" >> "$2"; then
        _pyvenv_activate_safe_echo "unable to add '$1' to '$2'" >&2
        return 1
    fi
    return 0
}

# Ask the user if the auto activation can activate a project.
#
# The answer is read from the standard input. If the input is closed, the
# answer is no.
#
# Args:
#   proj_dir:  string: The absolute path to the project directory.
#   proj_type: string: The type of the project.
#   use_lists: string: '1' to offer the answers "always" and "never", which
#                      add the project directory to a list. '0' to offer
#                      only "yes" and "no".
#
# Returns:
#   0 if the user allows the activation, 1 otherwise.
_pyvenv_auto_activate_ask() {
    if [ "$3" = 1 ]; then
        pa_choices_='[y]es/[N]o/[a]lways/n[e]ver'
    else
        pa_choices_='[y]es/[N]o'
    fi
    printf "pyvenv-activate: found %s project '%s'. Activate its virtual environment? (%s) " \
        "$2" "$1" "$pa_choices_" >&2
    unset pa_choices_

    if ! IFS= read -r pa_reply_; then
        # Terminate the line of the question.
        printf '\n' >&2
        pa_reply_=
    fi

    set -- "$1" "$2" "$3" "$pa_reply_"
    unset pa_reply_

    if [ "$3" != 1 ]; then
        case "$4" in
            [yY]|[yY][eE][sS]) return 0 ;;
            *) return 1 ;;
        esac
    fi

    case "$4" in
        [yY]|[yY][eE][sS])
            return 0
            ;;
        [aA]|[aA][lL][wW][aA][yY][sS])
            _pyvenv_auto_activate_add_to_list "$1" \
                "$PYVENV_ACTIVATE_ALLOWED_LIST"
            return 0
            ;;
        [eE]|[nN][eE][vV][eE][rR])
            _pyvenv_auto_activate_add_to_list "$1" \
                "$PYVENV_ACTIVATE_DISALLOWED_LIST"
            return 1
            ;;
        *)
            return 1
            ;;
    esac
}

# Check if the auto activation can activate a project.
#
# The disallowed list has priority over the allowed list. If no list
# contains the project directory, ask the user.
#
# The answer stays valid until the shell leaves the project. Thus, in prompt
# mode, the question is not asked again on each prompt.
#
# If no list contains the project, and the standard input, output or error
# is not a terminal, refuse without a question. The tests set
# `_PYVENV_AUTO_ACTIVATE_ASK_WITHOUT_TTY` to ask anyway.
#
# Args:
#   proj_file: string: The path to the project file.
#   proj_type: string: The type of the project.
#
# Returns:
#   0 if the activation is allowed, 1 otherwise.
_pyvenv_auto_activate_is_allowed() {
    if [ "$PYVENV_ACTIVATE_AUTO_PROMPT" = 0 ]; then
        return 0
    fi

    if [ "$1" = "$_PYVENV_AUTO_ACTIVATE_ASKED_PROJ_FILE" ]; then
        return "$_PYVENV_AUTO_ACTIVATE_ASKED_ANSWER"
    fi

    pa_proj_dir_="${1%/*}"
    if [ "$pa_proj_dir_" = "$1" ]; then
        # The project file is a relative path without a directory.
        pa_proj_dir_=.
    fi

    # The lists contain physical paths, so that a symbolic link to a project
    # does not bypass the disallowed list.
    # Command substitution strips the trailing newlines of the path. Print a
    # marker after the path to keep them, so that the newline check below
    # sees them. Unset CDPATH, so that cd does not resolve a relative path in
    # another directory.
    if ! pa_proj_dir_="$(unset CDPATH; _pyvenv_activate_builtin_cd -P -- \
        "${pa_proj_dir_:-/}" && pwd -P && echo x)"; then
        unset pa_proj_dir_
        return 1
    fi
    # Remove the marker, then the newline that pwd(1) prints.
    pa_proj_dir_="${pa_proj_dir_%x}"
    pa_proj_dir_="${pa_proj_dir_%?}"

    # grep(1) reads each line of a pattern as a separate pattern. So a path
    # with a newline can match the line of another directory in a list.
    case "$pa_proj_dir_" in
        *"
"*) pa_use_lists_=0 ;;
        *) pa_use_lists_=1 ;;
    esac

    if [ "$pa_use_lists_" = 1 ] \
    && grep -Fxq -- "$pa_proj_dir_" "$PYVENV_ACTIVATE_DISALLOWED_LIST" \
        2>/dev/null; then
        _PYVENV_AUTO_ACTIVATE_ASKED_ANSWER=1
    elif [ "$pa_use_lists_" = 1 ] \
    && grep -Fxq -- "$pa_proj_dir_" "$PYVENV_ACTIVATE_ALLOWED_LIST" \
        2>/dev/null; then
        _PYVENV_AUTO_ACTIVATE_ASKED_ANSWER=0
    elif { ! [ -t 0 ] || ! [ -t 1 ] || ! [ -t 2 ]; } \
    && [ -z "$_PYVENV_AUTO_ACTIVATE_ASK_WITHOUT_TTY" ]; then
        # No terminal to ask the user. In a loop that reads its input, the
        # input belongs to another command. In `$(cd dir)`, the input is
        # the terminal but the output is not, and the answer would be lost
        # with the subshell. In `cd dir 2>/dev/null`, the user would not see
        # the question on the standard error. Refuse without reading the
        # input, and keep no answer, so that the question comes at the next
        # check in a terminal.
        unset pa_proj_dir_ pa_use_lists_
        return 1
    elif _pyvenv_auto_activate_ask "$pa_proj_dir_" "$2" "$pa_use_lists_"; then
        _PYVENV_AUTO_ACTIVATE_ASKED_ANSWER=0
    else
        _PYVENV_AUTO_ACTIVATE_ASKED_ANSWER=1
    fi
    _PYVENV_AUTO_ACTIVATE_ASKED_PROJ_FILE="$1"

    unset pa_proj_dir_ pa_use_lists_
    return "$_PYVENV_AUTO_ACTIVATE_ASKED_ANSWER"
}

# }}}
# {{{ Check project

# Function to be run on prompt or when the current directory is changed to
# auto activate or deactivate the Python virtual environment.
#
# Returns:
#   0 on success, 1 on error.
pyvenv_auto_activate_check_proj() {
    pa_proj_="$(_pyvenv_activate_find_proj)"
    pa_proj_file_="${pa_proj_#*:}"
    pa_proj_type_="${pa_proj_%%:*}"
    unset pa_proj_

    if [ "$pa_proj_file_" != "$_PYVENV_AUTO_ACTIVATE_ASKED_PROJ_FILE" ]; then
        # Forget the answer of the user when we leave the project, so that
        # the question is asked again when we come back.
        unset _PYVENV_AUTO_ACTIVATE_ASKED_PROJ_FILE \
            _PYVENV_AUTO_ACTIVATE_ASKED_ANSWER
    fi

    if [ -n "$_PYVENV_AUTO_ACTIVATE_PROJ_FILE" ] \
    && [ "$pa_proj_file_" != "$_PYVENV_AUTO_ACTIVATE_PROJ_FILE" ]; then
        # Deactivate the virtual environment if we have left the project
        # directory.
        if ! pyvenv_deactivate >&2; then
            unset pa_proj_file_ pa_proj_type_
            return 1
        fi
        unset _PYVENV_AUTO_ACTIVATE_PROJ_FILE
    fi

    # Ask before getting the virtual environment directory, because `pipenv`
    # and `poetry` read the files of the project.
    if [ -n "$pa_proj_file_" ] && [ -n "$pa_proj_type_" ] \
    && [ "$pa_proj_file_" != "$_PYVENV_AUTO_ACTIVATE_PROJ_FILE" ] \
    && [ -z "$VIRTUAL_ENV" ] \
    && _pyvenv_auto_activate_is_allowed "$pa_proj_file_" "$pa_proj_type_"; then
        pa_venv_dir_="$(_pyvenv_activate_get_venv_dir \
            "$pa_proj_file_" "$pa_proj_type_" 2>/dev/null)"

        # For uv projects, we get the path even if the virtual environment
        # does not exist yet, for example before `uv sync`. Wait until it
        # exists: _PYVENV_AUTO_ACTIVATE_PROJ_FILE below marks the project as
        # done. A venv project keeps its error: its path file names a
        # directory that must exist.
        if [ -n "$pa_venv_dir_" ] \
        && { [ "$pa_proj_type_" != uv ] \
            || [ -f "$pa_venv_dir_/bin/activate" ]; }; then
            # Activate the virtual environment if we have entered a new pipenv
            # directory and that no virtual environment has been activated
            # before.
            export _PYVENV_AUTO_ACTIVATE_PROJ_FILE="$pa_proj_file_"
            if ! _pyvenv_activate_proj "$pa_proj_file_" "$pa_proj_type_" \
                                       "$pa_venv_dir_" >&2; then
                unset pa_proj_file_ pa_proj_type_ pa_venv_dir_
                return 1
            fi
        fi
    fi
    unset pa_proj_file_ pa_proj_type_ pa_venv_dir_
}

# }}}
# {{{ Enable

# Enable auto activate Python virtual environment by redefining the cd
# command.
#
# This should work on any POSIX shell, but there are some drawbacks.
# We need to redefine the command cd with our own function, and we can only
# check the project directory when changing the current directory.
#
# Args:
#   mode: string: The auto activate mode to use.
#
# Returns:
#   0 on success, 1 on error.
_pyvenv_auto_activate_enable_redefine_cd() {
    if [ "$1" = "prompt" ]; then
        _pyvenv_activate_safe_echo "prompt mode is not supported when redefining cd" >&2
        return 1
    fi

    # shellcheck disable=SC2039
    if [ "$(type cd)" != "cd is a shell builtin" ]; then
        _pyvenv_activate_safe_echo "command cd is already redefined" >&2
        return 1
    fi

    # Return the status of cd, not of the activation: the directory changes
    # even if the activation fails, and `cd dir && cmd` must run cmd.
    # shellcheck disable=SC2317,SC2329
    cd() {
        _pyvenv_activate_builtin_cd "$@" || return
        pyvenv_auto_activate_check_proj
        return 0
    }

    return 0
}

# Enable auto activate Python virtual environment on change directory.
_pyvenv_auto_activate_bash_chpwd_cmd() {
    if [ "$_PYVENV_AUTO_ACTIVATE_OLD_PWD" != "$PWD" ]; then
        pyvenv_auto_activate_check_proj
        _PYVENV_AUTO_ACTIVATE_OLD_PWD="$PWD"
    fi
}

# Enable auto activate Python virtual environment for Bash.
#
# Args:
#   mode: string: The auto activate mode to use.
#
# Returns:
#   0 on success, 1 on error.
_pyvenv_auto_activate_enable_bash() {
    if [ "$1" = "chpwd" ]; then
        pa_cmd_="_pyvenv_auto_activate_bash_chpwd_cmd"
    else
        pa_cmd_="pyvenv_auto_activate_check_proj"
    fi

    if ! _pyvenv_auto_activate_disable_bash; then
        unset pa_cmd_
        return 1
    fi
    PROMPT_COMMAND="${pa_cmd_}${PROMPT_COMMAND:+;$PROMPT_COMMAND}"

    unset pa_cmd_
    return 0
}

# Enable auto activate Python virtual environment for Zsh.
#
# Args:
#   mode: string: The auto activate mode to use.
#
# Returns:
#   0 on success, 1 on error.
_pyvenv_auto_activate_enable_zsh() {
    if [ "$1" = "chpwd" ]; then
        pa_hook_="chpwd"
    else
        pa_hook_="precmd"
    fi

    if ! autoload -Uz add-zsh-hook \
    || ! _pyvenv_auto_activate_disable_zsh \
    || ! add-zsh-hook "$pa_hook_" pyvenv_auto_activate_check_proj; then
        unset pa_hook_
        return 1
    fi

    unset pa_hook_
    return 0
}

# Enable auto activate Python virtual environment.
#
# Args:
#   [mode]: string: The auto activate mode to use.
#                   It can be one of the following:
#                   - prompt: The Python virtual environment is checked and
#                   activated on prompt.
#                   Since pyvenv_auto_activate_check_proj() is a no-op most of
#                   the time and is fast enough in that case, this is the best
#                   option when available.
#                   This mode is only supported for Bash and Zsh.
#                   - chpwd: The Python virtual environment is checked and
#                   activated when changing directory.
#                   - default: The default mode, use prompt mode when
#                   available, chpwd otherwise.
#
# Returns:
#   0 on success, 1 on error.
pyvenv_auto_activate_enable() {
    pa_mode_="${1:-default}"

    case "$pa_mode_" in
        prompt|chpwd|default)
            ;;
        *)
            _pyvenv_activate_safe_echo "unknown mode $pa_mode_" >&2
            unset pa_mode_
            return 1
            ;;
    esac

    if [ -n "$BASH_VERSION" ]; then
        set -- _pyvenv_auto_activate_enable_bash
    elif [ -n "$ZSH_VERSION" ]; then
        set -- _pyvenv_auto_activate_enable_zsh
    else
        set -- _pyvenv_auto_activate_enable_redefine_cd
    fi

    if ! "$1" "$pa_mode_"; then
        unset pa_mode_
        return 1
    fi

    _PYVENV_AUTO_ACTIVATE_ENABLED=1

    # The Bash hooks and the precmd hook of Zsh check at the first prompt,
    # after the startup files. An activation before that would save the PATH
    # of this moment, so leaving the project would remove what the startup
    # files add to PATH. The chpwd hook of Zsh and the redefined cd run only
    # on the next change of directory: check now, for a shell that starts in
    # a project. A failed activation does not make the enable fail.
    if [ -z "$BASH_VERSION" ] \
    && { [ -z "$ZSH_VERSION" ] || [ "$pa_mode_" = "chpwd" ]; }; then
        pyvenv_auto_activate_check_proj || :
    fi

    unset pa_mode_
    return 0
}

# }}}
# {{{ Disable

# Disable auto activate Python virtual environment when redefining the cd
# command.
#
# Returns:
#   0 on success, 1 on error.
_pyvenv_auto_activate_disable_redefine_cd() {
    # shellcheck disable=SC2039
    if [ "$(type cd)" = "cd is a shell builtin" ]; then
        # Nothing to do.
        return 0
    fi

    unset -f cd || return 1
    return 0
}

# Disable auto activate Python virtual environment on prompt for Bash.
#
# Returns:
#   0 on success, 1 on error.
_pyvenv_auto_activate_disable_bash() {
    PROMPT_COMMAND="$(_pyvenv_activate_safe_echo "$PROMPT_COMMAND" | \
        sed -E -e 's/pyvenv_auto_activate_check_proj;?//g' \
               -e 's/_pyvenv_auto_activate_bash_chpwd_cmd;?//g')"
}

# Disable auto activate Python virtual environment on prompt for Zsh
#
# Returns:
#   0 on success, 1 on error.
_pyvenv_auto_activate_disable_zsh() {
    autoload -Uz add-zsh-hook || return 1
    add-zsh-hook -D precmd pyvenv_auto_activate_check_proj || return 1
    add-zsh-hook -D chpwd pyvenv_auto_activate_check_proj || return 1
    return 0
}

# Disable auto activate Python virtual environment.
#
# Returns:
#   0 on success, 1 on error.
pyvenv_auto_activate_disable() {
    if [ -n "$BASH_VERSION" ]; then
        _pyvenv_auto_activate_disable_bash || return 1
    elif [ -n "$ZSH_VERSION" ]; then
        _pyvenv_auto_activate_disable_zsh || return 1
    else
        _pyvenv_auto_activate_disable_redefine_cd || return 1
    fi
    # Forget the project and the answer. A later enable must not deactivate
    # an environment that the user activated after the disable.
    unset _PYVENV_AUTO_ACTIVATE_ENABLED _PYVENV_AUTO_ACTIVATE_PROJ_FILE \
        _PYVENV_AUTO_ACTIVATE_ASKED_PROJ_FILE _PYVENV_AUTO_ACTIVATE_ASKED_ANSWER
}

# }}}
# }}}
# {{{ Pyvenv setup venv file path

# Setup pyvenv-activate to work with an existing python virtual environment.
#
# The virtual environment absolute path will be stored in a file named after
# the variable $PYVENV_ACTIVATE_VENV_PATH_FILE_NAME in the project directory.
#
# The file is created with read-only rights (400) for the owner.
#
# Args:
#   [venv_path]: string: The path to the virtual env to register.
#                        If not set, $VIRTUAL_ENV is used.
#   [proj_path]: string: The path to the project where to store the virtual
#                        environment path file.
#                        If not set, use the current directory.
# Returns:
#   0 on success, 1 on error.
pyvenv_setup_venv_file_path() {
    pa_venv_path_="$1"
    pa_proj_path_="$2"

    if [ -z "$pa_venv_path_" ]; then
        if [ -z "$VIRTUAL_ENV" ]; then
            _pyvenv_activate_safe_echo "no venv path provided and VIRTUAL_ENV variable not set" >&2
            unset pa_venv_path_ pa_proj_path_
            return 1
        fi
        pa_venv_path_="$VIRTUAL_ENV"
    fi

    if ! pa_venv_abs_path_="$(_pyvenv_activate_get_dir_abs_path "$pa_venv_path_")"; then
        _pyvenv_activate_safe_echo "unable to get absolute path of '$pa_venv_path_'" >&2
        unset pa_venv_path_ pa_proj_path_ pa_venv_abs_path_
        return 1
    fi
    pa_venv_path_="$pa_venv_abs_path_"
    unset pa_venv_abs_path_

    if ! [ -f "$pa_venv_path_/bin/activate" ]; then
        _pyvenv_activate_safe_echo "'$pa_venv_path_' is not a valid virtual environment" >&2
        unset pa_venv_path_ pa_proj_path_
        return 1
    fi

    if [ -z "$pa_proj_path_" ]; then
        pa_proj_path_="$PWD"
    fi

    if ! pa_proj_abs_path_="$(_pyvenv_activate_get_dir_abs_path "$pa_proj_path_")"; then
        _pyvenv_activate_safe_echo "unable to get absolute path of '$pa_proj_path_'" >&2
        unset pa_venv_path_ pa_proj_path_ pa_proj_abs_path_
        return 1
    fi
    pa_proj_path_="$pa_proj_abs_path_"
    unset pa_proj_abs_path_

    pa_venv_file_="$pa_proj_path_/$PYVENV_ACTIVATE_VENV_PATH_FILE_NAME"

    # `-e` is false for a dangling symbolic link, but the write would follow
    # it and create its target.
    if [ -e "$pa_venv_file_" ] || [ -L "$pa_venv_file_" ]; then
        _pyvenv_activate_safe_echo \
            "'$pa_venv_file_' is already present, remove it before" \
            "calling pyvenv_setup_venv_file_path() again" >&2
        unset pa_venv_path_ pa_proj_path_ pa_venv_file_
        return 1
    fi

    # Write venv file path with right perms. Another process can create the
    # file after the check above, so do not overwrite an existing file.
    if ! ( set -C; _pyvenv_activate_safe_echo "$pa_venv_path_" > "$pa_venv_file_" ) \
    || ! chmod 400 "$pa_venv_file_"; then
        unset pa_venv_path_ pa_proj_path_ pa_venv_file_
        return 1
    fi

    # Set auto activate if it is enabled, there is a virtual env activated and
    # if we are in the project.
    # Compare with a trailing "/", so that the project "/a/b" does not
    # contain "/a/bc".
    pa_abs_pwd_="$(_pyvenv_activate_get_dir_abs_path "$PWD")"
    if [ -n "$VIRTUAL_ENV" ] && [ -n "$_PYVENV_AUTO_ACTIVATE_ENABLED" ]; then
        case "$pa_abs_pwd_/" in
            "${pa_proj_path_%/}"/*)
                export _PYVENV_AUTO_ACTIVATE_PROJ_FILE="$pa_venv_file_"
                ;;
        esac
    fi

    unset pa_venv_path_ pa_proj_path_ pa_venv_file_ pa_abs_pwd_
}

# }}}
# {{{ pipenv-activate compatibility

# Activate Pipenv environment in the current shell.
#
# Compatibility function with old pipenv-activate.sh.
#
# Unlike `pipenv shell`, this function does not create a sub-shell. It
# activates the pipenv virtual environment directly in the current shell.
#
# Returns:
#   0 on success, 1 on error.
pipenv_activate() {
    pyvenv_activate
}

# Deactivate Pipenv environment in the current shell.
#
# Compatibility function with old pipenv-activate.sh.
#
# Returns:
#   0 on success, 1 on error.
pipenv_deactivate() {
    pyvenv_deactivate
}

# Function to be run on prompt or when the current directory is changed to
# auto activate or deactivate the Pipenv environment.
#
# Compatibility function with old pipenv-activate.sh.
#
# Returns:
#   0 on success, 1 on error.
pipenv_auto_activate_check_proj() {
    pyvenv_auto_activate_check_proj
}

# Enable auto activate Pipenv environment.
#
# Compatibility function with old pipenv-activate.sh.
#
# Args:
#   [mode]: string: The auto activate mode to use.
#                   It can be one of the following:
#                   - prompt: The Python virtual environment is checked and
#                   activated on prompt.
#                   Since pyvenv_auto_activate_check_proj() is a no-op most of
#                   the time and is fast enough in that case, this is the best
#                   option when available.
#                   This mode is only supported for Bash and Zsh.
#                   - chpwd: The Python virtual environment is checked and
#                   activated when changing directory.
#                   - default: The default mode, use prompt mode when
#                   available, cd otherwise.
#
# Returns:
#   0 on success, 1 on error.
pipenv_auto_activate_enable() {
    pyvenv_auto_activate_enable "$1"
}

# Disable auto activate Pipenv environment.
#
# Compatibility function with old pipenv-activate.sh.
#
# Returns:
#   0 on success, 1 on error.
pipenv_auto_activate_disable() {
    pyvenv_auto_activate_disable
}

# }}}
