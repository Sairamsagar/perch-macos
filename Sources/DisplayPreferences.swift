import AppKit
import ColorSync

/// Where a strip sits on a display without a camera cutout. Both values run
/// from 0 to 1 across the room left around the strip, with y measured from the
/// top, so a saved spot survives a new resolution, scale or arrangement.
struct StripAnchor: Codable, Equatable {
    var x: Double
    var y: Double

    init(x: Double, y: Double) {
        self.x = min(1,max(0,x.isFinite ? x:0.5))
        self.y = min(1,max(0,y.isFinite ? y:0))
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy:CodingKeys.self)
        self.init(x:try values.decode(Double.self,forKey:.x),y:try values.decode(Double.self,forKey:.y))
    }

    static let presets: [(name: String, anchor: StripAnchor?)] = [
        ("Top center",nil),
        ("Top left",StripAnchor(x:0,y:0)), ("Top right",StripAnchor(x:1,y:0)),
        ("Middle left",StripAnchor(x:0,y:0.5)), ("Middle right",StripAnchor(x:1,y:0.5)),
        ("Bottom left",StripAnchor(x:0,y:1)), ("Bottom center",StripAnchor(x:0.5,y:1)), ("Bottom right",StripAnchor(x:1,y:1))
    ]

    static func name(_ anchor: StripAnchor?) -> String {
        presets.first { $0.anchor == anchor }?.name ?? "Custom spot"
    }
}

enum StripVisibility: String, Codable, CaseIterable {
    case always, active, hidden
    var label: String {
        switch self {
        case .always: return "Always show"
        case .active: return "When busy"
        case .hidden: return "Hide"
        }
    }
}

/// How much of a display without a camera the open panel takes.
enum PanelSize: String, CaseIterable {
    case standard = "Standard", larger = "Larger", smaller = "Smaller"
}

struct DisplayPreference: Codable, Equatable {
    var visibility = StripVisibility.always
    var anchor: StripAnchor?
    /// Nil keeps the original tray size and decodes preferences saved before this choice.
    var roomy: Bool?
    /// A lower, narrower tray. `roomy` wins if both are set.
    var small: Bool?
    var size: PanelSize {
        get { roomy == true ? .larger:small == true ? .smaller:.standard }
        set { roomy = newValue == .larger ? true:nil;small = newValue == .smaller ? true:nil }
    }
}

/// Keyed by the display's own UUID. A CGDirectDisplayID can change after a
/// reconnect, so it would forget or swap positions between monitors.
struct DisplayPreferences: Codable, Equatable {
    private(set) var displays = [String:DisplayPreference]()
    static let storageKey = "displayPreferences"

    subscript(key: String) -> DisplayPreference {
        get { displays[key] ?? DisplayPreference() }
        set { displays[key] = newValue == DisplayPreference() ? nil:newValue }
    }

    static func read(_ defaults: UserDefaults = .standard) -> Self {
        guard let data = defaults.data(forKey:storageKey) else {return Self()}
        return (try? JSONDecoder().decode(Self.self,from:data)) ?? Self()
    }

    func save(_ defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else {return}
        defaults.set(data,forKey:Self.storageKey)
    }
}

/// One connected display as Settings lists it, including hidden ones.
struct ConnectedDisplay: Identifiable, Equatable {
    let key: String
    let name: String
    let movable: Bool
    var id: String { key }

    /// Two monitors of one model can report the same UUID. Number the repeats
    /// so each still has its own position.
    static func unique(_ keys: [String]) -> [String] {
        var seen = [String:Int]()
        return keys.map { key in
            let count = seen[key,default:0]+1
            seen[key] = count
            return count == 1 ? key:key+"#\(count)"
        }
    }

    static func hardwareKey(_ id: CGDirectDisplayID) -> String {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue(),
              let text = CFUUIDCreateString(nil,uuid) as String? else {
            return "\(CGDisplayVendorNumber(id))-\(CGDisplayModelNumber(id))-\(CGDisplaySerialNumber(id))"
        }
        return text
    }
}
