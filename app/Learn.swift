import Foundation

/// Pure: which raw number belongs to which slot after a press (tests/LearnTests.swift).
enum Learn {
    enum Result: Equatable { case raws([Int]), taken(Int) }
    /// The number another slot holds is only a guess or an older lesson: the two slots change numbers, so each number stays
    /// with one slot. In "Learn all" the slots before this one were pressed a moment ago: the same button twice is refused.
    static func assign(_ raws: [Int], slot: Int, raw: Int, all: Bool) -> Result {
        var r = raws
        if let other = r.firstIndex(of: raw), other != slot {
            if all && other < slot { return .taken(other) }
            r[other] = r[slot]
        }
        r[slot] = raw
        return .raws(r)
    }
}
