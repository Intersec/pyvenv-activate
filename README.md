# Pyvenv activate

[![Tests](https://github.com/Intersec/pyvenv-activate/actions/workflows/tests.yml/badge.svg)](https://github.com/Intersec/pyvenv-activate/actions)
[![License](https://img.shields.io/github/license/Intersec/pyvenv-activate)](https://github.com/Intersec/pyvenv-activate/blob/master/LICENSE)

`pyvenv-activate.sh` is a POSIX shell script containing functions to manually
or automatically activate and deactivate the Python virtual environment of
projects within the current shell.

It currently supports [Pipenv](https://github.com/pypa/pipenv),
[Poetry](https://github.com/python-poetry/poetry),
[uv](https://github.com/astral-sh/uv), and
[manual virtual environment](#setup-venv-path-file) projects.

Unlike `pipenv shell`, the virtual environment is loaded in the current shell, so no sub-shell starts when the virtual environment is activated.

For [Pipenv](https://github.com/pypa/pipenv) projects, similarly to
`pipenv run` or `pipenv shell`, when a `.env` is present, it is loaded when
the virtual environment is activated.

To activate a Pipenv or a Poetry project, [Pipenv](https://github.com/pypa/pipenv) or [Poetry](https://github.com/python-poetry/poetry) must be installed. uv projects and manual virtual environments need no tool.


## Table of Contents

* [Features](#features)
* [Installation](#installation)
    * [Plugin installation](#plugin-installation)
        * [Zsh](#zsh)
        * [Bash](#bash)
    * [Manual installation](#manual-installation)
* [Usage](#usage)
    * [Manually](#manually)
    * [Automatically](#automatically)
        * [Authorization](#authorization)
        * [Mode](#mode)
* [Configuration](#configuration)
* [Setup venv path file](#setup-venv-path-file)
* [Pipenv activate](#pipenv-activate)
* [Tests](#tests)

## Features

* Load the virtual environment within the current shell
* Simple functions for virtual environment activation/deactivation
* Automatic virtual environment activation/deactivation when entering or
  exiting a Python virtual environment project
* For [Pipenv](https://github.com/pypa/pipenv) projects:
    * Automatically load `.env` file
    * Respect [Pipenv configuration environment variables](https://pipenv.pypa.io/en/latest/configuration.html) (`PIPENV_MAX_DEPTH`, `PIPENV_DOTENV_LOCATION`, ...)
* For [uv](https://github.com/astral-sh/uv) projects, respect `UV_PROJECT_ENVIRONMENT`
* Works with every POSIX shell (bash, zsh, ksh, ...)

## Installation

### Plugin installation

`pyvenv-activate` can be used as a plugin for shells that support plugin
managers.

#### Zsh

[ZPlug](https://github.com/zplug/zplug)

```zsh
zplug "Intersec/pyvenv-activate"
pyvenv_auto_activate_enable # Optional, enable auto activate, see below
```

[Antigen](https://github.com/zsh-users/antigen)

```zsh
antigen bundle "Intersec/pyvenv-activate"
pyvenv_auto_activate_enable # Optional, enable auto activate, see below
```

[Zgen](https://github.com/tarjoilija/zgen)

```zsh
zgen load "Intersec/pyvenv-activate"
pyvenv_auto_activate_enable # Optional, enable auto activate, see below
```

[oh-my-zsh](https://github.com/robbyrussell/oh-my-zsh)

Copy this repository to ``$ZSH_CUSTOM/plugins``, where ``$ZSH_CUSTOM``
is the directory with custom plugins of oh-my-zsh ([read more](https://github.com/robbyrussell/oh-my-zsh/wiki/Customization/)):

```
git clone "https://github.com/Intersec/pyvenv-activate.git" "$ZSH_CUSTOM/plugins/pyvenv-activate"
```

Then, add `pyvenv-activate` to the list of plugins in your ``.zshrc``.
Make sure you insert it **before** the line `source $ZSH/oh-my-zsh.sh`:
```zsh
plugins=(... pyvenv-activate)
```

To enable automatic activation, add this line **after** the line
`source $ZSH/oh-my-zsh.sh`:
```zsh
pyvenv_auto_activate_enable # Optional, enable auto activate, see below
```

#### Bash

[oh-my-bash](https://github.com/ohmybash/oh-my-bash)

Copy this repository to ``$OSH_CUSTOM/plugins``, where ``$OSH_CUSTOM``
is the directory with custom plugins of oh-my-bash ([read more](https://github.com/ohmybash/oh-my-bash#custom-plugins-and-themes)):

```
git clone "https://github.com/Intersec/pyvenv-activate.git" "$OSH_CUSTOM/plugins/pyvenv-activate"
```

Then, add `pyvenv-activate` to the list of plugins in your ``.bashrc``.
Make sure you insert it **before** the line `source $OSH/oh-my-bash.sh`:
```bash
plugins=(... pyvenv-activate)
```

To enable automatic activation, add this line **after** the line `source $OSH/oh-my-bash.sh`:
```bash
pyvenv_auto_activate_enable # Optional, enable auto activate, see below
```

### Manual installation

`pyvenv-activate.sh` can be sourced directly without any dependency.
First, clone the repository:
```
mkdir -p "$HOME/.sh-plugins"
git clone "https://github.com/Intersec/pyvenv-activate.git" "$HOME/.sh-plugins/pyvenv-activate"
```

Next, you need to source `pyvenv-activate.sh` in the interactive
configuration file for your shell (`.bashrc` for bash, `.zshrc` for zsh, ...):
```
. $HOME/.sh-plugins/pyvenv-activate/pyvenv-activate.sh
pyvenv_auto_activate_enable # Optional, enable auto activate, see below
```

## Usage

### Manually

The virtual environment of a Python environment project can be activated in
the current shell manually with the function `pyvenv_activate`.
This works the same way as running `pipenv shell`, but no sub-shells are
created.

To deactivate the virtual environment, you need to run `pyvenv_deactivate`.

Example:
```console
pauss@home: envs$ . ~/dev/pyvenv-activate/pyvenv-activate.sh
pauss@home: envs$ python --version
Python 3.12.3
pauss@home: envs$ which python
/usr/bin/python
pauss@home: envs$ cd A
pauss@home: envs/A$ python --version
Python 3.12.3
pauss@home: envs/A$ which python
/usr/bin/python
pauss@home: envs/A$ pyvenv_activate
(A) pauss@home: envs/A$ python --version
Python 3.13.1
(A) pauss@home: envs/A$ which python
/home/pauss/.local/share/virtualenvs/A-1baQ-YWx/bin/python
(A) pauss@home: envs/A$ python -c 'import six; print(six.__version__)'
1.15.0
(A) pauss@home: envs/A$ cd ..
(A) pauss@home: envs$ python --version
Python 3.13.1
(A) pauss@home: envs$ which python
/home/pauss/.local/share/virtualenvs/A-1baQ-YWx/bin/python
(A) pauss@home: envs$ pyvenv_deactivate
pauss@home: envs$ python --version
Python 3.12.3
pauss@home: envs$ which python
/usr/bin/python
pauss@home: envs$ cd B
pauss@home: envs/B$ pyvenv_activate
(B) pauss@home: envs/B$ python --version
Python 3.13.1
(B) pauss@home: envs/B$ which python
/home/pauss/.local/share/virtualenvs/B-XFzaNdvP/bin/python
(B) pauss@home: envs/B$ python -c 'import six; print(six.__version__)'
Traceback (most recent call last):
  File "<string>", line 1, in <module>
ModuleNotFoundError: No module named 'six'
(B) pauss@home:(1) envs/B$ cd ../C
(B) pauss@home: envs/C$ pyvenv_deactivate
pauss@home: envs/C$ echo $VAR_A

pauss@home: envs/C$ pyvenv_activate
(C) pauss@home: envs/C$ echo $VAR_A
foo
(C) pauss@home: envs/C$ pyvenv_deactivate
pauss@home: envs/C$ echo $VAR_A

pauss@home: envs/C$
```

### Automatically

`pyvenv-activate` can also be used to automatically activate and deactivate
the virtual environment when entering or exiting a Python virtual environment
project.

In order to enable it, you need to call the function
`pyvenv_auto_activate_enable` in the interactive configuration file of your
shell (`.bashrc` for bash, `.zshrc` for zsh, ...).

It is possible to disable this mechanism by calling
`pyvenv_auto_activate_disable`.

Example:
```console
pauss@home: envs$ . ~/dev/pyvenv-activate/pyvenv-activate.sh
pauss@home: envs$ PYVENV_ACTIVATE_AUTO_PROMPT=0
pauss@home: envs$ pyvenv_auto_activate_enable
pauss@home: envs$ python --version
Python 3.12.3
pauss@home: envs$ which python
/usr/bin/python
pauss@home: envs$ cd A
(A) pauss@home: envs/A$ python --version
Python 3.13.1
(A) pauss@home: envs/A$ which python
/home/pauss/.local/share/virtualenvs/A-1baQ-YWx/bin/python
(A) pauss@home: envs/A$ python -c 'import six; print(six.__version__)'
1.15.0
(A) pauss@home: envs/A$ cd ..
pauss@home: envs$ python --version
Python 3.12.3
pauss@home: envs$ which python
/usr/bin/python
pauss@home: envs$ cd B
(B) pauss@home: envs/B$ python --version
Python 3.13.1
(B) pauss@home: envs/B$ which python
/home/pauss/.local/share/virtualenvs/B-XFzaNdvP/bin/python
(B) pauss@home: envs/B$ python -c 'import six; print(six.__version__)'
Traceback (most recent call last):
  File "<string>", line 1, in <module>
ModuleNotFoundError: No module named 'six'
(B) pauss@home:(1) envs/B$ cd ..
pauss@home: envs$ echo $VAR_A

pauss@home: envs$ cd C
(C) pauss@home: envs/C$ echo $VAR_A
foo
(C) pauss@home: envs/C$ cd ..
pauss@home: envs$ echo $VAR_A

pauss@home: envs$
```

#### Authorization

Activating a virtual environment can run code from the project: the `activate` script, the `.env` file, and the `pipenv` and `poetry` commands. So the automatic activation asks you before it activates a project. Answer yes only for a project that you trust: as with the `dotenv` plugin, an activated project can run any command in your shell.

```console
pauss@home: envs$ cd A
pyvenv-activate: found pipenv project '/home/pauss/envs/A'. Activate its virtual environment? ([y]es/[N]o/[a]lways/n[e]ver) a
(A) pauss@home: envs/A$
```

The answers are:
* `y`: Activate the project once.
* `n`, or an empty answer: Do not activate the project. This is the default.
* `a`: Activate the project, and add its directory to the allowed list. The next time, the project is activated without a question.
* `e`: Do not activate the project, and add its directory to the disallowed list. The next time, the project is not activated and no question is asked.

The answer stays valid until you leave the project. When you come back, the question is asked again, unless the directory is in a list.

If the standard input, output or error is not a terminal, as in `$(cd dir)` or `cd dir 2>/dev/null`, a project that no list contains is not activated, and no question is asked.

The lists are plain text files with one absolute physical path per line. If a directory is in both lists, the disallowed list wins. You can edit the lists to allow or disallow a directory manually. These variables set the files:
* `PYVENV_ACTIVATE_ALLOWED_LIST`: Default is `${XDG_DATA_HOME:-$HOME/.local/share}/pyvenv-activate/allowed.list`.
* `PYVENV_ACTIVATE_DISALLOWED_LIST`: Default is `${XDG_DATA_HOME:-$HOME/.local/share}/pyvenv-activate/disallowed.list`.

To activate each project without a question, set `PYVENV_ACTIVATE_AUTO_PROMPT=0`.

The manual functions `pyvenv_activate` and `pyvenv_reactivate` never ask.

#### Mode

For Bash and Zsh, by default, we check if we have entered or exited a Python
virtual environment project on each prompt.

This is useful because it covers the case when we change from one
directory to another, and when we create a new Python virtual environment
project.

Checking if we are in a Python virtual environment project is pretty fast, so
checking this on every prompt is usually not an issue.

For other POSIX shells, unfortunately, we don't have a hook that can be run on
every prompt.
So, in order to still have access to automatic activation, we redefine the
command `cd` to check the Python virtual environment project we change from
one directory to another.

If you don't want to check the Python virtual environment project on every
prompt for Bash and Zsh, and only do the check when we change from one
directory to another, `pyvenv_auto_activate_enable` actually takes an optional
argument which is the mode to use.

It can take three different values:
* `prompt`: Check the Python virtual environment project on every prompt. This
            is the default for Bash and Zsh. It is not available for other
            POSIX shells.
* `chpwd`: Check the Python virtual environment project we change from one
           directory to another.
           This is the default for POSIX shells other than Bash and Zsh.
* `default`: Use the best mode for the current shell.

Example:
```shell
pyvenv_auto_activate_enable chpwd
```

A shell that starts in a project activates it. In Bash, and in the `prompt` mode of Zsh, the check runs at the first prompt, after the startup files. In the other cases, `pyvenv_auto_activate_enable` checks the current directory.

## Configuration

Set these variables in your shell configuration file:
* `PYVENV_ACTIVATE_AUTO_PROMPT`: `0` to activate each project without a question. See [Authorization](#authorization). Default is `1`.
* `PYVENV_ACTIVATE_ALLOWED_LIST` and `PYVENV_ACTIVATE_DISALLOWED_LIST`: the list files of the auto activation. See [Authorization](#authorization).
* `PYVENV_ACTIVATE_TOP_LEVEL_ENV`: `1` to activate the highest project when projects are nested, instead of the lowest one. Default is `0`. Set it after you source `pyvenv-activate.sh`.
  - Pipenv commands always use the lowest project, so `pipenv run <command>` can use another environment than the active one.
  - A uv project always stops the search for a project, so this option has no effect above a uv project.

The tools have their own variables:
* Pipenv: `PIPENV_MAX_DEPTH`, `PIPENV_NO_INHERIT`, `PIPENV_PIPFILE`, `PIPENV_DOTENV_LOCATION` and `PIPENV_DONT_LOAD_ENV`.
* uv: `UV_PROJECT_ENVIRONMENT`. A relative path is relative to the project directory. Default is `.venv`.

A directory with a `uv.lock` or a `pylock.toml` file is a uv project.

## Setup venv path file

It is possible to use `pyvenv-activate` with projects that use
[venv](https://docs.python.org/3/tutorial/venv.html) or
[virtualenv](https://virtualenv.pypa.io/en/latest/).

In order to work, `pyvenv-activate` needs to know where to find the virtual
environment directory.

This is done by creating a special file `.pyvenv_venv_path` in the project
directory using the function `pyvenv_setup_venv_file_path`.

`pyvenv_setup_venv_file_path` takes two optional arguments:
* `venv_path`: The path to the virtual env to register.
               If not set, `$VIRTUAL_ENV` is used.
* `proj_path`: The path to the project where to store the virtual environment
               path file.
               If not set, use the current directory.


Example:
```console
pauss@home: envs/B$ virtualenv .venv
created virtual environment CPython3.13.1.final.0-64 in 165ms
  creator CPython3Posix(dest=/home/pauss/envs/B/.venv, clear=False, no_vcs_ignore=False, global=False)
  seeder FromAppData(download=False, pip=bundle, via=copy, app_data_dir=/home/pauss/.local/share/virtualenv)
    added seed packages: pip==24.3.1
  activators BashActivator,CShellActivator,FishActivator,PowerShellActivator,PythonActivator,XonshActivator
pauss@home: envs/B$ pyvenv_setup_venv_file_path .venv
pauss@home: envs/B$ ls -a
.  ..  .pyvenv_venv_path  .venv
pauss@home: envs/B$ pyvenv_activate
(.venv) pauss@home: envs/B$ which python
/home/pauss/envs/B/.venv/bin/python

```


## Pipenv activate

The first version of `pyvenv-activate` only supported `pipenv` and was called
`pipenv-activate`.

In order to keep backward compatibility, the public functions are kept, and
some symlinks to the new files are created.

## Tests

We use the unit test framework
[shUnit2](https://github.com/kward/shunit2).

First, you need to initialize, and potentially update, the git submodules:
```sh
git submodule update --init --recursive
```

Each test `./tests/*_test.sh` can be run individually, but it is also possible
to run all tests for all shells supported by
[shUnit2](https://github.com/kward/shunit2) on your platform by running the
script `./tests/run_all_tests`.

If no `-s` option is given, the tests run on `/bin/sh`, on `ash` through busybox, and on `/bin/bash`. They also run on the following shells when they are in `PATH`:
- [bash](https://en.wikipedia.org/wiki/Bash_(Unix_shell)), if it is another file than `/bin/bash`
- [dash](https://en.wikipedia.org/wiki/Almquist_shell#dash)
- [ksh](https://en.wikipedia.org/wiki/KornShell)
- [mksh](https://en.wikipedia.org/wiki/KornShell#mksh)
- [pdksh](https://en.wikipedia.org/wiki/KornShell)
- [zsh](https://en.wikipedia.org/wiki/Z_shell)
