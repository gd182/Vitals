#!/bin/bash
set -eu

cd "$(dirname "$0")/.."
check_dir=$(mktemp -d "${TMPDIR:-/tmp}/vitals-checks.XXXXXX")
machine_arch=$(uname -m)
cxx_flags=(-std=gnu++23 -mmacosx-version-min=14.6 -Werror=unguarded-availability)

for architecture in arm64 x86_64; do
    xcrun clang++ "${cxx_flags[@]}" -arch "$architecture" -O2 -Wall -Wextra -Werror \
        Tests/Cxx23Tests.cpp -o "$check_dir/cxx23-tests-$architecture"
done
"$check_dir/cxx23-tests-$machine_arch"

xcrun clang++ "${cxx_flags[@]}" -O2 -Wall -Wextra -Werror -I Vitals/Core \
    Tests/GPUReadingTests.cpp -o "$check_dir/gpu-reading-tests"
"$check_dir/gpu-reading-tests"

xcrun clang++ "${cxx_flags[@]}" -O2 -fobjc-arc -I Vitals/Core -I Vitals/Bridge \
    Tests/GPUStatsTests.mm Vitals/Bridge/SystemMonitor.mm \
    Vitals/Core/CPUStats.cpp Vitals/Core/MemoryStats.cpp \
    Vitals/Core/GPUStats.cpp Vitals/Core/ProcessStats.cpp Vitals/Core/ProcessNames.cpp \
    -framework Foundation -framework IOKit -framework CoreFoundation \
    -o "$check_dir/gpu-stats-tests"
"$check_dir/gpu-stats-tests"

xcrun swiftc -swift-version 5 -Onone -module-cache-path "$check_dir/swift-cache" \
    Tests/RAMDetailsLayoutTests.swift Vitals/Models/RAMDetailsLayout.swift \
    Vitals/Models/IndicatorStyle.swift -o "$check_dir/ram-details-layout-tests"
"$check_dir/ram-details-layout-tests"

xcrun swiftc -swift-version 5 -Onone -module-cache-path "$check_dir/swift-cache" \
    Tests/MetricHelpTests.swift Vitals/Models/MetricHelpTopic.swift \
    -o "$check_dir/metric-help-tests"
"$check_dir/metric-help-tests" Localizable.xcstrings

xcrun swiftc -swift-version 5 -Onone -module-cache-path "$check_dir/swift-cache" \
    Tests/PopoverResizeTests.swift Vitals/Utils/PopoverResizeAnimator.swift \
    -o "$check_dir/popover-resize-tests"
"$check_dir/popover-resize-tests"

xcrun swiftc -swift-version 5 -Onone -module-cache-path "$check_dir/swift-cache" \
    Tests/AppBuildInfoTests.swift Vitals/Models/AppBuildInfo.swift \
    -o "$check_dir/app-build-info-tests"
"$check_dir/app-build-info-tests"

xcrun clang++ "${cxx_flags[@]}" -O2 -fobjc-arc -I Vitals/Core -I Vitals/Bridge \
    Tests/MemoryDetailsTests.mm Vitals/Bridge/SystemMonitor.mm \
    Vitals/Core/CPUStats.cpp Vitals/Core/MemoryStats.cpp \
    Vitals/Core/GPUStats.cpp Vitals/Core/ProcessStats.cpp \
    Vitals/Core/ProcessNames.cpp \
    -framework Foundation -framework IOKit -framework CoreFoundation \
    -o "$check_dir/memory-details-tests"
"$check_dir/memory-details-tests"

xcrun clang++ "${cxx_flags[@]}" -O2 -Wall -Wextra -Werror -I Vitals/Core \
    Tests/MemoryUsageTests.cpp Vitals/Core/MemoryStats.cpp -o "$check_dir/memory-usage-tests"
"$check_dir/memory-usage-tests"

xcrun clang++ "${cxx_flags[@]}" -O2 -Wall -Wextra -Werror -I Vitals/Core \
    Tests/ProcessNamesTests.cpp Vitals/Core/ProcessNames.cpp \
    -o "$check_dir/process-name-tests"
"$check_dir/process-name-tests"

xcrun clang++ "${cxx_flags[@]}" -O2 -I Vitals/Core Tests/CoreMetricsTests.cpp \
    Vitals/Core/CPUStats.cpp Vitals/Core/MemoryStats.cpp \
    Vitals/Core/GPUStats.cpp Vitals/Core/ProcessStats.cpp \
    Vitals/Core/ProcessNames.cpp \
    -framework IOKit -framework CoreFoundation -o "$check_dir/vitals-core-metrics-tests"
