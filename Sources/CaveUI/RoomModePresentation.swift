public enum RoomModeKind: String, Sendable { case room, home }
public enum RoomFreshness: String, Sendable { case fresh, stale, offline }
public enum RoomAvailability: String, Sendable { case measured, estimated, stale, missing, unsupported, contradictory }
public struct RoomCapability: Identifiable, Sendable {
    public let id: String
    public let label: String
    public let displayValue: String?
    public let availability: RoomAvailability
    public init(id: String, label: String, displayValue: String?, availability: RoomAvailability) {
        self.id=id; self.label=label; self.displayValue=displayValue; self.availability=availability
    }
}
public struct RoomModeState: Sendable {
    public let mode: RoomModeKind
    public let label: String
    public let capabilities: [RoomCapability]
    public let freshness: RoomFreshness
    public init(mode: RoomModeKind, label: String, capabilities: [RoomCapability], freshness: RoomFreshness) {
        self.mode=mode; self.label=label; self.capabilities=capabilities; self.freshness=freshness
    }
}
public struct CapabilityText: Equatable, Sendable { public let value: String; public let status: String }
public enum RoomModePresentation {
    public static func capability(_ c: RoomCapability) -> CapabilityText {
        switch c.availability {
        case .measured: return .init(value:c.displayValue ?? "No reading",status:"Measured")
        case .estimated: return .init(value:c.displayValue ?? "No reading",status:"Estimated")
        case .stale: return .init(value:c.displayValue ?? "No reading",status:"Last known value")
        case .missing: return .init(value:"Not reported",status:"Missing")
        case .unsupported: return .init(value:"Not supported",status:"Unsupported")
        case .contradictory: return .init(value:"Value withheld",status:"Conflicting readings")
        }
    }
    public static func banner(_ freshness:RoomFreshness) -> String? {
        switch freshness {
        case .fresh:return nil
        case .stale:return "Stale data — values may be out of date."
        case .offline:return "Offline — values may be out of date."
        }
    }
}
