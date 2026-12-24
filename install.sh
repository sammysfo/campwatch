#!/bin/zsh
# Install (or reinstall) the LaunchAgent. Rerun this after moving the folder.
# Usage: ./install.sh [seconds between checks, default 600]
set -euo pipefail

dir="${0:A:h}"
interval="${1:-600}"
label="com.$USER.campwatch"
plist="$HOME/Library/LaunchAgents/$label.plist"

[[ "$interval" == <1-> ]] || { echo "Interval must be a number of seconds" >&2; exit 1; }
[[ -f "$dir/campwatch.env" ]] || {
  echo "Missing campwatch.env. Run: cp campwatch.env.example campwatch.env, then edit it" >&2
  exit 1
}
chmod 600 "$dir/campwatch.env"  # it holds a password

mkdir -p "$HOME/Library/LaunchAgents"
rm -f "$plist"
plutil -create xml1 "$plist"
plutil -insert Label -string "$label" "$plist"
plutil -insert ProgramArguments -json '[]' "$plist"
plutil -insert ProgramArguments.0 -string "$dir/run_campwatch.sh" "$plist"
plutil -insert RunAtLoad -bool true "$plist"
plutil -insert StartInterval -integer "$interval" "$plist"
plutil -insert StandardOutPath -string /tmp/campwatch.out.log "$plist"
plutil -insert StandardErrorPath -string /tmp/campwatch.err.log "$plist"

launchctl bootout "gui/$UID/$label" 2>/dev/null || true
launchctl bootstrap "gui/$UID" "$plist"
echo "Installed $label, checking every $interval seconds. Log: /tmp/campwatch.run.log"
