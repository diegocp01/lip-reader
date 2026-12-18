import Foundation

let prompts = ["Can you hear me?", "Please send me the file.", "Let's meet after lunch.",
               "I'll call you back.", "Is the room available?", "The meeting starts at ten.",
               "I need a few minutes.", "Can we move this to Friday?", "Thank you for your help.",
               "See you tomorrow.", "pat", "bat"]

struct Take {
    let raw: String
    let ms: Int
}
struct Trial: Identifiable {
    let id = UUID()
    let intended: String
    let take: Take
    let errors: Int
    let count: Int

    static func tokens(_ text: String) -> [Substring] {
        text.precomposedStringWithCompatibilityMapping.lowercased()
            .filter { !["'", "‘", "’"].contains($0) }
            .split { !$0.isLetter && !$0.isNumber }
    }

    init?(_ reference: String, _ prediction: Take) {
        let words = Self.tokens(reference)
        guard !words.isEmpty else { return nil }
        intended = reference
        take = prediction
        count = words.count
        var row = Array(0...words.count)
        for word in Self.tokens(prediction.raw) {
            var diagonal = row[0]
            row[0] += 1
            for j in 1...words.count {
                let above = row[j]
                row[j] = word == words[j - 1] ? diagonal : 1 + min(above, diagonal, row[j - 1])
                diagonal = above
            }
        }
        errors = row[words.count]
    }
}

extension Array where Element == Trial {
    var wer: String {
        let n = reduce(0) { $0 + $1.count }
        if n == 0 { return "—" }
        return String(format:"%.1f%%", 100 * Double(reduce(0) { $0 + $1.errors }) / Double(n))
    }
    var median: Int {
        guard !isEmpty else { return 0 }
        let times = map { $0.take.ms }.sorted()
        return (times[count/2] + times[(count-1)/2] + 1) / 2
    }
}
