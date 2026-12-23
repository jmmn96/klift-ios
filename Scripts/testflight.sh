#!/bin/zsh
# Makes an archive and uploads it to App Store Connect, for TestFlight. Needs Config/Local.xcconfig, and your Apple Account in
# Xcode > Settings > Accounts. The build number is the time, so every upload has a new one.
set -euo pipefail
cd ${0:h}/..
OUT=$(mktemp -d); BUILD=$(date -u +%Y%m%d.%H%M)
grep -q '^KLIFT_API_HOST = .*amazonaws' Config/Local.xcconfig || { echo "Config/Local.xcconfig has no live address"; exit 1 }
xcodebuild -project Klift.xcodeproj -scheme Klift -configuration Release -destination 'generic/platform=iOS' \
  -archivePath $OUT/Klift.xcarchive -allowProvisioningUpdates CURRENT_PROJECT_VERSION=$BUILD archive > $OUT/archive.log 2>&1 \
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
echo "Archive made, build $BUILD. Uploading…"
xcodebuild -exportArchive -archivePath $OUT/Klift.xcarchive -exportOptionsPlist $OUT/export.plist -exportPath $OUT/export \
  -allowProvisioningUpdates > $OUT/upload.log 2>&1 || { grep -iE "error" $OUT/upload.log | sort -u | head -12; echo "Log: $OUT/upload.log"; exit 1 }
echo "Uploaded build $BUILD. Apple needs a few minutes before it shows in TestFlight."
