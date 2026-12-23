import Foundation
import UIKit
import AVKit
import AVFoundation
import SwiftUI
import Combine

@MainActor
final class PiPManager: NSObject, ObservableObject {
    @Published private(set) var isPiPActive = false
    @Published private(set) var isPiPPossible = false
    @Published private(set) var isSupported = AVPictureInPictureController.isPictureInPictureSupported()
    @Published var autoStartOnBackground = true
    @Published var mixAudioWithOthers = true
    @Published private(set) var lastErrorMessage: String?

    let displayLayer = AVSampleBufferDisplayLayer()

    private var pipController: AVPictureInPictureController?
    private var possibleObservation: NSKeyValueObservation?
    private let renderer = PiPHUDRenderer()
    private let audioKeeper = SilentAudioKeeper()
    private var renderTimer: Timer?
    private var lastTheme: PiPTheme?
    private weak var monitor: ThermalMonitor?
    private var cancellables = Set<AnyCancellable>()

    override init() {
        super.init()
        displayLayer.videoGravity = .resizeAspect
        let timebase: CMTimebase?
        var tb: CMTimebase?
        CMTimebaseCreateWithSourceClock(allocator: kCFAllocatorDefault, sourceClock: CMClockGetHostTimeClock(), timebaseOut: &tb)
        timebase = tb
        if let timebase {
            displayLayer.controlTimebase = timebase
            CMTimebaseSetTime(timebase, time: .zero)
            CMTimebaseSetRate(timebase, rate: 1.0)
        }
    }

    func attach(monitor: ThermalMonitor) {
        self.monitor = monitor
        setupPiPIfNeeded()
        // Immediately render an initial frame so AVSampleBufferDisplayLayer is ready
        pushFrame()

        // Re-render whenever thermal sample or theme settings change
        monitor.$currentSample
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.pushFrame()
            }
            .store(in: &cancellables)

        monitor.$pipTheme
            .receive(on: RunLoop.main)
            .sink { [weak self] newTheme in
                guard let self else { return }
                if self.lastTheme != newTheme {
                    self.lastTheme = newTheme
                    self.displayLayer.flush()
                    self.pushFrame()
                }
            }
            .store(in: &cancellables)

        monitor.$unit
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.pushFrame()
            }
            .store(in: &cancellables)

        monitor.$showHistoryInPiP
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.pushFrame()
            }
            .store(in: &cancellables)
    }

    private func setupPiPIfNeeded() {
        guard pipController == nil else { return }
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            lastErrorMessage = "Thiết bị này không hỗ trợ Picture-in-Picture."
            return
        }

        audioKeeper.configureSession(mixWithOthers: mixAudioWithOthers)

        let source = AVPictureInPictureController.ContentSource(
            sampleBufferDisplayLayer: displayLayer,
            playbackDelegate: self
        )
        let controller = AVPictureInPictureController(contentSource: source)
        controller.delegate = self
        controller.canStartPictureInPictureAutomaticallyFromInline = autoStartOnBackground
        if controller.responds(to: NSSelectorFromString("setControlsStyle:")) {
            controller.setValue(1, forKey: "controlsStyle")
        }
        pipController = controller

        possibleObservation = controller.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] ctrl, _ in
            Task { @MainActor in
                self?.isPiPPossible = ctrl.isPictureInPicturePossible
            }
        }
    }

    func updateAutoStart(_ enabled: Bool) {
        autoStartOnBackground = enabled
        pipController?.canStartPictureInPictureAutomaticallyFromInline = enabled
    }

    func togglePiP() {
        if isPiPActive {
            stopPiP()
        } else {
            startPiP()
        }
    }

    func startPiP() {
        lastErrorMessage = nil
        setupPiPIfNeeded()
        audioKeeper.start(mixWithOthers: mixAudioWithOthers)
        pushFrame()

        guard let pipController else {
            lastErrorMessage = "Không thể khởi tạo bộ điều khiển PiP."
            return
        }

        // Small dispatch lets AVSampleBufferDisplayLayer latch the latest frame before transition
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self else { return }
            self.pushFrame()
            pipController.startPictureInPicture()
            self.startHeartbeatTimer()
        }
    }

    func stopPiP() {
        pipController?.stopPictureInPicture()
        stopHeartbeatTimer()
        audioKeeper.stop()
    }

    private func startHeartbeatTimer() {
        renderTimer?.invalidate()
        renderTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pushFrame()
            }
        }
        if let renderTimer {
            RunLoop.main.add(renderTimer, forMode: .common)
        }
    }

    private func stopHeartbeatTimer() {
        renderTimer?.invalidate()
        renderTimer = nil
    }

    func pushFrame() {
        guard let monitor else { return }
        if displayLayer.status == .failed {
            displayLayer.flush()
        }
        guard displayLayer.isReadyForMoreMediaData else { return }

        let now = displayLayer.controlTimebase.map { CMTimebaseGetTime($0) } ?? CMTime(seconds: CACurrentMediaTime(), preferredTimescale: 600)
        if let sampleBuffer = renderer.makeSampleBuffer(
            sample: monitor.currentSample,
            history: monitor.history,
            peakC: monitor.peakTempC,
            unit: monitor.unit,
            theme: monitor.pipTheme,
            showHistory: monitor.showHistoryInPiP,
            isOverheating: monitor.isOverheating,
            presentationTime: now
        ) {
            displayLayer.enqueue(sampleBuffer)
        }
    }
}

