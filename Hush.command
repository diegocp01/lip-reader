#!/bin/zsh
set -eu
cd "${0:A:h}"
if [[ -x "$HOME/Applications/Hush.app/Contents/MacOS/Hush" ]] && [[ "$(/usr/bin/plutil -extract CFBundleVersion raw "$HOME/Applications/Hush.app/Contents/Info.plist")" == 3 ]]; then
    exec /usr/bin/open "$HOME/Applications/Hush.app"
fi
[[ -x Hush.app/Contents/MacOS/Hush ]] || ./build-mac.sh
exec /usr/bin/open "$PWD/Hush.app"
