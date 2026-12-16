#!/bin/sh
# Run by Xcode (the "Bundle binder and runtime" phase of the Runner target).
# Copies desktop/bundle/ into a release app, before Xcode signs it.
#
# Debug and profile builds are left alone: the app prefers a bundled binder to
# the one in the repository, which would hide changes made during development.
set -eu

[ "$CONFIGURATION" = "Release" ] || exit 0

source="$PROJECT_DIR/../bundle"
contents="$TARGET_BUILD_DIR/$CONTENTS_FOLDER_PATH"

if [ ! -x "$source/mlstudio-binder" ] || [ ! -f "$source/runtime/services.toml" ]; then
  echo "error: desktop/bundle is missing the binder or the runtime (python scripts/dev.py package)"
  exit 1
fi

mkdir -p "$contents/Helpers"
ditto "$source/mlstudio-binder" "$contents/Helpers/mlstudio-binder"
# Replace, so that files a newer runtime dropped do not linger.
rm -rf "$contents/Resources/runtime"
ditto "$source/runtime" "$contents/Resources/runtime"