"$check_dir/vitals-core-metrics-tests"

xcrun swiftc -swift-version 5 -Onone -module-cache-path "$check_dir/swift-cache" \
    Vitals/Models/PreferenceKeys.swift \
    Tests/ProcessAccessTests.swift Vitals/Models/ProcessAccessController.swift \
    Vitals/Models/ProcessUsage.swift -o "$check_dir/process-access-tests"
"$check_dir/process-access-tests"

xcrun clang++ "${cxx_flags[@]}" -O2 -fobjc-arc -I Vitals/Core \
    Tests/ProcessHelperTests.mm Vitals/Core/ProcessStats.cpp Vitals/Core/ProcessNames.cpp \
    -framework Foundation -framework Security -o "$check_dir/process-helper-tests"
"$check_dir/process-helper-tests"

xcrun clang++ "${cxx_flags[@]}" -O2 -fobjc-arc -I Vitals/Core \
    Tests/ProcessAccessPeerTests.mm Vitals/Core/ProcessStats.cpp Vitals/Core/ProcessNames.cpp \
    -framework Foundation -framework Security -o "$check_dir/process-peer-tests"
"$check_dir/process-peer-tests"

xcrun swiftc -swift-version 5 -Onone -module-cache-path "$check_dir/swift-cache" \
    Vitals/Models/PreferenceKeys.swift \
    Tests/ProcessAuthorizationTests.swift Vitals/Models/ProcessAccessController.swift \
    Vitals/Models/ProcessUsage.swift -o "$check_dir/process-authorization-tests"
"$check_dir/process-authorization-tests"

ane_objects=()
for name in Monitor JSON Bridge; do
    xcrun clang++ "${cxx_flags[@]}" -O2 -I Vitals/Core/ANEMonitorCore/include \
        -c "Vitals/Core/ANEMonitorCore/src/$name.cpp" -o "$check_dir/ane-$name.o"
    ane_objects+=("$check_dir/ane-$name.o")
done

