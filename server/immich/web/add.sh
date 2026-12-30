#!/bin/sh
# Puts Harrbor's Compare button into Immich's web page, each time Immich starts.
# Whatever goes wrong here, Immich starts as it is.
www=${1:-/build/www}
page=$www/index.html
here=$(dirname "$0")
[ -f "$page" ] && [ -f "$here/compare.js" ] || exit 0
cp "$here/compare.js" "$www/harrbor-compare.js" || exit 0
# A new address when it changed, so browsers fetch it.
version=$(cksum < "$here/compare.js" | cut -d' ' -f1)
sed "/harrbor-compare\.js/d; s|</head>|<script defer src=\"/harrbor-compare.js?v=$version\"></script>\n  </head>|" "$page" > "$page.new" || exit 0
if grep -q harrbor-compare "$page.new" && grep -q '</html>' "$page.new"; then
  cat "$page.new" > "$page"
  # The packed copies are of the page without it.
  rm -f "$page.br" "$page.gz"
fi
rm -f "$page.new"
exit 0
