import Foundation

enum ProjectID: String, Codable, Sendable, CaseIterable, Identifiable {
    case house, laundry, finances, digital, van, health, market, stretch

    var id: String { rawValue }
}

/// A Life Reset project.
struct LifeProject: Hashable, Sendable, Identifiable {
    var id: ProjectID
    var title: String
    var symbol: String
    /// Mandatory projects must be done by the Life Reset deadline.
    var mandatory: Bool
    var preferred: DayKey
    var deadline: DayKey
    var definitionOfDone: [String]
}

/// One piece of project work. Estimates and dates are editable defaults.
struct ProjectTask: Hashable, Sendable, Identifiable {
    enum Kind: String, Codable, Sendable {
        /// Needs you at home with time (DIY, cleaning, the van, shopping).
        case physical
        /// Phone or laptop: can be done anywhere, including when away.
        case admin
        /// Something that happens without you (a delivery, a valuation). Never scheduled; you confirm it.
        case wait
    }

    var id: String
    var project: ProjectID
    var order: Int
    var title: String
    var detail: String = ""
    var hours: Double
    var kind: Kind = .physical
    var dependsOn: [String] = []
    var earliest: DayKey? = nil
    /// Target date. Without one, the project's preferred finish applies.
    var latest: DayKey? = nil
    /// Days after this is done before anything that depends on it can start (drying, curing, processing).
    var waitDays: Int = 0
    /// For `.wait` tasks: the expected number of days from when they can start until they happen.
    var leadDays: Int = 0
    /// Starts an external clock (an order, a booking, a request). These are surfaced early.
    var startsClock = false
    var needsDry = false
    var needsBecky = false
    /// Someone else involved, e.g. "Mum".
    var withPerson: String? = nil
    var delegable = false
    var materials: [String] = []
    var safety: String? = nil
}

/// What a contractor job has got to.
enum ContractorStage: String, Codable, Sendable, CaseIterable, Comparable {
    case notStarted, contacted, quoted, booked, confirmed, completed, paid

    var title: String {
        switch self {
        case .notStarted: "Not contacted"
        case .contacted: "Contacted"
        case .quoted: "Quoted"
        case .booked: "Booked"
        case .confirmed: "Confirmed"
        case .completed: "Done"
        case .paid: "Paid"
        }
    }

    /// The next thing to do while arranging the job.
    var nextStep: String {
        switch self {
        case .notStarted: "Get quotes"
        case .contacted: "Chase the quotes"
        case .quoted: "Choose and book"
        case .booked: "Confirm the date"
        case .confirmed, .completed, .paid: "Waiting for the job"
        }
    }

    var next: ContractorStage? {
        let all = Self.allCases
        guard let index = all.firstIndex(of: self), index + 1 < all.count else { return nil }
        return all[index + 1]
    }

    private var order: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    static func < (lhs: ContractorStage, rhs: ContractorStage) -> Bool { lhs.order < rhs.order }
}

/// Everything you've recorded about a task. Stored; the catalogue itself is code.
struct TaskState: Codable, Hashable, Sendable {
    enum Status: String, Codable, Sendable { case todo, done, blocked, skipped }

    var status: Status = .todo
    var completedOn: DayKey?
    var hoursDone: Double = 0
    var deferredTo: DayKey?
    var deferrals = 0
    var blockedReason: String?
    var delegated: Bool?
    var stage: ContractorStage = .notStarted
    /// When a delegated job or a `.wait` task is expected to happen.
    var expectedOn: DayKey?
    var note: String?

