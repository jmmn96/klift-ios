import KliftKit
import SwiftUI

/// Races to complete, such as the SuperHalfs (klift ADR 0057). Your own progress only: nobody else sees it, and there is no ranking.
struct RaceListsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        List {
            if let problem = model.racesProblem, model.raceList == nil { Problem(problem) }
            if let log = model.log, let series = model.raceList?.series {
                Section {
                    ForEach(series) { series in
                        let progress = SeriesProgress(series, log: log, now: model.now)
                        NavigationLink(value: Route.raceSeries(series.id)) {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(series.name).font(.headline)
                                SeriesBar(progress: progress)
                                Text(progress.summary).font(.subheadline).foregroundStyle(Color.quiet)
                            }
                            .padding(.vertical, 4)
                            .accessibilityElement(children: .combine)
                        }
                    }
                } footer: {
                    Note { Text("Klift isn't connected to these series. They decide what counts for their medals.") }
                }
            }
        }
        .navigationTitle("Race lists")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.loadRaces() }
    }
}

extension SeriesProgress {
    /// "2 of 6", with what is next when you have started.
    var summary: String { isComplete ? String(localized: "Complete: \(done.count) of \(series.races.count) races")
            : series.needed < series.races.count ? String(localized: "\(count) of \(series.needed), from \(series.races.count) races") : String(localized: "\(count) of \(series.needed)") }
}

/// A piece for every race it takes. Never without the words next to it.
private struct SeriesBar: View {
    let progress: SeriesProgress

    var body: some View {
        HStack(spacing: progress.series.needed > 12 ? 2 : 4) {
            ForEach(0..<progress.series.needed, id: \.self) { n in
                Capsule().fill(n < progress.count ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.fill.secondary)).frame(height: 6)
            }
        }
        .accessibilityHidden(true)
    }
}

struct RaceSeriesView: View {
    @Environment(AppModel.self) private var model
    let id: String

    var body: some View {
        List {
            if let problem = model.problem { Problem(problem) }
            if let log = model.log, let list = model.raceList, let series = list.series(id) {
                let progress = SeriesProgress(series, log: log, now: model.now)
                Section { SeriesBoard(progress: progress) }.listRowBackground(Color.rubber)
                if !progress.done.isEmpty {
                    Section("Done, fastest first") {
                        ForEach(progress.done) { item in
                            if let run = item.best {
                                link(item) { InfoRow(title: item.race.name, detail: "\(item.race.place) · \(dayText(run.performedOn))", value: clock(run.durationS)) }
                            }
                        }
                    }
                }
                if !progress.left.isEmpty {
                    Section(progress.isComplete ? "More races" : "Still to run") {
                        ForEach(progress.left) { item in link(item) { InfoRow(title: item.race.name, detail: detail(item, log)) } }
                    }
                }
                Section {
                    if let url = series.url, url.scheme == "https" { Link(destination: url) { Label("Site of \(series.organiser)", systemImage: "safari") } }
                } footer: {
                    Note {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(ServerText.seriesNote(series.note))
                            if !series.organiser.isEmpty { Text("Klift isn't connected to \(series.organiser). They decide what counts for their medal.") }
                            Text("Dates come from the organisers. Klift last checked them on \((calendarDate(list.checkedOn) ?? .now).formatted(.dateTime.day().month(.wide).year())): look at their site before you enter.")
                        }
                    }
                }
            }
        }
        .navigationTitle(model.raceList?.series(id)?.name ?? String(localized: "Race list"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.loadRaces() }
        .onAppear { model.problem = nil }
    }

    private func link(_ item: SeriesProgress.Item, @ViewBuilder _ row: () -> some View) -> some View { NavigationLink(value: Route.listedRace(series: id, race: item.race.key), label: row) }

    private func detail(_ item: SeriesProgress.Item, _ log: Log) -> String {
        [item.race.place, log.planned(item.race, now: model.now) != nil ? String(localized: "In your plan") : nil, item.race.daysText(now: model.now), item.race.entryText(now: model.now),
         item.early.map { String(localized: "Your race of \(dayText($0.performedOn)) was too early to count") }].compactMap(\.self).joined(separator: " · ")
    }
}

private struct SeriesBoard: View {
    @ScaledMetric(relativeTo: .largeTitle) private var bigSize = 56.0
    let progress: SeriesProgress

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(progress.count)").font(.system(size: bigSize, weight: .semibold).width(.condensed)).monospacedDigit()
                Text("of \(progress.series.needed)").font(.title3).foregroundStyle(Color.quiet)
                Spacer(minLength: 0)
                if progress.isComplete { Label("Complete", systemImage: "medal.fill").font(.headline) }
            }
            .accessibilityElement(children: .combine)
            SeriesBar(progress: progress)
        }
        .foregroundStyle(.white)
        .padding(.vertical, 8)
        .environment(\.colorScheme, .dark)
    }
}

