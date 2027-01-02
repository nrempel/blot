#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
export LC_ALL=C

failed=0
fail() {
    printf 'ERROR: %s\n' "$1" >&2
    failed=1
}

if version=$(xcodebuild -version 2>/dev/null) &&
    printf '%s\n' "$version" | awk '$1 == "Xcode" && $2 + 0 >= 26 { found = 1 } END { exit !found }'
then
    printf '%s\n' "$version" | sed -n '1p'
else
    fail 'Xcode 26 or newer is required. Install and open Xcode, then select it in Xcode → Settings → Locations → Command Line Tools.'
fi

config=Config/Local.xcconfig
if [ ! -r "$config" ]; then
    fail "Cannot read $config. Run: cp Config/Local.xcconfig.example $config"
    exit 1
fi

setting() {
    awk -v key="$1" '
        {
            sub(/\/\/.*/, "")
            if ($0 ~ "^[[:space:]]*" key "[[:space:]]*=") {
                sub(/^[^=]*=[[:space:]]*/, "")
                sub(/[[:space:]]+$/, "")
                value = $0
                found = 1
            }
        }
        END { if (found) print value; else exit 1 }
    ' "$config"
}

team=$(setting DEVELOPMENT_TEAM || :)
if ! printf '%s\n' "$team" | grep -Eq '^[A-Z0-9]{10}$'; then
    fail "Set DEVELOPMENT_TEAM in $config to your 10-character Apple Team ID."
fi

bundle=$(setting BLOT_BUNDLE_ID || :)
case "$bundle" in
    com.example.blot)
        fail "Replace the example BLOT_BUNDLE_ID in $config with your own identifier."
        ;;
    com.nrempel.blot)
        printf '%s\n' 'NOTE: com.nrempel.blot is the official release identifier. For a self-install, use your own bundle ID.' >&2
        ;;
    *)
        if ! printf '%s\n' "$bundle" | grep -Eq '^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$'; then
            fail "Set BLOT_BUNDLE_ID in $config to a reverse-DNS identifier (for example, org.yourname.blot)."
        fi
        ;;
esac

mode=$(setting BLOT_FREE_TEAM || printf NO)
case "$mode" in
    YES|NO) ;;
    *) fail "Set BLOT_FREE_TEAM to YES for a Personal Team, or omit it/use NO for a build with App Groups." ;;
esac
if setting 'BLOT_(ENTITLEMENTS|APP_ENTITLEMENTS|FREE_TEAM_FLAGS)(_[A-Z]+)?' >/dev/null; then
    fail "Remove entitlement or flag overrides from $config; BLOT_FREE_TEAM controls both."
fi

# Both GitHub App client IDs are optional and public. Neither is ever a client secret.
# Each pattern matches what the app accepts for that setting.
for key in BLOT_GITHUB_CLIENT_ID BLOT_GITHUB_WRITE_CLIENT_ID; do
    id=$(setting "$key" || :)
    case "$key" in
        BLOT_GITHUB_CLIENT_ID) shape='^[A-Za-z0-9._-]{8,64}$' ;;
        *) shape='^[A-Za-z0-9.]{8,64}$' ;;
    esac
    if [ -n "$id" ] && ! printf '%s\n' "$id" | grep -Eq "$shape"; then
        fail "$key in $config does not look like a GitHub App client ID (for example, Iv23li...). Remove it or see docs/providers.md."
    fi
done
read_id=$(setting BLOT_GITHUB_CLIENT_ID || :)
write_id=$(setting BLOT_GITHUB_WRITE_CLIENT_ID || :)
if [ -n "$write_id" ] && [ "$read_id" = "$write_id" ]; then
    fail "BLOT_GITHUB_WRITE_CLIENT_ID must be a second GitHub App, not the read-only BLOT_GITHUB_CLIENT_ID. See docs/providers.md#github-writes."
fi
if setting 'BLOT_GITHUB[A-Z_]*SECRET[A-Z_]*' >/dev/null; then
    fail "Remove the GitHub client secret from $config. Blot uses device flow and never needs one."
fi

[ "$failed" -eq 0 ] || exit 1
printf 'Local setup looks ready (BLOT_FREE_TEAM=%s). Xcode will verify signing on your device.\n' "$mode"
printf 'Private GitHub reading (BLOT_GITHUB_CLIENT_ID): %s\n' "$([ -n "$read_id" ] && printf on || printf 'off, optional')"
printf 'GitHub publishing (BLOT_GITHUB_WRITE_CLIENT_ID): %s\n' "$([ -n "$write_id" ] && printf on || printf 'off, optional')"
