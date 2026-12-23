import Foundation
import SwiftUI

/// A line of the event log on the Device page.
public struct DeviceEvent: Identifiable, Hashable {
    public let id = UUID()
    public let timestamp: Date
    public let severity: Severity
    public let category: String
    public let message: String

    public enum Severity: String, Hashable {
        case info, warning, error

        var title: String { rawValue.capitalized }

        var color: RGB {
            switch self {
            case .info:    return Palette.secondaryText
            case .warning: return Palette.meterMid
            case .error:   return Palette.meterHigh
            }
        }
    }
}
