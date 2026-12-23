import Foundation
import SwiftUI

enum ThermalUnit: String, CaseIterable, Identifiable {
    case celsius = "°C"
    case fahrenheit = "°F"
    var id: String { rawValue }

    func format(_ celsius: Double, decimals: Int = 1) -> String {
        let value = self == .celsius ? celsius : (celsius * 9.0 / 5.0 + 32.0)
        return String(format: "%.\(decimals)f%@", value, rawValue)
    }
}

enum PiPTheme: String, CaseIterable, Identifiable {
    case cyber = "Cyber"
    case minimal = "Tối giản"
    case compact = "Thanh gọn"
    var id: String { rawValue }
}

enum SensorSource: String {
    case iokitFull = "IOKit (Pin + SoC)"
    case iokitBattery = "IOKit (Pin)"
    case estimated = "ThermalState (Ước tính)"

    var isRealHardware: Bool {
        self != .estimated
    }

    var badgeText: String {
        switch self {
        case .iokitFull: return "REAL"
        case .iokitBattery: return "BATT"
        case .estimated: return "EST"
        }
    }
}

struct ThermalSample: Identifiable, Sendable {
    let id = UUID()
    let timestamp: Date
    let primaryTempC: Double
    let batteryTempC: Double?
    let cpuPercent: Double
    let memoryPercent: Double
    let thermalState: ProcessInfo.ThermalState
    let source: SensorSource
    let fps: Int
    let batteryLevel: Double
    let isCharging: Bool
    let isLowPowerMode: Bool
    let chargerWatts: Double?
    let voltageV: Double?
    let amperageMA: Double?
    let cycleCount: Int?
    let rawSensors: [String: Double]
}

extension ProcessInfo.ThermalState {
    var displayNameVi: String {
        switch self {
        case .nominal: return "Bình thường"
        case .fair: return "Hơi ấm"
        case .serious: return "Nóng"
        case .critical: return "Quá nhiệt"
        @unknown default: return "Không rõ"
        }
    }

    var shortLabel: String {
        switch self {
        case .nominal: return "MAT"
        case .fair: return "AM"
        case .serious: return "NONG"
        case .critical: return "NGUY"
        @unknown default: return "??"
        }
    }

    var accentColor: Color {
        switch self {
        case .nominal: return Color(red: 0.16, green: 0.85, blue: 0.56)
        case .fair: return Color(red: 0.98, green: 0.78, blue: 0.20)
        case .serious: return Color(red: 1.00, green: 0.45, blue: 0.18)
        case .critical: return Color(red: 1.00, green: 0.22, blue: 0.30)
        @unknown default: return .gray
        }
    }

    var uiColor: UIColor {
        switch self {
        case .nominal: return UIColor(red: 0.16, green: 0.85, blue: 0.56, alpha: 1)
        case .fair: return UIColor(red: 0.98, green: 0.78, blue: 0.20, alpha: 1)
        case .serious: return UIColor(red: 1.00, green: 0.45, blue: 0.18, alpha: 1)
        case .critical: return UIColor(red: 1.00, green: 0.22, blue: 0.30, alpha: 1)
        @unknown default: return .systemGray
        }
    }
}
