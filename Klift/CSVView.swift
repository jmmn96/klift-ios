import KliftKit
import SwiftUI
import UniformTypeIdentifiers

private struct CSVFile: FileDocument {
    static let readableContentTypes = [UTType.commaSeparatedText]
    let data: Data
    init(_ data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

/// Export and import of lifts (klift ADR 0015). The server reads the file; it says what is wrong before anything is saved.
struct CSVView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("lastImport") private var lastImport = Data()
    @State private var export: CSVFile?
    @State private var isChoosing = false
    @State private var csv: Data?
    @State private var report: ImportReport?
    @State private var createsMissing = false
    @State private var isUndoing = false
    @State private var note: String?

    var body: some View {
        Form {
            if let problem = model.problem { Problem(problem) }
            if let note { Text(note) }
            Section {
                Button("Export lifts", systemImage: "square.and.arrow.up") { Task { export = await model.exportLifts().map(CSVFile.init) } }
            } footer: {
                Note {
                    Text("One row per set. The file can be imported again as it is.")
                }
            }
            Section {
                Button(report == nil ? "Choose a CSV file" : "Choose another file", systemImage: "folder") { isChoosing = true }
                if let report { result(report) }
            } header: {
                Text("Import")
            } footer: {
                Note {
                    Text("One row per set, with a header row: date (YYYY-MM-DD), exercise, weight_kg, reps, and optionally set, unit (s when the reps are seconds), rpe, side (L or R), warmup (y) and notes. Weights in kg: dumbbells per hand, kettlebells per bell, 0 for bodyweight.")
                }
            }
            if let last = try? JSONDecoder().decode(LastImport.self, from: lastImport) {
                Section("Last import") {
                    Text("\(counted(last.entries, "lift")), \(dayText(last.day))")
                    Button("Undo this import", role: .destructive) { isUndoing = true }
                        .confirmationDialog("Delete the \(counted(last.entries, "lift")) of this import? Changes you made to them since are lost too.", isPresented: $isUndoing, titleVisibility: .visible) {
                            Button("Delete \(counted(last.entries, "lift"))", role: .destructive) {
                                Task { if await model.undoImport(last.id) { (lastImport, note) = (Data(), "The import is undone.") } }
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
        .fileExporter(isPresented: Binding { export != nil } set: { if !$0 { export = nil } }, document: export, contentType: .commaSeparatedText,
                      defaultFilename: "lifts-\(calendarDay(.now)).csv") { _ in export = nil }
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.commaSeparatedText, .plainText]) { choice in
            if case .success(let url) = choice { Task { await check(url) } }
        }
    }

    @ViewBuilder private func result(_ report: ImportReport) -> some View {
        if report.entries > 0 {
            Text("\(counted(report.entries, "lift")), \(counted(report.sets, "set")) from \(report.firstDate.map(dayText) ?? "") to \(report.lastDate.map(dayText) ?? ""), \(counted(report.exercises, "exercise")), \(counted(report.sessions, "session"))")
                .fontWeight(.medium)
        } else {
            Text("Nothing new to import").fontWeight(.medium)
        }
        if report.duplicates > 0 { Text("\(counted(report.duplicates, "lift")) already in your log will be skipped").foregroundStyle(Color.quiet) }
        if !report.errors.isEmpty {
            Problem("Fix these rows in the file, then choose it again. Nothing is imported until every row is right.")
            ForEach(report.errors, id: \.text) { Text($0.text).font(.subheadline) }
            if report.moreErrors > 0 { Text("And \(report.moreErrors) more").foregroundStyle(Color.quiet) }
        }
        if !report.missingExercises.isEmpty {
            Text("Klift doesn't know: \(report.missingExercises.joined(separator: ", ")). Rename them in the file to Klift's names, or create them.")
            Toggle("Create them as my own exercises", isOn: $createsMissing)
        }
        Button("Import", systemImage: "square.and.arrow.down") { Task { await save() } }.fontWeight(.semibold).disabled(!report.canImport(creatingMissing: createsMissing))
    }

    private func check(_ url: URL) async {
        (csv, report, note, createsMissing) = (nil, nil, nil, false)
        let isOpen = url.startAccessingSecurityScopedResource()
        defer { if isOpen { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return note = "The file can't be read." }
        guard data.count <= 2_000_000 else { return note = "The file is larger than 2 MB: split it into smaller files." }
        csv = data
        report = await model.checkImport(data)
    }

    private func save() async {
        guard let csv, let done = await model.importLifts(csv, creatingMissing: createsMissing) else { return }
        if let id = done.importId { lastImport = (try? JSONEncoder().encode(LastImport(id: id, entries: done.entries, day: calendarDay(.now)))) ?? Data() }
        note = "Imported \(counted(done.entries, "lift"))" + (done.createdExercises.isEmpty ? "" : " and \(counted(done.createdExercises.count, "new exercise"))")
        (self.csv, report) = (nil, nil)
    }
}
