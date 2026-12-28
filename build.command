#!/bin/zsh
set -eu
cd "${0:A:h}"
app="${1:-$PWD/dist/SleepBar.app}"
flags=()
if [[ "${2:-}" == "--test" ]]; then
    flags+=(-D SELF_TEST Tests.swift)
fi
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Info.plist "$app/Contents/"
appID="$(plutil -extract CFBundleIdentifier raw Info.plist)"
if [[ "${2:-}" == "--test" ]]; then
    plutil -replace CFBundleIdentifier -string "$appID.UITest" "$app/Contents/Info.plist"
fi
cp -R Resources/* "$app/Contents/Resources/"
work=$(mktemp -d)
trap 'rm -f "$work"/*(N); rmdir "$work"' EXIT
targets=("$(uname -m)")
if [[ "${UNIVERSAL:-0}" == 1 ]]; then targets=(arm64 x86_64); fi
build_binary() {
    local name="$1"
    shift
    local arch
    local -a parts
    parts=()
    for arch in "${targets[@]}"; do
        xcrun swiftc -swift-version 6 -O -target "$arch-apple-macosx13.0" -module-name "$name" \
            "$@" -o "$work/$name-$arch"
        parts+=("$work/$name-$arch")
    done
    lipo -create "${parts[@]}" -output "$app/Contents/MacOS/$name"
}
build_binary SleepBarTimers -parse-as-library -D POWER_HELPER TimerHelper.swift TimerService.swift Power.swift
helper="$app/Contents/MacOS/SleepBarTimers"
codesign --force --options runtime --identifier "$appID.Timers" --sign - "$helper"
digest="$(shasum -a 256 "$helper" | cut -d ' ' -f 1)"
echo "let helperDigest = \"$digest\"" > "$work/HelperDigest.swift"
build_binary SleepBar "$work/HelperDigest.swift" HelperAccess.swift TimerService.swift \
    Localization.swift Blockers.swift BlockerPanel.swift Power.swift Model.swift Panel.swift Surface.swift main.swift "${flags[@]}"
plutil -lint "$app/Contents/Info.plist"
codesign --force --options runtime --sign - "$app"
codesign --verify --strict --deep --all-architectures "$app"
echo "已生成 $app"
