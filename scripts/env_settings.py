#!/usr/bin/env python3
"""The settings of scripts/env.sh, local.env included, for what is not a bash script.

    scripts/env_settings.py NAME [NAME ...]     prints one value per line, e.g. AOSP_SRC AOSP_WORK

In a Python script:  from env_settings import setting;  setting("AOSP_OUT")
env.sh stays the one place that knows the rules and the defaults.
"""
import os
import subprocess
import sys

ENV_SH = os.path.join(os.path.dirname(os.path.realpath(__file__)), "env.sh")


def setting(name, home=None):
    """The value of one variable, "" when it is not set. home: whose ~ the defaults use
    (under sudo $HOME is root's). Ends the program when env.sh does, which says why."""
    r = subprocess.run(["bash", "-c", 'source "$1" && printf %s "${!2}"', "bash", ENV_SH, name],
                       env=dict(os.environ, HOME=home) if home else None,
                       stdout=subprocess.PIPE, text=True)
    if r.returncode != 0:
        sys.exit(r.returncode)
    return r.stdout


if __name__ == "__main__":
    if len(sys.argv) < 2 or sys.argv[1].startswith("-"):
        sys.exit(__doc__)
    for variable in sys.argv[1:]:
        print(setting(variable))