xcrun swiftc -swift-version 5 -Onone -module-cache-path "$check_dir/swift-cache" \
    -I Vitals/Core/ANEMonitorCore/include \
    Vitals/Models/PreferenceKeys.swift \
    Tests/MonitoringTests.swift Vitals/Models/MonitoringPreferences.swift \
    Vitals/Models/MenuBarModule.swift \
    Vitals/Services/ANE/*.swift Vitals/Models/ANEHistory.swift Vitals/ViewModels/ANEPanelModel.swift \
    Vitals/Models/ProcessUsage.swift Vitals/Models/UsageColorScale.swift Vitals/Utils/CircularBuffer.swift \
    Vitals/Utils/HistoryData.swift Vitals/ViewModels/SystemViewModel.swift \
    Vitals/Services/MonitorWorker.swift Vitals/Models/ProcessAccessController.swift \
    Vitals/Models/ProcessListState.swift \
    "${ane_objects[@]}" -Xlinker -lc++ -framework IOKit -framework CoreFoundation \
    -o "$check_dir/monitoring-tests"
"$check_dir/monitoring-tests"

xcrun swiftc -swift-version 5 -Onone -module-cache-path "$check_dir/swift-cache" \
    Tests/SensorCompatibilityTests.swift Vitals/Core/SensorReader.swift Vitals/Core/SMCReader.swift \
    -o "$check_dir/sensor-tests"
"$check_dir/sensor-tests"

xcrun swiftc -swift-version 5 -Onone -module-cache-path "$check_dir/swift-cache" \
    Vitals/Models/PreferenceKeys.swift \
    Tests/ChartColorTests.swift Vitals/Models/UsageColorScale.swift Vitals/Models/UsagePalette.swift \
    Vitals/Models/UsageColorMode.swift Vitals/Models/UsageColorPreferences.swift Vitals/Models/IndicatorMetric.swift \
    Vitals/Utils/CircularBuffer.swift Vitals/Utils/HistoryData.swift \
    Vitals/Views/Components/GradientLineView.swift Vitals/Views/Components/CircularIndicator.swift \
    -o "$check_dir/color-tests"
"$check_dir/color-tests"

xcrun swiftc -swift-version 5 -Onone -module-cache-path "$check_dir/swift-cache" \
    Vitals/Models/PreferenceKeys.swift \
    Vitals/Models/MenuBarModule.swift \
    Tests/SettingsPreferencesTests.swift Vitals/Models/MenuBarPreferences.swift Vitals/Models/DashboardConfig.swift \
    Vitals/Models/IndicatorStyle.swift Vitals/Models/ProcessListLayout.swift \
    Vitals/Models/UsageColorMode.swift Vitals/Models/UsageColorPreferences.swift Vitals/Models/IndicatorMetric.swift \
    -o "$check_dir/settings-tests"
"$check_dir/settings-tests"

xcrun swiftc -swift-version 5 -Onone -module-cache-path "$check_dir/swift-cache" \
    Vitals/Models/PreferenceKeys.swift \
    Tests/AppearanceControlsTests.swift Vitals/Models/UsageColorMode.swift \
    Vitals/Models/UsageColorPreferences.swift Vitals/Models/IndicatorMetric.swift \
    Vitals/Views/Components/AnchoredColorPicker.swift -o "$check_dir/appearance-controls-tests"
"$check_dir/appearance-controls-tests"

xcrun swiftc -swift-version 5 -Onone -module-cache-path "$check_dir/swift-cache" \
    Tests/LoginItemTests.swift Vitals/Models/LoginItemSettings.swift \
    -o "$check_dir/login-tests"
"$check_dir/login-tests"

xcrun swiftc -swift-version 5 -Onone \
    -module-cache-path "$check_dir/swift-cache" \
    Tests/UpdateCheckerTests.swift \
    Vitals/Models/GitHubRelease.swift \
    Vitals/Models/AppVersion.swift \
    Vitals/Services/GitHubReleaseService.swift \
    Vitals/Services/UpdateSelector.swift \
    Vitals/ViewModels/UpdateChecker.swift \
    -o "$check_dir/update-tests"
"$check_dir/update-tests"

xcodebuild -quiet -project Vitals.xcodeproj -scheme Vitals -testPlan Vitals \
    -configuration Debug -destination "platform=macOS,arch=$machine_arch" \
    -derivedDataPath "$check_dir/native-tests" \
    -only-testing:VitalsTests SWIFT_EMIT_LOC_STRINGS=NO CODE_SIGNING_ALLOWED=NO test

if [[ "${1:-}" == "--ui" ]]; then
    xcodebuild -quiet -project Vitals.xcodeproj -scheme Vitals -configuration Release \
        -destination "platform=macOS,arch=$machine_arch" \
        -derivedDataPath "$check_dir/build" SWIFT_EMIT_LOC_STRINGS=NO CODE_SIGNING_ALLOWED=NO build
    cp -R "$check_dir/build/Build/Products/Release/Vitals.app" "$check_dir/Smoke.app"
    /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier org.vitals.Smoke.$RANDOM" "$check_dir/Smoke.app/Contents/Info.plist"
    swift_sources=()
    while IFS= read -r source; do
        swift_sources+=("$source")
    done < <(find Vitals -type f -name '*.swift' ! -name 'VitalsApp.swift')
    object_dir="$check_dir/build/Build/Intermediates.noindex/Vitals.build/Release/Vitals.build/Objects-normal/$machine_arch"
    native_objects=()
    for name in SystemMonitor CPUStats MemoryStats GPUStats ProcessStats ProcessNames Monitor JSON Bridge; do
        native_objects+=("$object_dir/$name.o")
    done
    package_products="$check_dir/build/Build/Products/Release"
    package_objects=()
    for name in MarkdownUI NetworkImage cmark-gfm cmark-gfm-extensions; do
        package_objects+=("$package_products/$name.o")
    done
    xcrun swiftc -swift-version 5 -Onone -target "$machine_arch-apple-macos14.6" \
        -default-isolation MainActor -module-cache-path "$check_dir/swift-cache" \
        -I "$package_products" -I Vitals/Core/ANEMonitorCore/include \
        -import-objc-header Vitals/Bridge/SystemMonitor.h \
        Tests/PopoverSmokeTests.swift "${swift_sources[@]}" "${native_objects[@]}" "${package_objects[@]}" \
        -Xlinker -lc++ -framework IOKit -framework CoreFoundation \
        -o "$check_dir/Smoke.app/Contents/MacOS/Vitals"
    "$check_dir/Smoke.app/Contents/MacOS/Vitals" -updateInterval 0.5 -backgroundUpdateInterval 3 -hasCompletedSetup NO -menuBarCPU YES -menuBarRAM YES -menuBarGPU YES
fi

bash Tests/run-ane-checks.sh

echo "Checks completed. Build artifacts: $check_dir"
