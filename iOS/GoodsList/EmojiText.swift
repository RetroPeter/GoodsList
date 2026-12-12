import Foundation

/// The first emoji anywhere in an item text becomes the item's picture, exactly
/// like on the server (server/app/emojis.py, split_emoji). Applied here too, so
/// a picked or typed emoji shows as the picture at once: offline, while the
/// change waits to be sent, and in lists kept only on this device.
enum EmojiText {
    // Code points that start an emoji: symbols & pictographs, dingbats,
    // misc symbols/technical, arrows block (same ranges as the server).
    private static let starts: [ClosedRange<UInt32>] = [0x1F000...0x1FAFF, 0x2600...0x27BF, 0x2300...0x23FF, 0x2B00...0x2BFF]
    private static let regional: ClosedRange<UInt32> = 0x1F1E6...0x1F1FF // two of them form a flag
    private static let skinTone: ClosedRange<UInt32> = 0x1F3FB...0x1F3FF
    private static let vs16: UInt32 = 0xFE0F
    private static let zwj: UInt32 = 0x200D

    private static func isStart(_ cp: UInt32) -> Bool { starts.contains { $0.contains(cp) } }

    /// (emoji, text without it); (nil, text) when there is none. Further emojis stay in the text.
    static func split(_ text: String) -> (emoji: String?, text: String) {
        let scalars = Array(text.unicodeScalars)
        let cps = scalars.map(\.value)
        var i = 0
        while i < cps.count {
            let cp = cps[i]
            var end: Int
            if regional.contains(cp) {
                end = i + 1 < cps.count && regional.contains(cps[i + 1]) ? i + 2 : i + 1
            } else if isStart(cp) {
                end = i + 1
                while end < cps.count {
                    let next = cps[end]
                    if next == vs16 || skinTone.contains(next) {
                        end += 1
                    } else if next == zwj, end + 1 < cps.count, isStart(cps[end + 1]) {
                        end += 2
                    } else {
                        break
                    }
                }
            } else {
                i += 1
                continue
            }
            func string(_ range: Range<Int>) -> String { String(String.UnicodeScalarView(scalars[range])) }
            let rest = (string(0..<i) + " " + string(end..<cps.count))
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            return (string(i..<end), rest)
        }
        return (nil, text)
    }
}
