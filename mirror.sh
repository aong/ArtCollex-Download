#!/usr/bin/env bash
# Copies the newest ArtCollex installer and plugin from artcollex.com into a release here.
# Run by .github/workflows/mirror.yml. Nothing happens when the newest version is here already.
set -euo pipefail
API=${API:-https://api.artcollex.com}
SITE=${SITE:-https://artcollex.com}
EXE=ArtCollex-Setup.exe
CCX=ArtCollex.ccx
MIN=${MIN:-100000000}

version=$(curl -fsS --retry 5 --retry-all-errors "$API/api/latest" | jq -r '.version // empty')
[[ $version =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "::error::artcollex.com gave no version ('$version')"; exit 1; }
tag="v$version"
size() { curl -fsSI --retry 5 --retry-all-errors "$SITE/download/$1" | tr -d '\r' | awk 'tolower($1)=="content-length:"{n=$2} END{print n}'; }
want=$(size "$EXE")
have=$(gh release view "$tag" --json isDraft,assets --jq "select(.isDraft|not) | .assets[] | select(.name==\"$EXE\") | .size" 2>/dev/null || true)
echo "newest $version: site $want bytes, here ${have:-nothing}"
if [[ -n $have && $have == "$want" ]]; then echo "Up to date."; exit 0; fi

mkdir -p out
for f in "$EXE" "$CCX"; do
  for try in 1 2 3 4 5 6; do
    curl -fsSL --connect-timeout 20 --speed-limit 20000 --speed-time ${STALL:-60} -C - -o "out/$f" "$SITE/download/$f" && break
    [[ $try == 6 ]] && { echo "::error::could not download $f"; exit 1; }
    sleep $((try * 5))
  done
done
# Only a whole Windows program and a whole plugin are published.
[[ $(stat -c %s "out/$EXE") == "$want" && $want -gt $MIN && $(head -c 2 "out/$EXE") == MZ ]] || { echo "::error::$EXE is not complete"; exit 1; }
[[ $(head -c 2 "out/$CCX") == PK ]] || { echo "::error::$CCX is not a plugin file"; exit 1; }

{ echo "ArtCollex $version for Windows 10 and 11 (64-bit)."; echo; echo "https://artcollex.com"; echo; echo '```'; (cd out && sha256sum "$EXE" "$CCX"); echo '```'; } > notes.md
if gh release view "$tag" >/dev/null 2>&1; then
  gh release upload "$tag" "out/$EXE" "out/$CCX" --clobber
  gh release edit "$tag" --notes-file notes.md --draft=false --latest
else
  # A draft until both files are up, so the "latest" link never points at a missing file.
  gh release create "$tag" "out/$EXE" "out/$CCX" --draft --title "ArtCollex $version" --notes-file notes.md
  gh release edit "$tag" --draft=false --latest
fi
echo "Published $tag."
