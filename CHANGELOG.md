# Change log

## [4.1] - 2026-12-16

Fixes:
- In Bash, and in the `prompt` mode of Zsh, a shell that starts in a project activates it at the first prompt, after the startup files. Leaving the project no longer removes from `PATH` what the startup files add.

## [4.0] - 2026-11-30

Breaking change:
- The automatic activation asks before it activates a project, like the `dotenv` plugin of oh-my-zsh. The answers can be stored in an allowed list and a disallowed list. Set `PYVENV_ACTIVATE_AUTO_PROMPT=0` to get the previous behavior.
- `PYVENV_ACTIVATE_TOP_LEVEL_ENV` selects the top-level mode only for `1`. Values such as `yes` or `true` selected it before, with an error message. They now select the lowest level.

Security:
- Do not import Python modules from the current directory in the embedded Python scripts. On a `cd` out of a Pipenv project, a module of the new directory could run before the question.
- `pyvenv_setup_venv_file_path` refuses to write over a dangling symbolic link, instead of creating its target.

Fixes:
- Skip `.env` keys that are not valid shell variable names. Such a key could run a command on activation.
- Skip `.env` keys that replace the variables of the loader.
- Skip `.env` keys without a value, instead of stopping at them.
- Keep trailing newlines in `.env` values and in restored values.
- Fix the export state of variables restored after the `.env` file.
- Undo a failed activation, also when the `.env` script fails, and unset the helper variables on errors.
- Do nothing on a second activation of the same environment, also behind a symbolic link.
- Ignore `CDPATH` in the internal calls to `cd`.
- Find only one project when a uv project is above another project in top-level mode.
- The redefined `cd` returns the status of `cd`, not of the activation.
- Activate a uv project after its virtual environment is created.
- Deactivate the environment in a child shell without the `deactivate` function.
- Accept `.pyvenv_venv_path` files with SELinux or macOS attributes, users without a name, and files without a last newline.
- Activate the current project when the automatic activation is enabled.
- `pyvenv_auto_activate_disable` forgets the project, so a later enable does not deactivate an environment that you activated.
- Small fixes in `pyvenv_setup_venv_file_path`.

Other:
- Fix the README and document the configuration variables.
- Update the CI workflow, and run the tests on mksh, on the Homebrew shells and on `/bin/bash`.

## [3.0] - 2025-05-09

- Support `uv` package manager.

## [2.1] - 2024-02-19

- Fix broken tests with old Azure pipeline. Use Github actions instead.
- Add `PYVENV_ACTIVATE_TOP_LEVEL_ENV` option to use top-level environment instead of lowest level by default (#4).
- Add `pyvenv_reactivate` command.

## [2.0] - 2021-07-22

- Rename `pipenv-activate` to `pyvenv-activate`.
- Support Poetry and manually virtual environments.

## [1.1] - 2020-10-20

- Fix retrieving Python executable path of Pipenv when `pipenv` executable is
  a shim like with ASDF.

## [1.0] - 2020-07-23

- First version of pipenv-activate to manually or automatically activate
  Pipenv environment when entering a Pipenv project directory.
