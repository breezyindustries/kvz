#!/bin/sh
# Writes dist/kvz.rb, the Homebrew formula of a release.  publish.sh uploads it
# with the tarball, and breezyindustries/homebrew-quark fetches it from there.
#   usage: formula.sh <tag>
set -eu
cd "$(dirname "$0")/../.."
tag=${1:?usage: formula.sh <tag>}
sha=$(cut -d' ' -f1 "dist/kvz-${tag}-darwin-arm64.tar.gz.sha256")
sed -e "s/@VERSION@/${tag#v}/g" -e "s/@TAG@/${tag}/g" -e "s/@SHA256@/${sha}/g" \
  packaging/homebrew/kvz.rb.tmpl > dist/kvz.rb
echo "wrote dist/kvz.rb for ${tag}"
