#!/bin/sh
# Run by Xcode (the "Bundle host library and runtime" phase of the Runner target), on every build, before Xcode signs the app.
# Makes what the app carries (scripts/mlstudio_pack.py: the runtime as a native executable, its source, uv and the host
# library) and copies it into the app: the host library into Frameworks, service/ runtime/ uv/ into Resources.
#
# The executable is made again only when the runtime's code or runtime/uv.lock changes; the runtime's source and the host
# library are brought up to date each time. ML_STUDIO_BUNDLE=0 leaves all of it out (a quick UI-only build).
set -eu

[ "${ML_STUDIO_BUNDLE:-1}" = "0" ] && exit 0

# Xcode gives scripts a short PATH: where cargo, uv and Homebrew's tools usually are.
export PATH="$HOME/.cargo/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"

root="$PROJECT_DIR/../.."
source="$PROJECT_DIR/../bundle"
contents="$TARGET_BUILD_DIR/$CONTENTS_FOLDER_PATH"

python3 "$root/scripts/mlstudio_pack.py" build --out "$source" --bridge

mkdir -p "$contents/Frameworks" "$contents/Resources"
ditto "$source/lib/libmlstudio_bridge.dylib" "$contents/Frameworks/libmlstudio_bridge.dylib"
# Replace, so that files a newer runtime dropped do not linger.
for part in service runtime uv; do
  rm -rf "$contents/Resources/$part"
  ditto "$source/$part" "$contents/Resources/$part"
done
