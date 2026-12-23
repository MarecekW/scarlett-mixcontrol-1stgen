import Foundation

/// Gain arithmetic for the matrix mixer, free of device and UI state.
/// Factors are linear (1 = 0 dB); no pan, balance or width makes anything
/// louder than its fader.
public enum MixGain {
    /// The lowest gain the matrix stores ("off").
    public static let floorDb: Double = -128
    public static let maxDb: Double = 6

    /// A left and a right side.
    public struct Sides: Equatable, Sendable {
        public var left: Double
        public var right: Double
        public init(left: Double, right: Double) {
            self.left = left
            self.right = right
        }
    }

    public static func factor(db: Double) -> Double {
        db <= floorDb ? 0 : pow(10, db / 20)
    }

    /// Factors of 0.0001 (−80 dB) and less are off.
    public static func db(factor: Double) -> Double {
        factor <= 0.0001 ? floorDb : 20 * log10(factor)
    }

    /// Two gains in a row; off if either is.
    public static func sum(_ a: Double, _ b: Double) -> Double {
        min(a, b) <= floorDb ? floorDb : max(floorDb, a + b)
    }

    /// Pan (-1 left … +1 right) of one channel, or balance of a stereo pair:
    /// only turns the opposite side down.
    public static func panFactors(_ pan: Double) -> Sides {
        let pan = max(-1, min(1, pan))
        return Sides(left: min(1, 1 - pan), right: min(1, 1 + pan))
    }

    /// What a stereo pair's channel sends to its own side and to the other
    /// one.  Width 1 is full stereo, 0 is mono.
    public static func widthFactors(_ width: Double) -> (own: Double, other: Double) {
        let width = max(0, min(1, width))
        return ((1 + width) / 2, (1 - width) / 2)
    }

    /// The fader level and pan that send these two gains (dB).
    public static func levelAndPan(leftDb: Double, rightDb: Double) -> (level: Double, pan: Double) {
        let left = max(floorDb, leftDb), right = max(floorDb, rightDb)
        let level = max(left, right)
        guard level > floorDb, left != right else { return (level, 0) }
        let quieter = factor(db: min(left, right) - level)
        // Below the floor means silent, whatever the louder side is at.
        let distance = min(left, right) <= floorDb ? 1 : 1 - quieter
        return (level, left > right ? -distance : distance)
    }
}
