#!/usr/bin/env bash
# Release BeamNG.Flight: check, build beamng-flight.zip, the companion and the Flight server, push main, tag it, publish
# a GitHub release with them.
# Two channels (docs/RELEASING.md): dev builds for testers (X.Y.Z-dev.N, GitHub pre-releases) and stable releases
# (X.Y.Z), the ones players get. A version with a suffix is always published as a pre-release, so a dev build can't
# reach BeamNG.Earth's Add-ons page, which installs the newest non-prerelease release that has this asset.
#
#   tools/release.sh dev                the next dev build: X.Y.Z-dev.(N+1) of the current dev series, or, when there
#                                       is none since the last stable release, (its minor + 1).0-dev.1
#   tools/release.sh stable             the current dev series' X.Y.Z as a stable release
#   tools/release.sh X.Y.Z              a stable release of that version (another number than the dev series')
#   --dry-run                           checks and build only (files in a temp folder), nothing tagged or pushed
#   --notes-file FILE                   release notes. Required for a stable release (written for players, covering
#                                       everything since the last stable release, dark approves them); a dev build
#                                       defaults to its commits since the previous tag of either channel
#
# The zip holds only the game folders (art/, lua/, scripts/, ui/) and LICENSE (MIT asks for it in every copy) at its
# top, no wrapping folder: BeamNG.Earth's Add-ons page needs that.
set -euo pipefail

ASSET=beamng-flight.zip
# the companion add-on (docs/feature-specs/companion.md): its modules packed into one Python file
# (tools/build_companion.py), a second asset of the same release, which BeamNG.Earth's Add-ons page installs and runs
COMPANION_ASSET=beamng-flight-companion.py
# the Flight server (server/, docs/feature-specs/network.md): one program per system for whoever hosts one, so they
# don't need Go. Go's name for the system / processor, and the asset's name. Macs: arm64 is Apple silicon, amd64 Intel.
SERVER_BUILDS=(
  "linux/amd64 beamng-flight-server-linux-amd64"
  "windows/amd64 beamng-flight-server-windows-amd64.exe"
  "darwin/arm64 beamng-flight-server-macos-arm64"
  "darwin/amd64 beamng-flight-server-macos-amd64"
)
GAME_DIRS=(art lua scripts settings ui)

die() { echo "release: $*" >&2; exit 1; }

what=${1:-}
shift || true
dry=0
notes_file=
while [ $# -gt 0 ]; do
  case $1 in
    --dry-run) dry=1 ;;
    --notes-file) notes_file=${2:?--notes-file needs a path}; shift ;;
    *) die "unknown option $1" ;;
  esac
  shift
done
[[ $what = dev || $what = stable || $what =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
  die "usage: tools/release.sh dev|stable|X.Y.Z [--dry-run] [--notes-file FILE]"
[ -z "$notes_file" ] || [ -f "$notes_file" ] || die "no notes file at $notes_file"

cd "$(git rev-parse --show-toplevel)"

# ---- the version -------------------------------------------------------------------------------------
# (from the tags, GitHub's included; a stable tag is vX.Y.Z, a dev build's vX.Y.Z-dev.N)
git fetch -q --tags origin || die "can't fetch the tags from GitHub"
newest() { sort -V | tail -n 1; }
last_stable=$(git tag -l 'v*' | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sed 's/^v//' | newest || true)
# the dev series: the newest dev builds' X.Y.Z, if it's above the last stable release (else that series shipped)
series=$(git tag -l 'v*-dev.*' | sed -E 's/^v([0-9]+\.[0-9]+\.[0-9]+)-dev\.[0-9]+$/\1/;t;d' | newest || true)
if [ -n "$series" ] && [ -n "$last_stable" ] &&
   [ "$(printf '%s\n%s\n' "$series" "$last_stable" | newest)" = "$last_stable" ]; then
  series=
fi
case $what in
  dev)
    if [ -n "$series" ]; then
      n=$(git tag -l "v$series-dev.*" | sed -E 's/.*-dev\.([0-9]+)$/\1/' | sort -n | tail -n 1)
      version=$series-dev.$((n + 1))
    else
      IFS=. read -r major minor _ <<< "${last_stable:-0.0.0}"
      version=$major.$((minor + 1)).0-dev.1
    fi ;;
  stable)
    [ -n "$series" ] || die "no dev series since v${last_stable:-?}: name the version (tools/release.sh X.Y.Z)"
    version=$series ;;
  *) version=$what ;;
