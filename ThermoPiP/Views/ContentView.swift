import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var monitor: ThermalMonitor
    @EnvironmentObject private var pipManager: PiPManager

    var body: some View {
        TabView {
            DashboardView()
                .tabItem {
                    Label("Giám sát", systemImage: "thermometer.medium")
                }

            SensorsView()
                .tabItem {
                    Label("Cảm biến", systemImage: "cpu")
                }

            SettingsView()
                .tabItem {
                    Label("Cài đặt", systemImage: "slider.horizontal.3")
                }
        }
        .tint(monitor.currentSample.thermalState.accentColor)
    }
}
