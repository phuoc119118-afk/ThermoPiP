import SwiftUI

struct SensorsView: View {
    @EnvironmentObject private var monitor: ThermalMonitor

    var body: some View {
        NavigationStack {
            List {
                Section("Nguồn dữ liệu cảm biến") {
                    LabeledContent("Chế độ hiện tại", value: monitor.currentSample.source.rawValue)
                    LabeledContent("iOS ThermalState", value: monitor.currentSample.thermalState.displayNameVi)
                    if let batt = monitor.currentSample.batteryTempC {
                        LabeledContent("Nhiệt độ Pin (IOKit)", value: monitor.unit.format(batt))
                    }
                    if let watts = monitor.currentSample.chargerWatts {
                        LabeledContent("Công suất sạc", value: String(format: "%.0f W", watts))
                    }
                    if let volt = monitor.currentSample.voltageV {
                        LabeledContent("Điện áp Pin", value: String(format: "%.3f V", volt))
                    }
                    if let amp = monitor.currentSample.amperageMA {
                        LabeledContent("Dòng sạc / xả", value: String(format: "%.0f mA", amp))
                    }
                    if let cycles = monitor.currentSample.cycleCount {
                        LabeledContent("Chu kỳ sạc", value: "\(cycles)")
                    }
                }

                if monitor.currentSample.rawSensors.isEmpty {
                    Section("Ghi chú về giới hạn iOS Sandbox") {
                        Text("Khi cài file .ipa thông thường (AltStore / Sideloadly / ESign / LiveContainer), Apple khóa quyền đọc trực tiếp nhiệt độ °C từ IOKit. Ứng dụng tự động dùng ProcessInfo.thermalState + tải CPU/pin để ước tính và hiển thị nhãn EST.\n\nNếu cài bản TrollStore (.tipa) có quyền no-sandbox & hid.client.event-monitor, ThermoPiP sẽ tự động mở khóa toàn bộ cảm biến Pin và PMU/SoC thực tế (nhãn REAL).")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Section("Cảm biến PMU / SoC (\(monitor.currentSample.rawSensors.count))") {
                        ForEach(monitor.currentSample.rawSensors.sorted(by: { $0.value > $1.value }), id: \.key) { name, tempC in
                            HStack {
                                Text(name)
                                    .font(.caption.monospaced())
                                Spacer()
                                Text(monitor.unit.format(tempC))
                                    .font(.subheadline.monospacedDigit().bold())
                                    .foregroundStyle(tempC >= monitor.alertThresholdC ? .orange : .green)
                            }
                        }
                    }
                }

                Section("Thông tin hệ thống") {
                    let totalGB = Double(TPHardwareProbe.readTotalMemoryBytes()) / 1_073_741_824.0
                    let appMB = Double(TPHardwareProbe.readAppMemoryBytes()) / 1_048_576.0
                    LabeledContent("Tổng RAM thiết bị", value: String(format: "%.1f GB", totalGB))
                    LabeledContent("RAM ứng dụng sử dụng", value: String(format: "%.1f MB", appMB))
                    LabeledContent("Chế độ nguồn điện thấp", value: monitor.currentSample.isLowPowerMode ? "Đang bật" : "Tắt")
                    LabeledContent("Tần số quét tối đa", value: "\(UIScreen.main.maximumFramesPerSecond) Hz")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color(red: 0.043, green: 0.055, blue: 0.090).ignoresSafeArea())
            .navigationTitle("Cảm biến")
        }
    }
}
