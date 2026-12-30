#!/bin/sh
# Puts Harrbor's features into Immich, each time Immich starts. Whatever goes
# wrong here, Immich starts as it is.
www=${1:-/build/www}
server=${2:-/usr/src/app/server/dist}
version=${3:-$IMMICH_SOURCE_REF}
page=$www/index.html
here=$(cd "$(dirname "$0")" && pwd)
[ -f "$page" ] && [ -f "$here/compare.js" ] || exit 0

# The web app with the features, when there is one for exactly this version.
if [ -n "$version" ] && [ -s "$here/www-$version/index.html" ]; then
  cp -r "$here/www-$version/." "$www/"
fi

cp "$here/compare.js" "$www/harrbor-compare.js" || exit 0
# A new address when it changed, so browsers fetch it.
stamp=$(cksum < "$here/compare.js" | cut -d' ' -f1)
sed "/harrbor-compare\.js/d; s|</head>|<script defer src=\"/harrbor-compare.js?v=$stamp\"></script>\n  </head>|" "$page" > "$page.new" || exit 0
if grep -q harrbor-compare "$page.new" && grep -q '</html>' "$page.new"; then
  cat "$page.new" > "$page"
  # The packed copies are of the page without it.
  rm -f "$page.br" "$page.gz"
fi
rm -f "$page.new"

# What is switched off, written by Harrbor. Read from there each time.
# Only when it is there: the web server does not start with a broken link.
if [ -s "$here/features.json" ]; then ln -sf "$here/features.json" "$www/harrbor-features.json"; else rm -f "$www/harrbor-features.json"; fi

[ -d "$server" ] && node "$here/server.mjs" "$server" "$here/features.json"
exit 0