esac
tag=v$version
prerelease=0
[[ $version = *-* ]] && prerelease=1
if [ $prerelease = 0 ] && [ -n "$last_stable" ]; then
  { [ "$version" != "$last_stable" ] && [ "$(printf '%s\n%s\n' "$version" "$last_stable" | newest)" = "$version" ]; } ||
    die "$version isn't above the last stable release, $last_stable"
fi
echo "version $version ($([ $prerelease = 1 ] && echo 'dev build, a GitHub pre-release' || echo 'stable release'))"

# ---- the repo is in a releasable state ----------------------------------------------------------
[ "$(git branch --show-current)" = main ] || die "not on main"
[ -z "$(git status --porcelain)" ] || die "working tree not clean"
if [ $prerelease = 0 ] && [ -z "$notes_file" ]; then
  [ $dry = 1 ] || die "a stable release needs --notes-file (players' notes since v${last_stable:-0}, approved by dark)"
  echo "note: no --notes-file; the real release will need one"
fi
if [ $dry = 0 ]; then
  git fetch -q origin main
  # main may be ahead of GitHub (it's pushed below, once the checks and the build pass), never behind or diverged
  git merge-base --is-ancestor origin/main HEAD || die "origin/main has commits main doesn't (pull first)"
  git rev-parse -q --verify "refs/tags/$tag" >/dev/null && die "tag $tag already exists"
  git ls-remote --exit-code --tags origin "refs/tags/$tag" >/dev/null && die "tag $tag already exists on GitHub"
fi

# ---- checks -----------------------------------------------------------------------------------------
echo "checking Lua syntax"
while IFS= read -r f; do luajit -bl "$f" >/dev/null || die "Lua syntax error in $f"; done < <(git ls-files '*.lua')
echo "checking JS syntax"
while IFS= read -r f; do node --check "$f" || die "JS syntax error in $f"; done < <(git ls-files '*.js')
echo "checking JSON"
while IFS= read -r f; do python3 -m json.tool "$f" >/dev/null || die "bad JSON in $f"; done < <(git ls-files '*.json')
echo "checking the in-game guide is up to date (tools/guide.py)"
python3 tools/guide.py --check || die "run python3 tools/guide.py and commit ui/.../mfd/guide.js"
echo "checking the Flight server (its Go tests)"
command -v go >/dev/null || die "Go isn't installed (or not on PATH): it builds the Flight server (server/, Go 1.22 or newer)"
(cd server && go vet ./... && go test ./...) || die "the Flight server's checks failed (server/)"
echo "checking for personal info"
if git grep -nIE '/home/|(^|[^A-Za-z0-9_.-])/data/|Documents/github' -- ':!tools/release.sh'; then  # (/data/ only as a path's start: beamngFlight/data/ is ours)
  die "machine-specific paths in tracked files (see CLAUDE.local.md)"
fi
echo "checking shipped code doesn't use the dev-only mod"
if git grep -nIi 'beamngFlightDev\|beamng_flight_dev' -- "${GAME_DIRS[@]}"; then
  die "shipped files mention the dev-only mod (dev/beamng_flight_dev), which players don't have"
fi

# ---- generated data (gitignored, built fresh for each release) ------------------------------------
AIRPORTS=lua/ge/extensions/beamngFlight/data/airports.tsv
echo "building airport data from OurAirports"
python3 tools/build_airports.py || die "tools/build_airports.py failed"
PRONOUNCE=lua/ge/extensions/beamngFlight/data/pronounce.lua
echo "building the speech engine's pronunciation table (needs espeak-ng here; never shipped)"
python3 tools/build_speech.py || die "tools/build_speech.py failed"

