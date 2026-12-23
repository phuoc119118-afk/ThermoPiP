import SwiftUI

struct DashboardView: View {
    @EnvironmentObject private var monitor: ThermalMonitor
    @EnvironmentObject private var pipManager: PiPManager
    @EnvironmentObject private var advisor: GeminiThermalAdvisor
    @AppStorage("gemini_api_key") private var geminiAPIKey: String = ""

    private var accent: Color {
        monitor.isOverheating
            ? Color(red: 1.0, green: 0.25, blue: 0.30)
            : monitor.currentSample.thermalState.accentColor
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    pipPreviewCard
                    pipActionButton
                    themePicker
                    metricsGrid
                    historyChartCard
                    geminiAdvisorCard
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(Color(red: 0.043, green: 0.055, blue: 0.090).ignoresSafeArea())
            .navigationTitle("ThermoPiP")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(monitor.currentSample.source.isRealHardware ? Color.green : Color.orange)
                            .frame(width: 8, height: 8)
                        Text(monitor.currentSample.source.badgeText)
                            .font(.caption.bold())
                            .foregroundStyle(.white.opacity(0.9))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.white.opacity(0.08), in: Capsule())
                }
            }
        }
    }

    // MARK: - Live PiP Preview (Hosts the actual AVSampleBufferDisplayLayer)

    private var pipPreviewCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(
                    pipManager.isPiPActive ? "ĐANG CHẠY TRONG PIP" : "XEM TRƯỚC KHUNG PIP",
                    systemImage: pipManager.isPiPActive ? "pip.fill" : "pip"
                )
                .font(.caption.bold())
                .foregroundStyle(pipManager.isPiPActive ? accent : .secondary)

                Spacer()

                Text(monitor.currentSample.thermalState.displayNameVi)
                    .font(.caption.bold())
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(accent.opacity(0.18), in: Capsule())
                    .foregroundStyle(accent)
            }

            let target = PiPHUDRenderer.targetSize(for: monitor.pipTheme)
            SampleBufferPiPView(displayLayer: pipManager.displayLayer)
                .aspectRatio(target.width / target.height, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .stroke(accent.opacity(0.35), lineWidth: 1)
                )

            if let error = pipManager.lastErrorMessage {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red.opacity(0.9))
            } else if !pipManager.isSupported {
                Text("Simulator/thiết bị này không hỗ trợ PiP phần cứng. Hãy cài .ipa lên iPhone thật.")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
        .padding(14)
        .background(Color(red: 0.08, green: 0.10, blue: 0.15), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    // MARK: - Main PiP CTA

    private var pipActionButton: some View {
        Button {
            pipManager.togglePiP()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: pipManager.isPiPActive ? "pip.exit" : "pip.enter")
                    .font(.title3.bold())
                Text(pipManager.isPiPActive ? "Đóng cửa sổ PiP" : "Bật PiP nổi trên màn hình")
                    .font(.headline)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(pipManager.isPiPActive ? Color.red.opacity(0.85) : accent)
            .foregroundStyle(pipManager.isPiPActive ? .white : .black)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
    }

    // MARK: - Theme Picker

    private var themePicker: some View {
        Picker("Giao diện PiP", selection: $monitor.pipTheme) {
            ForEach(PiPTheme.allCases) { theme in
                Text(theme.rawValue).tag(theme)
            }
        }
        .pickerStyle(.segmented)
    }

    // MARK: - Metrics Grid

    private var metricsGrid: some View {
        let s = monitor.currentSample
        let battValue = s.batteryLevel >= 0 ? String(format: "%.0f%%", s.batteryLevel) : "--"
        let battSub = s.isCharging
            ? (s.chargerWatts.map { String(format: "Sạc %.0fW", $0) } ?? "Đang sạc")
            : (s.isLowPowerMode ? "Tiết kiệm pin" : "Dùng pin")

        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            metricTile(title: "ĐỈNH PHIÊN", value: monitor.unit.format(monitor.peakTempC), sub: "TB \(monitor.unit.format(monitor.averageTempC))", icon: "flame.fill", color: .orange)
            metricTile(title: "PIN HIỆN TẠI", value: battValue, sub: battSub, icon: s.isCharging ? "battery.100percent.bolt" : "battery.75percent", color: s.isCharging ? .green : .cyan)
            metricTile(title: "TẢI CPU", value: String(format: "%.0f%%", s.cpuPercent), sub: String(format: "RAM %.0f%%", s.memoryPercent), icon: "cpu.fill", color: .blue)
            metricTile(title: "TỐC ĐỘ KHUNG HÌNH", value: "\(s.fps) FPS", sub: "Làm mới \(String(format: "%.1fs", monitor.refreshInterval))", icon: "speedometer", color: .yellow)
        }
    }

    private func metricTile(title: String, value: String, sub: String, icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: icon)
                    .foregroundStyle(color)
                    .font(.caption.bold())
                Text(title)
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.title2.monospacedDigit().bold())
                .foregroundStyle(.white)
            Text(sub)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color(red: 0.08, green: 0.10, blue: 0.15), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: - Sparkline History Chart

    private var historyChartCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Biểu đồ nhiệt độ (60 mẫu gần nhất)")
                    .font(.subheadline.bold())
                Spacer()
                Button("Đặt lại") {
                    monitor.clearHistory()
                }
                .font(.caption.bold())
                .foregroundStyle(accent)
            }

            GeometryReader { geo in
                let values = monitor.history.map(\.primaryTempC)
                if values.count >= 2 {
                    let minV = max(20, (values.min() ?? 30) - 2)
                    let maxV = max(minV + 5, (values.max() ?? 40) + 2)
                    let stepX = geo.size.width / CGFloat(max(1, values.count - 1))

                    ZStack {
                        Path { path in
                            for (idx, val) in values.enumerated() {
                                let x = CGFloat(idx) * stepX
                                let y = geo.size.height - CGFloat((val - minV) / (maxV - minV)) * geo.size.height
                                if idx == 0 {
                                    path.move(to: CGPoint(x: x, y: geo.size.height))
                                    path.addLine(to: CGPoint(x: x, y: y))
                                } else {
                                    path.addLine(to: CGPoint(x: x, y: y))
                                }
                            }
                            path.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height))
                            path.closeSubpath()
                        }
                        .fill(LinearGradient(colors: [accent.opacity(0.32), accent.opacity(0.02)], startPoint: .top, endPoint: .bottom))

                        Path { path in
                            for (idx, val) in values.enumerated() {
                                let x = CGFloat(idx) * stepX
                                let y = geo.size.height - CGFloat((val - minV) / (maxV - minV)) * geo.size.height
                                if idx == 0 {
                                    path.move(to: CGPoint(x: x, y: y))
                                } else {
                                    path.addLine(to: CGPoint(x: x, y: y))
                                }
                            }
                        }
                        .stroke(accent, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    }
                } else {
                    Text("Đang thu thập dữ liệu cảm biến...")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(height: 110)
        }
        .padding(14)
        .background(Color(red: 0.08, green: 0.10, blue: 0.15), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: - Optional Gemini AI Thermal Advisor

    private var geminiAdvisorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Cố vấn nhiệt độ AI (Gemini)", systemImage: "sparkles")
                    .font(.subheadline.bold())
                    .foregroundStyle(.white)
                Spacer()
                Button {
                    Task {
                        await advisor.analyze(summary: monitor.thermalStateSummaryText, apiKey: geminiAPIKey)
                    }
                } label: {
                    if advisor.isLoading {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Text("Phân tích")
                            .font(.caption.bold())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Color.blue.opacity(0.25), in: Capsule())
                            .foregroundStyle(.cyan)
                    }
                }
                .disabled(advisor.isLoading)
            }

            if let advice = advisor.adviceText {
                Text(advice)
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
            } else if let err = advisor.errorMessage {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.orange)
            } else {
                Text("Tùy chọn: dùng `gemini-4-hydrogen` qua Interactions API để chẩn đoán nguyên nhân nóng máy. Thêm API Key trong tab Cài đặt.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(Color(red: 0.08, green: 0.10, blue: 0.15), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}
