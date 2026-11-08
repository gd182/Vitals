nonisolated enum IndicatorMetric: String, CaseIterable {
    case cpuTemperature, cpuUsage, ramUsage, gpuRender, gpuUsage, gpuTiler

    var namespace: String { "indicator_\(rawValue)" }

    var settingsLabelKey: String {
        switch self {
        case .cpuTemperature: "indicator_cpu_temperature"
        case .cpuUsage: "indicator_cpu_usage"
        default: labelKey
        }
    }

    var labelKey: String {
        switch self {
        case .cpuTemperature: "cpu_temperature"
        case .cpuUsage: "CPU"
        case .ramUsage: "RAM"
        case .gpuRender: "gpu_label_render"
        case .gpuUsage: "gpu_label_util"
        case .gpuTiler: "gpu_label_tiler"
        }
    }
}