# ---- build: tracked files of the game folders, plus the generated data ------------------------------
# Built outside the repo: during development the repo is linked into the game's mods/unpacked/, and the game mounts
# any zip it finds under mods/ as another mod (an old core.lua inside it then shadows the live one).
out=$(mktemp -d)
zip_path="$out/$ASSET"
# (docs kept next to code, e.g. planes/<model>.md, stay out: ':!*.md')
{ git ls-files -z -- "${GAME_DIRS[@]}" ':!*.md'; printf '%s\0' "$AIRPORTS" "$PRONOUNCE" LICENSE; } | python3 -c '
import sys, zipfile
files = [f for f in sys.stdin.buffer.read().decode().split("\0") if f]
with zipfile.ZipFile(sys.argv[1], "w", zipfile.ZIP_DEFLATED) as z:
    for f in sorted(files):
        z.write(f, f)
    # the version the SYS page shows (core.lua VERSION_FILE); a development copy has none and shows "dev"
    z.writestr("lua/ge/extensions/beamngFlight/data/version.txt", sys.argv[2] + "\n")
print(f"built {sys.argv[1]}: {len(files)} files, version {sys.argv[2]}")
' "$zip_path" "$version"
python3 - "$zip_path" "${GAME_DIRS[@]}" <<'EOF'
import sys, zipfile
names = zipfile.ZipFile(sys.argv[1]).namelist()
allowed = tuple(d + "/" for d in sys.argv[2:])
bad = [n for n in names if not n.startswith(allowed) and n != "LICENSE"]
if bad or "LICENSE" not in names or not any(n.startswith("scripts/") and n.endswith("modScript.lua") for n in names):
    sys.exit(f"release: zip layout wrong: {bad or 'no LICENSE or no scripts/*/modScript.lua'}")
EOF

# the companion, its modules packed into one file with the release's version written in
companion_path="$out/$COMPANION_ASSET"
python3 tools/build_companion.py --version "$version" --out "$companion_path" || die "tools/build_companion.py failed"

# the Flight server for each system, the release's version written in (server/relay.go `version`). No C code and no
# paths from this machine in it.
server_paths=()
for b in "${SERVER_BUILDS[@]}"; do
  read -r target name <<< "$b"
  echo "building $name"
  (cd server && CGO_ENABLED=0 GOOS=${target%/*} GOARCH=${target#*/} \
    go build -trimpath -ldflags "-X main.version=$version" -o "$out/$name" .) || die "building $name failed"
  server_paths+=("$out/$name")
done
# (-X says nothing when the variable is gone or renamed: start the Linux one for a second and read its first line)
[[ $(timeout 1 "$out/beamng-flight-server-linux-amd64" -host 127.0.0.1 -port 0) = *"server $version "* ]] ||
  die "the built Flight server doesn't start or doesn't say version $version"

if [ $dry = 1 ]; then
  echo "dry run, nothing tagged or pushed. Built:"
  printf '  %s\n' "$zip_path" "$companion_path" "${server_paths[@]}"
  exit 0
fi

# ---- publish ----------------------------------------------------------------------------------------
if [ -z "$notes_file" ]; then   # (a dev build: its commits since the previous tag of either channel)
  notes_file=$(mktemp)
  generated=$notes_file
  trap 'rm -f "$generated"' EXIT
  last=$(git describe --tags --abbrev=0 --match 'v*' 2>/dev/null || true)
  { echo "Dev build for testing: may have bugs; BeamNG.Earth's Add-ons page doesn't install it."
    echo; echo "## Changes since ${last:-the start}"; echo
    git log --format='- %s' ${last:+"$last"..HEAD}; } > "$notes_file"
fi

# the companion's install steps at the top of the notes, until BeamNG.Earth installs a mod and its companion together
# (TecnaGamer/BeamNG.Earth#1679; docs/RELEASING.md): delete tools/release-notes-companion.md then
if [ -f tools/release-notes-companion.md ]; then
  with_companion=$(mktemp)
  trap 'rm -f "$with_companion" ${generated:+"$generated"}' EXIT
  { grep -v '^<!--' tools/release-notes-companion.md; echo; cat "$notes_file"; } > "$with_companion"
  notes_file=$with_companion
fi

git push origin main   # (the tag's commits on GitHub's main too, not only under the tag)
git tag -a "$tag" -m "BeamNG.Flight $tag"
git push origin "$tag"
flags=()
[ $prerelease = 1 ] && flags+=(--prerelease)
gh release create "$tag" "$zip_path" "$companion_path" "${server_paths[@]}" \
  --title "BeamNG.Flight $tag" --notes-file "$notes_file" --verify-tag "${flags[@]}"
echo "released $tag"
