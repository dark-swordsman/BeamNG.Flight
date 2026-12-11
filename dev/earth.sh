#!/bin/sh
# dev/earth.sh (development only): start BeamNG.Earth with the CPU cap helper (dev/cpucap.py), for Mod Dev Tools'
# "BeamNG.Earth CPUs". Point BeamNG.Earth's Steam shortcut (or whatever starts it) here, with the BeamNG.Earth
# AppImage as the argument:  dev/earth.sh /path/to/beamng-earth.appimage
# BeamNG.Earth runs in a cgroup of its own (a systemd user scope), so the cap touches nothing else; the helper also
# moves stray game processes out of it. The helper exits on its own once BeamNG.Earth is gone.
here=$(dirname "$(readlink -f "$0")")
[ -n "$1" ] || { echo "usage: $0 /path/to/beamng-earth.appimage [args]" >&2; exit 2; }

mkdir -p "${XDG_STATE_HOME:-$HOME/.local/state}/beamng-flight-dev"
# old flight recordings gzipped (#140), quickly, before BeamNG.Earth starts
python3 "$here/flightzip.py" >>"${XDG_STATE_HOME:-$HOME/.local/state}/beamng-flight-dev/flightzip.log" 2>&1 </dev/null
setsid python3 "$here/cpucap.py" >>"${XDG_STATE_HOME:-$HOME/.local/state}/beamng-flight-dev/cpucap.log" 2>&1 </dev/null &

if command -v systemd-run >/dev/null 2>&1; then
  exec systemd-run --user --scope --quiet --collect --unit="beamng-earth-$$" -- "$@"
fi
exec "$@"
