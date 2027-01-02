#!/bin/sh
# Builds the iPhone/iPad app on a Mac with Xcode.
# Without IOS_TEAM_ID the .ipa is unsigned and must be signed before an iPhone accepts it.
# IOS_TEAM_ID=ABCDE12345 ./build-ios.sh signs it with that Apple developer team.
# The team 0000000000 in export_presets.cfg is a placeholder, Godot refuses to export without one.
# IOS_EXPORT_METHOD: release-testing (default, registered devices), debugging, or app-store-connect.
set -eu
cd "$(dirname "$0")"
GODOT="${GODOT:-tools/godot/Godot.app/Contents/MacOS/Godot}"
TEAM="${IOS_TEAM_ID:-}"
METHOD="${IOS_EXPORT_METHOD:-release-testing}"
WORK=build/ios
ARCHIVE="$WORK/riot-rumble.xcarchive"

rm -rf "$WORK"
mkdir -p "$WORK"
"$GODOT" --headless --path game --export-release iOS "../$WORK/riot-rumble.xcodeproj"
[ -d "$WORK/riot-rumble.xcodeproj" ] || { echo "iOS export failed"; exit 1; }

archive() {
	xcodebuild -quiet -project "$WORK/riot-rumble.xcodeproj" -scheme riot-rumble -configuration Release \
		-destination "generic/platform=iOS" -archivePath "$ARCHIVE" "$@" archive
}

if [ -z "$TEAM" ]; then
	OUT=build/riot-rumble-unsigned.ipa
	archive CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=
	mkdir "$WORK/Payload"
	cp -R "$ARCHIVE/Products/Applications/"*.app "$WORK/Payload/"
	rm -f "$OUT"
	(cd "$WORK" && zip -qry "../../$OUT" Payload)
else
	OUT=build/riot-rumble.ipa
	archive -allowProvisioningUpdates DEVELOPMENT_TEAM="$TEAM" CODE_SIGN_STYLE=Automatic CODE_SIGN_IDENTITY="Apple Development" PROVISIONING_PROFILE_SPECIFIER=
	plutil -create xml1 "$WORK/options.plist"
	plutil -insert method -string "$METHOD" "$WORK/options.plist"
	plutil -insert teamID -string "$TEAM" "$WORK/options.plist"
	plutil -insert destination -string export "$WORK/options.plist"
	xcodebuild -exportArchive -archivePath "$ARCHIVE" -exportPath "$WORK/signed" \
		-exportOptionsPlist "$WORK/options.plist" -allowProvisioningUpdates
	cp "$WORK/signed/"*.ipa "$OUT"
fi
echo "Created $OUT"
