import AVFoundation
import CoreVideo
import Foundation
import HandNavCore
import Vision

struct CameraDeviceInfo: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
}

final class CameraHandTracker: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let session = AVCaptureSession()

    private let processingQueue = DispatchQueue(label: "com.handnav.vision", qos: .userInteractive)
    private let handPoseRequest: VNDetectHumanHandPoseRequest = {
        let req = VNDetectHumanHandPoseRequest()
        req.maximumHandCount = 1
        return req
    }()

    private var videoInput: AVCaptureDeviceInput?
    private let videoOutput = AVCaptureVideoDataOutput()
    private var isConfigured = false

    var onFrame: (@Sendable (HandPoseSample?, Double) -> Void)?
    var onError: (@Sendable (String) -> Void)?

    static func availableCameras() -> [CameraDeviceInfo] {
        let discovery = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInWideAngleCamera, .external, .continuityCamera],
            mediaType: .video,
            position: .unspecified
        )
        return discovery.devices.map { CameraDeviceInfo(id: $0.uniqueID, name: $0.localizedName) }
    }

    func start(cameraID: String?) {
        processingQueue.async { [weak self] in
            self?.configureAndStart(cameraID: cameraID)
        }
    }

    func stop() {
        processingQueue.async { [weak self] in
            guard let self else { return }
            if self.session.isRunning {
                self.session.stopRunning()
            }
        }
    }

    func switchCamera(to cameraID: String?) {
        processingQueue.async { [weak self] in
            self?.configureAndStart(cameraID: cameraID)
        }
    }

    private func configureAndStart(cameraID: String?) {
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
            return
        }

        let targetDevice: AVCaptureDevice? = {
            if let cameraID, let matched = AVCaptureDevice(uniqueID: cameraID) {
                return matched
            }
            return AVCaptureDevice.default(for: .video)
        }()

        guard let device = targetDevice else {
            onError?("No webcam found.")
            return
        }

        session.beginConfiguration()
        if session.canSetSessionPreset(.vga640x480) {
            session.sessionPreset = .vga640x480
        }

        if let existing = videoInput {
            session.removeInput(existing)
            videoInput = nil
        }

        do {
            let input = try AVCaptureDeviceInput(device: device)
            if session.canAddInput(input) {
                session.addInput(input)
                videoInput = input
            } else {
                session.commitConfiguration()
                onError?("Could not attach camera input.")
                return
            }
        } catch {
            session.commitConfiguration()
            onError?("Camera error: \(error.localizedDescription)")
            return
        }

        if !isConfigured {
            videoOutput.videoSettings = [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ]
            videoOutput.alwaysDiscardsLateVideoFrames = true
            videoOutput.setSampleBufferDelegate(self, queue: processingQueue)
            if session.canAddOutput(videoOutput) {
                session.addOutput(videoOutput)
            }
            isConfigured = true
        }

        try? device.lockForConfiguration()
        let desiredDuration = CMTime(value: 1, timescale: 30)
        if device.activeFormat.videoSupportedFrameRateRanges.contains(where: {
            $0.minFrameDuration <= desiredDuration && desiredDuration <= $0.maxFrameDuration
        }) {
            device.activeVideoMinFrameDuration = desiredDuration
            device.activeVideoMaxFrameDuration = desiredDuration
        }
        device.unlockForConfiguration()

        session.commitConfiguration()

        if !session.isRunning {
            session.startRunning()
        }
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }

        let startTime = CFAbsoluteTimeGetCurrent()
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])

        var parsedSample: HandPoseSample?
        do {
            try handler.perform([handPoseRequest])
            if let observation = handPoseRequest.results?.first {
                let pts = try observation.recognizedPoints(.all)
                var joints: [HandJoint: JointPoint] = [:]
                joints.reserveCapacity(21)

                for (visionKey, handJoint) in Self.jointMap {
                    if let p = pts[visionKey] {
                        joints[handJoint] = JointPoint(
                            x: p.location.x,
                            y: p.location.y,
                            confidence: p.confidence
                        )
                    }
                }

                let timestamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
                let width = Double(CVPixelBufferGetWidth(pixelBuffer))
                let height = Double(CVPixelBufferGetHeight(pixelBuffer))
                let aspect = height > 0 ? (width / height) : (4.0 / 3.0)
                parsedSample = HandPoseSample(
                    timestamp: timestamp.isFinite ? timestamp : startTime,
                    joints: joints,
                    aspectRatio: aspect
                )
            }
        } catch {
            // Drop malformed frame silently to maintain frame cadence.
        }

        let latencyMs = (CFAbsoluteTimeGetCurrent() - startTime) * 1000.0
        onFrame?(parsedSample, latencyMs)
    }

    private static let jointMap: [(VNHumanHandPoseObservation.JointName, HandJoint)] = [
        (.wrist, .wrist),
        (.thumbCMC, .thumbCMC),
        (.thumbMP, .thumbMP),
        (.thumbIP, .thumbIP),
        (.thumbTip, .thumbTip),
        (.indexMCP, .indexMCP),
        (.indexPIP, .indexPIP),
        (.indexDIP, .indexDIP),
        (.indexTip, .indexTip),
        (.middleMCP, .middleMCP),
        (.middlePIP, .middlePIP),
        (.middleDIP, .middleDIP),
        (.middleTip, .middleTip),
        (.ringMCP, .ringMCP),
        (.ringPIP, .ringPIP),
        (.ringDIP, .ringDIP),
        (.ringTip, .ringTip),
        (.littleMCP, .littleMCP),
        (.littlePIP, .littlePIP),
        (.littleDIP, .littleDIP),
        (.littleTip, .littleTip)
    ]
}
