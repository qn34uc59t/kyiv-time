#!/bin/sh
# Builds mac/build/KyivTime.app for this Mac (ad-hoc signed, no developer account needed).
# `mac/build.sh install` also puts it in ~/Applications and starts it.
set -e
cd "$(dirname "$0")"
app=build/KyivTime.app
res="$app/Contents/Resources"
rm -rf "$app" build/web build/icon.iconset
mkdir -p "$app/Contents/MacOS" "$res" build/icon.iconset

(cd .. && npx vite build --outDir mac/build/web --emptyOutDir --logLevel warn)
swiftc -O -swift-version 5 -target arm64-apple-macos15.0 Sources/*.swift -o "$app/Contents/MacOS/KyivTime"

for s in 16 32 128 256; do
  sips -z $s $s ../public/icons/maskable-512.png --out build/icon.iconset/icon_${s}x$s.png >/dev/null
  sips -z $((s * 2)) $((s * 2)) ../public/icons/maskable-512.png --out build/icon.iconset/icon_${s}x$s@2x.png >/dev/null
done
iconutil -c icns build/icon.iconset -o "$res/AppIcon.icns"

cp Info.plist "$app/Contents/"
cp Resources/* ../src/data/cities.json "$res/"
cp ../node_modules/@fontsource-variable/inter/files/inter-latin-wght-normal.woff2 "$res/inter.woff2"
cp -R build/web "$res/web"
# Install clips and the service worker have no use inside the app.
rm -rf "$res/web/clips" "$res/web/og.png" "$res/web/sw.js" "$res"/web/workbox-*.js "$res/web/registerSW.js"
codesign --force --sign - "$app" 2>/dev/null
echo "Built mac/$app"

if [ "$1" = install ]; then
  to="$HOME/Applications/KyivTime.app"
  pkill -x KyivTime && sleep 1
  mkdir -p "$HOME/Applications"
  rm -rf "$to"
  mv "$app" "$to" # moved, so there is only ever one copy for macOS to find
  open "$to"
  echo "Installed $to"
fi
