import Foundation

/// Everything Daybreak keeps, in one file. Not encrypted.
public struct Backup: Codable, Equatable, Sendable {
    public enum Problem: String, LocalizedError, Sendable {
        case foreign = "This is not a Daybreak backup."
        case newer = "This backup comes from a newer version of Daybreak. Update the app first."
        case damaged = "This backup is damaged and was not loaded."
        public var errorDescription: String? { rawValue }
    }
    public enum Place: String, Codable, Sendable { case picture, sound }
    public struct File: Codable, Equatable, Sendable {
        public var place: Place, name: String, data: Data
        public init(place: Place, name: String, data: Data) { self.place = place; self.name = name; self.data = data }
        /// A plain name of the expected kind. A path could write anywhere.
        var isSafe: Bool {
            guard name.count <= 120, !name.hasPrefix("."), !name.contains(where: { $0 == "/" || $0 == "\\" || $0 == ":" || $0.isNewline || $0 == "\0" }) else { return false }
            return place == .picture ? name.hasSuffix(".jpg") : name.hasPrefix("own-") && name.hasSuffix(".wav")
        }
    }
    static let mark = "Daybreak backup", latest = 1
    var mark = Self.mark
    var version = Self.latest
    public var made: Date
    /// Encoded by the app. Its fields can change without this file changing.
    public var ledger: Data, settings: Data
    public var files: [File]
    var sum: UInt32 = 0

    public init(made: Date, ledger: Data, settings: Data, files: [File]) { self.made = made; self.ledger = ledger; self.settings = settings; self.files = files }

    public func encoded() throws -> Data {
        var full = self; full.sum = full.check()
        let encoder = PropertyListEncoder(); encoder.outputFormat = .binary
        return try encoder.encode(full)
    }
    public static func read(_ data: Data) throws -> Backup {
        struct Head: Codable { var mark: String; var version: Int }
        let decoder = PropertyListDecoder()
        guard let head = try? decoder.decode(Head.self, from: data), head.mark == mark else { throw Problem.foreign }
        guard head.version <= latest else { throw Problem.newer }
        guard let backup = try? decoder.decode(Backup.self, from: data), backup.sum == backup.check(), backup.files.allSatisfy(\.isSafe) else { throw Problem.damaged }
        return backup
    }
    /// CRC-32 over all content.
    private func check() -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        func add(_ data: Data) {
            data.withUnsafeBytes { bytes in for byte in bytes { crc = Self.table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) } }
        }
        add(ledger); add(settings)
        for file in files { add(Data((file.place.rawValue + file.name).utf8)); add(file.data) }
        return ~crc
    }
    private static let table: [UInt32] = (0..<256).map { (0..<8).reduce(UInt32($0)) { crc, _ in crc & 1 == 1 ? 0xEDB8_8320 ^ (crc >> 1) : crc >> 1 } }
}

extension Occurrence {
    /// Set up anew on this phone: alerts registered elsewhere, snoozes and half-done missions mean nothing here.
    public static func restored(_ rule: Rule, at now: Date, calendar: Calendar = .current) -> Occurrence? {
        guard !rule.quick else { return nil }
        if let date = rule.next(after: now, calendar: calendar) { return Occurrence(rule, at: date, calendar: calendar) }
        // Its single day has passed.
        var off = rule; off.enabled = false; off.day = nil
        return off.next(after: now, calendar: calendar).map { Occurrence(off, at: $0, calendar: calendar) }
    }
}
