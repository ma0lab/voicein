import Foundation

struct VocabularyEntry: Codable, Identifiable {
    var id: UUID = UUID()
    var word: String
    var reading: String

    var promptToken: String {
        reading.isEmpty ? word : "\(word)(\(reading))"
    }
}
