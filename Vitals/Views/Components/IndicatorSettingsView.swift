import SwiftUI

struct IndicatorStylePicker: View {
    @Binding var style: IndicatorStyle

    var body: some View {
        Picker("indicator_style", selection: $style) {
            Text("indicator_style_ring").tag(IndicatorStyle.ring)
            Text("indicator_style_value").tag(IndicatorStyle.value)
        }
        .pickerStyle(.menu)
    }
}

struct IndicatorSettingsView: View {
    enum Module: String {
        case cpu = "CPU", ram = "RAM", gpu = "GPU"
        var title: String { rawValue }
    }
    let module: Module
    private let metrics: [IndicatorMetric]
    @AppStorage private var style: IndicatorStyle

    init(module: Module) {
        self.module = module
        let metrics: [IndicatorMetric]
        let styleKey: String
        switch module {
        case .cpu:
            metrics = [.cpuUsage, .cpuTemperature]
            styleKey = "cpuIndicatorStyle"
        case .ram:
            metrics = [.ramUsage]
            styleKey = "ramIndicatorStyle"
        case .gpu:
            metrics = [.gpuUsage, .gpuRender, .gpuTiler]
            styleKey = "gpuIndicatorStyle"
        }
        self.metrics = metrics
        _style = AppStorage(wrappedValue: .ring, styleKey)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(verbatim: module.title).font(.headline)
            IndicatorStylePicker(style: $style)
            IndicatorColorControls(metrics: metrics, onReset: { style = .ring })
        }
        .padding(20)
        .frame(width: 320)
    }
}
