#!/bin/zsh
# Makes an archive and uploads it to App Store Connect, for TestFlight. Needs Config/Local.xcconfig, and an App Store Connect API key
# (README.md: TestFlight) or your Apple Account in Xcode > Settings > Accounts. The build number is the time, so every upload has a new one.
set -euo pipefail
cd ${0:h}/..
OUT=$(mktemp -d); BUILD=$(date -u +%Y%m%d.%H%M)
grep -q '^KLIFT_API_HOST = .*amazonaws' Config/Local.xcconfig || { echo "Config/Local.xcconfig has no live address"; exit 1 }
# The key is outside the repo. An account that is signed in to Xcode can sign out; a key doesn't
AUTH=(); KEYS=~/.appstoreconnect
if [ -f $KEYS/klift.env ]; then
  value() { sed -n "s/^$1=//p" $KEYS/klift.env | tr -d ' "' }
  ID=$(value KEY_ID); ISSUER=$(value ISSUER_ID); KEY=$KEYS/private_keys/AuthKey_$ID.p8
  [ -n "$ID" ] && [ -n "$ISSUER" ] && [ -f $KEY ] || { echo "~/.appstoreconnect needs KEY_ID and ISSUER_ID in klift.env, and private_keys/AuthKey_<KEY_ID>.p8"; exit 1 }
  [ "$(stat -f %Lp $KEY)" = 600 ] || { echo "Others can read the key: chmod 600 $KEY"; exit 1 }
  AUTH=(-authenticationKeyPath $KEY -authenticationKeyID $ID -authenticationKeyIssuerID $ISSUER)
fi
xcodebuild -project Klift.xcodeproj -scheme Klift -configuration Release -destination 'generic/platform=iOS' \
  -archivePath $OUT/Klift.xcarchive -allowProvisioningUpdates $AUTH CURRENT_PROJECT_VERSION=$BUILD archive > $OUT/archive.log 2>&1 \
  || { grep -E "error:" $OUT/archive.log | sort -u; echo "Log: $OUT/archive.log"; exit 1 }
cat > $OUT/export.plist <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
P
echo "Archive made, build $BUILD. Uploading with ${${AUTH:+the API key}:-the Apple Account in Xcode}…"
xcodebuild -exportArchive -archivePath $OUT/Klift.xcarchive -exportOptionsPlist $OUT/export.plist -exportPath $OUT/export \
  -allowProvisioningUpdates $AUTH > $OUT/upload.log 2>&1 || { grep -iE "error" $OUT/upload.log | sort -u | head -12; echo "Log: $OUT/upload.log"; exit 1 }
echo "Uploaded build $BUILD. Apple needs a few minutes before it shows in TestFlight."
