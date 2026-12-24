/// A plane declaring trouble, by transponder code or the emergency field in its broadcast.
public enum Emergency: String, Sendable, CaseIterable {
    case general, radio, hijack, fuel, downed

    public init?(squawk: String?, field: String?) {
        switch squawk {
        case "7500": self = .hijack
        case "7600": self = .radio
        case "7700": self = .general
        default:
            // "lifeguard" marks a medical flight with priority, not a plane in trouble.
            switch field?.lowercased() {
            case "general": self = .general
            case "nordo": self = .radio
            case "unlawful": self = .hijack
            case "minfuel": self = .fuel
            case "downed": self = .downed
            default: return nil
            }
        }
    }

    public var title: String {
        switch self {
        case .general: return "Emergency declared"
        case .radio: return "Radio failure"
        case .hijack: return "Unlawful interference"
        case .fuel: return "Low fuel declared"
        case .downed: return "Downed aircraft signal"
        }
    }

    /// The transponder code pilots dial for it, where there is one.
    public var code: String? {
        switch self {
        case .general: return "7700"
        case .radio: return "7600"
        case .hijack: return "7500"
        default: return nil
        }
    }
}