// MARK: - AVPictureInPictureControllerDelegate

extension PiPManager: AVPictureInPictureControllerDelegate {
    nonisolated func pictureInPictureControllerWillStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in
            self.isPiPActive = true
            self.audioKeeper.start(mixWithOthers: self.mixAudioWithOthers)
            self.startHeartbeatTimer()
        }
    }

    nonisolated func pictureInPictureControllerDidStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in
            self.isPiPActive = true
            self.pushFrame()
        }
    }

    nonisolated func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor in
            self.isPiPActive = false
            self.stopHeartbeatTimer()
            self.audioKeeper.stop()
        }
    }

    nonisolated func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, failedToStartPictureInPictureWithError error: Error) {
        Task { @MainActor in
            self.isPiPActive = false
            self.stopHeartbeatTimer()
            self.audioKeeper.stop()
            self.lastErrorMessage = "Lỗi bật PiP: \(error.localizedDescription)"
        }
    }

    nonisolated func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void) {
        completionHandler(true)
    }
}

// MARK: - AVPictureInPictureSampleBufferPlaybackDelegate

extension PiPManager: AVPictureInPictureSampleBufferPlaybackDelegate {
    nonisolated func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, setPlaying playing: Bool) {
        Task { @MainActor in
            if playing {
                self.pushFrame()
            }
        }
    }

    nonisolated func pictureInPictureControllerTimeRangeForPlayback(_ pictureInPictureController: AVPictureInPictureController) -> CMTimeRange {
        // Infinite duration marks the PiP stream as live so iOS hides the scrubber bar.
        CMTimeRange(start: .zero, duration: .positiveInfinity)
    }

    nonisolated func pictureInPictureControllerIsPlaybackPaused(_ pictureInPictureController: AVPictureInPictureController) -> Bool {
        false
    }

    nonisolated func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, didTransitionToRenderSize newRenderSize: CMVideoDimensions) {
        Task { @MainActor in
            self.pushFrame()
        }
    }

    nonisolated func pictureInPictureController(_ pictureInPictureController: AVPictureInPictureController, skipByInterval skipInterval: CMTime, completion completionHandler: @escaping () -> Void) {
        completionHandler()
    }
}

// MARK: - SwiftUI Bridge View

struct SampleBufferPiPView: UIViewRepresentable {
    let displayLayer: AVSampleBufferDisplayLayer

    func makeUIView(context: Context) -> LayerHostView {
        let view = LayerHostView()
        view.attach(layer: displayLayer)
        return view
    }

    func updateUIView(_ uiView: LayerHostView, context: Context) {
        uiView.setNeedsLayout()
    }

    final class LayerHostView: UIView {
        private weak var hostedLayer: AVSampleBufferDisplayLayer?

        func attach(layer: AVSampleBufferDisplayLayer) {
            hostedLayer?.removeFromSuperlayer()
            hostedLayer = layer
            self.layer.addSublayer(layer)
            backgroundColor = .clear
            layer.frame = bounds
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            hostedLayer?.frame = bounds
            CATransaction.commit()
        }
    }
}
