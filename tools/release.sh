#!/usr/bin/env bash
# Makes a release of Tribute Manager as a Hailstone add-on (the client's docs/addons.md): packs tributemanager/ with
# the client's tools/make_addon.py, signs hailstone-addon.txt, and with --publish uploads both as a GitHub release of
# this repository, the one players paste on the Add-ons screen. The tests run first.
#
#   tools/release.sh 0.1.0              pack into release/v0.1.0/, nothing uploaded
#   tools/release.sh 0.1.0 --publish    the same, then gh release create v0.1.0
#
# Needs a hailstone-client checkout ($HAILSTONE_CLIENT) for tools/make_addon.py, a built hailstone_sign
# ($HAILSTONE_SIGN, default $HAILSTONE_CLIENT/build/hailstone_sign) and the add-on key's secret half ($ADDON_KEY).
# Keep the key off GitHub and keep using the same one: a player's client refuses an update signed with another.
set -euo pipefail

NAME=tributemanager
CAPS=read,commands,actions,ui # TLO reads; /tribman; the tribute toggle (/notify) and DoOpen; the window
REQUIRED_TLOS=EverQuest,Me,Zone
SUGGESTED_TLOS=Target,Window
RELEASE_REPO=allhopeislost/hailstone-tribute-manager
DESCRIPTION="Turns personal tribute on and off by zone and by fight."
AUTHOR=allhopeislost
TITLE="Tribute Manager" # the name players see; needs a client whose make_addon.py knows --title

version=${1:?usage: tools/release.sh <version> [--publish]}
version=${version#v}
publish=${2:-}
here=$(cd "$(dirname "$0")/.." && pwd)
client=$(cd "${HAILSTONE_CLIENT:?set HAILSTONE_CLIENT to a hailstone-client checkout}" && pwd)
sign=${HAILSTONE_SIGN:-$client/build/hailstone_sign}
key=${ADDON_KEY:?set ADDON_KEY to the secret half of the add-on key}
out=$here/release/v$version
tag=v$version

[ -f "$client/tools/make_addon.py" ] || { echo "no hailstone-client at $client" >&2; exit 1; }
[ -x "$sign" ] || { echo "no hailstone_sign at $sign: build the client, or set HAILSTONE_SIGN" >&2; exit 1; }
[ -f "$key" ] || { echo "no add-on key at $key: '$sign keygen $key' once" >&2; exit 1; }
if [ -n "$(git -C "$here" status --porcelain)" ]; then
  echo "the working tree has changes: commit them first, so the release matches a commit" >&2
  exit 1
fi

(cd "$here" && lua5.4 tests/run.lua)
rm -rf "$out"
python3 "$client/tools/make_addon.py" --name "$NAME" --kind script --version "$version" --caps "$CAPS" \
    --required-tlos "$REQUIRED_TLOS" --suggested-tlos "$SUGGESTED_TLOS" \
    --dir "$here/tributemanager" --title "$TITLE" --author "$AUTHOR" --description "$DESCRIPTION" \
    --notes "https://github.com/$RELEASE_REPO/releases/tag/$tag" --out "$out"
"$sign" sign "$key" "$out/hailstone-addon.txt"
"$sign" verify "$("$sign" public "$key")" "$out/hailstone-addon.txt"
ls -l "$out"

if [ "$publish" = "--publish" ]; then
  gh release create "$tag" -R "$RELEASE_REPO" --target "$(git -C "$here" rev-parse HEAD)" \
     --title "Tribute Manager $version" \
     --notes "Install from Hailstone's Add-ons screen: paste https://github.com/$RELEASE_REPO." "$out"/*
fi