    init(status: Status = .todo, completedOn: DayKey? = nil, hoursDone: Double = 0, deferredTo: DayKey? = nil, deferrals: Int = 0,
         blockedReason: String? = nil, delegated: Bool? = nil, stage: ContractorStage = .notStarted, expectedOn: DayKey? = nil,
         note: String? = nil) {
        self.status = status
        self.completedOn = completedOn
        self.hoursDone = hoursDone
        self.deferredTo = deferredTo
        self.deferrals = deferrals
        self.blockedReason = blockedReason
        self.delegated = delegated
        self.stage = stage
        self.expectedOn = expectedOn
        self.note = note
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = try c.decodeIfPresent(Status.self, forKey: .status) ?? .todo
        completedOn = try c.decodeIfPresent(DayKey.self, forKey: .completedOn)
        hoursDone = try c.decodeIfPresent(Double.self, forKey: .hoursDone) ?? 0
        deferredTo = try c.decodeIfPresent(DayKey.self, forKey: .deferredTo)
        deferrals = try c.decodeIfPresent(Int.self, forKey: .deferrals) ?? 0
        blockedReason = try c.decodeIfPresent(String.self, forKey: .blockedReason)
        delegated = try c.decodeIfPresent(Bool.self, forKey: .delegated)
        stage = try c.decodeIfPresent(ContractorStage.self, forKey: .stage) ?? .notStarted
        expectedOn = try c.decodeIfPresent(DayKey.self, forKey: .expectedOn)
        note = try c.decodeIfPresent(String.self, forKey: .note)
    }

    var isClosed: Bool { status == .done || status == .skipped }
}

/// The laundry backlog, one load at a time. A load only counts once it's put away.
struct LaundryState: Codable, Hashable, Sendable {
    enum Stage: String, Codable, Sendable, CaseIterable {
        case wash, dry, fold, putAway

        var action: String {
            switch self {
            case .wash: "Put a load on"
            case .dry: "Hang it up or dry it"
            case .fold: "Fold it"
            case .putAway: "Put it away"
            }
        }

        var title: String {
            switch self {
            case .wash: "Washing"
            case .dry: "Drying"
            case .fold: "Folding"
            case .putAway: "Putting away"
            }
        }
    }

    static let backlog = 12

    var loadsDone = 0
    /// Nil when no load is in progress.
    var stage: Stage?
    var log: [DayKey] = []

    var isCleared: Bool { loadsDone >= Self.backlog }
    var nextAction: String { (stage ?? .wash).action }

    mutating func advance(on day: DayKey) {
        switch stage {
        case nil: stage = .dry
        case .wash: stage = .dry
        case .dry: stage = .fold
        case .fold: stage = .putAway
        case .putAway:
            stage = nil
            loadsDone += 1
            log.append(day)
        }
    }

    mutating func undo() {
        switch stage {
        case nil:
            guard loadsDone > 0 else { return }
            loadsDone -= 1
            if !log.isEmpty { log.removeLast() }
            stage = .putAway
        case .wash, .dry: stage = nil
        case .fold: stage = .dry
        case .putAway: stage = .fold
        }
    }
}

enum ProjectCatalogue {
    static let projects: [LifeProject] = [
        LifeProject(id: .house, title: "House ready to sell", symbol: "house", mandatory: true,
                    preferred: Timeline.preferredFinish, deadline: Timeline.lifeResetDeadline,
                    definitionOfDone: ["All twelve house jobs done", "Attic cleaned and organised", "Decorating and repairs done",
                                       "Paving cleaned and repaired", "Clutter gone", "Whole house deep cleaned",
                                       "Ready for estate agent photos"]),
        LifeProject(id: .laundry, title: "Laundry backlog", symbol: "washer", mandatory: true,
                    preferred: Timeline.laundryTarget, deadline: Timeline.lifeResetDeadline,
                    definitionOfDone: ["All 12 loads washed, dried, folded and put away"]),
        LifeProject(id: .finances, title: "Finances consolidated", symbol: "sterlingsign.circle", mandatory: true,
                    preferred: Timeline.preferredFinish, deadline: Timeline.lifeResetDeadline,
                    definitionOfDone: ["Subscriptions reviewed and unwanted ones cancelled", "Debts reviewed, agreed repayments made",
                                       "Bills documented and moved to the joint account", "Salaries, budget, allowances and savings agreed",
                                       "Working before the first Lloyds payday"]),
        LifeProject(id: .digital, title: "Digital life organised", symbol: "folder", mandatory: true,
                    preferred: Timeline.preferredFinish, deadline: Timeline.lifeResetDeadline,
                    definitionOfDone: ["Google Drive organised, personal and work separate", "Duplicates and old projects dealt with",
                                       "Important documents easy to find", "Every domain reviewed, unwanted renewals off",
                                       "Kept domains written down"]),
        LifeProject(id: .van, title: "Van finished", symbol: "bus", mandatory: true,
                    preferred: Timeline.preferredFinish, deadline: Timeline.lifeResetDeadline,
                    definitionOfDone: ["Both panels fitted", "Mattress delivered and installed", "Three curtains made and fitted",
                                       "Final inspection done"]),
        LifeProject(id: .health, title: "Health set-up", symbol: "heart.text.square", mandatory: true,
                    preferred: Timeline.preferredFinish, deadline: Timeline.lifeResetDeadline,
                    definitionOfDone: ["Physio assessment done", "Alcohol safety check done", "Gym return planned"]),
        LifeProject(id: .market, title: "Go to market", symbol: "signpost.right", mandatory: false,
                    preferred: Timeline.listingPreferred, deadline: Timeline.listingDeadline,
                    definitionOfDone: ["Agent chosen and price agreed with Becky", "EPC sorted", "Photos and description approved",
                                       "Property live"]),
        LifeProject(id: .stretch, title: "Stretch: Borky Studio and portfolio", symbol: "paintpalette", mandatory: false,
                    preferred: London.day(2027, 3, 31), deadline: London.day(2027, 4, 30),
                    definitionOfDone: ["Only when everything mandatory is on track"]),
    ]

