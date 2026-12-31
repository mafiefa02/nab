import CoreGraphics
import Testing
@testable import Nab

private typealias Event = Onboarding.Event

private let allEvents: [Event] = [
    .opened(access: true), .opened(access: false), .asked, .accessGranted, .accessRefused, .continued,
    .shortcutTaken, .shortcutFree, .keysChanged, .captureEnded(alsoOpened: nil), .captureEnded(alsoOpened: "Other"),
    .copied(alsoOpened: nil), .copied(alsoOpened: "Other"), .closed,
]

private extension Onboarding {
    func after(_ events: Event...) -> Onboarding {
        events.reduce(into: self) { $0.handle($1) }
    }
}

/// Every state that `events` can lead to, breadth first.
private func reachable(from starts: [Onboarding], events: (Onboarding) -> [Event]) -> Set<Onboarding> {
    var seen = Set(starts), queue = starts
    while !queue.isEmpty {
        let state = queue.removeFirst()
        for event in events(state) {
            let next = state.after(event)
            if seen.insert(next).inserted { queue.append(next) }
        }
    }
    return seen
}

/// What the user or macOS can do at a step to get on. A copy needs the practice card.
private func waysOn(_ state: Onboarding) -> [Event] {
    switch state.step {
    case .welcome: [.asked]
    case .waiting: [.accessGranted]
    case .confirm: [.continued]
    case .card: [.captureEnded(alsoOpened: nil), .captureEnded(alsoOpened: "Other"), .copied(alsoOpened: nil), .copied(alsoOpened: "Other")]
    case .taken: [.shortcutFree]
    case .clash: [.continued]
    case .copied: []
    }
}

struct EveryOnboardingState {
    private let starts = [Onboarding.Progress.new, .asked, .done].flatMap { progress in
        [true, false].map { Onboarding(progress: progress).after(.opened(access: $0)) }
    }
    private var states: Set<Onboarding> { reachable(from: starts) { _ in allEvents } }

    @Test func allStepsAreExplored() {
        #expect(Set(states.map(\.step)) == [.welcome, .waiting, .confirm, .card, .taken, .clash(app: "Other"), .copied])
    }

    @Test func eachCanStillReachTheFirstCopy() {
        for state in states {
            let ends = reachable(from: [state], events: waysOn)
            #expect(ends.contains { $0.step == .copied && $0.progress == .done }, "\(state)")
        }
    }

    @Test func copiedIsShownOnlyAfterACopy() {
        for state in states {
            #expect(state.step != .copied || state.hasPicture, "\(state)")
            for event in allEvents where !state.hasPicture && state.after(event).hasPicture {
                guard case .copied = event else { Issue.record("\(state) \(event)"); continue }
            }
        }
    }

    @Test func onlyACopyOrClosingFinishes() {
        for state in states {
            for event in allEvents {
                let isFinished = state.after(event).progress == .done
                switch event {
                case .copied, .closed: #expect(isFinished, "\(state) \(event)")
                default: #expect(!isFinished || state.progress == .done, "\(state) \(event)")
                }
            }
        }
    }

    @Test func withoutAccessThePracticeCardIsNeverShown() {
        for state in states {
            for event in [Event.opened(access: false), .asked, .accessRefused] {
                let next = state.after(event)
                let isIgnored = event == .asked && next == state
                #expect(isIgnored || [.welcome, .waiting].contains(next.step), "\(state) \(event)")
            }
        }
        let refused = [Onboarding.Progress.new, .asked, .done].map { Onboarding(progress: $0).after(.opened(access: false)) }
        let withoutAccess = reachable(from: refused) { _ in
            allEvents.filter {
                switch $0 {
                case .opened(access: true), .accessGranted, .copied: false
                default: true
                }
            }
        }
        #expect(Set(withoutAccess.map(\.step)) == [.welcome, .waiting])
    }

    @Test func aRelaunchAfterAskingContinues() throws {
        let asked = states.filter { $0.progress == .asked }
        #expect(!asked.isEmpty)
        for state in asked {
            let saved = try #require(Onboarding.Progress(rawValue: state.progress.rawValue))
            #expect(Onboarding(progress: saved).after(.opened(access: false)).step == .waiting)
            #expect(Onboarding(progress: saved).after(.opened(access: true)).step == .confirm)
        }
    }
}

