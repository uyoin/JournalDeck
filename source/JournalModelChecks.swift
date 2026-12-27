import Foundation

// Run by the build before packaging. Synthetic fixtures only, no login or network.
@MainActor enum JournalModelChecks {
    static func run() throws {
        let rows = """
        [{"number":"100001","title":"A","publication":"Journal X","status":"Ready to Revise"},
         {"number":"100002","title":"B","publication":"Journal Y","status":"With Editor"},
         {"number":"100003","title":"B","publication":"Journal Z","status":"Rejected"}]
        """
        let authorHub = """
        [{"title":"C","status":"Under Review","number":"EX-001","publication":"Journal W"}]
        """
        let t = try JSONDecoder().decode([TaylorManuscript].self,from:Data(rows.utf8))
        let e = try JSONDecoder().decode([ElsevierPaper].self,from:Data(authorHub.utf8))
        let index = SubmissionIndex(taylor:t,elsevier:e)
        precondition(index.totals.pending == 3 && index.totals.total == 3)
        precondition(index.excluded(t[2].attemptID) && !index.excluded(t[1].attemptID))
        let list = WidgetPapers(index,journals:t,trackers:e)
        let preview = list.preview()
        precondition(Set(preview.rows.map(\.status)) == ["Ready to Revise","With Editor","Under Review"])
        let selection = WidgetSelection([e[0].attemptID,t[1].attemptID])
        precondition(list.preview(selection:selection).rows.map(\.number) == ["EX-001","100002"])
        let date = Date()
        let card = WidgetSnapshot(pending:3,accepted:0,taylorCount:2,elsevierCount:1,
                                  lastUpdate:date,needsAttention:false,preview:preview)
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at:temp) }
        _ = try WidgetSnapshot.publish(card,at:temp)
        precondition(WidgetSnapshot.load(from:temp)?.preview?.rows.count == 3)
        let clock = SubmissionClock(now:date)
        precondition(!clock.due(at:date.addingTimeInterval(3599)))
        precondition(clock.due(at:date.addingTimeInterval(3601)))
        let sample = UUID().uuidString
        precondition(ElsevierStore.trackingURL(from:"https://track.authorhub.elsevier.com/?uuid="+sample) != nil)
        precondition(ElsevierStore.trackingURL(from:"https://example.org/?uuid="+sample) == nil)
        print("Journal model checks passed including three active rows and one historical attempt")
    }
}