    static func project(_ id: ProjectID) -> LifeProject { projects.first { $0.id == id } ?? projects[0] }

    static let tasks: [ProjectTask] = house + finances + digital + van + health + market + stretch

    static func task(_ id: String) -> ProjectTask? { tasks.first { $0.id == id } }

    private static func d(_ y: Int, _ m: Int, _ day: Int) -> DayKey { London.day(y, m, day) }

    // MARK: House (the job order respects the spec, with carpets moved after the decorating)

    static let house: [ProjectTask] = [
        ProjectTask(id: "house.declutter.living", project: .house, order: 1, title: "Declutter the living room and kitchen", hours: 2,
                    latest: d(2026, 12, 21)),
        ProjectTask(id: "house.declutter.bedrooms", project: .house, order: 2, title: "Declutter the bedrooms", hours: 2,
                    latest: d(2026, 12, 21)),
        ProjectTask(id: "house.declutter.office", project: .house, order: 3, title: "Declutter the office", hours: 1.5,
                    latest: d(2026, 12, 21)),
        ProjectTask(id: "house.declutter.rest", project: .house, order: 4, title: "Declutter the hall, bathroom and cupboards", hours: 1.5,
                    latest: d(2026, 12, 21)),
        ProjectTask(id: "house.materials", project: .house, order: 5, title: "Buy the DIY materials",
                    detail: "Before the Christmas closures. Check the boiler manual's clearances before buying the cover materials.",
                    hours: 2.5, latest: d(2026, 12, 19),
                    materials: ["Colour-matched paint (bedroom, office, dining room)", "Filler and sandpaper", "Brushes, rollers, dust sheets",
                                "Bathroom silicone and remover", "Paving mortar", "Boiler cover timber and vents", "Kitchen bin backing panel"]),
        ProjectTask(id: "house.attic", project: .house, order: 10, title: "Tidy the attic and clear the brick dust",
                    detail: "Dust from next door's renovation.", hours: 6, latest: d(2027, 1, 8), delegable: true,
                    safety: "Brick dust can contain silica. Best done by professionals; otherwise an FFP3 mask and a vacuum, never dry sweeping."),
        ProjectTask(id: "house.bedroom", project: .house, order: 20, title: "Touch up the main bedroom paint", hours: 4,
                    dependsOn: ["house.attic", "house.materials"], latest: d(2027, 1, 10), waitDays: 1),
        ProjectTask(id: "house.office.fill", project: .house, order: 30, title: "Fill the holes in the office", hours: 1.5,
                    dependsOn: ["house.attic", "house.materials"], latest: d(2027, 1, 9), waitDays: 1),
        ProjectTask(id: "house.office.paint", project: .house, order: 40, title: "Touch up the office paint", hours: 4,
                    dependsOn: ["house.office.fill"], latest: d(2027, 1, 11), waitDays: 1),
        ProjectTask(id: "house.boiler", project: .house, order: 50, title: "Build the boiler covering", hours: 8,
                    dependsOn: ["house.materials"], latest: d(2027, 1, 15),
                    safety: "Keep the ventilation, clearances and service access the boiler manual asks for. If unsure, ask a Gas Safe engineer."),
        ProjectTask(id: "house.kitchen", project: .house, order: 60, title: "Fit the backing behind the kitchen bin", hours: 2,
                    dependsOn: ["house.materials"], latest: d(2027, 1, 15)),
        ProjectTask(id: "house.dining", project: .house, order: 70, title: "Touch up the dining room walls and ceiling", hours: 10,
                    dependsOn: ["house.attic", "house.materials"], latest: d(2027, 1, 17), waitDays: 1),
        ProjectTask(id: "house.silicone", project: .house, order: 80, title: "Redo the silicone around the shower tray",
                    detail: "Leave it about 24 hours before using the shower.", hours: 2,
                    dependsOn: ["house.materials"], latest: d(2027, 1, 17), waitDays: 1),
        ProjectTask(id: "house.jetwash", project: .house, order: 90, title: "Jet wash the front and back paving", hours: 4,
                    latest: d(2027, 1, 19), needsDry: true),
        ProjectTask(id: "house.mortar", project: .house, order: 100, title: "Re-mortar the front paving", hours: 4,
                    dependsOn: ["house.jetwash", "house.materials"], latest: d(2027, 1, 20), waitDays: 2, needsDry: true,
                    safety: "Needs above about 5 °C and no frost or rain for two days while it cures."),
        ProjectTask(id: "house.carpets", project: .house, order: 110, title: "Clean the carpets",
                    detail: "After the decorating, so paint and dust don't land on clean carpets.", hours: 4,
                    dependsOn: ["house.bedroom", "house.office.paint", "house.dining"], latest: d(2027, 1, 20), delegable: true),
        ProjectTask(id: "house.deepclean", project: .house, order: 120, title: "Deep clean the whole house", hours: 12,
                    dependsOn: ["house.carpets", "house.silicone", "house.boiler", "house.kitchen", "house.mortar",
                                "house.declutter.living", "house.declutter.bedrooms", "house.declutter.office", "house.declutter.rest"],
                    latest: d(2027, 1, 22), delegable: true),
        ProjectTask(id: "house.inspect", project: .house, order: 130, title: "Final walk-round: ready for photos", hours: 1,
                    dependsOn: ["house.deepclean"], latest: d(2027, 1, 22)),
    ]

