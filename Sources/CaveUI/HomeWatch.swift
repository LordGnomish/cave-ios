// Keeps asking the home, and tells the screen what to show. The rules are in contracts/home-2.md. The states, the times and
// the words are those of src/lib/watchHome.ts in cave-portal. The app has to be different in this:
// - The phone stops an app in the background, and cuts its line. So there is goesAway, and one state more: away.
// - The phone may sleep and tell nobody. But its clock goes on, so a second that was much too long was a pause.
// - A browser does not say why a line has ended. Here a no on the line is seen, and counts at once.
// The values are always in one of these states. From the first three, askNow and wasAway lead to asking at once:
//   asking   A question is on its way. All who want to ask now are one wish, and that is asked after a good answer.
//   quiet    The last answer was good. It asks again after 30 seconds, or when the line says changed, begins or ends.
//   waiting  The last answer was lost. It asks again after 1, 2, 4, 8, and then always 15 seconds, and not earlier.
//   away     The app is in the background. Nothing runs, and nothing is on its way. Only wasAway leads out of here.
//   over     The home said no, or somebody called stop. This is like away, but nothing leads out of here.
// A question that was given up stays on its way, because a no for it still counts. When a third one goes out, the oldest
// ends. Names and lines that were lost wait for the same times, and a line is lost too when it is silent for 30 seconds.

@MainActor final class HomeWatch {
    typealias Shown = (state: HomeClient.State, things: [HomeThing])
    /// Four timers, and what can be on its way. A question for the values has a number, because there may be two.
    private enum Name: Hashable { case second, values, names, line, question(Int), namesQuestion, openLine }
    private let site: String
    private let ask: HomeAsk
    private let tell: (Shown, HomeNames?) throws -> Void
    private var client: HomeClient
    private var ends: [Name: () -> Void] = [:] // what runs or is on its way, and what ends it
    private var lost: [Name: Int] = [:] // how many values, names or lines were lost in a row
    private var (isAway, isOver) = (false, false)
    private var lastSecond = 0
    private var question = 0 // the last one for the values. Only its answer leads on
    private var hasWish = false // to ask once more after it
    private var pressed = -1_000 // when a press has asked the last time
    private var names: HomeNames?
    private var namesAsked = 0 // the last time
    private var wantsNames = false // once more, after the question that is open
    private var now: Int { ask.tools.now().stopwatch }
    private var hasSlept: Bool { now - lastSecond > 10_000 }
    private func end(_ name: Name) { ends.removeValue(forKey: name)?() }

    /// tell is called at once, after every answer, and every second, until the home says no or somebody calls stop.
    init(site: String, ask: HomeAsk, tell: @escaping (Shown, HomeNames?) throws -> Void) {
        (self.site, self.ask, self.tell) = (site, ask, tell)
        client = HomeClient(site: site, room: ask.room)
        wasAway()
    }

    /// For a person who pulls down. One pull in a second counts, and the others are nothing.
    func askNow() {
        guard now - pressed >= 1_000 else { return }
        pressed = now
        askForValues()
    }

    func goesAway() {
        isAway = true
        for name in ends.keys { end(name) }
    }

    /// For an app that comes back from the background. The start is the end of a pause too.
    func wasAway() {
        guard !isOver else { return }
        isAway = false
        (lastSecond, namesAsked) = (now, now) // both count from here
        client.wasAway()
        say()
        start(.second, after: 1, act: say) // things get old by themselves
        askForValues()
        askForNames()
        openLine()
    }

    func stop() {
        (isOver, names) = (true, nil)
        goesAway()
    }

    private func askForValues() {
        let word = ask.tools.newWord() // the client refuses it if it is still on its way. The next one will be another
        guard !isAway, client.asks(word, at: ask.tools.now()) else { return start(.values, after: 1, act: askForValues) }
        end(.values)
        hasWish = false
        let open = ends.keys.compactMap { if case .question(let number) = $0 { number } else { nil } }
        if open.count > 1 { end(.question(open.min()!)) }
        question += 1
        send(.question(question), .values, word) { [self, mine = question] _ in
            guard mine == question else { return }
            let isGood = client.shows(at: ask.tools.now()).state == .good
            if isGood { lost[.values] = nil }
            start(.values, after: isGood ? 30 : nil, act: askForValues)
            if isGood, hasWish { askForValues() }
            say()
        }
    }

