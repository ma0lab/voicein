import Foundation

struct ReplacementRule: Codable, Identifiable {
    var id: UUID = UUID()
    var pattern: String
    var replacement: String
    var isRegex: Bool = false
    var isEnabled: Bool = true
}