    // MARK: Finances (a task list, not a banking app)

    static let finances: [ProjectTask] = [
        ProjectTask(id: "fin.subs.review", project: .finances, order: 1, title: "List every household subscription",
                    detail: "From the last three months of statements.", hours: 1.5, kind: .admin, latest: d(2026, 12, 18)),
        ProjectTask(id: "fin.subs.agree", project: .finances, order: 2, title: "Agree which subscriptions go", hours: 0.5, kind: .admin,
                    dependsOn: ["fin.subs.review"], needsBecky: true),
        ProjectTask(id: "fin.subs.cancel", project: .finances, order: 3, title: "Cancel the agreed subscriptions", hours: 1, kind: .admin,
                    dependsOn: ["fin.subs.agree"], latest: d(2027, 1, 8)),
        ProjectTask(id: "fin.debts.review", project: .finances, order: 4, title: "List outstanding debts", hours: 1, kind: .admin,
                    latest: d(2026, 12, 16)),
        ProjectTask(id: "fin.debts.figures", project: .finances, order: 5, title: "Request early settlement figures",
                    detail: "Letters can take 5–10 working days.", hours: 0.5, kind: .admin, dependsOn: ["fin.debts.review"],
                    latest: d(2026, 12, 17), waitDays: 7, startsClock: true),
        ProjectTask(id: "fin.debts.agree", project: .finances, order: 6, title: "Agree affordable repayments", hours: 1, kind: .admin,
                    dependsOn: ["fin.debts.figures"], latest: d(2027, 1, 10), needsBecky: true,
                    safety: "Only what's affordable. Keep an emergency buffer and essential protections."),
        ProjectTask(id: "fin.debts.pay", project: .finances, order: 7, title: "Pay off the agreed debts",
                    detail: "Manually, in your banking app.", hours: 1, kind: .admin, dependsOn: ["fin.debts.agree"],
                    latest: d(2027, 1, 15), waitDays: 3, startsClock: true),
        ProjectTask(id: "fin.bills.list", project: .finances, order: 8, title: "List every household bill", hours: 1, kind: .admin,
                    latest: d(2026, 12, 18)),
        ProjectTask(id: "fin.bills.accounts", project: .finances, order: 9, title: "Note which account pays each bill", hours: 0.5,
                    kind: .admin, dependsOn: ["fin.bills.list"]),
        ProjectTask(id: "fin.joint.agree", project: .finances, order: 10, title: "Agree the joint account set-up", hours: 1, kind: .admin,
                    dependsOn: ["fin.bills.accounts"], latest: d(2026, 12, 31), needsBecky: true),
        ProjectTask(id: "fin.bills.move", project: .finances, order: 11, title: "Move the agreed bills to the joint account",
                    detail: "Direct Debit switches take about 10 working days. Track each until confirmed.", hours: 2, kind: .admin,
                    dependsOn: ["fin.joint.agree"], latest: d(2027, 1, 8), waitDays: 10, startsClock: true),
        ProjectTask(id: "fin.salaries", project: .finances, order: 12, title: "Agree how salaries are split", hours: 0.5, kind: .admin,
                    dependsOn: ["fin.joint.agree"], needsBecky: true),
        ProjectTask(id: "fin.budget", project: .finances, order: 13, title: "Set up the household budget", hours: 2, kind: .admin,
                    dependsOn: ["fin.salaries", "fin.bills.accounts", "fin.allowances", "fin.savings"]),
        ProjectTask(id: "fin.allowances", project: .finances, order: 14, title: "Agree personal spending allowances", hours: 0.5,
                    kind: .admin, dependsOn: ["fin.salaries"], needsBecky: true),
        ProjectTask(id: "fin.savings", project: .finances, order: 15, title: "Agree savings priorities and amounts", hours: 0.5,
                    kind: .admin, dependsOn: ["fin.salaries"], needsBecky: true),
        ProjectTask(id: "fin.confirm", project: .finances, order: 16, title: "Check balances and upcoming payments", hours: 0.5,
                    kind: .admin, dependsOn: ["fin.bills.move", "fin.debts.pay"]),
        ProjectTask(id: "fin.review", project: .finances, order: 17, title: "Review the finished set-up together", hours: 1,
                    kind: .admin, dependsOn: ["fin.subs.cancel", "fin.budget", "fin.confirm"],
                    latest: d(2027, 1, 22), needsBecky: true),
    ]

