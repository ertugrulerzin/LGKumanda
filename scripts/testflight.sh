#!/bin/sh
# Archives the iPhone app and uploads it to App Store Connect (TestFlight; also submittable for review).
#
# Needs: the App Store Connect API key in ~/.apple/PBY9P5GVFB (key-id, issuer, AuthKey_*.p8),
# the signing keychain there (ios-signing.keychain-db + ios-keychain-pass) and the
# "LG Kumanda App Store Multicast" provisioning profile. Bump CURRENT_PROJECT_VERSION first.
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
K="$HOME/.apple/PBY9P5GVFB"
KID="$(cat "$K/key-id")"
ISS="$(cat "$K/issuer")"
VERSION="$(sed -n "s/ *MARKETING_VERSION: '\(.*\)'/\1/p" project.yml)"
BUILD="$(sed -n "s/ *CURRENT_PROJECT_VERSION: '\(.*\)'/\1/p" project.yml)"
OUT="build/TestFlight"
ARCHIVE="$OUT/LGKumanda-$VERSION-$BUILD.xcarchive"
mkdir -p "$OUT"

security unlock-keychain -p "$(cat "$K/ios-keychain-pass")" "$K/ios-signing.keychain-db"

sed -e 's#<string>export</string>#<string>upload</string>#' \
    -e 's#LG Kumanda App Store<#LG Kumanda App Store Multicast<#' \
    Configuration/ExportOptions.plist > "$OUT/export-upload.plist"

xcodegen generate -q
xcodebuild -project LGKumanda.xcodeproj -scheme LGKumanda -configuration Release -destination 'generic/platform=iOS' \
  -archivePath "$ARCHIVE" -derivedDataPath build/dd archive -allowProvisioningUpdates \
  -authenticationKeyPath "$K/AuthKey_$KID.p8" -authenticationKeyID "$KID" -authenticationKeyIssuerID "$ISS"
xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$OUT/upload-$BUILD" \
  -exportOptionsPlist "$OUT/export-upload.plist" \
  -authenticationKeyPath "$K/AuthKey_$KID.p8" -authenticationKeyID "$KID" -authenticationKeyIssuerID "$ISS"
echo "LG Kumanda $VERSION ($BUILD) uploaded."
