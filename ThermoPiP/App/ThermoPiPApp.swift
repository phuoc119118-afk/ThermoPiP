import SwiftUI

@main
struct ThermoPiPApp: App {
    @StateObject private var monitor = ThermalMonitor()
    @StateObject private var pipManager = PiPManager()
    @StateObject private var advisor = GeminiThermalAdvisor()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(monitor)
                .environmentObject(pipManager)
                .environmentObject(advisor)
                .preferredColorScheme(.dark)
                .onAppear {
                    monitor.start()
                    pipManager.attach(monitor: monitor)
                }
        }
    }
}
