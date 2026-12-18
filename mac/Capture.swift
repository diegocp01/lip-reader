import AppKit
import AVFoundation
import SwiftUI
import Vision

// Match audio and video by host-clock time. Keep at most one short take.
// AVAudioEngine's input tap is installed only while a button is held.
final class Microphone {
    private let system = AVAudioEngine()
    private let lock = NSLock()
    private var samples = [Float]()
    private var epoch = 0.0
    private var rate = 0.0
    private var installed = false
    private var token: UInt32?
    private var released = Double.infinity

    func start(_ id: UInt32) throws {
        let node = system.inputNode
        let fmt = node.outputFormat(forBus:0)
        guard fmt.channelCount > 0, fmt.sampleRate > 0, fmt.commonFormat == .pcmFormatFloat32 else {
            throw Problem("Connect a microphone and try again.")
        }
        lock.withLock {
            samples = []
            rate = fmt.sampleRate
            token = id
            released = .infinity
        }
        node.installTap(onBus:0,bufferSize:1024,format:nil) { [weak self] buffer,time in
            guard let self, let src = buffer.floatChannelData?[0], time.isHostTimeValid else { return }
            self.lock.withLock {
                guard self.token == id else { return }
                if self.samples.isEmpty { self.epoch = AVAudioTime.seconds(forHostTime:time.hostTime) }
                let count = min(Int(buffer.frameLength),Int(11*self.rate)-self.samples.count)
                if count > 0 { self.samples.append(contentsOf:UnsafeBufferPointer(start:src,count:count)) }
            }
        }
        installed = true
        do { try system.start() } catch { stop(); throw Problem("Microphone unavailable. Check the input device.") }
    }

    func stop() {
        guard installed else { return }
        lock.withLock { token = nil; released = CMClockGetTime(CMClockGetHostTimeClock()).seconds }
        system.inputNode.removeTap(onBus:0)
        system.stop()
        installed = false
    }
    func clear() { lock.withLock { samples = []; rate = 0 } }

    // Limit gain to 30 dB. No voice activation, noise gate or transcription.
    static func normalize(_ samples: [Float]) -> Data {
        let peak = samples.reduce(Float(0)) { max($0,abs($1)) }
        let gain: Float = min(31.62, 0.88 / max(peak,0.00001))
        let words = samples.map { Int16(clamping:Int(($0*gain*32767).rounded())).littleEndian }
        return words.withUnsafeBytes { Data($0) }
    }
    func injectTestAudio(_ track: Data, start: Double) throws {
        guard track.count == 67200*4 else { throw Problem("Wrong test audio size.") }
        lock.withLock {
            samples = track.withUnsafeBytes { raw in
                (0..<67200).map { raw.loadUnaligned(fromByteOffset:$0*4,as:Float.self) }
            }
            rate = 48000
            epoch = start
            released = start + 1.4
        }
    }

    func finish(start: Double, duration: Double) throws -> Data {
        try lock.withLock {
            defer { samples = []; rate = 0 }
            guard rate > 0 else { throw Problem("No microphone samples. Check your Mac’s sound input.") }
            let n = Int((duration*Double(Clip.rate)).rounded())
            var mono = [Float](repeating:0,count:n)
            var available = 0
            for i in 0..<n {
                let t = start + Double(i)/Double(Clip.rate)
                let x = (t-epoch)*rate
                guard t < released, x >= 0, x < Double(samples.count-1) else { continue }
                let j = Int(x)
                if rate == 48000 && j > 0 {
                    mono[i] = (samples[j-1] + 2*samples[j] + samples[j+1])*0.25
                } else {
                    mono[i] = samples[j]+(samples[j+1]-samples[j])*Float(x-Double(j))
                }
                available += 1
            }
            guard available > n/2 else { throw Problem("Too little synchronized audio. Hold a beat before and after.") }
            return Self.normalize(mono)
        }
    }
}

final class MouthTracker {
    private let context = CIContext(options: [.cacheIntermediates:false])
    private var frames = [Snapshot]()
    private var shapes = [[Double]]()
    private var center: CGPoint?
    private var scale = 0.0
    private var missed = 0
    private var failure: Problem?
    private(set) var start: Double?

