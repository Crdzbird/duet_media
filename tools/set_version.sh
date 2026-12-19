#!/usr/bin/env bash
# Sets one version for every package: the pubspecs, the constraints between
# them, the podspecs and the versions shown in the READMEs and the guides.
#
# Usage: tools/set_version.sh 0.8.0
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "${1:-}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "usage: $0 x.y.z" >&2; exit 2; }
NEW="$1"
PACKAGES="duet_media duet_media_android duet_media_detection duet_media_darwin
  duet_media_platform_interface"
for p in $PACKAGES; do
  perl -pi -e "s/^version: .*/version: $NEW/; s/^(  duet_media_\w+: )\^[\d.]+/\${1}^$NEW/" "$p/pubspec.yaml"
  grep -q "^# $NEW\$" "$p/CHANGELOG.md" || echo "note: $p/CHANGELOG.md has no $NEW entry" >&2
done
find . -name '*.podspec' -path './duet_media_*' -not -path '*/Pods/*' -not -path '*/.symlinks/*' \
  -exec perl -pi -e "s/^(  s\.version\s+= )'.*'/\${1}'$NEW'/" {} +
perl -pi -e "s/^(  duet_media(?:_detection)?: )\^[\d.]+/\${1}^$NEW/" README.md duet_media/README.md \
  duet_media/doc/detection.md duet_media_detection/README.md
echo "all packages at $NEW"
