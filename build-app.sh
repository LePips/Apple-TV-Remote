#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

app="$PWD/TV Remote.app"
binary=.build/release/TVRemote
case "$*" in
    "") swift build -c release ;;
    --skip-build) ;;
    --archive)
        options=(-c release --scratch-path .build/universal --arch arm64 --arch x86_64)
        swift build "${options[@]}"
        bin_dir=$(swift build "${options[@]}" --show-bin-path)
        binary="$bin_dir/TVRemote"
        lipo "$binary" -verify_arch arm64
        lipo "$binary" -verify_arch x86_64

        # Keep files from an existing local app out of the release.
        staging=$(mktemp -d "$PWD/.build/universal/package.XXXXXX")
        trap 'rm -rf "$staging"' EXIT
        app="$staging/TV Remote.app"
        ;;
    *) echo "Usage: $0 [--skip-build | --archive]" >&2; exit 2 ;;
esac

if [[ ! -x "$binary" ]]; then
    echo "Missing $binary. Run ./build-app.sh to build it." >&2
    exit 1
fi

contents="$app/Contents"
mkdir -p "$contents/MacOS" "$contents/Resources"
install -m 755 "$binary" "$contents/MacOS/TVRemote"
install -m 644 Packaging/Remote.icns LICENSE Packaging/idb-license.txt "$contents/Resources/"
install -m 644 Packaging/Info.plist "$contents/"
minimum=$(otool -l "$binary" | awk '$1 == "minos" && !seen++ {print $2}')
if [[ -n "$minimum" ]]; then
    plutil -insert LSMinimumSystemVersion -string "$minimum" "$contents/Info.plist"
fi
codesign --force --sign - "$app"
codesign --verify --strict --all-architectures "$app"

if [[ "$*" == --archive ]]; then
    version=$(plutil -extract CFBundleShortVersionString raw -o - "$contents/Info.plist")
    archive="TVRemote-$version-macOS-universal.zip"
    mkdir -p dist
    ditto -c -k --norsrc --keepParent "$app" "dist/$archive"
    (cd dist && shasum -a 256 "$archive" > "$archive.sha256")
    printf '%s\n' "dist/$archive" "dist/$archive.sha256"
else
    echo "$app"
fi
