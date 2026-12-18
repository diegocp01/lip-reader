import SwiftUI
import AVFoundation

enum Phase: String {
    case off = "Camera off", starting = "Starting", ready = "Ready"
    case capturing = "Capturing", reading = "Reading", retry = "Try again"
}

final class Session: ObservableObject {
    let camera = Camera()
    @Published var phase: Phase = .off
    @Published var previewing = false
    @Published var mouth: CGImage?
    @Published var note = ""
    @Published var seconds = 0.0
    @Published var testing = false
    @Published var text = ""
    @Published var take: Take?
    @Published var reference = ""
    @Published var trials = [Trial]()
    @Published var results = false
    @Published var copied = false
    private var draft = ""
    private var previous: Take?
    private var engine: Engine?
    private var generation = UUID()
    private var tag: UInt32 = 0
    private var timer: Timer?
    private var idle: DispatchWorkItem?
    private var released = 0.0
    private var source: String?
    var checking = false

    var busy: Bool { [.starting, .capturing, .reading].contains(phase) }
    var finished: Bool { testing && trials.count == prompts.count }
    var prompt: String { trials.count < prompts.count ? prompts[trials.count] : "Test complete" }
    var hint: String {
        if !note.isEmpty { return note }
        switch phase {
        case .off: return "On release, Hush sends mouth video and microphone audio to OpenAI."
        case .starting: return "Checking camera and microphone access…"
        case .capturing: return "Mouth the words naturally. Release when you’re done."
        case .reading: return "Astra Fast is reading your video and audio…"
        case .ready, .retry:
            if testing && take != nil { return "Enter the words you mouthed to score the original prediction." }
            return "Hold Space or the button. Leave a beat before and after your words."
        }
    }

    func start() {
        guard !busy && !previewing else { return }
        phase = .starting
        note = ""
        let token = UUID()
        generation = token
        do { _ = try Astra.key() } catch {
            stop((error as? Problem)?.message ?? "Check your OpenAI key.")
            return
        }
        let child = Engine()
        child.checking = checking
        engine = child
        child.crop = { [weak self] id,image in
            guard let self, self.generation == token, self.tag == id, self.phase == .capturing else { return }
            self.mouth = image
        }
        child.done = { [weak self] id,raw,error in
            guard let self, self.generation == token, self.tag == id, self.phase == .reading else { return }
            self.receive(raw,error)
        }
        if checking { previewing = true; readyIfPossible(); return }
        func authorized(_ allowed: Bool, afterPrompt: Bool = false) {
            // The permission dialog briefly deactivates the app.
            DispatchQueue.main.asyncAfter(deadline: .now() + (afterPrompt ? 0.25 : 0)) { [weak self] in
                guard let self, self.generation == token else { return }
                guard allowed else {
                    self.stop("Allow Hush under Camera and Microphone in System Settings → Privacy & Security.")
                    return
                }
                guard NSApp.isActive else { self.stop(); return }
                self.camera.start { [weak self] running in
                    guard let self, self.generation == token else { return }
                    guard NSApp.isActive else { self.stop(); return }
                    guard running else { self.stop("Camera unavailable. Check the connection and try again."); return }
                    self.previewing = true
                    self.readyIfPossible()
                }
            }
        }
        Task { @MainActor [weak self] in
            var prompted = false
            for kind in [AVMediaType.video, .audio] {
                guard self?.generation == token else { return }
                if AVCaptureDevice.authorizationStatus(for:kind) == .notDetermined {
                    prompted = true
                    guard await AVCaptureDevice.requestAccess(for:kind) else { authorized(false); return }
                } else if AVCaptureDevice.authorizationStatus(for:kind) != .authorized { authorized(false); return }
            }
            authorized(true, afterPrompt:prompted)
        }
    }

    func testWithAudio(_ data: Data?) { if checking { engine?.testAudio = data } }