    // MARK: Digital

    static let digital: [ProjectTask] = [
        ProjectTask(id: "dig.drive.review", project: .digital, order: 1, title: "Look through the Google Drive folders", hours: 1,
                    kind: .admin, latest: d(2026, 12, 18)),
        ProjectTask(id: "dig.drive.structure", project: .digital, order: 2, title: "Decide the folder structure",
                    detail: "Keep it simple: Personal, Work, Projects, Archive.", hours: 0.5, kind: .admin, dependsOn: ["dig.drive.review"]),
        ProjectTask(id: "dig.drive.personal", project: .digital, order: 3, title: "Sort personal documents", hours: 2, kind: .admin,
                    dependsOn: ["dig.drive.structure"]),
        ProjectTask(id: "dig.drive.work", project: .digital, order: 4, title: "Sort professional documents", hours: 2, kind: .admin,
                    dependsOn: ["dig.drive.structure"]),
        ProjectTask(id: "dig.drive.archive", project: .digital, order: 5, title: "Move old projects to Archive", hours: 1, kind: .admin,
                    dependsOn: ["dig.drive.structure"]),
        ProjectTask(id: "dig.drive.duplicates", project: .digital, order: 6, title: "Find and deal with duplicates",
                    detail: "You decide what goes. Nothing is deleted for you.", hours: 1.5, kind: .admin,
                    dependsOn: ["dig.drive.personal", "dig.drive.work"]),
        ProjectTask(id: "dig.drive.unneeded", project: .digital, order: 7, title: "Review files you don't need", hours: 1, kind: .admin,
                    dependsOn: ["dig.drive.duplicates"]),
        ProjectTask(id: "dig.drive.important", project: .digital, order: 8, title: "Put important documents where you can find them",
                    hours: 0.5, kind: .admin, dependsOn: ["dig.drive.personal"]),
        ProjectTask(id: "dig.domains.list", project: .digital, order: 9, title: "List every domain and its renewal date", hours: 1,
                    kind: .admin, latest: d(2026, 12, 18)),
        ProjectTask(id: "dig.domains.decide", project: .digital, order: 10, title: "Mark each domain keep or let go", hours: 0.5,
                    kind: .admin, dependsOn: ["dig.domains.list"]),
        ProjectTask(id: "dig.domains.cancel", project: .digital, order: 11, title: "Turn off renewal on the unwanted domains",
                    detail: "Manually, at each registrar.", hours: 0.5, kind: .admin, dependsOn: ["dig.domains.decide"]),
        ProjectTask(id: "dig.domains.record", project: .digital, order: 12, title: "Write down the domains you're keeping", hours: 0.5,
                    kind: .admin, dependsOn: ["dig.domains.decide"]),
    ]

