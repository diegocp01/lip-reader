// Offline contract test. This executable never opens a device or the network.
import Foundation

@main struct ReadPlanTests {
    struct Invalid: Error {}
    static func ensure(_ condition: Bool) throws { if !condition { throw Invalid() } }

    static func main() async throws {
        var requestCount = 0
        var tag = 0
        var hasAudio = true
        var expected = 0
        var downgrade = false

        func mock(_ body: JSON) async throws -> JSON {
            requestCount += 1
            try ensure(body["model"] as? String == "gpt-6.3-astra")
            try ensure(body["service_tier"] as? String == "fast")
            try ensure(body["store"] as? Bool == false)
            let items = body["input"] as! [JSON]
            let result: JSON
            if items.count == 1 {
                try ensure(body["tool_choice"] as? String == "required")
                result = ["type":"video_read_call","call_id":"test","execution":"client",
                          "video_id":"take","start_seconds":0,"end_seconds":10,
                          "modalities":hasAudio ? ["audio","frames"] : ["frames"],
                          "frames":["fps":25,"size":["width":256,"height":256]] as JSON]
            } else {
                try ensure(items.count == 3 && items[1]["type"] as? String == "video_read_call")
                try ensure(items[2]["type"] as? String == "video_read_call_output")
                let media = items[2]["output"] as! JSON
                guard let frames = media["frames"] as? [JSON] else { throw Invalid() }
                try ensure(frames.count == expected)
                let prefix = "data:image/jpeg;base64,"
                for (i,item) in frames.enumerated() {
                    try ensure(item["image_url"] as? String == prefix + Data([UInt8(tag),UInt8(i)]).base64EncodedString())
                    try ensure(item["timestamp_seconds"] as? Double == Double(i)/25)
                }
                if hasAudio {
                    let sound = media["audio"] as! JSON
                    let b64 = (sound["audio_url"] as! String).split(separator:",").last!
                    let wav = Data(base64Encoded:String(b64))!
                    try ensure(wav.dropFirst(44) == Data(repeating:UInt8(tag),count:expected*1920))
                } else { try ensure(media["audio"] == nil) }
                result = ["type":"message","content":[["type":"output_text","text":"result-\(tag)"]]]
            }
            let response: JSON = ["model":Astra.model,"service_tier":downgrade ? "default":"fast",
                    "status":"completed","output":[result]]
            let data = try JSONSerialization.data(withJSONObject:response)
            return try JSONSerialization.jsonObject(with:data) as! JSON
        }

        func run(_ count: Int, _ sound: Bool, _ rounds: Int) async throws {
            tag += 1
            hasAudio = sound
            expected = count
            let frames = (0..<count).map { Snapshot(time:Double($0)/25,jpeg:Data([UInt8(tag),UInt8($0)])) }
            let clip = Clip(frames:frames, duration:Double(count)/25,
                            pcm:sound ? Data(repeating:UInt8(tag),count:count*1920) : Data())
            let prior = requestCount
            let prediction = try await Astra.read(clip,transport:mock)
            try ensure(prediction.text == "result-\(tag)" && prediction.rounds == rounds)
            try ensure(requestCount-prior == rounds)
        }

        try await run(35,true,2)
        try await run(250,true,1)
        try await run(15,true,1)
        try await run(35,false,2)
        try await run(61,false,1)
        try await run(75,true,1)
        downgrade = true
        do { try await run(31,true,1); throw Invalid() } catch is Problem {}
        downgrade = false
        try await run(49,true,2)
        print("PASS: current media only, variable lengths, isolated audio modes, Fast tier and cache invalidation.")
    }
}
