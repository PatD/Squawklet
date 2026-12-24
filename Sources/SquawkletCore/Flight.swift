import Foundation

/// What to call a plane: short for the menu bar, longer for the open view.
public struct Flight: Equatable, Sendable {
    public var code: String
    public var number: String
    public var title: String
    public var typeName: String
    public var isAirline: Bool

    public init(_ plane: Aircraft, lookup: Lookup?) {
        let type = Self.friendlyType(plane)
        typeName = type ?? "Aircraft type unknown"
        if let call = plane.callsign, call.count > 3, let airline = lookup?.airline(icao: String(call.prefix(3))),
           call.dropFirst(3).first?.isNumber == true, call != plane.registration?.replacingOccurrences(of: "-", with: "") {
            let digits = String(call.dropFirst(3))
            code = plane.military ? String(call.prefix(3)) : airline.code
            number = code + digits
            title = airline.name + " " + digits
            isAirline = true
        } else {
            code = plane.military ? "MIL" : plane.type ?? "PVT"
            number = plane.callsign ?? plane.registration ?? code
            title = type ?? plane.callsign ?? plane.registration ?? "Unidentified"
            isAirline = false
        }
    }

    /// The line under the title: the type for an airline, whose title is the flight, and the registration or callsign for anyone else.
    public var subtitle: String {
        isAirline ? typeName : number == code || number == title ? "Private or unlisted" : number
    }

    static func friendlyType(_ plane: Aircraft) -> String? {
        if let t = plane.type, let known = common[t] { return known }
        guard let raw = plane.typeName else { return plane.type }
        var words = raw.split(separator: " ").map(String.init)
        // Feeds shout the maker's name: "CESSNA 172 Skyhawk".
        if let maker = words.first, maker.count > 3, maker == maker.uppercased() { words[0] = maker.capitalized }
        return words.joined(separator: " ")
    }

    static let common: [String: String] = [
        "A20N": "Airbus A320neo", "A21N": "Airbus A321neo", "A19N": "Airbus A319neo", "A318": "Airbus A318", "A319": "Airbus A319",
        "A320": "Airbus A320", "A321": "Airbus A321", "A332": "Airbus A330-200", "A333": "Airbus A330-300", "A339": "Airbus A330-900neo",
        "A306": "Airbus A300", "A359": "Airbus A350-900", "A35K": "Airbus A350-1000", "A388": "Airbus A380",
        "BCS1": "Airbus A220-100", "BCS3": "Airbus A220-300", "B712": "Boeing 717", "B733": "Boeing 737-300", "B737": "Boeing 737-700",
        "B738": "Boeing 737-800", "B739": "Boeing 737-900", "B37M": "Boeing 737 MAX 7", "B38M": "Boeing 737 MAX 8", "B39M": "Boeing 737 MAX 9",
        "B744": "Boeing 747-400", "B748": "Boeing 747-8", "B752": "Boeing 757-200", "B753": "Boeing 757-300", "B762": "Boeing 767-200",
        "B763": "Boeing 767-300", "B764": "Boeing 767-400", "B772": "Boeing 777-200", "B77L": "Boeing 777-200LR", "B77W": "Boeing 777-300ER",
        "B788": "Boeing 787-8", "B789": "Boeing 787-9", "B78X": "Boeing 787-10", "MD11": "McDonnell Douglas MD-11",
        "CRJ2": "Bombardier CRJ200", "CRJ7": "Bombardier CRJ700", "CRJ9": "Bombardier CRJ900", "E170": "Embraer E170", "E75L": "Embraer E175",
        "E75S": "Embraer E175", "E190": "Embraer E190", "E195": "Embraer E195", "E290": "Embraer E190-E2", "E295": "Embraer E195-E2",
        "E135": "Embraer ERJ-135", "E145": "Embraer ERJ-145", "DH8D": "Dash 8 Q400", "AT76": "ATR 72-600", "AT72": "ATR 72",
        "C172": "Cessna 172", "C182": "Cessna 182", "C150": "Cessna 150", "C152": "Cessna 152", "C206": "Cessna 206", "C208": "Cessna Caravan",
        "SR20": "Cirrus SR20", "SR22": "Cirrus SR22", "S22T": "Cirrus SR22T", "P28A": "Piper Cherokee", "PA44": "Piper Seminole", "DA40": "Diamond DA40",
        "DA42": "Diamond DA42", "BE36": "Beechcraft Bonanza", "BE20": "Beechcraft King Air 200", "B350": "Beechcraft King Air 350", "PC12": "Pilatus PC-12",
        "PC24": "Pilatus PC-24", "C56X": "Cessna Citation Excel", "C68A": "Cessna Citation Latitude", "C700": "Cessna Citation Longitude",
        "E55P": "Embraer Phenom 300", "CL35": "Bombardier Challenger 350", "GLF4": "Gulfstream IV", "GLF5": "Gulfstream V", "GLF6": "Gulfstream G650",
        "C130": "C-130 Hercules", "C30J": "C-130J Super Hercules", "C17": "C-17 Globemaster", "K35R": "KC-135 Stratotanker", "V22": "V-22 Osprey",
        "H60": "Black Hawk", "R44": "Robinson R44", "EC35": "Airbus H135", "B407": "Bell 407",
    ]

    /// Drawn with straight wings and a propeller-plane tail.
    public static func isSmall(_ plane: Aircraft) -> Bool {
        guard let t = plane.type else { return (plane.speedKnots ?? 300) < 180 && (plane.altitudeFeet ?? 30000) < 12000 }
        return ["C1", "C2", "P28", "PA", "SR2", "S22T", "DA4", "DA2", "BE3", "BE2", "BE5", "B350", "M20", "RV", "PC12", "AT4", "AT7", "DH8"].contains { t.hasPrefix($0) } && t != "C25A" && t != "C25B" && t != "C25C" && t != "C25M"
    }
}
