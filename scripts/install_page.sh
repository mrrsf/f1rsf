#!/bin/bash
# Usage: IPA_URL=... install_page.sh <version> <build>   -> fills install/public/ (manifest + page)
set -euo pipefail
cd "$(dirname "$0")/.."
VER="$1"; BUILD="$2"
NOTES="${NOTES:-}"
WHEN="$(TZ=Europe/London date "+%-d %b %Y, %H:%M")"
esc(){ printf '%s' "$1" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g'; }
U="https://f1rsf.web.app"
D="install/public"; mkdir -p "$D"
IPA_HREF="$(printf '%s' "$IPA_URL" | sed 's/&/\&amp;/g')"
cp Assets.xcassets/AppIcon.appiconset/AppIcon.png "$D/icon.png"
if command -v sips >/dev/null; then sips -z 57 57 "$D/icon.png" --out "$D/icon57.png" >/dev/null; else cp "$D/icon.png" "$D/icon57.png"; fi
cat > "$D/manifest.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>items</key><array><dict>
<key>assets</key><array>
<dict><key>kind</key><string>software-package</string><key>url</key><string>$IPA_HREF</string></dict>
<dict><key>kind</key><string>display-image</string><key>url</key><string>$U/icon57.png</string></dict>
<dict><key>kind</key><string>full-size-image</string><key>url</key><string>$U/icon.png</string></dict>
</array>
<key>metadata</key><dict>
<key>bundle-identifier</key><string>com.rsf.pitwall</string>
<key>bundle-version</key><string>$VER</string>
<key>kind</key><string>software</string>
<key>title</key><string>Pit Wall</string>
</dict></dict></array></dict></plist>
PL
cat > "$D/index.html" <<HT
<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="format-detection" content="telephone=no"><title>Install Pit Wall</title>
<link rel="apple-touch-icon" href="icon.png">
<style>body{margin:0;min-height:100vh;display:flex;flex-direction:column;align-items:center;justify-content:center;
font-family:-apple-system,system-ui;background:radial-gradient(circle at 30% 10%,#5a0000,#0b0b10 60%);color:#fff;text-align:center}
img{width:120px;border-radius:27px;box-shadow:0 10px 40px #e1060066}h1{margin:18px 0 0;font-size:34px;letter-spacing:-.5px}
a.btn{display:inline-block;margin-top:28px;padding:16px 44px;border-radius:30px;background:#e10600;color:#fff;font-weight:800;font-size:19px;text-decoration:none}
p{opacity:.75;max-width:320px}.v{font-size:18px;font-weight:700;margin-top:6px;opacity:.9}.d{margin:6px 0 0;font-size:14px}
.n{margin-top:18px;max-width:320px;padding:12px 16px;border-radius:16px;background:#ffffff14;font-size:14px;line-height:1.4}</style></head>
<body><img src="icon.png?v=$BUILD"><h1>Pit Wall</h1><div class="v">Version $(esc "$VER") ($BUILD)</div><p class="d">Updated $WHEN (UK time)</p>$( [ -n "$NOTES" ] && printf '<div class="n"><b>What\x27s new</b><br>%s</div>' "$(esc "$NOTES")" )
<a class="btn" href="itms-services://?action=download-manifest&amp;url=https%3A%2F%2Ff1rsf.web.app%2Fmanifest.plist">Install</a>
<p style="font-size:13px;margin-top:30px">Open this page in Safari on your iPhone. Works on iPhones registered with the developer account.</p>
</body></html>
HT
echo "Install page ready in $D"
