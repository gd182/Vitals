import SwiftUI

struct AppearanceSettingsView: View {
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("panelWidth") private var panelWidth: Double = 360
    @State private var chart = "chart_CPU"
    @AppStorage("panelCompact") private var compact = true
    @AppStorage("panelSectionTitles") private var sectionTitles = true
    @AppStorage("chartFill") private var chartFill = true
    @AppStorage("ramShowSwap") private var showSwap = true
    @AppStorage("ramShowMemoryBreakdown") private var showMemoryBreakdown = true
    @AppStorage("ramShowMemoryPressure") private var showMemoryPressure = true
    @AppStorage("ramRepeatIndicatorValues") private var repeatIndicatorValues = true
    @AppStorage("ramIndicatorStyle")
        private var ramIndicatorStyle: IndicatorStyle = .ring
    @AppStorage("cpuIndicatorStyle") private var cpuIndicatorStyle: IndicatorStyle = .ring
    @AppStorage("gpuIndicatorStyle") private var gpuIndicatorStyle: IndicatorStyle = .ring
    @AppStorage("cpuProcessVisibleRows") private var cpuProcessRows = ProcessListLayout.defaultVisibleRows
    @AppStorage("ramProcessVisibleRows") private var ramProcessRows = ProcessListLayout.defaultVisibleRows

    private var palette = UsagePalette()

    @State private var tab = 0

    init(initialTab: Int = 0) {
        _tab = State(initialValue: initialTab)
    }

    var body: some View {
        Form {
            Picker("settings_tab_appearance", selection: $tab) {
                Text("panel_layout").tag(0)
                Text("appearance_colors").tag(1)
                Text("appearance_charts").tag(2)
            }
            .pickerStyle(.segmented)
            if tab == 0 {
                Picker("settings_theme", selection: $appearance) {
                    Text("settings_theme_system").tag("system")
                    Text("settings_theme_light").tag("light")
                    Text("settings_theme_dark").tag("dark")
                }
                .pickerStyle(.segmented)
                Picker("panel_size", selection: $panelWidth) {
                    Text("panel_size_standard").tag(360.0)
                    Text("panel_size_wide").tag(420.0)
                }
                .pickerStyle(.segmented)
                Picker("panel_density", selection: $compact) {
                    Text("panel_compact").tag(true)
                    Text("panel_spacious").tag(false)
                }
                .pickerStyle(.segmented)
                Toggle("panel_section_titles", isOn: $sectionTitles)
                Toggle("chart_fill", isOn: $chartFill)
                Section("CPU") {
                    IndicatorStylePicker(style: $cpuIndicatorStyle)
                    processRowsStepper($cpuProcessRows)
                    Button {
                        cpuIndicatorStyle = .ring
                        cpuProcessRows = ProcessListLayout.defaultVisibleRows
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                    }
                    .help("panel_reset")
                }
                Section("RAM") {
                    processRowsStepper($ramProcessRows)
                    IndicatorStylePicker(style: $ramIndicatorStyle)
                    Toggle("ram_repeat_indicator_values", isOn: $repeatIndicatorValues)
                        .help("ram_repeat_indicator_values_help")
                        .accessibilityIdentifier("ram-repeat-indicator-values")
                    Toggle("memory_breakdown", isOn: $showMemoryBreakdown)
                    Toggle("memory_swap_used", isOn: $showSwap)
                    Toggle("memory_pressure", isOn: $showMemoryPressure)
                    Button {
                            showMemoryBreakdown = true
                            showSwap = true
                            showMemoryPressure = true
                            ramIndicatorStyle = .ring
                            repeatIndicatorValues = true
                            ramProcessRows = ProcessListLayout.defaultVisibleRows
                        } label: { Image(systemName: "arrow.counterclockwise") }
                        .help("panel_reset")
                        .accessibilityIdentifier("ram-appearance-reset")
                }
                Section("GPU") {
                    IndicatorStylePicker(style: $gpuIndicatorStyle)
                    Button { gpuIndicatorStyle = .ring } label: {
                        Image(systemName: "arrow.counterclockwise")
                    }
                    .help("panel_reset")
                }
            } else if tab == 1 {
                Section {
                    IndicatorColorControls(metrics: IndicatorMetric.allCases)
                }
                Section("usage_colors") {
                    AnchoredColorPicker("usage_normal", selection: palette.binding(for: .normal))
                    AnchoredColorPicker("threshold_warning", selection: palette.binding(for: .warning))
                    AnchoredColorPicker("threshold_critical", selection: palette.binding(for: .critical))
                    Button { palette.reset() } label: { Image(systemName: "arrow.counterclockwise") }
                        .help("panel_reset")
                }
            } else {
                Section("panel_chart_settings") {
                    Picker("settings_modules", selection: $chart) {
                        Text("CPU").tag("chart_CPU")
                        Text("RAM").tag("chart_RAM")
                        Text("block_chart_gpu_util").tag("chart_GPU_utl")
                        Text("block_chart_gpu_render").tag("chart_GPU_render")
                        Text("block_chart_gpu_tiler").tag("chart_GPU_tiler")
                        Text("block_chart_gpu_ane").tag("chart_GPU_ane")
                    }
                    ChartControlsView(namespace: chart).id(chart)
                }
            }
        }
        .formStyle(.grouped)
    }

    private func processRowsStepper(_ storedRows: Binding<Int>) -> some View {
        let rows = Binding(
            get: { ProcessListLayout.validatedVisibleRows(storedRows.wrappedValue) },
            set: { storedRows.wrappedValue = ProcessListLayout.validatedVisibleRows($0) }
        )
        return Stepper(value: rows, in: ProcessListLayout.visibleRowRange) {
            HStack {
                Text("process_visible_rows")
                Spacer()
                Text(rows.wrappedValue, format: .number).monospacedDigit()
            }
        }
    }
}