    func push(_ sample: CMSampleBuffer, at stamp: Double) -> CGImage? {
        guard failure == nil, let buffer = CMSampleBufferGetImageBuffer(sample) else { return nil }
        guard stamp.isFinite else { return nil }
        if let first = start, let last = frames.last {
            if stamp-first-last.time < 0.015 || stamp-first >= 10 { return nil }
            if stamp-first-last.time > 0.24 { failure = Problem("Camera froze. Try brighter light."); return nil }
        }
        do {
            let request = VNDetectFaceLandmarksRequest()
            try VNImageRequestHandler(cvPixelBuffer:buffer,orientation:.up,options:[:]).perform([request])
            guard let faces = request.results, faces.count == 1, let face = faces.first,
                  let lips = face.landmarks?.outerLips, let inner = face.landmarks?.innerLips,
                  let left = face.landmarks?.leftEye, let right = face.landmarks?.rightEye else {
                missed += 1
                if missed > 2 || (request.results?.count ?? 0) > 1 { failure = Problem("Center one face with your whole mouth visible.") }
                return nil
            }
            let image = CIImage(cvPixelBuffer:buffer)
            let size = image.extent.size
            func rect(_ region: VNFaceLandmarkRegion2D) -> CGRect {
                region.pointsInImage(imageSize:size).reduce(CGRect.null) { $0.union(CGRect(origin:$1,size:.zero)) }
            }
            let a = rect(left), b = rect(right), outer = rect(lips), gap = rect(inner)
            let eyes = hypot(b.midX-a.midX,b.midY-a.midY)
            guard eyes > 36, outer.width > 22, outer.height > 0, gap.height.isFinite,
                  image.extent.contains(outer.insetBy(dx:-eyes*0.12,dy:-eyes*0.12)) else {
                throw Problem("Move closer and keep your entire mouth in view.")
            }
            guard abs(face.yaw?.doubleValue ?? 0) < 0.55 else { throw Problem("Look straight at the camera.") }
            let now = CGPoint(x:outer.midX,y:outer.midY)
            let last = center ?? now
            let c = CGPoint(x:last.x*0.36+now.x*0.64,y:last.y*0.36+now.y*0.64)
            center = c
            scale = scale == 0 ? eyes : 0.75*scale+0.25*eyes
            let side = min(scale*1.80,min(size.width,size.height))
            let x = min(max(c.x-side/2,0),size.width-side)
            let y = min(max(c.y-side/2,0),size.height-side)
            let bounds = CGRect(x:x,y:y,width:side,height:side)
            guard bounds.contains(outer) else { throw Problem("Keep your mouth centered.") }
            let factor = CGFloat(Snapshot.side)/side
            let crop = image.cropped(to:bounds).transformed(by:CGAffineTransform(translationX:-x,y:-y))
                       .transformed(by:CGAffineTransform(scaleX:factor,y:factor))
            guard let cg = context.createCGImage(crop,from:CGRect(x:0,y:0,width:Snapshot.side,height:Snapshot.side)) else {
                throw Problem("Couldn’t prepare the mouth video.")
            }
            if start == nil { start = stamp }
            frames.append(Snapshot(time:stamp-start!,jpeg:try Snapshot.encode(cg)))
            shapes.append([gap.height/eyes,outer.height/eyes,outer.width/eyes])
            return cg
        } catch { failure = error as? Problem ?? Problem("Couldn’t track your lips. Try again."); return nil }
    }
    func finish() throws -> ([Snapshot], Double, Double) {
        if let failure { throw failure }
        guard let start, let last = frames.last, last.time > 0.31, frames.count >= 7 else {
            throw Problem("Hold a little longer and keep your mouth in view.")
        }
        let duration = min(10, last.time + min(0.067,last.time/Double(frames.count-1)))
        guard Double(frames.count)/duration >= 12 else { throw Problem("Too few frames. Try better light.") }
        func span(_ k: Int) -> Double {
            let values = shapes.map { $0[k] }.sorted()
            return values[values.count-1-values.count/20] - values[values.count/20]
        }
        guard span(0) > 0.045 || (span(1) > 0.048 && span(2) > 0.064) else {
            throw Problem("No clear lip movement. Try mouthing the words more distinctly.")
        }
        return (frames,start,duration)
    }
}

final class Engine {
    enum Op { case begin,end,cancel }
    let mic = Microphone()
    private var tracker: MouthTracker?
    private var current: UInt32 = 0
    private var job: Task<Void,Never>?
    var checking = false
    var testAudio: Data?
    var crop: ((UInt32,CGImage) -> Void)?
    var done: ((UInt32,String?,String?) -> Void)?