    // MARK: Van

    static let van: [ProjectTask] = [
        ProjectTask(id: "van.assess", project: .van, order: 1, title: "Check what's left on the van", hours: 1, latest: d(2026, 12, 12)),
        ProjectTask(id: "van.mattress.measure", project: .van, order: 2, title: "Measure for the custom mattress", hours: 0.5,
                    latest: d(2026, 12, 12)),
        ProjectTask(id: "van.mattress.research", project: .van, order: 3, title: "Find mattress suppliers and their delivery dates",
                    detail: "Ask each for a delivery date before 22 January, with Christmas closures.", hours: 1.5, kind: .admin,
                    dependsOn: ["van.mattress.measure"], latest: d(2026, 12, 13)),
        ProjectTask(id: "van.mattress.order", project: .van, order: 4, title: "Order the mattress", hours: 0.5, kind: .admin,
                    dependsOn: ["van.mattress.research"], latest: d(2026, 12, 14), startsClock: true),
        ProjectTask(id: "van.mattress.confirm", project: .van, order: 5, title: "Confirm the mattress delivery date",
                    detail: "Enter the date. If it's after 22 January, look at alternatives now.", hours: 0.25, kind: .admin,
                    dependsOn: ["van.mattress.order"], latest: d(2026, 12, 18), startsClock: true),
        ProjectTask(id: "van.mattress.arrive", project: .van, order: 6, title: "Mattress delivered", hours: 0, kind: .wait,
                    dependsOn: ["van.mattress.confirm"], leadDays: 21),
        ProjectTask(id: "van.mattress.install", project: .van, order: 7, title: "Install the mattress", hours: 1,
                    dependsOn: ["van.mattress.arrive"]),
        ProjectTask(id: "van.panel1", project: .van, order: 8, title: "Fit the first internal panel", hours: 3,
                    dependsOn: ["van.assess"], latest: d(2027, 1, 12)),
        ProjectTask(id: "van.panel2", project: .van, order: 9, title: "Fit the second internal panel", hours: 3,
                    dependsOn: ["van.panel1"], latest: d(2027, 1, 16)),
        ProjectTask(id: "van.curtains.measure", project: .van, order: 10, title: "Measure the three curtain windows", hours: 0.5,
                    latest: d(2026, 12, 14)),
        ProjectTask(id: "van.curtains.mum", project: .van, order: 11, title: "Talk to Mum about making the curtains", hours: 0.5,
                    kind: .admin, dependsOn: ["van.curtains.measure"], latest: d(2026, 12, 20), startsClock: true, withPerson: "Mum"),
        ProjectTask(id: "van.curtains.material", project: .van, order: 12, title: "Buy the curtain material", hours: 1,
                    dependsOn: ["van.curtains.mum"], latest: d(2026, 12, 21)),
        ProjectTask(id: "van.curtains.made", project: .van, order: 13, title: "Curtains made", detail: "Mum is making them.", hours: 0,
                    kind: .wait, dependsOn: ["van.curtains.material"], leadDays: 21, withPerson: "Mum"),
        ProjectTask(id: "van.curtains.fit", project: .van, order: 14, title: "Fit all three curtains", hours: 2,
                    dependsOn: ["van.curtains.made"]),
        ProjectTask(id: "van.inspect", project: .van, order: 15, title: "Final van inspection", hours: 0.5,
                    dependsOn: ["van.mattress.install", "van.panel2", "van.curtains.fit"], latest: d(2027, 1, 22)),
    ]

