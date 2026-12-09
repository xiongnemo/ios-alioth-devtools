#!/bin/bash
# LocalSend-<version>.ipa: LocalSend (https://github.com/localsend/localsend, Apache-2.0: files between the devices on
# the same Wi-Fi) for iOS arm64, built from its source by the Flutter SDK on macOS with Xcode and signed ad hoc
# (codesign -s -), not by Apple: for the K40 port's iOS 16.5, which runs such applications. AirDrop cannot work there
# (no AWDL on its Qualcomm Wi-Fi), and LocalSend's releases have no IPA (on iOS it is App Store only).
# usage: bash localsend/build.sh SRC      SRC = a checkout of a LocalSend tag; `flutter` on PATH (the version SRC/.fvmrc
# names), rustup, and GNU sed (brew install gnu-sed). OUT=DIR (default build/localsend) gets LocalSend-<version>.ipa
# and LocalSend-LICENSE.txt.
#
# What differs from LocalSend's own iOS build (support/scripts/compile_ios.sh: `flutter build ipa`, signed by its team):
#  - the in-app purchases (the donation page's App Store products) are taken out with LocalSend's own
#    support/scripts/remove_proprietary_dependencies.sh, as its F-Droid build does: there is no App Store on the port;
#  - each bundle is signed with LocalSend's own entitlements (ios/Runner/Runner.entitlements,
#    ios/ShareExtension/ShareExtension.entitlements) without aps-environment (push: there is no Apple push service on
#    the port, and LocalSend sends none), plus what the port's installer gives an application that brings no signature:
#    application-identifier, team identifier and a keychain group under the made-up team HAKIOSSIDE (nothing checks the
#    team there). Kept: com.apple.developer.networking.multicast -- XNU drops the multicast and broadcast packets of an
#    app built with an iOS 14 or later SDK that lacks it (bsd/net/necp.c), and LocalSend finds devices by multicast --
#    and the app group group.org.localsend.localsendApp, which the share extension shares with the app. The port's
#    signers keep an application's own entitlements as they are, so these are what the app runs with.
#  - LocalSend's LICENSE goes into the app (LICENSE-LocalSend.txt) and beside the IPA.
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$1" && pwd)
OUT=${OUT:-$HERE/../build/localsend}
TEAM=HAKIOSSIDE
WORK=$(mktemp -d)
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)

# the Flutter SDK LocalSend asks for, and no other
want=$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["flutter"])' "$SRC/.fvmrc")
have=$(flutter --version --machine | python3 -c 'import json, sys; print(json.load(sys.stdin)["frameworkVersion"])')
echo "Flutter $have (LocalSend's .fvmrc: $want)"
[ "$have" = "$want" ] || { echo "localsend: Flutter $have is not the $want LocalSend asks for" >&2; exit 1; }

# the Rust toolchain LocalSend pins, with the iOS target (its rust-toolchain.toml lists only Android and macOS ones)
rust=$(sed -n 's/^channel = "\(.*\)"/\1/p' "$SRC/packages/localsend_isolates/rust-toolchain.toml")
rustup toolchain install "$rust" --profile minimal --target aarch64-apple-ios

cd "$SRC"
# (the script's `sed -i EXPR FILE` is GNU sed's)
PATH="$(brew --prefix gnu-sed)/libexec/gnubin:$PATH" sh support/scripts/remove_proprietary_dependencies.sh
if grep -n in_app_purchase app/pubspec.yaml; then
	echo "localsend: in_app_purchase is still in app/pubspec.yaml" >&2
	exit 1
fi

cd app
VERSION=$(sed -n 's/^version: \([0-9][0-9.]*\).*/\1/p' pubspec.yaml)
flutter pub get
flutter build ios --release --no-codesign

APP=build/ios/iphoneos/Runner.app
ID=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP/Info.plist")
cp "$SRC/LICENSE" "$APP/LICENSE-LocalSend.txt"
# ENTS BUNDLE-ID OUT: the bundle's own entitlements without push, with the port's application identifier
ents() {
	if [ -f "$1" ]; then cp "$1" "$3"; else printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?>' \
		'<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">' \
		'<plist version="1.0"><dict/></plist>' > "$3"; fi
	/usr/libexec/PlistBuddy -c 'Delete :aps-environment' "$3" 2> /dev/null || true
	/usr/libexec/PlistBuddy -c "Add :application-identifier string $TEAM.$2" \
		-c "Add :com.apple.developer.team-identifier string $TEAM" \
		-c 'Add :keychain-access-groups array' -c "Add :keychain-access-groups:0 string $TEAM.$ID" "$3"
}
# (ad hoc: every framework, then each extension with its entitlements, then the application around them)
for f in "$APP"/Frameworks/*.framework "$APP"/Frameworks/*.dylib; do
	[ -e "$f" ] || continue
	codesign --force --sign - --timestamp=none "$f"
done
for x in "$APP"/PlugIns/*.appex; do
	[ -d "$x" ] || continue
	name=$(basename "$x" .appex)
	ents "ios/$name/$name.entitlements" "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$x/Info.plist")" \
		"$WORK/$name.plist"
	codesign --force --sign - --timestamp=none --entitlements "$WORK/$name.plist" "$x"
	codesign -d --entitlements - --xml "$x" 2> /dev/null | plutil -p - || true
done
ents ios/Runner/Runner.entitlements "$ID" "$WORK/Runner.plist"
codesign --force --sign - --timestamp=none --entitlements "$WORK/Runner.plist" "$APP"
codesign -dv "$APP" 2>&1 | head -5
codesign -d --entitlements - --xml "$APP" 2> /dev/null | plutil -p - || true

IPA=LocalSend-$VERSION.ipa
rm -rf "$OUT/Payload" "$OUT/$IPA"
mkdir -p "$OUT/Payload"
cp -R "$APP" "$OUT/Payload/"
(cd "$OUT" && zip -qry "$IPA" Payload && rm -rf Payload)
cp "$SRC/LICENSE" "$OUT/LocalSend-LICENSE.txt"
rm -rf "$WORK"
ls -l "$OUT"