struct OnboardingTests {
    let new = Onboarding(progress: .new)

    @Test func fromFirstLaunchToFirstCopy() {
        var steps: [Onboarding.Step] = []
        var onboarding = new
        for event in [Event.opened(access: false), .asked, .accessGranted, .continued, .captureEnded(alsoOpened: nil), .copied(alsoOpened: nil)] {
            onboarding.handle(event)
            steps.append(onboarding.step)
        }
        #expect(steps == [.welcome, .waiting, .confirm, .card, .card, .copied])
        #expect(onboarding.progress == .done)
    }

    @Test func quitAndReopenContinuesAtTheSecondAlert() {
        let quit = new.after(.opened(access: false), .asked)
        #expect(Onboarding(progress: quit.progress).after(.opened(access: true), .continued).step == .card)
    }

    @Test func aClashIsNamedUntilTheOtherAppStaysAway() {
        let clash = new.after(.opened(access: true), .captureEnded(alsoOpened: "Other"))
        #expect(clash.step == .clash(app: "Other"))
        #expect(clash.after(.continued).step == .card)
        #expect(clash.after(.captureEnded(alsoOpened: nil), .copied(alsoOpened: nil)).step == .copied)
    }

    @Test func aCopyDespiteAClashStillCounts() {
        let clash = new.after(.opened(access: true), .captureEnded(alsoOpened: "Other"), .copied(alsoOpened: "Other"))
        #expect(clash.step == .clash(app: "Other"))
        #expect(clash.progress == .done)
        #expect(clash.after(.continued).step == .copied)
    }

    @Test func otherKeysEndAClash() {
        let clash = new.after(.opened(access: true), .captureEnded(alsoOpened: "Other"))
        #expect(clash.after(.keysChanged).step == .card)
        #expect(clash.after(.copied(alsoOpened: "Other"), .keysChanged).step == .copied)
        #expect(clash.after(.shortcutFree).step == .clash(app: "Other"))
    }

    @Test func openingAgainStartsWithoutTheOldPicture() {
        let again = new.after(.opened(access: true), .copied(alsoOpened: nil), .closed, .opened(access: true))
        #expect(again.step == .card)
        #expect(again.after(.captureEnded(alsoOpened: "Other"), .continued).step == .card)
    }
}

struct OtherAppsTests {
    private func window(_ id: CGWindowID, of owner: pid_t, _ width: CGFloat = 400, _ height: CGFloat = 300) -> OtherApps.Window {
        OtherApps.Window(id: id, owner: owner, layer: 25, frame: CGRect(x: 0, y: 0, width: width, height: height))
    }

    private func newcomer(in windows: OtherApps.Window...) -> String? {
        let apps: [pid_t: OtherApps.App] = [
            1: .init(bundleID: "com.mafiefa.nab", name: "Nab"),
            2: .init(bundleID: "com.apple.finder", name: "Finder"),
            3: .init(bundleID: "com.example.tools", name: "Screen Tools"),
            4: .init(bundleID: nil, name: "Bare"),
        ]
        return OtherApps.newcomer(in: windows, before: [10, 11], own: 1) { apps[$0] }
    }

    @Test func onlyANewWindowOfAnotherAppCounts() {
        #expect(newcomer(in: window(10, of: 3)) == nil)
        #expect(newcomer(in: window(20, of: 1)) == nil)
        #expect(newcomer(in: window(20, of: 2)) == nil)
        #expect(newcomer(in: window(20, of: 3, 400, 39)) == nil)
        #expect(newcomer(in: window(20, of: 99)) == nil)
        #expect(newcomer(in: window(20, of: 3, 40, 40)) == "Screen Tools")
    }

    @Test func theFirstOneThatCountsIsNamed() {
        #expect(newcomer(in: window(20, of: 1), window(21, of: 2), window(22, of: 4), window(23, of: 3)) == "Bare")
    }
}
