#!/bin/sh
# Portable sources import Foundation unconditionally and guard every other framework.
# Apple UI and Keychain files import those frameworks at the start of a line, so they stay out.
set -eu
cd "$(dirname "$0")/.."
find Blot -name '*.swift' -exec awk '
    FNR == 1 { if (portable && !native) print file; file = FILENAME; portable = native = 0 }
    /^import Foundation$/ { portable = 1; next }
    /^(@[A-Za-z_]+ )*import / { native = 1 }
    END { if (portable && !native) print file }' {} + | LC_ALL=C sort
