#if os(iOS)
import AVFoundation
import SwiftUI

/// Shows the camera with a card frame and calls `onCardScanned` once, when the number is certain.
///
/// It asks for the camera permission. The app needs `NSCameraUsageDescription` in its Info.plist. Use it in portrait.
/// Images are processed on the device and are not stored. Always let the user check the number.
public struct CardScanner: View {
    private let isTorchOn: Bool
    private let onFrame: (ScanFrame) -> Void
    private let onError: (Error) -> Void
    private let onCardScanned: (CardNumber) -> Void
    @State private var permission = AVCaptureDevice.authorizationStatus(for: .video)
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    /// - Parameters:
    ///   - onFrame: Called for every analysed camera image. Helps to find out why a card is not read.
    ///   - onError: Called when the camera cannot be used.
    public init(isTorchOn: Bool = false, onFrame: @escaping (ScanFrame) -> Void = { _ in }, onError: @escaping (Error) -> Void = { _ in },
                onCardScanned: @escaping (CardNumber) -> Void) {
        (self.isTorchOn, self.onFrame, self.onError, self.onCardScanned) = (isTorchOn, onFrame, onError, onCardScanned)
    }

    public var body: some View {
        ZStack {
            Color.black
            switch permission {
            case .authorized:
                CameraPreview(isTorchOn: isTorchOn, onFrame: onFrame, onError: onError, onCardScanned: onCardScanned)
                CardFrameShade()
                // Keeps the card out of the picture that iOS takes for the app switcher.
                if scenePhase != .active { Color.black }
            case .notDetermined:
                Color.black.task {
                    _ = await AVCaptureDevice.requestAccess(for: .video)
                    permission = AVCaptureDevice.authorizationStatus(for: .video)
                }
            default:
                VStack(spacing: 16) {
                    Text("permission_needed", bundle: .module).multilineTextAlignment(.center)
                    Button { URL(string: UIApplication.openSettingsURLString).map { openURL($0) } } label: { Text("open_settings", bundle: .module) }
                        .buttonStyle(.borderedProminent)
                }
                .foregroundColor(.white)
                .padding(24)
            }
        }
        .ignoresSafeArea()
    }
}

private struct CameraPreview: UIViewRepresentable {
    let isTorchOn: Bool
    let onFrame: (ScanFrame) -> Void
    let onError: (Error) -> Void
    let onCardScanned: (CardNumber) -> Void

    func makeUIView(context: Context) -> CameraView {
        let view = CameraView()
        update(view)
        view.start()
        return view
    }

    func updateUIView(_ view: CameraView, context: Context) { update(view) }
    static func dismantleUIView(_ view: CameraView, coordinator: ()) { view.stop() }

    private func update(_ view: CameraView) {
        (view.onFrame, view.onError, view.onCardScanned) = (onFrame, onError, onCardScanned)
        view.setTorch(isTorchOn)
    }
}

private struct CardFrameShade: View {
    var body: some View {
        GeometryReader { geometry in
            let size = CardFrame.size(in: geometry.size)
            let card = RoundedRectangle(cornerRadius: size.width * 0.04).size(size)
                .offset(x: (geometry.size.width - size.width) / 2, y: (geometry.size.height - size.height) / 2)
            Rectangle().fill(.black.opacity(0.55)).mask { Rectangle().overlay { card.blendMode(.destinationOut) }.compositingGroup() }
            card.stroke(.white, lineWidth: 2)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
#endif
