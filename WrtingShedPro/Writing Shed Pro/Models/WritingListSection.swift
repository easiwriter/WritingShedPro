import Foundation
import SwiftData

@Model
final class WritingListSection {
    var id: UUID = UUID()
    var name: String = ""
    var userOrder: Int = 0
    var modifiedDate: Date = Date()

    var projects: [Project]? = []

    var journals: [Journal]? = []

    init(name: String, userOrder: Int) {
        self.name = name
        self.userOrder = userOrder
    }
}
