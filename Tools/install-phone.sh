#!/bin/bash
# Build Sanjaya for the iPhone and install it. Run on the Mac that has Xcode and is paired with the phone.
#
#   bash Tools/install-phone.sh --new-profile   in Terminal at that Mac's own screen: also makes or renews the
#                                               provisioning profile. A free Apple account's lasts 7 days.
#   bash Tools/install-phone.sh                 anywhere, SSH included, while the profile is valid
#   bash Tools/install-phone.sh --build-only    the same without the phone
#
# ~/.config/sanjaya/build.env, not in git, sets PHONE (the phone's UDID) and TEAM (the Apple team id). KEYCHAIN_SECRET is
# optional: a 1Password reference to the password of a signing keychain.
set -euo pipefail
export PATH=/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin
source ~/.config/sanjaya/build.env
cd "$(dirname "$0")/.."
sign=()
if [ -n "${KEYCHAIN_SECRET:-}" ]; then
  OP_SERVICE_ACCOUNT_TOKEN="$(cat ~/.config/op/service-account-token)"
  export OP_SERVICE_ACCOUNT_TOKEN
  security unlock-keychain -p "$(op read --no-newline "$KEYCHAIN_SECRET")" ~/Library/Keychains/signing.keychain-db
  # The login keychain can hold the same certificate, and over SSH that one is locked.
  sign=("OTHER_CODE_SIGN_FLAGS=--keychain $HOME/Library/Keychains/signing.keychain-db")
fi
new=()
[ "${1:-}" = "--new-profile" ] && new=(-allowProvisioningUpdates -allowProvisioningDeviceRegistration)
to="id=$PHONE"
[ "${1:-}" = "--build-only" ] && to="generic/platform=iOS"
log=$(mktemp -t sanjaya-phone)
bash Tools/get-voice.sh
make gen
echo "Building…"
if ! xcodebuild -project Sanjaya.xcodeproj -scheme ClientiOS -configuration Debug -derivedDataPath build/phone -quiet \
  -destination "$to" ${sign[@]+"${sign[@]}"} ${new[@]+"${new[@]}"} \
  CODE_SIGN_STYLE=Automatic CODE_SIGN_IDENTITY="Apple Development" DEVELOPMENT_TEAM="$TEAM" build >"$log" 2>&1; then
  grep -E "error:" "$log" | sort -u | head -5
  echo "The build failed. All of it is in $log"
  exit 1
fi
if [ "${1:-}" = "--build-only" ]; then
  echo "Built."
  exit 0
fi
echo "Installing. Keep the phone unlocked…"
xcrun devicectl device install app --device "$PHONE" build/phone/Build/Products/Debug-iphoneos/Sanjaya.app >"$log" 2>&1 \
  || { tail -5 "$log"; exit 1; }
echo "Sanjaya is on the phone."
