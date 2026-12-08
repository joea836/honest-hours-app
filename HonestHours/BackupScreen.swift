import CoreTransferable
import HoursStore
import PayEngine
import ScreenModels
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Everything on this phone as one file, ready to be shared. It is only made when it is shared.
struct BackupDocument: Transferable {
    let file: BackupFile
    /// "HonestHours_Backup_2026-12-08.json"
    let name: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { document in
            let folder = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let place = folder.appendingPathComponent(document.name)
            try document.file.encoded().write(to: place, options: .atomic)
            return SentTransferredFile(place)
        }
    }
}

/// Save every job and shift to one file, and put such a file back. Free for everyone, always.
struct BackupScreen: View {
    @Environment(\.modelContext) private var context
    @Environment(\.locale) private var locale
    @Query(sort: \Job.sortIndex) private var jobs: [Job]

    /// The settings that travel with a backup.
    private static let settingKeys = ["hoursStyle", "reminders", "timesheetMode", "appearance"]

    @State private var choosing = false
    @State private var waiting: BackupFile?
    @State private var problem: String?
    @State private var restored = 0

    var body: some View {
        let now = AppClock.now()
        let file = BackupStore.make(jobs: jobs, settings: savedSettings, at: now)
        return BackupLayout(
            contents: BackupText.contents(jobs: file.jobs.count, shifts: file.shifts.count + file.clock.sessions.count),
            document: BackupDocument(
                file: file,
                name: BackupText.fileName(on: LocalDate(now, in: .current)) + ".json"
            ),
            wasRestored: restored > 0,
            onRestore: { choosing = true }
        )
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("BACKUP")
                    .font(Theme.display(22))
                    .tracking(2)
                    .foregroundStyle(Theme.text)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("backupTitle")
            }
        }
        .toolbarBackground(Theme.ground, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .sensoryFeedback(.success, trigger: restored)
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.json]) { result in
            switch result {
            case .success(let place):
                read(place)
            case .failure:
                problem = "The file couldn’t be opened. Nothing on this phone was changed."
            }
        }
        .confirmationDialog(
            "Replace everything on this phone?",
            isPresented: showingQuestion,
            titleVisibility: .visible,
            presenting: waiting
        ) { file in
            Button("Replace with this backup", role: .destructive) { restore(file) }
            Button("Cancel", role: .cancel) { waiting = nil }
        } message: { file in
            Text("This backup has " + BackupText.summary(of: file, timeZone: .current, locale: locale)
                + " The jobs and shifts on this phone now will be removed. This can’t be undone.")
        }
        .alert("That didn’t work", isPresented: showingProblem) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
    }

    private var savedSettings: [String: String] {
        var found: [String: String] = [:]
        for key in Self.settingKeys {
            if let value = UserDefaults.standard.string(forKey: key) { found[key] = value }
        }
        return found
    }

    private var showingQuestion: Binding<Bool> {
        Binding(get: { waiting != nil }, set: { if !$0 { waiting = nil } })
    }

    private var showingProblem: Binding<Bool> {
        Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })
    }

    /// Reads the chosen file. Nothing is changed until the question is answered.
    private func read(_ place: URL) {
        let allowed = place.startAccessingSecurityScopedResource()
        defer { if allowed { place.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: place) else {
            problem = "The file couldn’t be opened. Nothing on this phone was changed."
            return
        }
        switch BackupText.read(data) {
        case .success(let file):
            waiting = file
        case .failure(let error):
            problem = BackupText.problem(error)
        }
    }

    private func restore(_ file: BackupFile) {
        waiting = nil
        do {
            try BackupStore.restore(file, context: context)
            for key in Self.settingKeys {
                if let value = file.settings[key] {
                    UserDefaults.standard.set(value, forKey: key)
                } else {
                    UserDefaults.standard.removeObject(forKey: key)
                }
            }
            // The job that was picked may be gone: the Clock falls back to the first one.
            UserDefaults.standard.removeObject(forKey: "selectedJobID")
            restored += 1
        } catch {
            problem = "The backup wasn’t put back. Nothing on this phone was changed."
        }
    }
}

/// The Backup screen drawn from ready-made values.
struct BackupLayout: View {
    /// "2 jobs and 31 shifts"
    let contents: String
    let document: BackupDocument
    var wasRestored = false
    let onRestore: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if wasRestored {
                    Text("Backup put back. Your jobs and shifts are as they were in the file.")
                        .font(Theme.body(15, .semibold))
                        .foregroundStyle(Theme.accentInk)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 16)
                        .accessibilityIdentifier("backupRestored")
                }

                SettingHeading(title: "On this phone")
                SettingCard {
                    Text(contents)
                        .font(Theme.body(17, .semibold))
                        .monospacedDigit()
                        .foregroundStyle(Theme.text)
                        .padding(.horizontal, 16)
                        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                        .accessibilityIdentifier("backupContents")
                }

                ShareLink(item: document, preview: SharePreview(document.name)) {
                    Text("SAVE A BACKUP")
                        .font(Theme.display(22))
                        .tracking(1.5)
                        .foregroundStyle(Theme.ground)
                        .frame(maxWidth: .infinity)
                        .frame(height: 64)
                        .background(Theme.text, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .padding(.top, 16)
                .accessibilityHint("Makes one file with every job and shift, to keep wherever you like")
                .accessibilityIdentifier("saveBackupButton")
                note("One file with every job, shift and setting. Keep it in Files, iCloud Drive or email it to yourself, so a lost or new phone doesn’t lose your hours.")

                SettingHeading(title: "From a file")
                Button(action: onRestore) {
                    Text("Put a backup back")
                        .font(Theme.body(17, .semibold))
                        .foregroundStyle(Theme.text)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .overlay(
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(Theme.track, lineWidth: 1.5)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityHint("Choose a backup file. You are asked before anything is replaced")
                .accessibilityIdentifier("restoreBackupButton")
                note("Replaces everything on this phone with what is in the file. You’ll be asked first.")

                Text("Backup is free, and always will be. Your hours are yours.")
                    .font(Theme.body(13))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 24)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(Theme.ground.ignoresSafeArea())
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(Theme.body(13))
            .foregroundStyle(Theme.muted)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.top, 8)
    }
}
