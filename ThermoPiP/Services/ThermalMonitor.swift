import Foundation
import UIKit
import Combine
import QuartzCore

@MainActor
final class ThermalMonitor: ObservableObject {
    @Published private(set) var currentSample: ThermalSample
    @Published private(set) var history: [ThermalSample] = []
    @Published private(set) var peakTempC: Double = 0
    @Published private(set) var isMonitoring: Bool = false

    @Published var unit: ThermalUnit = .celsius
    @Published var refreshInterval: TimeInterval = 1.0 {
        didSet {
            if isMonitoring {
                restartTimer()
            }
        }
    }
    @Published var alertThresholdC: Double = 42.0
    @Published var pipTheme: PiPTheme = .cyber
    @Published var showHistoryInPiP: Bool = true

    private var timer: Timer?
    private var displayLink: CADisplayLink?
    private var frameCount: Int = 0
    private var lastFPSTime: CFTimeInterval = 0
    private var currentFPS: Int = 60
    private var smoothedEstimatedTemp: Double = 32.5
    private let maxHistoryCount = 60

    init() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        let initial = ThermalSample(
            timestamp: Date(),
            primaryTempC: 32.0,
            batteryTempC: nil,
            cpuPercent: 0,
            memoryPercent: 0,
            thermalState: ProcessInfo.processInfo.thermalState,
            source: .estimated,
            fps: UIScreen.main.maximumFramesPerSecond,
            batteryLevel: max(0, Double(UIDevice.current.batteryLevel) * 100.0),
            isCharging: UIDevice.current.batteryState == .charging || UIDevice.current.batteryState == .full,
            isLowPowerMode: ProcessInfo.processInfo.isLowPowerModeEnabled,
            chargerWatts: nil,
            voltageV: nil,
            amperageMA: nil,
            cycleCount: nil,
            rawSensors: [:]
        )
        self.currentSample = initial
        self.peakTempC = initial.primaryTempC
    }

    func start() {
        guard !isMonitoring else { return }
        isMonitoring = true
        UIDevice.current.isBatteryMonitoringEnabled = true
        startDisplayLink()
        sampleNow()
        restartTimer()
    }

    func stop() {
        isMonitoring = false
        timer?.invalidate()
        timer = nil
        displayLink?.invalidate()
        displayLink = nil
    }

    func resetPeak() {
        peakTempC = currentSample.primaryTempC
    }

    func clearHistory() {
        history.removeAll()
        peakTempC = currentSample.primaryTempC
    }

    private func restartTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: refreshInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.sampleNow()
            }
        }
        if let timer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private func startDisplayLink() {
        displayLink?.invalidate()
        lastFPSTime = CACurrentMediaTime()
        frameCount = 0
        let proxy = DisplayLinkProxy { [weak self] link in
            self?.handleFrame(link)
        }
        let link = CADisplayLink(target: proxy, selector: #selector(DisplayLinkProxy.tick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func handleFrame(_ link: CADisplayLink) {
        frameCount += 1
        let now = link.timestamp
        let elapsed = now - lastFPSTime
        if elapsed >= 0.5 {
            currentFPS = Int(round(Double(frameCount) / elapsed))
            frameCount = 0
            lastFPSTime = now
        }
    }

    func sampleNow() {
        let hw = TPHardwareProbe.readSnapshot()
        let thermalState = ProcessInfo.processInfo.thermalState
        let rawCPU = TPHardwareProbe.readSystemCPUUsage()
        let cpuPercent = rawCPU >= 0 ? rawCPU : 0
        let memRatio = TPHardwareProbe.readSystemMemoryUsedRatio()
        let memPercent = memRatio * 100.0
        let rawBatt = Double(UIDevice.current.batteryLevel)
        let batteryLevel = rawBatt >= 0 ? rawBatt * 100.0 : -1
        let bState = UIDevice.current.batteryState
        let isCharging = (bState == .charging || bState == .full)
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled

        // Determine sensor source & primary temperature
        let batteryTemp: Double? = hw.batteryTemperatureC > 0 ? hw.batteryTemperatureC : nil
        let dieTemp: Double? = hw.maxDieTemperatureC > 0 ? hw.maxDieTemperatureC : nil

        let source: SensorSource
        let primaryTemp: Double

        if let die = dieTemp, batteryTemp != nil {
            source = .iokitFull
            primaryTemp = die
        } else if let batt = batteryTemp {
            source = .iokitBattery
            primaryTemp = batt
        } else if let die = dieTemp {
            source = .iokitFull
            primaryTemp = die
        } else {
            // Honest estimated thermal index from official ProcessInfo.thermalState + load
            source = .estimated
            let base: Double
            switch thermalState {
            case .nominal: base = 31.0
            case .fair: base = 37.5
            case .serious: base = 43.0
            case .critical: base = 48.0
            @unknown default: base = 33.0
            }
            let loadBonus = (cpuPercent / 100.0) * 3.8 + (isCharging ? 1.8 : 0.0) - (lowPower ? 0.8 : 0.0)
            let target = min(54.0, max(26.0, base + loadBonus))
            smoothedEstimatedTemp = smoothedEstimatedTemp * 0.65 + target * 0.35
            primaryTemp = smoothedEstimatedTemp
        }

        var sensorDict: [String: Double] = [:]
        for (k, v) in hw.sensors {
            sensorDict[k] = v.doubleValue
        }

        let sample = ThermalSample(
            timestamp: Date(),
            primaryTempC: primaryTemp,
            batteryTempC: batteryTemp,
            cpuPercent: cpuPercent,
            memoryPercent: memPercent,
            thermalState: thermalState,
            source: source,
            fps: currentFPS,
            batteryLevel: batteryLevel,
            isCharging: isCharging,
            isLowPowerMode: lowPower,
            chargerWatts: hw.chargerWatts >= 0 ? hw.chargerWatts : nil,
            voltageV: hw.batteryVoltageV >= 0 ? hw.batteryVoltageV : nil,
            amperageMA: hw.batteryAmperageMA != 0 ? hw.batteryAmperageMA : nil,
            cycleCount: hw.cycleCount >= 0 ? hw.cycleCount : nil,
            rawSensors: sensorDict
        )

        currentSample = sample
        if sample.primaryTempC > peakTempC {
            peakTempC = sample.primaryTempC
        }

        history.append(sample)
        if history.count > maxHistoryCount {
            history.removeFirst(history.count - maxHistoryCount)
        }
    }

    var isOverheating: Bool {
        currentSample.primaryTempC >= alertThresholdC ||
        currentSample.thermalState == .serious ||
        currentSample.thermalState == .critical
    }

    var averageTempC: Double {
        guard !history.isEmpty else { return currentSample.primaryTempC }
        return history.map(\.primaryTempC).reduce(0, +) / Double(history.count)
    }

    var thermalStateSummaryText: String {
        let s = currentSample
        var lines: [String] = [
            "Nhiệt độ hiện tại: \(unit.format(s.primaryTempC)) (\(s.source.rawValue))",
            "Đỉnh: \(unit.format(peakTempC)) | TB: \(unit.format(averageTempC))",
            "Trạng thái iOS ThermalState: \(s.thermalState.displayNameVi)",
            String(format: "CPU: %.0f%% | RAM: %.0f%% | FPS: %d", s.cpuPercent, s.memoryPercent, s.fps),
            String(format: "Pin: %.0f%% (%@) | Low Power: %@", s.batteryLevel, s.isCharging ? "Đang sạc" : "Dùng pin", s.isLowPowerMode ? "Bật" : "Tắt")
        ]
        if let batt = s.batteryTempC {
            lines.append("Nhiệt độ pin thực tế (IOKit): \(unit.format(batt))")
        }
        if let watts = s.chargerWatts {
            lines.append(String(format: "Công suất sạc: %.0fW", watts))
        }
        return lines.joined(separator: "\n")
    }
}

private final class DisplayLinkProxy: NSObject {
    private let callback: (CADisplayLink) -> Void
    init(_ callback: @escaping (CADisplayLink) -> Void) {
        self.callback = callback
    }
    @objc func tick(_ link: CADisplayLink) {
        callback(link)
    }
}