extension SeriesRace {
    var countryName: String { Locale.current.localizedString(forRegionCode: country) ?? country }
    var place: String { "\(city), \(countryName)" }

    /// "Sun 3 Oct 2027", or two days.
    func daysText(now: Date) -> String {
        let days = days(now: now)
        return days.isEmpty ? String(localized: "No date yet") : listed(days.map(dayText))
    }

    func entryText(now: Date) -> String? {
        guard !days(now: now).isEmpty else { return nil }
        switch entries {
        case "open": return String(localized: "Entries open")
        case "full": return String(localized: "Full")
        case "later": return String(localized: "Entries open later")
        default: return nil
        }
    }
}

/// One race of a list: when it is, and which of your runs it was.
struct ListedRaceView: View {
    @Environment(AppModel.self) private var model
    @State private var isChoosing = false
    let seriesId, key: String

    var body: some View {
        List {
            if let problem = model.problem { Problem(problem) }
            if let log = model.log, let series = model.raceList?.series(seriesId), let race = series.races.first(where: { $0.key == key }) {
                let mine = log.runs(of: race), found = log.candidates(for: race), days = race.days(now: model.now)
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(race.name).font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
                        Text("\(race.place) · \(distanceName(race.distanceM))").foregroundStyle(Color.quiet)
                    }
                    LabeledContent("Next", value: race.daysText(now: model.now))
                    if let entries = race.entryText(now: model.now) { LabeledContent("Entries", value: entries) }
                    if let day = log.planned(race, now: model.now) {
                        Label("In your plan on \(dayText(day))", systemImage: "checkmark.circle.fill")
                    } else {
                        ForEach(days, id: \.self) { day in
                            Button(days.count > 1 ? "Add to plan: \(dayText(day))" : "Add to plan", systemImage: "calendar.badge.plus") { Task { await model.plan(race, on: day) } }
                        }
                    }
                    if race.url.scheme == "https" { Link(destination: race.url) { Label("Organiser's site", systemImage: "safari") } }
                } footer: {
                    if days.isEmpty { Note { Text("Klift only shows a date that the organiser gives. Look at their site.") } }
                }
                Section {
                    ForEach(mine) { run in
                        HStack {
                            InfoRow(title: dayText(run.performedOn), detail: tooEarly(run, race, series) ?? "\(run.name) · \(run.pace)", value: clock(run.durationS))
                            Menu {
                                Button("Open this race", systemImage: "pencil") { model.runDraft = RunDraft(editing: run) }
                                Button("Not this race", systemImage: "xmark") { Task { await model.set(run, as: nil) } }
                            } label: {
                                Image(systemName: "ellipsis.circle").frame(minWidth: 44, minHeight: 44)
                            }
                            .accessibilityLabel("Options for your race of \(dayText(run.performedOn))")
                        }
                    }
                    if mine.isEmpty { Text("Not in your log yet").foregroundStyle(Color.quiet) }
                    if !found.isEmpty { Button("Choose a race you ran", systemImage: "list.bullet") { isChoosing = true } }
                    Button(mine.isEmpty ? "I ran it: log it" : "Log another year", systemImage: "square.and.pencil") { model.runDraft = RunDraft(ran: race, today: calendarDay(model.now)) }
                } header: {
                    Text("Your races here")
                }
            }
        }
        .buttonStyle(.borderless)
        .disabled(model.isBusy)
        .navigationTitle("Race")
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.loadRaces() }
        .onAppear { model.problem = nil }
        .sheet(isPresented: $isChoosing) {
            if let log = model.log, let race = model.raceList?.series(seriesId)?.races.first(where: { $0.key == key }) { RaceChooser(race: race, runs: log.candidates(for: race)) }
        }
    }

    private func tooEarly(_ run: Run, _ race: SeriesRace, _ series: RaceSeries) -> String? {
        race.countsFrom.flatMap { run.performedOn < $0 ? String(localized: "Doesn't count for \(series.name): races count from \(dayText($0))") : nil }
    }
}

/// Which race of your log it was.
private struct RaceChooser: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let race: SeriesRace
    let runs: [Run]

    var body: some View {
        NavigationStack {
            List {
                if let problem = model.problem { Problem(problem) }
                Section("Which one was the \(race.name)?") {
                    ForEach(runs) { run in
                        Button { Task { if await model.set(run, as: race) { dismiss() } } } label: {
                            InfoRow(title: run.name, detail: "\(dayText(run.performedOn)) · \(kilometres(run.distanceM))", value: clock(run.durationS)).contentShape(.rect)
                        }
                        .tint(.primary)
                    }
                }
                .textCase(nil)
            }
            .disabled(model.isBusy)
            .navigationTitle("Your races")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}
