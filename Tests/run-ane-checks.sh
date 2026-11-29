#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
ane_checks=$(mktemp -d "${TMPDIR:-/tmp}/vitals-ane-checks.XXXXXX")
ane_core=Vitals/Core/ANEMonitorCore
objects=()
for name in Monitor JSON Bridge; do
    object="$ane_checks/$name.o"
    xcrun clang++ -std=gnu++23 -mmacosx-version-min=14.6 -O2 -Wall -Wextra -Werror \
        -I "$ane_core/include" -c "$ane_core/src/$name.cpp" -o "$object"
    objects+=("$object")
done
xcrun clang++ -std=gnu++23 -mmacosx-version-min=14.6 -O2 -I "$ane_core/include" \
    Tests/ANECoreTests.cpp "${objects[@]}" -framework IOKit -framework CoreFoundation \
    -o "$ane_checks/core-tests"
"$ane_checks/core-tests"
xcrun swiftc -swift-version 6 -strict-concurrency=complete -target "$(uname -m)-apple-macos14.6" \
    -module-cache-path "$ane_checks/swift-cache" -I "$ane_core/include" \
    Vitals/Models/PreferenceKeys.swift \
    Tests/ANETabTests.swift Vitals/Services/ANE/*.swift Vitals/Models/ANEHistory.swift \
    Vitals/ViewModels/ANEPanelModel.swift "${objects[@]}" \
    -Xlinker -lc++ -framework IOKit -framework CoreFoundation -o "$ane_checks/swift-tests"
"$ane_checks/swift-tests" Tests/Fixtures/ANEPower.json
if strings "$ane_checks/Monitor.o" | /usr/bin/grep -E 'libIOReport|IOReportCreateSubscription|powermetrics' > /dev/null; then
    echo "Unexpected acquisition dependency in minimal ANE reader" >&2
    exit 1
fi
echo "ANE checks completed: $ane_checks"
