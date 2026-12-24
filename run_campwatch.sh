#!/bin/zsh
# Load the config and run one check. Extra arguments go to the checker, e.g. --dry-run
set -euo pipefail

cd "${0:A:h}"  # this script's own folder, wherever it lives
source ./campwatch.env
exec /usr/bin/python3 check_reserveca.py "$@"
