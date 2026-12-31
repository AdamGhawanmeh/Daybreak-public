import SwiftUI
import UniformTypeIdentifiers
import UserNotifications
import WakeCore

/// What goes into a backup file and how it comes back.
enum BackupStore {
    /// Choices worth moving to another phone. Counters, permissions and caches stay behind.
    private static let keys = ["brighten","byEnabled","codeNames","eveningMinutes","eveningReminder","feelings","hushMissions","keepAlive","keepVolume",Look.key,"missionLimit","ownPhrases","retryDefault","savedLines",
        "sleepAudio","sleepMovement","sleepRecheck",SleepChoice.sound,SleepChoice.recent,SleepChoice.volume,SleepChoice.timer,SleepChoice.together,"useSpeaker","weatherUnit","lastRoutine","lastAlarm","lastQuick","bedtimeOn","bedtimeMinute"]
    static var before: URL { URL.documentsDirectory.appending(path:"Before restore.daybreak") }

    @MainActor static func make(_ ledger: Ledger) throws -> Backup {
        var copy = ledger
        // Recordings of a night are private and large.
        for i in copy.sleep.indices { copy.sleep[i].clips = nil }
        copy.sleep.removeAll { $0.end == nil }
        copy.retired = []; copy.routine = nil
        var files: [Backup.File] = []
        for rule in ledger.alarms.map(\.rule) {
            for url in [backgroundURL(rule.id)] + rule.steps.map({ reference($0.id) }) { if let data = try? Data(contentsOf:url) { files.append(.init(place:.picture,name:url.lastPathComponent,data:data)) } }
        }
        for step in (ledger.habits ?? []).flatMap(\.steps) { if let data = try? Data(contentsOf:reference(step.id)) { files.append(.init(place:.picture,name:reference(step.id).lastPathComponent,data:data)) } }
        for sound in Tones.own { if let url = Tones.url(sound.id), url.lastPathComponent == sound.id+".wav" { files.append(.init(place:.sound,name:url.lastPathComponent,data:try Data(contentsOf:url))) } }
        let settings = UserDefaults.standard.dictionaryRepresentation().filter { keys.contains($0.key) }
        return Backup(made:Date(),ledger:try JSONEncoder().encode(copy),settings:try PropertyListSerialization.data(fromPropertyList:settings,format:.binary,options:0),files:files)
    }
    /// Reads all of it before anything is changed.
    struct Contents { let backup: Backup, ledger: Ledger, settings: [String:Any] }
    static func open(_ data: Data) throws -> Contents {
        let backup = try Backup.read(data)
        guard let ledger = try? JSONDecoder().decode(Ledger.self,from:backup.ledger), let settings = try? PropertyListSerialization.propertyList(from:backup.settings,format:nil) as? [String:Any] else { throw Backup.Problem.damaged }
        return Contents(backup:backup,ledger:ledger,settings:settings.filter { keys.contains($0.key) })
    }
    static func open(_ url: URL) throws -> Contents {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        return try open(Data(contentsOf:url))
    }
    static func write(_ contents: Contents) throws {
        for file in contents.backup.files {
            let folder = file.place == .picture ? URL.documentsDirectory : Tones.folder
            try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
            try file.data.write(to:folder.appending(path:file.name),options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
        }
        for (key,value) in contents.settings { UserDefaults.standard.set(value,forKey:key) }
    }
}
extension AlarmStore {
    /// Replaces everything. The old data stays in a file of its own until the next time.
    func load(_ contents: BackupStore.Contents) async -> Bool {
        guard locked == nil, active == nil else { message = "An alarm is ringing. Finish it first."; return false }
        do {
            try BackupStore.make(data).encoded().write(to:BackupStore.before,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
            try BackupStore.write(contents)
            let now = Date(), clips = data.sleep.flatMap { ($0.clips ?? []).map(\.file) }
            var next = contents.ledger
            next.alarms = next.alarms.compactMap { Occurrence.restored($0.rule,at:now) }
            next.sleep.removeAll { $0.end == nil }; next.routine = nil
            // A night being tracked at this moment goes on.
            if let running = data.sleep.first(where:{ $0.end == nil }) { next.sleep.insert(running,at:0) }
            let kept = Set(next.sleep.flatMap { ($0.clips ?? []).map(\.file) })
            try update { $0 = next }
            SnoreFiles.remove(clips.filter { !kept.contains($0) })
        } catch { message = error.localizedDescription; return false }
        // Reminders of the old alarms go. The regular ones are planned again.
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        await repair()
        tick()
        Bedtime.shared.start(); EveningReminder.plan()
        return true
    }
}

extension UTType { static let daybreak = UTType(exportedAs:"com.adamghawanmeh.daybreak.backup",conformingTo:.data) }
struct BackupDocument: FileDocument {
    static let readableContentTypes = [UTType.daybreak]
    let data: Data
    init(_ data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents:data) }
}

struct BackupPage: View {
    @EnvironmentObject private var store: AlarmStore
    @State private var document: BackupDocument?
    @State private var saving = false
    @State private var opening = false
    @State private var found: BackupStore.Contents?
    @State private var note: String?
    @State private var working = false
    @State private var hasOld = FileManager.default.fileExists(atPath:BackupStore.before.path)
    var body: some View {
        List {
            Section { Scenery("backup",height:170) }.listRowBackground(Color.clear)
            Section {
                Button { save() } label: { RowLabel("Save a backup","square.and.arrow.up.fill",.orange) }
                Button { opening = true } label: { RowLabel("Load a backup","square.and.arrow.down.fill",.blue) }
                if hasOld { Button { look { try BackupStore.open(BackupStore.before) } } label: { RowLabel("Undo the last load","arrow.uturn.backward",.gray) } }
            } header: { InfoHeader("One file","It holds alarms, habits, routines, history, settings, photos and your own sounds. Snoring recordings are left out.") }.listRowBackground(Color.panel)
            Section { Label("The file is not encrypted. Anyone who has it can read it.",systemImage:"lock.open.fill").font(.subheadline).foregroundStyle(.secondary) }.listRowBackground(Color.panel)
        }.foregroundStyle(Color.primary).scrollContentBackground(.hidden).background(Color.night).navigationTitle("Backup").navigationBarTitleDisplayMode(.inline)
        .disabled(working).overlay { if working { ProgressView().controlSize(.large) } }
        .fileExporter(isPresented:$saving,document:document,contentType:.daybreak,defaultFilename:"Daybreak \(Date().formatted(.iso8601.year().month().day()))") { result in
            document = nil
            switch result { case .success: note = "Backup saved."; case .failure(let error): note = error.localizedDescription }
        }
        .fileImporter(isPresented:$opening,allowedContentTypes:[.daybreak,.data]) { result in look { try BackupStore.open(result.get()) } }
        .confirmationDialog("Replace everything in Daybreak?",isPresented:Binding(get:{ found != nil },set:{ if !$0 { found = nil } }),titleVisibility:.visible,presenting:found) { contents in
            Button("Replace",role:.destructive) { load(contents) }
        } message: { c in
            Text("Backup from \(c.backup.made.formatted(date:.abbreviated,time:.shortened)) with \(c.ledger.alarms.filter { $0.rule.habit == nil }.count) alarms and \((c.ledger.habits ?? []).filter { $0.ended == nil }.count) habits. What you have now is kept, so you can go back.")
        }
        .alert("Backup",isPresented:Binding(get:{ note != nil },set:{ if !$0 { note = nil } })) { Button("OK") {} } message: { Text(note ?? "") }
    }
    private func save() {
        do { document = BackupDocument(try BackupStore.make(store.data).encoded()); saving = true } catch { note = error.localizedDescription }
    }
    private func look(_ open: ()throws->BackupStore.Contents) { do { found = try open() } catch { note = error.localizedDescription } }
    private func load(_ contents: BackupStore.Contents) {
        working = true
        Task {
            let done = await store.load(contents)
            working = false; hasOld = FileManager.default.fileExists(atPath:BackupStore.before.path)
            if done { note = "Backup loaded." }
        }
    }
}
