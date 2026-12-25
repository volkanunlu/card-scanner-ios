#if os(iOS)
import AVFoundation
import CardScannerCore
import UIKit

public enum CardScannerError: LocalizedError {
    case noCamera

    public var errorDescription: String? { String(localized: "no_camera", bundle: .module) }
}

/// Shows the camera and passes the part inside the card frame to the analyzer.
final class CameraView: UIView, AVCaptureVideoDataOutputSampleBufferDelegate {
    var onCardScanned: (CardNumber) -> Void = { _ in }
    var onFrame: (ScanFrame) -> Void = { _ in }
    var onError: (Error) -> Void = { _ in }

    private let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "CardScanner.camera", qos: .userInitiated)
    private var device: AVCaptureDevice?
    // Used only on `queue`.
    private let analyzer = FrameAnalyzer()
    private var isFinished = false
    private var viewSize = CGSize.zero

    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    private var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

    func start() {
        preview.session = session
        preview.videoGravity = .resizeAspectFill
        queue.async { [self] in
            do {
                try configure()
                session.startRunning()
            } catch {
                finish { $0.onError(error) }
            }
        }
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(focus)))
    }

    func stop() {
        queue.async { [self] in
            isFinished = true
            session.stopRunning()
        }
    }

    func setTorch(_ isOn: Bool) {
        queue.async { [self] in
            guard let device, device.hasTorch, (device.torchMode == .on) != isOn else { return }
            change(device) { $0.torchMode = isOn ? .on : .off }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = bounds.size
        queue.async { [self] in
            viewSize = size
            zoom()
        }
    }

    private func configure() throws {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else { throw CardScannerError.noCamera }
        let input = try AVCaptureDeviceInput(device: device)
        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)

        session.beginConfiguration()
        defer { session.commitConfiguration() }
        guard session.canAddInput(input), session.canAddOutput(output) else { throw CardScannerError.noCamera }
        session.addInput(input)
        session.addOutput(output)
        if session.canSetSessionPreset(.hd1920x1080) { session.sessionPreset = .hd1920x1080 }
        if let connection = output.connection(with: .video) {
            if #available(iOS 17, *) {
                if connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
            } else if connection.isVideoOrientationSupported {
                connection.videoOrientation = .portrait
            }
        }
        self.device = device
        change(device) {
            if $0.isFocusModeSupported(.continuousAutoFocus) { $0.focusMode = .continuousAutoFocus }
            if $0.isAutoFocusRangeRestrictionSupported { $0.autoFocusRangeRestriction = .near }
        }
        zoom()
    }

    private func zoom() {
        guard let device, viewSize.width > 0 else { return }
        let size = CMVideoFormatDescriptionGetDimensions(device.activeFormat.formatDescription)
        let image = CGSize(width: Int(min(size.width, size.height)), height: Int(max(size.width, size.height)))
        let minFocus = device.minimumFocusDistance > 0 ? CGFloat(device.minimumFocusDistance) : nil
        let zoom = CardFrame.zoom(minFocus: minFocus, fieldOfView: CGFloat(device.activeFormat.videoFieldOfView), image: image, view: viewSize)
        change(device) { $0.videoZoomFactor = min(max(zoom, $0.minAvailableVideoZoomFactor), $0.maxAvailableVideoZoomFactor) }
    }

    private func change(_ device: AVCaptureDevice, _ work: (AVCaptureDevice) -> Void) {
        guard (try? device.lockForConfiguration()) != nil else { return }
        work(device)
        device.unlockForConfiguration()
    }

    @objc private func focus(_ tap: UITapGestureRecognizer) {
        let point = preview.captureDevicePointConverted(fromLayerPoint: tap.location(in: self))
        queue.async { [self] in
            guard let device, device.isFocusPointOfInterestSupported else { return }
            change(device) {
                $0.focusPointOfInterest = point
                $0.focusMode = .continuousAutoFocus
            }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard !isFinished, viewSize.width > 0, let pixels = CMSampleBufferGetImageBuffer(buffer),
              let card = GrayImage(pixels, visibleIn: viewSize) else { return }
        do {
            let (number, frame) = try analyzer.analyze(card)
            DispatchQueue.main.async { [weak self] in self?.onFrame(frame) }
            if let number { finish { $0.onCardScanned(number) } }
        } catch {
            finish { $0.onError(error) }
        }
    }

    /// Reports only the first result.
    private func finish(_ report: @escaping (CameraView) -> Void) {
        guard !isFinished else { return }
        isFinished = true
        DispatchQueue.main.async { [weak self] in self.map(report) }
    }
}

private extension GrayImage {
    /// Copies the brightness of the card frame. The first plane of the camera image is already gray.
    init?(_ buffer: CVPixelBuffer, visibleIn view: CGSize) {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let address = CVPixelBufferGetBaseAddressOfPlane(buffer, 0) else { return nil }
        let size = CGSize(width: CVPixelBufferGetWidthOfPlane(buffer, 0), height: CVPixelBufferGetHeightOfPlane(buffer, 0))
        let area = CardFrame.area(in: size, view: view).integral.intersection(CGRect(origin: .zero, size: size))
        guard !area.isEmpty else { return nil }
        let (left, top, width, height) = (Int(area.minX), Int(area.minY), Int(area.width), Int(area.height))
        let step = CVPixelBufferGetBytesPerRowOfPlane(buffer, 0)
        let bytes = address.assumingMemoryBound(to: UInt8.self)
        let pixels = [Int32](unsafeUninitializedCapacity: width * height) { target, count in
            for y in 0..<height { for x in 0..<width { target[y * width + x] = Int32(bytes[(top + y) * step + left + x]) } }
            count = width * height
        }
        self.init(width: width, height: height, pixels: pixels)
    }
}
#endif
