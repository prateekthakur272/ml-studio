#!/bin/sh
# Run by Xcode (the "Bundle host library and runtime" phase of the Runner target).
# Copies the host library and the runtime from bundle/ into a release app, before Xcode signs it.
#
# Debug and profile builds are left alone: the app prefers a bundled library to the one in the repository, which
# would hide changes made during development.
set -eu

[ "$CONFIGURATION" = "Release" ] || exit 0

source="$PROJECT_DIR/../bundle"
contents="$TARGET_BUILD_DIR/$CONTENTS_FOLDER_PATH"

if [ ! -f "$source/libmlstudio_bridge.dylib" ] || [ ! -f "$source/runtime/run_service.py" ]; then
  echo "error: bundle/ is missing libmlstudio_bridge.dylib or the runtime"
  exit 1
fi

mkdir -p "$contents/Frameworks"
ditto "$source/libmlstudio_bridge.dylib" "$contents/Frameworks/libmlstudio_bridge.dylib"
# Replace, so that files a newer runtime dropped do not linger.
rm -rf "$contents/Resources/runtime"
ditto "$source/runtime" "$contents/Resources/runtime"
