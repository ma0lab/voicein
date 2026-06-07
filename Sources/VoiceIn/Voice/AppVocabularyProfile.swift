import Foundation

struct AppVocabularyProfile: Codable, Identifiable {
    var id: UUID = UUID()
    var bundleID: String
    var appName: String
    var vocabulary: [VocabularyEntry]
}
