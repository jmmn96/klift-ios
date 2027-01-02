import KliftKit
import SwiftUI
import UniformTypeIdentifiers

private struct ExportFile: FileDocument {
    static let readableContentTypes = [UTType.commaSeparatedText, .json]
    let data: Data, type: UTType, name: String
    init(_ data: Data, _ type: UTType, name: String) { (self.data, self.type, self.name) = (data, type, name) }
    init(configuration: ReadConfiguration) throws { self.init(configuration.file.regularFileContents ?? Data(), configuration.contentType, name: "") }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

/// Export of everything (klift ADR 0041), and export and import of lifts (klift ADR 0015). The server reads the file; it says what is wrong before anything is
/// saved. Before that, `CheckedCSV` refuses a file with instructions for an AI or a database, on the phone (klift ADR 0060).
struct CSVView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("lastImport") private var lastImport = Data()
    @State private var export: ExportFile?
    @State private var isChoosing = false
    @State private var csv: CheckedCSV?
    @State private var report: ImportReport?
    @State private var createsMissing = false
    @State private var isUndoing = false
    @State private var note: String?

    var body: some View {
        Form {
            if let problem = model.problem { Problem(problem) }
            if let note { Text(note) }
            Section {
                Button("Export everything", systemImage: "square.and.arrow.up") {
                    Task { export = await model.exportAll().map { ExportFile($0, .json, name: "klift-\(calendarDay(.now)).json") } }
                }
            } header: {
                Text("Export")
            } footer: {
                Note {
                    Text("One JSON file with everything Klift stores about you: lifts, WODs, runs, plans, routines, weigh-ins, your own exercises and settings.")
                }
            }
            Section {
                Button("Export lifts", systemImage: "square.and.arrow.up") {
                    Task { export = await model.exportLifts().map { ExportFile($0, .commaSeparatedText, name: "lifts-\(calendarDay(.now)).csv") } }
                }
            } footer: {
                Note {
                    Text("A CSV file with one row per set. It can be imported again as it is.")
                }
            }
            Section {
                Button(csv == nil ? "Choose a CSV file" : "Choose another file", systemImage: "folder") { isChoosing = true }
                if let csv, !csv.findings.isEmpty { refusal(csv.findings) }
                if let csv, let report { result(report, csv) }
            } header: {
                Text("Import")
            } footer: {
                Note {
                    Text("One row per set, with a header row: date (YYYY-MM-DD), exercise, weight_kg, reps, and optionally set, unit (s when the reps are seconds), rpe, side (L or R), warmup (y) and notes. Weights in kg: dumbbells per hand, kettlebells per bell, 0 for bodyweight.")
                }
            }
            if let last = try? JSONDecoder().decode(LastImport.self, from: lastImport) {
                Section("Last import") {
                    Text("\(counted(last.entries, .lift)), \(dayText(last.day))")
                    Button("Undo this import", role: .destructive) { isUndoing = true }
                        .confirmationDialog("Delete the \(counted(last.entries, .lift)) of this import? Changes you made to them since are lost too.", isPresented: $isUndoing, titleVisibility: .visible) {
                            Button("Delete \(counted(last.entries, .lift))", role: .destructive) {
                                Task { if await model.undoImport(last.id) { (lastImport, note) = (Data(), String(localized: "The import is undone.")) } }
                            }
                        }
                }
            }
        }
        .disabled(model.isBusy)
        .overlay { if model.isBusy { ProgressView() } }
        .navigationTitle("Export and import")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { model.problem = nil }
        .fileExporter(isPresented: Binding { export != nil } set: { if !$0 { export = nil } }, document: export, contentType: export?.type ?? .json,
                      defaultFilename: export?.name) { _ in export = nil }
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.commaSeparatedText, .plainText]) { choice in
            if case .success(let url) = choice { Task { await check(url) } }
        }
    }

    @ViewBuilder private func result(_ report: ImportReport, _ csv: CheckedCSV) -> some View {
        if report.entries > 0 {
            Text("\(counted(report.entries, .lift)), \(counted(report.sets, .set)) from \(report.firstDate.map(dayText) ?? "") to \(report.lastDate.map(dayText) ?? ""), \(counted(report.exercises, .exercise)), \(counted(report.sessions, .session))")
                .fontWeight(.medium)
        } else {
            Text("Nothing new to import").fontWeight(.medium)
        }
        if report.duplicates > 0 { Text("\(counted(report.duplicates, .lift)) already in your log will be skipped").foregroundStyle(Color.quiet) }
        if !report.errors.isEmpty {
            Problem(String(localized: "Fix these rows in the file, then choose it again. Nothing is imported until every row is right."))
            ForEach(report.errors, id: \.text) { Text($0.text).font(.subheadline) }
            if report.moreErrors > 0 { Text("And \(report.moreErrors) more").foregroundStyle(Color.quiet) }
        }
        if !report.missingExercises.isEmpty {
            Text("Klift doesn't know: \(report.missingExercises.joined(separator: ", ")). Rename them in the file to Klift's names, or create them.")
            Toggle("Add them as new exercises", isOn: $createsMissing)
        }
        if csv.hidden > 0 { Text("\(counted(csv.hidden, .hiddenCharacter)) taken out of the file").foregroundStyle(Color.quiet) }
        Button("Import", systemImage: "square.and.arrow.down") { Task { await save() } }.fontWeight(.semibold).disabled(!report.canImport(creatingMissing: createsMissing))
    }

    @ViewBuilder private func refusal(_ findings: [CheckedCSV.Finding]) -> some View {
        Problem(String(localized: "Klift won't import this file. It has text that reads like an instruction to an AI or a database. Nothing was sent."))
        ForEach(findings.prefix(10)) { Text("Row \($0.row): \($0.text)").font(.subheadline) }
        if findings.count > 10 { Text("And \(findings.count - 10) more").foregroundStyle(Color.quiet) }
        Text("If the file is your own, change these rows and choose it again.").foregroundStyle(Color.quiet)
    }

    private func check(_ url: URL) async {
        (csv, report, note, createsMissing) = (nil, nil, nil, false)
        let isOpen = url.startAccessingSecurityScopedResource()
        defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return note = String(localized: "The file can't be read.") }
        guard data.count <= 2_000_000 else { return note = String(localized: "The file is larger than 2 MB: split it into smaller files.") }
        let checked = await Task.detached { CheckedCSV(data) }.value
        csv = checked
        if let data = checked.data { report = await model.checkImport(data) }
    }

    private func save() async {
        guard let data = csv?.data, let done = await model.importLifts(data, creatingMissing: createsMissing) else { return }
        if let id = done.importId { lastImport = (try? JSONEncoder().encode(LastImport(id: id, entries: done.entries, day: calendarDay(.now)))) ?? Data() }
        note = done.createdExercises.isEmpty ? String(localized: "Imported \(counted(done.entries, .lift))")
            : String(localized: "Imported \(counted(done.entries, .lift)) and \(counted(done.createdExercises.count, .newExercise))")
        (self.csv, report) = (nil, nil)
    }
}