    private func wish() {
        hasWish = ends[.question(question)] != nil
        if !hasWish, lost[.values] == nil { askForValues() } // while it is waiting, the next one comes by itself
    }

    private func askForNames() {
        wantsNames = ends[.namesQuestion] != nil
        guard !isAway, !wantsNames else { return }
        end(.names)
        namesAsked = now
        let word = ask.tools.newWord()
        send(.namesQuestion, .names, word) { [self] answer in
            let found = HomeNames(answer, site: site, ask: word)
            names = found ?? names
            if found != nil { lost[.names] = nil } else { start(.names, act: askForNames) }
            if found != nil, wantsNames { askForNames() }
            say()
        }
    }

    /// Its ten seconds are a timer like the others. Whoever ends that ends the request too, and the answer is lost.
    private func send(_ name: Name, _ what: HomeAsk.Question, _ word: String, then: @escaping (HomeAnswer) -> Void) {
        var answer = HomeAnswer.noAnswerInTime
        var endRequest: () -> Void = {}
        let endTimer = ask.tools.every(10_000) { self.end(name) }
        ends[name] = { [self] in
            endTimer()
            endRequest()
            client.hears(word, answer)
            then(answer)
        }
        ask.send(what, word, begins: { endRequest = $0 }) { [self] heard, isWhole in
            guard isWhole else { return stops(ifNo: heard) }
            if hasSlept { wasAway() } // and so this question is given up
            answer = heard
            end(name)
        }
    }

    /// A no is about the session. Wherever it comes from, it ends everything, and the names are gone.
    private func stops(ifNo answer: HomeAnswer) {
        client.hearsElsewhere(answer)
        let shown = client.shows(at: ask.tools.now())
        guard [.signedOut, .notAllowed].contains(shown.state) else { return }
        stop()
        try? tell(shown, names)
    }

    private func openLine() {
        guard !isAway else { return }
        end(.openLine)
        start(.line, after: 30, act: lineEnds)
        var reader = HomeLine()
        var isNew = true // until its first word
        ask.send(.changes, "", begins: { ends[.openLine] = $0 }) { [self] answer, isEnd in
            stops(ifNo: answer)
            if hasSlept { return wasAway() } // and a new line has taken its place
            guard !isEnd, case .response(200, let type?, let bytes) = answer, // and nothing but this type is a line
                  type.wholeMatch(of: #/(?i)\s*text/event-stream\s*(;.*)?/#) != nil else { return lineEnds() }
            for word in reader.hears(bytes) {
                start(.line, after: 30, act: lineEnds)
                if !isNew { lost[.line] = nil } // a line that always ends after its first word is not well
                if isNew || word == .changed { wish() }
                isNew = false
            }
            if reader.isBroken { lineEnds() }
        }
    }

    private func lineEnds() {
        end(.openLine)
        start(.line, act: openLine)
        wish()
    }

    /// The screen may stop everything from inside of tell. So whatever comes after it looks at isAway first.
    private func say() {
        guard !isAway else { return }
        if hasSlept { return wasAway() }
        lastSecond = now
        let shown = client.shows(at: ask.tools.now())
        try? tell(shown, names) // if this fails, it is told again in a second
        if now - namesAsked >= 60_000, shown.things.contains(where: { names?.called($0) == nil }) { askForNames() }
    }

    /// A timer takes the place of the one with the same name. Without seconds it waits 1, 2, 4, 8, and then always 15.
    private func start(_ name: Name, after seconds: Int? = nil, act: @escaping () -> Void) {
        end(name)
        guard !isAway else { return }
        let times = lost[name, default: 0]
        if seconds == nil { lost[name] = times + 1 }
        ends[name] = ask.tools.every(1_000 * (seconds ?? [1, 2, 4, 8, 15][min(times, 4)]), act: act)
    }
}
