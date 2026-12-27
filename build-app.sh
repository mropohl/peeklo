#!/usr/bin/env bash
set -euo pipefail
cd -- "$(dirname -- "$0")"

if [[ "$(uname -s)" != Darwin ]]; then
  printf '%s\n' 'Build Peeklo on macOS 26 or later with Xcode 26 or newer.' >&2
  exit 1
fi

sign_identity="${PEEKLO_SIGN_IDENTITY:-}"
notary_profile="${PEEKLO_NOTARY_PROFILE:-}"
if [[ -n "$notary_profile" && -z "$sign_identity" ]]; then
  printf '%s\n' 'Set PEEKLO_SIGN_IDENTITY to your Developer ID Application signing identity for notarization.' >&2
  exit 1
fi

oauth_config="${PEEKLO_GMAIL_OAUTH_CLIENT:-}"
if [[ -n "$oauth_config" ]]; then
  if [[ ! -f "$oauth_config" ]] ||
     [[ "$(/usr/bin/plutil -extract installed.client_id raw -o - -- "$oauth_config" 2>/dev/null)" != *.apps.googleusercontent.com ]] ||
     [[ -z "$(/usr/bin/plutil -extract installed.client_secret raw -o - -- "$oauth_config" 2>/dev/null)" ]]; then
    printf '%s\n' 'Use a valid Google Desktop app OAuth JSON for PEEKLO_GMAIL_OAUTH_CLIENT.' >&2
    exit 1
  fi
fi

swift build --configuration release
binary_dir="$(swift build --configuration release --show-bin-path)"
mkdir -p dist
staging="$(mktemp -d "$PWD/dist/.build.XXXXXX")"
trap 'rm -rf -- "$staging"' EXIT
bundle="$staging/Peeklo.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources/Wallpapers"
install -m 755 "$binary_dir/Peeklo" "$bundle/Contents/MacOS/Peeklo"
install -m 644 LICENSE "$bundle/Contents/Resources/LICENSE"
install -m 644 Info.plist "$bundle/Contents/Info.plist"
mkdir -p "$bundle/Contents/Resources/Branding"
install -m 644 Branding/*.png "$bundle/Contents/Resources/Branding/"
install -m 644 PeekloAvatar.png "$bundle/Contents/Resources/PeekloAvatar.png"
install -m 644 Wallpapers/*.jpg "$bundle/Contents/Resources/Wallpapers/"
if [[ -f AppIcon.icns ]]; then
  install -m 644 AppIcon.icns "$bundle/Contents/Resources/AppIcon.icns"
  /usr/libexec/PlistBuddy -c 'Add :CFBundleIconFile string AppIcon' "$bundle/Contents/Info.plist"
fi
if [[ -n "$oauth_config" ]]; then
  install -m 644 "$oauth_config" "$bundle/Contents/Resources/GmailDesktopOAuth.json"
fi
if [[ -n "$sign_identity" ]]; then
  codesign --force --timestamp --options runtime --sign "$sign_identity" "$bundle"
else
  codesign --force --sign - "$bundle"
fi
codesign --verify --strict "$bundle"

release_zip=""
if [[ -n "$notary_profile" ]]; then
  version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$bundle/Contents/Info.plist")"
  case "$(/usr/bin/lipo -archs "$bundle/Contents/MacOS/Peeklo")" in
    arm64) platform="Apple-silicon" ;;
    x86_64) platform="Intel" ;;
    "arm64 x86_64"|"x86_64 arm64") platform="Universal" ;;
    *)
      printf '%s\n' 'Could not determine the release architecture.' >&2
      exit 1 ;;
  esac
  release_zip="$PWD/dist/Peeklo-$version-macOS-$platform.zip"
  if [[ -e "$release_zip" ]]; then
    printf 'Release already exists at %s. Bump the version before packaging another release.\n' "$release_zip" >&2
    exit 1
  fi

  /usr/bin/ditto -c -k --sequesterRsrc --keepParent "$bundle" "$staging/notary-upload.zip"
  xcrun notarytool submit "$staging/notary-upload.zip" --keychain-profile "$notary_profile" --wait --output-format json |
    tee "$staging/notary-result.json"
  if [[ "$(/usr/bin/plutil -extract status raw -o - "$staging/notary-result.json")" != Accepted ]]; then
    printf '%s\n' 'Apple did not accept the build. Use the submission ID above with xcrun notarytool log.' >&2
    exit 1
  fi
  xcrun stapler staple "$bundle"
  xcrun stapler validate "$bundle"
  /usr/bin/syspolicy_check distribution "$bundle"
  /usr/bin/ditto -c -k --sequesterRsrc --keepParent "$bundle" "$staging/release.zip"
fi

if [[ -d dist/Peeklo.app ]]; then
  rm -rf -- dist/Peeklo.app
fi
mv -- "$bundle" dist/Peeklo.app
printf 'Built %s\n' "$PWD/dist/Peeklo.app"
if [[ -n "$release_zip" ]]; then
  mv -- "$staging/release.zip" "$release_zip"
  printf 'Notarized download %s\n' "$release_zip"
  shasum -a 256 "$release_zip"
fi
