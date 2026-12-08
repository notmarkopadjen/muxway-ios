#!/usr/bin/env bash
# Archives the app, signed, and uploads it to App Store Connect for TestFlight. Run by
# .github/workflows/testflight.yml on GitHub's hosted macOS runner, with the owner's values in
# the repository's secrets (docs/features/testflight.md, the owner's decision of 2026-12-08).
#
# Signing is Xcode's automatic signing, authorised by an App Store Connect API key: Xcode fetches
# the profiles and signs the upload with a cloud-managed distribution certificate, so no
# distribution certificate is kept anywhere. An Apple Development certificate (.p12) may be given
# so that the archive does not have one made on every runner.
#
# Everything secret lives in one directory under the runner's temporary directory, made private,
# and is deleted however the script ends, with the keychain it made and Config/Local.xcconfig.
# Nothing of a secret is echoed: xcodebuild's output goes to a file, and only its last lines are
# shown on a failure, the team and the identifier replaced (GitHub masks the secrets as well).
#
#   needs: ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_P8 APPLE_TEAM_ID MUXWAY_BUNDLE_ID BUILD_NUMBER
#   may:   SIGNING_CERT_P12 (base64) SIGNING_CERT_PASSWORD
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
for v in ASC_KEY_ID ASC_ISSUER_ID ASC_KEY_P8 APPLE_TEAM_ID MUXWAY_BUNDLE_ID BUILD_NUMBER; do
    [ -n "${!v:-}" ] || { echo "$v is not set" >&2; exit 2; }
done
[[ "$BUILD_NUMBER" =~ ^[0-9]{1,9}$ ]] || { echo "BUILD_NUMBER is not a number" >&2; exit 2; }
[[ "$MUXWAY_BUNDLE_ID" =~ ^[A-Za-z0-9.-]+$ ]] || { echo "MUXWAY_BUNDLE_ID is not an identifier" >&2; exit 2; }
[[ "$APPLE_TEAM_ID" =~ ^[A-Z0-9]{10}$ ]] || { echo "APPLE_TEAM_ID is not a team" >&2; exit 2; }

umask 077
work="${RUNNER_TEMP:-${TMPDIR:-/tmp}}/muxway-testflight"
rm -rf "$work"
mkdir -p "$work"
keychain=""
cleanup() {
    if [ -n "$keychain" ]; then security delete-keychain "$keychain" >/dev/null 2>&1 || true; fi
    rm -rf "$work" Config/Local.xcconfig
}
trap cleanup EXIT

# What a log shows of a failure: its end, the owner's values replaced.
redact() {
    perl -pe 's/\Q$ENV{MUXWAY_BUNDLE_ID}\E/<identifier>/g; s/\Q$ENV{APPLE_TEAM_ID}\E/<team>/g; s/\Q$ENV{ASC_KEY_ID}\E/<key>/g; s/\Q$ENV{ASC_ISSUER_ID}\E/<issuer>/g'
}

# The API key: its PEM as given, or base64 of it.
key="$work/AuthKey.p8"
if printf '%s' "$ASC_KEY_P8" | grep -q 'BEGIN PRIVATE KEY'; then
    printf '%s\n' "$ASC_KEY_P8" > "$key"
else
    printf '%s' "$ASC_KEY_P8" | base64 --decode > "$key"
fi

# The owner's identifier and team, as Config/Base.xcconfig reads them; deleted at the end.
cat > Config/Local.xcconfig <<EOF
MUXWAY_BUNDLE_ID = $MUXWAY_BUNDLE_ID
DEVELOPMENT_TEAM = $APPLE_TEAM_ID
CODE_SIGN_STYLE = Automatic
CURRENT_PROJECT_VERSION = $BUILD_NUMBER
EOF

if [ -n "${SIGNING_CERT_P12:-}" ]; then
    keychain="$work/signing.keychain-db"
    pass=$(openssl rand -hex 24)
    security create-keychain -p "$pass" "$keychain"
    security set-keychain-settings -lut 3600 "$keychain"
    security unlock-keychain -p "$pass" "$keychain"
    printf '%s' "$SIGNING_CERT_P12" | base64 --decode > "$work/cert.p12"
    security import "$work/cert.p12" -k "$keychain" -P "${SIGNING_CERT_PASSWORD:-}" -T /usr/bin/codesign -T /usr/bin/security >/dev/null
    rm -f "$work/cert.p12"
    security set-key-partition-list -S apple-tool:,apple: -s -k "$pass" "$keychain" >/dev/null
    # shellcheck disable=SC2046
    security list-keychains -d user -s "$keychain" $(security list-keychains -d user | tr -d '"')
fi

scripts/xcodegen.sh

auth=(-allowProvisioningUpdates -authenticationKeyPath "$key" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")

echo "archiving build $BUILD_NUMBER"
if ! xcodebuild -project Muxway.xcodeproj -scheme Muxway -configuration Release -destination generic/platform=iOS \
        -archivePath "$work/Muxway.xcarchive" "${auth[@]}" archive > "$work/archive.log" 2>&1; then
    echo "the archive failed; its last lines:" >&2
    grep -E 'error:|warning: .*sign|BUILD FAILED|ARCHIVE FAILED' "$work/archive.log" | tail -30 | redact >&2 || true
    tail -15 "$work/archive.log" | redact >&2
    exit 1
fi

cat > "$work/ExportOptions.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key><string>app-store-connect</string>
    <key>destination</key><string>upload</string>
    <key>teamID</key><string>$APPLE_TEAM_ID</string>
    <key>signingStyle</key><string>automatic</string>
    <key>uploadSymbols</key><true/>
    <key>manageAppVersionAndBuildNumber</key><false/>
    <key>testFlightInternalTestingOnly</key><true/>
</dict>
</plist>
EOF

echo "uploading build $BUILD_NUMBER"
if ! xcodebuild -exportArchive -archivePath "$work/Muxway.xcarchive" -exportOptionsPlist "$work/ExportOptions.plist" \
        -exportPath "$work/export" "${auth[@]}" > "$work/export.log" 2>&1; then
    echo "the upload failed; its last lines:" >&2
    grep -E 'error|Error|EXPORT FAILED' "$work/export.log" | tail -30 | redact >&2 || true
    tail -15 "$work/export.log" | redact >&2
    exit 1
fi
version=$(sed -En 's/^MARKETING_VERSION = (.*)$/\1/p' Config/Base.xcconfig)
echo "uploaded: version $version, build $BUILD_NUMBER; App Store Connect processes it before TestFlight offers it"
