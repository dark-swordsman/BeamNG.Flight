#!/usr/bin/env bash
# Release BeamNG.Flight: check, build beamng-flight.zip, tag vX.Y.Z on main, publish a GitHub release with the zip.
#
#   tools/release.sh 0.1.0              build, tag, push the tag, publish
#   tools/release.sh 0.1.0 --dry-run    checks and build only (zip in a temp folder), nothing pushed
#   tools/release.sh 0.1.0 --notes-file notes.md   release notes from a file (default: commits since the last tag)
#
# The zip holds only the game folders (art/, lua/, scripts/, ui/) and LICENSE (MIT asks for it in every copy) at its
# top, no wrapping folder: BeamNG.Earth's Add-ons page needs that, and installs the newest non-prerelease release that has this asset.
set -euo pipefail

ASSET=beamng-flight.zip
GAME_DIRS=(art lua scripts settings ui)

die() { echo "release: $*" >&2; exit 1; }

version=${1:-}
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
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "usage: tools/release.sh X.Y.Z [--dry-run] [--notes-file FILE]"
tag=v$version

cd "$(git rev-parse --show-toplevel)"

# ---- the repo is in a releasable state ----------------------------------------------------------
[ "$(git branch --show-current)" = main ] || die "not on main"
[ -z "$(git status --porcelain)" ] || die "working tree not clean"
if [ $dry = 0 ]; then
  git fetch -q origin main
  [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || die "main differs from origin/main (push or pull first)"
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
echo "checking for personal info"
if git grep -nIE '/home/|(^|[^A-Za-z0-9_.-])/data/|Documents/github' -- ':!tools/release.sh'; then  # (/data/ only as a path's start: beamngFlight/data/ is ours)
  die "machine-specific paths in tracked files (see CLAUDE.local.md)"
fi

# ---- generated data (gitignored, built fresh for each release) ------------------------------------
AIRPORTS=lua/ge/extensions/beamngFlight/data/airports.tsv
echo "building airport data from OurAirports"
python3 tools/build_airports.py || die "tools/build_airports.py failed"

# ---- build: tracked files of the game folders, plus the generated data ------------------------------
# Built outside the repo: during development the repo is linked into the game's mods/unpacked/, and the game mounts
# any zip it finds under mods/ as another mod (an old core.lua inside it then shadows the live one).
out=$(mktemp -d)
zip_path="$out/$ASSET"
# (docs kept next to code, e.g. planes/<model>.md, stay out: ':!*.md')
{ git ls-files -z -- "${GAME_DIRS[@]}" ':!*.md'; printf '%s\0' "$AIRPORTS" LICENSE; } | python3 -c '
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

if [ $dry = 1 ]; then
  echo "dry run: built $zip_path, nothing tagged or pushed"
  exit 0
fi

# ---- publish ----------------------------------------------------------------------------------------
if [ -z "$notes_file" ]; then
  notes_file=$(mktemp)
  trap 'rm -f "$notes_file"' EXIT
  last=$(git describe --tags --abbrev=0 2>/dev/null || true)
  { echo "## Changes"; echo; git log --format='- %s' ${last:+"$last"..HEAD}; } > "$notes_file"
fi

git tag -a "$tag" -m "BeamNG.Flight $tag"
git push origin "$tag"
gh release create "$tag" "$zip_path" --title "BeamNG.Flight $tag" --notes-file "$notes_file" --verify-tag
echo "released $tag"
