import Foundation

/// Recovering stereo links from the matrix.  The device has no link flag:
/// linking (here and in the original MixControl) pans an odd/even input
/// pair hard L/R at equal levels on every mix pair.
public enum LinkInference {
    /// A gain at or below this counts as silent (the device's floor is -128).
    public static let silentDb = -127.0

    /// Left channels (0, 2, 4, …) of input pairs that look linked.
    ///
    /// `gains[channel][bus]` are the matrix gains read from the device, buses
    /// in L/R order (M1, M2, M3, …).  `hasSource[channel]` is false when the
    /// channel's source is Off.  A pair counts when both channels have a
    /// source and, on every mix pair, either all four cells are silent or
    /// the pair is hard L/R (left channel only on the left bus, right channel
    /// only on the right bus) with levels within 1 dB, and at least one mix
    /// pair is audible.  Older versions sent whole dB, which could leave equal
    /// levels 1 dB apart.
    public static func linkedPairs(gains: [[Double]], hasSource: [Bool]) -> Set<Int> {
        var found = Set<Int>()
        let channels = min(gains.count, hasSource.count)
        for l in stride(from: 0, to: channels - 1, by: 2) {
            let r = l + 1
            guard hasSource[l], hasSource[r],
                  gains[l].count == gains[r].count else { continue }
            var audible = false
            var linked = true
            for pair in 0..<(gains[l].count / 2) {
                let lOnL = gains[l][pair * 2], lOnR = gains[l][pair * 2 + 1]
                let rOnL = gains[r][pair * 2], rOnR = gains[r][pair * 2 + 1]
                if [lOnL, lOnR, rOnL, rOnR].allSatisfy({ $0 <= silentDb }) { continue }
                guard lOnR <= silentDb, rOnL <= silentDb,
                      lOnL > silentDb, rOnR > silentDb,
                      abs(lOnL - rOnR) <= 1 else { linked = false; break }
                audible = true
            }
            if linked && audible { found.insert(l) }
        }
        return found
    }
}
