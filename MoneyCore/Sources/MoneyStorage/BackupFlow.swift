import Foundation
import MoneyCore

/// The daily backup to a folder: when one is due, and what follows from each result. Only one is saved at a time.
/// What is asked for meanwhile comes after it, because two at once could put an older file over a newer one.
struct BackupFlow: StateMachine, Equatable, Sendable {
    struct Folder: Equatable, Sendable { var bookmark: Data, name: String }

    /// What the store has now.
    struct Need: Equatable, Sendable { let changes: Int, day: Day, isEmpty: Bool }

    struct Job: Equatable, Sendable {
        let bookmark: Data, day: Day
        /// How many changes are in it.
        let changes: Int
        /// The file this one takes the place of.
        let replacing: String?
    }

    struct Saved: Equatable, Sendable { let fileName, folderName: String, newBookmark: Data?, photoProblem: String? }

    enum Work: Equatable, Sendable {
        case idle
        case saving(Job, then: Next)
    }

    /// What follows once the save that runs is done.
    enum Next: Equatable, Sendable {
        case nothing, again
        /// The folder was changed or turned off meanwhile, so its result doesn't count.
        case startOver
    }

    /// Nil while automatic backup is off.
    private(set) var folder: Folder?
    /// When the last one was saved, and in which file.
    private(set) var lastDate: Date?
    private(set) var lastFile: String?
    /// Why the last one failed.
    private(set) var problem: String?
    /// Still set when the app was stopped while saving.
    private(set) var isUnfinished = false
    private(set) var work = Work.idle
    /// The changes that are in the last one.
    private(set) var savedChanges = 0
    /// Files with fewer changes than this hold what a restore replaced, so they must stay as they are.
    private var restoredAt = 0

    init(folder: Folder? = nil, lastDate: Date? = nil, lastFile: String? = nil, problem: String? = nil, isUnfinished: Bool = false) {
        (self.folder, self.lastDate, self.lastFile, self.problem, self.isUnfinished) = (folder, lastDate, lastFile, problem, isUnfinished)
    }

    var isRunning: Bool { folder != nil && work != .idle }

    enum Event: Equatable, Sendable {
        case folderChosen(Data, name: String, Need), folderRefused(String), turnedOff
        /// The app was opened or left, or the user tries again.
        case asked(Need)
        case saved(Saved, madeAt: Date, Need), notSaved(String, Need)
        case restored(changes: Int)
    }

    enum Effect: Equatable, Sendable { case save(Job) }

    mutating func take(_ event: Event) -> Effect? {
        switch event {
        case .folderChosen(let bookmark, let name, let need):
            forget()
            folder = Folder(bookmark: bookmark, name: name)
            return start(need)
        case .folderRefused(let problem):
            forget()
            self.problem = problem
        case .turnedOff: forget()
        case .asked(let need): return start(need)
        case .saved(let saved, let date, let need):
            guard case .saving(let job, let next) = work else { return nil }
            work = .idle
            if next != .startOver {
                folder = Folder(bookmark: saved.newBookmark ?? job.bookmark, name: saved.folderName)
                (lastDate, problem, savedChanges, isUnfinished) = (date, saved.photoProblem, job.changes, false)
                lastFile = job.changes < restoredAt ? nil : saved.fileName
            }
            return next == .nothing ? nil : start(need)
        case .notSaved(let problem, let need):
            guard case .saving(_, let next) = work else { return nil }
            work = .idle
            if next != .startOver { (self.problem, isUnfinished) = (problem, false) }
            return next == .nothing ? nil : start(need)
        case .restored(let changes): (lastFile, restoredAt) = (nil, changes)
        }
        return nil
    }

    private mutating func forget() {
        (folder, lastDate, lastFile, problem, isUnfinished) = (nil, nil, nil, nil, false)
        if case .saving(let job, _) = work { work = .saving(job, then: .startOver) }
    }

    /// Once a day, and after every change.
    private mutating func start(_ need: Need) -> Effect? {
        guard let folder, !need.isEmpty else { return nil }
        if case .saving(let job, let next) = work {
            if next == .nothing, job.changes != need.changes || job.day != need.day { work = .saving(job, then: .again) }
            return nil
        }
        guard problem != nil || isUnfinished || savedChanges != need.changes || lastDate.map({ Day($0) }) != need.day else { return nil }
        let job = Job(bookmark: folder.bookmark, day: need.day, changes: need.changes, replacing: lastFile)
        (work, isUnfinished) = (.saving(job, then: .nothing), true)
        return .save(job)
    }
}
