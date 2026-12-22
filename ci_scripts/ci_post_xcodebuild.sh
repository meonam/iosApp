#!/bin/sh
set -e

# Xcode Cloud post-archive hook: embed APNs notification & ringtone .caf audio into .app bundle
# Mirrors Step 5 of .github/workflows/ios-build.yml
if [ "$CI_XCODEBUILD_ACTION" = "archive" ] && [ -n "$CI_ARCHIVE_PATH" ]; then
  APP_BUNDLE=$(find "$CI_ARCHIVE_PATH/Products/Applications" -maxdepth 1 -name "*.app" | head -n 1)
  REPO_ROOT="${CI_PRIMARY_REPOSITORY_PATH:-$(pwd)}"
  AUDIO_DIR="$REPO_ROOT/iosApp/Audio"
  [ -d "$REPO_ROOT/iosApp/iosApp/Audio" ] && AUDIO_DIR="$REPO_ROOT/iosApp/iosApp/Audio"

  if [ -n "$APP_BUNDLE" ] && [ -d "$AUDIO_DIR" ]; then
    echo "[XcodeCloud] Embedding APNs .caf audio from $AUDIO_DIR into $APP_BUNDLE"
    for mp3file in "$AUDIO_DIR"/voice_*.mp3; do
      [ -f "$mp3file" ] || continue
      base=$(basename "$mp3file" .mp3)
      afconvert -f caff -d ima4 -c 1 "$mp3file" "$APP_BUNDLE/${base}.caf" || true
    done
    if [ -f "$AUDIO_DIR/phone_ring.wav" ]; then
      afconvert -f caff -d ima4 -c 1 "$AUDIO_DIR/phone_ring.wav" "$APP_BUNDLE/phone_ring.caf" || cp "$AUDIO_DIR/phone_ring.wav" "$APP_BUNDLE/phone_ring.wav"
      if [ -f "$APP_BUNDLE/phone_ring.caf" ] && [ -f "$APP_BUNDLE/Audio/phone_ring.wav" ]; then
        rm -f "$APP_BUNDLE/Audio/phone_ring.wav"
      fi
    fi
    ls -lh "$APP_BUNDLE"/*.caf || true
  fi
fi