    // MARK: Health set-up

    static let health: [ProjectTask] = [
        ProjectTask(id: "health.physio.book", project: .health, order: 1, title: "Book an IT band physio assessment", hours: 0.5,
                    kind: .admin, latest: d(2026, 12, 14), startsClock: true),
        ProjectTask(id: "health.physio.visit", project: .health, order: 2, title: "Physio assessment", hours: 0, kind: .wait,
                    dependsOn: ["health.physio.book"], leadDays: 10),
        ProjectTask(id: "health.physio.rehab", project: .health, order: 3, title: "Enter the physio's exercises in Train", hours: 0.5,
                    kind: .admin, dependsOn: ["health.physio.visit"]),
        ProjectTask(id: "health.alcohol", project: .health, order: 4, title: "Alcohol safety check before Dry January",
                    detail: "If you get shakes, sweats or anxiety in the morning, or need a drink to feel normal, speak to a GP before stopping. Stopping suddenly can be dangerous with physical dependence.",
                    hours: 0.25, kind: .admin, latest: d(2026, 12, 21)),
        ProjectTask(id: "health.gym.plan", project: .health, order: 5, title: "Plan the first three gym sessions back", hours: 0.5,
                    kind: .admin, latest: d(2027, 1, 4)),
    ]

    // MARK: Go to market (February)

    static let market: [ProjectTask] = [
        ProjectTask(id: "market.agents", project: .market, order: 1, title: "Research estate agents", hours: 1, kind: .admin,
                    earliest: d(2027, 1, 4)),
        ProjectTask(id: "market.valuations.book", project: .market, order: 2, title: "Book valuations for 23–30 January", hours: 0.5,
                    kind: .admin, dependsOn: ["market.agents"], latest: d(2027, 1, 16), startsClock: true),
        ProjectTask(id: "market.valuations", project: .market, order: 3, title: "Valuations", hours: 0, kind: .wait,
                    dependsOn: ["market.valuations.book"], leadDays: 10),
        ProjectTask(id: "market.discuss", project: .market, order: 4, title: "Talk through the valuations", hours: 1, kind: .admin,
                    dependsOn: ["market.valuations"], needsBecky: true),
        ProjectTask(id: "market.price", project: .market, order: 5, title: "Agree the listing price", hours: 0.5, kind: .admin,
                    dependsOn: ["market.discuss"], needsBecky: true),
        ProjectTask(id: "market.agent", project: .market, order: 6, title: "Choose the estate agent", hours: 0.5, kind: .admin,
                    dependsOn: ["market.discuss"]),
        ProjectTask(id: "market.epc", project: .market, order: 7, title: "Check the EPC requirements", hours: 0.5, kind: .admin,
                    earliest: d(2027, 1, 4)),
        ProjectTask(id: "market.photos", project: .market, order: 8, title: "Book the property photos", hours: 0.5, kind: .admin,
                    dependsOn: ["market.agent", "house.inspect"], startsClock: true),
        ProjectTask(id: "market.description", project: .market, order: 9, title: "Review the property description", hours: 0.5,
                    kind: .admin, dependsOn: ["market.photos"]),
        ProjectTask(id: "market.approve", project: .market, order: 10, title: "Approve the listing", hours: 0.25, kind: .admin,
                    dependsOn: ["market.description", "market.price", "market.epc"]),
        ProjectTask(id: "market.live", project: .market, order: 11, title: "Property live", hours: 0, kind: .wait,
                    dependsOn: ["market.approve"], leadDays: 3),
        ProjectTask(id: "market.viewings", project: .market, order: 12, title: "Set up the viewing-prep checklist", hours: 0.5,
                    kind: .admin, dependsOn: ["market.live"]),
    ]

    // MARK: Stretch (optional, only when everything mandatory is on track)

    static let stretch: [ProjectTask] = [
        ProjectTask(id: "stretch.borky", project: .stretch, order: 1, title: "Borky Studio website", hours: 4, kind: .admin),
        ProjectTask(id: "stretch.portfolio", project: .stretch, order: 2, title: "Portfolio improvements", hours: 4, kind: .admin),
        ProjectTask(id: "stretch.cases", project: .stretch, order: 3, title: "Case study improvements", hours: 4, kind: .admin),
    ]
}
