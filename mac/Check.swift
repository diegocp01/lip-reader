import AppKit
import AVFoundation

// Development-only input selected by an explicit launch argument. The real
// camera and microphone stay off. The two moving samples use the live API.
@MainActor func runCheck(_ s: Session) {
    guard let index = CommandLine.arguments.firstIndex(of:"--self-test"),
          index+1 < CommandLine.arguments.count else { exit(2) }
    let directory = URL(fileURLWithPath: CommandLine.arguments[index+1])
    s.checking = true
    Task { @MainActor in
        @MainActor func inspect(_ name: String) async throws {
            guard let path = ProcessInfo.processInfo.environment["HUSH_TEST_DIR"] else { return }
            try await Task.sleep(nanoseconds: 350_000_000)
            guard s.checking, let view = NSApp.windows.first(where: { $0.isVisible && $0.contentView != nil && $0.frame.width > 800 })?.contentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
            view.cacheDisplay(in: view.bounds, to: rep)
            let url = URL(fileURLWithPath: path).appendingPathComponent(name+".png")
            try rep.representation(using: .png, properties: [:])?.write(to: url)
        }
        @MainActor func waitFor(_ predicate: () -> Bool) async throws {
            for _ in 0..<3600 {
                if predicate() { return }
                if s.phase == .retry { throw CheckError.rejected(s.note) }
                try await Task.sleep(nanoseconds: 20_000_000)
            }
            throw CheckError.timeout
        }
        do {
            try await inspect("native-off")
            let start = ProcessInfo.processInfo.systemUptime
            s.start()
            try await waitFor { s.phase == .ready }
            print("Startup",ProcessInfo.processInfo.systemUptime-start)
            let audio = try Data(contentsOf: directory.appendingPathComponent("quiet.f32"))
            let benchmark = CommandLine.arguments.contains("--benchmark")
            let samples = ["still-frontal", "frontal", "frontal"] + (benchmark ? ["frontal","frontal","frontal"] : [])
            for test in samples {
                let asset = AVURLAsset(url: directory.appendingPathComponent(test+".mp4"))
                let tracks = try await asset.load(.tracks)
                guard tracks.count == 1, tracks[0].mediaType == .video else { throw CheckError.fixture }
                let reader = try AVAssetReader(asset:asset)
                let output = AVAssetReaderTrackOutput(track:tracks[0],
                    outputSettings:[kCVPixelBufferPixelFormatTypeKey as String:kCVPixelFormatType_32BGRA])
                reader.add(output)
                guard reader.startReading() else { throw CheckError.fixture }
                s.text = ""
                s.take = nil
                s.testWithAudio(s.testing ? audio : nil)
                s.begin("check")
                var frames = 0
                var inset = false
                let began = ProcessInfo.processInfo.systemUptime
                while let frame = output.copyNextSampleBuffer() {
                    s.inject(frame)
                    frames += 1
                    let delay = began + Double(frames)*0.04 - ProcessInfo.processInfo.systemUptime
                    if delay > 0 { try await Task.sleep(nanoseconds: UInt64(delay*1e9)) }
                    inset = inset || s.mouth != nil
                }
                s.release("check")
                try await waitFor { s.phase == .retry || s.phase == .ready }
                print(test, frames, s.phase.rawValue, s.text, s.take?.ms ?? 0, "ms", s.note)
                guard inset, s.mouth == nil, frames == 35 else { throw CheckError.crop }
                if test == "frontal" {
                    guard s.phase == .ready, !s.text.isEmpty else { throw CheckError.fixture }
                    if s.testing {
                        if s.trials.isEmpty { try await inspect("native-test") }
                        let before = s.trials.count
                        s.text = "edited"
                        s.reference = s.take!.raw
                        s.score()
                        guard s.trials.count == before+1, s.trials[before].errors == 0 else { throw CheckError.scoring }
                    } else { s.changeMode(true) }
                } else {
                    guard s.text.isEmpty, s.phase == .retry, s.note.contains("movement") else { throw CheckError.fixture }
                }
            }
            if benchmark {
                let warm = Array(s.trials.dropFirst())
                print("Warm release-to-text median",warm.median,"ms")
            }
            let mockTrials = prompts.map { Trial($0, Take(raw:$0,ms:400))! }
            guard mockTrials.count == 12, mockTrials.median == 400,
                  mockTrials.allSatisfy({ $0.errors == 0 }) else { throw CheckError.scoring }
            for answer in [["model":Astra.model,"service_tier":"default","status":"completed"],
                           ["model":"other","service_tier":"fast","status":"completed"]] {
                do { try Astra.check(answer); throw CheckError.fixture }
                catch is Problem { continue }
            }
            guard Trial("pat", Take(raw:"BAT",ms:0))?.errors == 1,
                  Trial("I'll go",Take(raw:"I’LL GO.",ms:0))?.errors == 0 else { throw CheckError.scoring }
            print("Native silent and quiet-audio request checks passed.")
            s.stop()
            exit(0)
        } catch {
            print("Check failed", error)
            s.stop()
            exit(1)
        }
    }
}
private enum CheckError: Error { case fixture, crop, timeout, scoring, rejected(String) }
