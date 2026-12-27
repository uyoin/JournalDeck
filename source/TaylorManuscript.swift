import AppKit
import SwiftUI
import WebKit

struct TaylorManuscript: Codable, TrackedSubmission {
    var byline: AuthorByline? = nil
    let number, title, status: String
    var publication: String

    var authorRoles: [AuthorRole]? = nil
    var correspondingFromRule: Bool? = nil
    var submittedAt: Double? = nil  // Unix seconds, when supplied by the portal

    var retained: Bool? = nil

    var source: String { "Taylor & Francis" }

    var displayNumber: String { number.hasPrefix("pending:") ? "待分配稿号" : number }

    var category: PaperStatus? {
        let value = status.lowercased()
        if value.hasPrefix("withdrawn") { return .withdrawn }
        if value.hasPrefix("desk reject") { return .deskRejected }
        if value.hasPrefix("declined") || value.hasPrefix("not accepted") { return .rejected }
        if value.hasPrefix("reject") { return .rejected }
        if value.hasPrefix("in production") { return .accepted }
        if value.hasPrefix("accept") || value.hasPrefix("published") { return .accepted }
        if value.hasPrefix("draft") || value.hasPrefix("replaced") { return nil }
        return .pending
    }
}

struct TaylorSnapshot: Codable {
    let date: Date
    var manuscripts: [TaylorManuscript]
}