    private func readyIfPossible() {
        guard previewing else { return }
        NSApp.keyWindow?.makeFirstResponder(nil)
        phase = .ready
        schedule()
    }
    private func schedule(_ interval: TimeInterval = 60, message: String = "Camera paused after a minute of inactivity.") {
        idle?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.stop(message, retry: interval != 60) }
        idle = task
        DispatchQueue.main.asyncAfter(deadline: .now() + interval, execute: task)
    }

    func stop(_ message: String = "", retry: Bool = true) {
        generation = UUID()
        timer?.invalidate()
        idle?.cancel()
        source = nil
        mouth = nil
        previewing = false
        camera.stop()
        engine?.shutdown()
        engine = nil
        phase = retry && !message.isEmpty ? .retry : .off
        note = message
    }

    func begin(_ key: String) {
        guard !busy, !finished, previewing, let engine else { return }
        idle?.cancel()
        if !checking {
            do { try engine.mic.start(tag &+ 1) }
            catch { stop((error as? Problem)?.message ?? "Couldn’t start the microphone."); return }
        }
        source = key
        note = ""
        mouth = nil
        copied = false
        tag &+= 1
        seconds = 0
        phase = .capturing
        if checking { engine.send(.begin, tag) }
        else { camera.begin(engine, id: tag) }
        let start = ProcessInfo.processInfo.systemUptime
        let tick = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.seconds = ProcessInfo.processInfo.systemUptime - start
            if self.seconds >= 10 { self.release(key) }
        }
        timer = tick
        RunLoop.main.add(tick, forMode: .common)
    }

    func inject(_ frame: CMSampleBuffer) {
        guard checking && phase == .capturing else { return }
        engine?.push(frame, id: tag)
    }

    func release(_ key: String) {
        guard source == key, phase == .capturing else { return }
        released = ProcessInfo.processInfo.systemUptime
        camera.stopDelivery()
        engine?.mic.stop()
        timer?.invalidate()
        source = nil
        phase = .reading
        if checking { engine?.send(.end, tag) }
        else { camera.end(cancel: false) }
        schedule(70, message: "Reading timed out. Restart the camera to retry.")
    }

    func cancel(_ message: String = "Take cancelled.") {
        guard phase == .capturing || phase == .reading else { return }
        if phase == .reading { stop(message); return }
        timer?.invalidate()
        engine?.mic.stop()
        camera.end(cancel: true)
        tag &+= 1
        phase = .retry
        note = message
        source = nil
        mouth = nil
        schedule()
    }

    private func receive(_ prediction: String?,_ message: String?) {
        mouth = nil
        guard let raw = prediction else {
            if testing { take = nil; text = ""; reference = "" }
            phase = .retry
            note = message ?? "Try another take."
            schedule()
            return
        }
        let latency = (ProcessInfo.processInfo.systemUptime - released) * 1000
        take = Take(raw: raw, ms: Int(latency.rounded()))
        mouth = nil
        if testing {
            text = raw
            reference = ""
        } else if !raw.isEmpty {
            if let last = text.last, !last.isWhitespace { text += " " }
            text += raw
        }
        phase = raw.isEmpty ? .retry : .ready
        note = raw.isEmpty ? "No text returned. Try again." : ""
        schedule()
    }

    func changeMode(_ test: Bool) {
        guard !busy, test != testing else { return }
        swap(&text, &draft)
        swap(&take, &previous)
        testing = test
        note = ""
        copied = false
        if phase == .retry { phase = previewing ? .ready : .off }
    }
    func score() {
        guard !busy, testing, !finished, let take,
              let trial = Trial(reference, take) else { return }
        trials.append(trial)
        NSApp.keyWindow?.makeFirstResponder(nil)
        self.take = nil
        text = ""
        reference = ""
        if finished {
            stop()
            results = true
        } else {
            note = "Last take · \([trial].wer) WER · \(take.ms) ms"
        }
    }
    func reset() {
        trials = []
        reference = ""
        take = nil
        text = ""
        note = ""
    }
    func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copied = true
        DispatchQueue.main.asyncAfter(deadline: .now()+1.4) { [weak self] in self?.copied = false }
    }
}
