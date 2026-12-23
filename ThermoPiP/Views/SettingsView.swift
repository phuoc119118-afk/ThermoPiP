import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var monitor: ThermalMonitor
    @EnvironmentObject private var pipManager: PiPManager
    @AppStorage("gemini_api_key") private var geminiAPIKey: String = ""

    var body: some View {
        NavigationStack {
            Form {
                Section("Hiển thị") {
                    Picker("Đơn vị nhiệt độ", selection: $monitor.unit) {
                        ForEach(ThermalUnit.allCases) { u in
                            Text(u.rawValue).tag(u)
                        }
                    }
                    .pickerStyle(.segmented)

                    Picker("Giao diện PiP", selection: $monitor.pipTheme) {
                        ForEach(PiPTheme.allCases) { t in
                            Text(t.rawValue).tag(t)
                        }
                    }

                    Toggle("Hiện biểu đồ trong khung PiP (Cyber)", isOn: $monitor.showHistoryInPiP)
                }

                Section("Thu thập & Cảnh báo") {
                    Picker("Tốc độ làm mới", selection: $monitor.refreshInterval) {
                        Text("0.5 giây").tag(0.5)
                        Text("1.0 giây").tag(1.0)
                        Text("2.0 giây").tag(2.0)
                        Text("3.0 giây").tag(3.0)
                    }

                    VStack(alignment: .leading) {
                        HStack {
                            Text("Ngưỡng cảnh báo nóng")
                            Spacer()
                            Text(monitor.unit.format(monitor.alertThresholdC, decimals: 0))
                                .monospacedDigit()
                                .foregroundStyle(.orange)
                        }
                        Slider(value: $monitor.alertThresholdC, in: 35...55, step: 1)
                            .tint(.orange)
                    }
                }

                Section("Picture-in-Picture") {
                    Toggle("Tự bật PiP khi thoát app", isOn: Binding(
                        get: { pipManager.autoStartOnBackground },
                        set: { pipManager.updateAutoStart($0) }
                    ))

                    Toggle("Trộn âm thanh (không tắt tiếng game/nhạc)", isOn: $pipManager.mixAudioWithOthers)
                }

                Section {
                    SecureField("Nhập Gemini API Key (tùy chọn)", text: $geminiAPIKey)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    if !geminiAPIKey.isEmpty {
                        Button("Xóa API Key", role: .destructive) {
                            geminiAPIKey = ""
                        }
                    }
                } header: {
                    Text("Cố vấn AI (Gemini)")
                } footer: {
                    Text("Dùng Interactions API (`gemini-4-hydrogen`) với `store: false`. Chỉ lưu cục bộ trên iPhone của bạn.")
                }

                Section("Thông tin") {
                    LabeledContent("Phiên bản", value: "1.0.0")
                    LabeledContent("Hỗ trợ PiP hệ thống", value: pipManager.isSupported ? "Có" : "Không")
                    Button("Đặt lại nhiệt độ đỉnh") {
                        monitor.resetPeak()
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color(red: 0.043, green: 0.055, blue: 0.090).ignoresSafeArea())
            .navigationTitle("Cài đặt")
        }
    }
}