    // These operations run serially on the video queue (main for fixtures).
    func push(_ frame: CMSampleBuffer,id: UInt32, at hostTime: Double? = nil) {
        guard id == current, let image = tracker?.push(frame,at:hostTime ?? frame.presentationTimeStamp.seconds) else { return }
        DispatchQueue.main.async { [weak self] in self?.crop?(id,image) }
    }
    func send(_ op: Op,_ id: UInt32) {
        if op == .begin { current = id; tracker = MouthTracker(); return }
        guard current == id else { return }
        defer { tracker = nil }
        guard op == .end else { mic.clear(); return }
        do {
            guard let (frames,start,duration) = try tracker?.finish() else { throw Problem("Try another take.") }
            let sound: Data
            if checking && testAudio == nil {
                sound = Data()
            } else {
                if checking, let testAudio { try mic.injectTestAudio(testAudio,start:start) }
                sound = try mic.finish(start:start,duration:duration)
            }
            let clip = Clip(frames:frames,duration:duration,pcm:sound)
            DispatchQueue.main.async { [weak self] in self?.read(clip,id) }
        } catch {
            mic.clear()
            let text = (error as? Problem)?.message ?? "Couldn’t read this take."
            DispatchQueue.main.async { [weak self] in self?.done?(id,nil,text) }
        }
    }

    private func read(_ clip: Clip,_ id: UInt32) {
        guard done != nil else { return }
        job = Task { @MainActor [weak self] in
            do {
                let prediction = try await Astra.read(clip)
                try Task.checkCancellation()
                if self?.checking == true { print(Astra.model,"fast",prediction) }
                self?.done?(id,prediction.text,nil)
            } catch {
                guard !Task.isCancelled else { return }
                self?.done?(id,nil,(error as? Problem)?.message ?? "Couldn’t reach OpenAI. Check your connection.")
            }
        }
    }
    func shutdown() {
        crop = nil
        done = nil
        job?.cancel()
        job = nil
        mic.stop()
        mic.clear()
    }
}

final class Camera: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "Hush.camera", qos: .userInitiated)
    private let output = AVCaptureVideoDataOutput()
    private var active: (Engine, UInt32)?
    private var began = 0.0
    private let gate = NSLock()
    private var holding = false

    func start(_ callback: @escaping (Bool) -> Void) {
        queue.async { [self] in
            func reply(_ value: Bool) { DispatchQueue.main.async { callback(value) } }
            if session.inputs.isEmpty {
                guard let device = AVCaptureDevice.default(for: .video),
                      let input = try? AVCaptureDeviceInput(device: device),
                      session.canAddInput(input), session.canAddOutput(output) else {
                    reply(false)
                    return
                }
                session.beginConfiguration()
                session.addInput(input)
                if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
                else { session.sessionPreset = .medium }
                output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
                output.alwaysDiscardsLateVideoFrames = true
                session.addOutput(output)
                session.commitConfiguration()
            }
            if !session.isRunning { session.startRunning() }
            reply(session.isRunning)
        }
    }

    func begin(_ engine: Engine, id: UInt32) {
        let now = CMClockGetTime(CMClockGetHostTimeClock()).seconds
        gate.withLock { holding = true }
        queue.async { [self] in
            began = now
            active = (engine, id)
            engine.send(.begin, id)
            output.setSampleBufferDelegate(self, queue: queue)
        }
    }
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer,
                       from connection: AVCaptureConnection) {
        guard let (engine, id) = active, gate.withLock({ holding }),
              let clock = session.synchronizationClock else { return }
        // Match AVAudioTime.hostTime even if the camera uses a device clock.
        let pts = CMSyncConvertTime(sampleBuffer.presentationTimeStamp, from:clock, to:CMClockGetHostTimeClock()).seconds
        guard pts >= began else { return }
        autoreleasepool { engine.push(sampleBuffer, id:id, at:pts) }
    }
    func stopDelivery() { gate.withLock { holding = false } }
    func end(cancel: Bool) {
        stopDelivery()
        queue.async { [self] in
            output.setSampleBufferDelegate(nil, queue: nil)
            guard let (engine, id) = active else { return }
            active = nil
            engine.send(cancel ? .cancel : .end, id)
        }
    }
    func stop() {
        end(cancel: true)
        queue.async { [self] in if session.isRunning { session.stopRunning() } }
    }
}

struct Preview: NSViewRepresentable {
    let session: AVCaptureSession
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        if let link = preview.connection, link.isVideoMirroringSupported {
            link.automaticallyAdjustsVideoMirroring = false
            link.isVideoMirrored = true
        }
        view.layer = preview
        view.wantsLayer = true
        return view
    }
    func updateNSView(_ view: NSView, context: Context) {}
}
