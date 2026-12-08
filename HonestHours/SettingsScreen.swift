import HoursStore
import PayEngine
import ScreenModels
import SwiftData
import SwiftUI

/// The Settings tab: the list of jobs, how hours are shown, reminders, and a short note on privacy.
struct SettingsScreen: View {
    @Environment(\.modelContext) private var context
    @Environment(\.locale) private var locale
    @Query(sort: \Job.sortIndex) private var jobs: [Job]
    @AppStorage("hoursStyle") private var hoursStyleName = HoursStyle.clock.rawValue
    @AppStorage("reminders") private var reminders = ""
    @AppStorage("appearance") private var appearanceName = AppAppearance.dark.rawValue

    @State private var path: [SettingsRoute] = []
    @State private var problem: String?
    @State private var changes = 0

    private var openJobs: [Job] {
        jobs.filter { !$0.isArchived }
    }

    var body: some View {
        NavigationStack(path: $path) {
            SettingsLayout(
                model: SettingsScreenModel(jobs: jobs.map(\.record), locale: locale),
                hoursStyle: HoursStyle(rawValue: hoursStyleName) ?? .clock,
                onHoursStyle: { style in
                    hoursStyleName = style.rawValue
                    changes += 1
                },
                appearance: AppAppearance(stored: appearanceName),
                onAppearance: { choice in
                    appearanceName = choice.rawValue
                    changes += 1
                },
                remindersSummary: RemindersModel(ReminderSettings(stored: reminders), locale: locale).summary,
                onReminders: { path.append(.reminders) },
                onBackup: { path.append(.backup) },
                onOpen: { path.append(.job($0)) },
                onAdd: add,
                onMove: move,
                onRestore: restore
            )
            .navigationTitle("Settings")
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: SettingsRoute.self) { route in
                switch route {
                case .job(let id):
                    if let job = jobs.first(where: { $0.id == id }) {
                        JobSettingsScreen(job: job, allJobs: jobs)
                    }
                case .reminders:
                    RemindersScreen()
                case .backup:
                    BackupScreen()
                }
            }
        }
        .tint(Theme.text)
        .sensoryFeedback(.success, trigger: changes)
        .alert("That didn’t work", isPresented: showingProblem) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
    }

    private var showingProblem: Binding<Bool> {
        Binding(
            get: { problem != nil },
            set: { if !$0 { problem = nil } }
        )
    }

    private func add() {
        do {
            let job = try JobStore.add(
                name: SettingsScreenModel.newJobName(existing: jobs.map(\.name)),
                like: openJobs.first ?? jobs.first,
                today: LocalDate(AppClock.now(), in: .current),
                among: jobs,
                context: context
            )
            changes += 1
            // Straight into the new job, so the name and rate can be set.
            path.append(.job(job.id))
        } catch {
            problem = "The job wasn’t added. Please try again."
        }
    }

    private func move(_ id: UUID, by step: Int) {
        var order = openJobs
        guard let from = order.firstIndex(where: { $0.id == id }) else { return }
        let to = from + step
        guard order.indices.contains(to) else { return }
        order.swapAt(from, to)
        do {
            try JobStore.reorder(order + jobs.filter(\.isArchived), context: context)
            changes += 1
        } catch {
            problem = "The order wasn’t saved. Please try again."
        }
    }

    private func restore(_ id: UUID) {
        guard let job = jobs.first(where: { $0.id == id }) else { return }
        do {
            try JobStore.restore(job, context: context)
            changes += 1
        } catch {
            problem = "The job wasn’t brought back. Please try again."
        }
    }
}

/// Where a row in Settings leads.
enum SettingsRoute: Hashable {
    case job(UUID)
    case reminders
    case backup
}

/// The Settings list drawn from a ready-made model.
struct SettingsLayout: View {
    let model: SettingsScreenModel
    var hoursStyle = HoursStyle.clock
    var onHoursStyle: (HoursStyle) -> Void = { _ in }
    var appearance = AppAppearance.dark
    var onAppearance: (AppAppearance) -> Void = { _ in }
    /// "Off", "1 on" or "2 on".
    var remindersSummary = "Off"
    var onReminders: () -> Void = {}
    var onBackup: () -> Void = {}
    let onOpen: (UUID) -> Void
    let onAdd: () -> Void
    /// Moves a job up (-1) or down (+1) the list.
    let onMove: (UUID, Int) -> Void
    let onRestore: (UUID) -> Void

    @Environment(\.locale) private var locale

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("SETTINGS")
                    .font(Theme.display(22))
                    .tracking(2)
                    .foregroundStyle(Theme.text)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("settingsTitle")

                SettingHeading(title: "Jobs")
                SettingCard {
                    ForEach(Array(model.jobs.enumerated()), id: \.element.id) { index, job in
                        if index > 0 { SettingDivider() }
                        jobRow(job, index: index)
                    }
                }

                Button(action: onAdd) {
                    Text("Add a job")
                        .font(Theme.body(17, .semibold))
                        .foregroundStyle(Theme.text)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .overlay {
                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                .strokeBorder(Theme.ring, lineWidth: 1.5)
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .padding(.top, 10)
                .accessibilityIdentifier("addJobButton")

                if !model.archived.isEmpty {
                    SettingHeading(title: "Archived jobs")
                    SettingCard {
                        ForEach(Array(model.archived.enumerated()), id: \.element.id) { index, job in
                            if index > 0 { SettingDivider() }
                            archivedRow(job)
                        }
                    }
                }

                SettingHeading(title: "App")
                SettingCard {
                    Menu {
                        ForEach(HoursStyle.allCases, id: \.self) { style in
                            Button { onHoursStyle(style) } label: {
                                if style == hoursStyle {
                                    Label(style.title(locale: locale), systemImage: "checkmark")
                                } else {
                                    Text(style.title(locale: locale))
                                }
                            }
                        }
                    } label: {
                        SettingRowFace(label: "Show hours as", value: hoursStyle.text(27_000, locale: locale))
                    }
                    .accessibilityLabel("Show hours as")
                    .accessibilityValue(hoursStyle.title(locale: locale))
                    .accessibilityIdentifier("setting-hoursStyle")

                    SettingDivider()
                    Menu {
                        ForEach(AppAppearance.allCases, id: \.self) { choice in
                            Button { onAppearance(choice) } label: {
                                if choice == appearance {
                                    Label(choice.title, systemImage: "checkmark")
                                } else {
                                    Text(choice.title)
                                }
                            }
                        }
                    } label: {
                        SettingRowFace(label: "Appearance", value: appearance.title)
                    }
                    .accessibilityLabel("Appearance")
                    .accessibilityValue(appearance.title)
                    .accessibilityIdentifier("setting-appearance")

                    SettingDivider()
                    Button(action: onReminders) {
                        SettingRowFace(label: "Reminders", value: remindersSummary)
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityHint("Opens the reminders")
                    .accessibilityIdentifier("setting-reminders")
                }

                SettingHeading(title: "Your data")
                Text("Your hours stay on this phone. There is no account, and nothing is tracked or sent anywhere.")
                    .font(Theme.body(15))
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                SettingCard {
                    Button(action: onBackup) {
                        SettingRowFace(label: "Backup", value: "Save or put back")
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityHint("Save every job and shift to a file, or put a backup back")
                    .accessibilityIdentifier("setting-backup")
                }
                .padding(.top, 12)

                Text("Pay shown is an estimate before tax. Overtime rules depend on your contract and local law.")
                    .font(Theme.body(13))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 16)
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(Theme.ground.ignoresSafeArea())
    }

    private func jobRow(_ job: JobListRow, index: Int) -> some View {
        Button { onOpen(job.id) } label: {
            HStack(spacing: 12) {
                JobDot(colour: job.colour)
                VStack(alignment: .leading, spacing: 2) {
                    Text(job.name)
                        .font(Theme.body(17, .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                    Text(job.summary)
                        .font(Theme.body(14))
                        .monospacedDigit()
                        .foregroundStyle(Theme.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                Spacer(minLength: 8)
                SettingChevron()
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityHint("Opens this job’s settings")
        .accessibilityIdentifier("jobRow")
        .contextMenu {
            if index > 0 {
                Button { onMove(job.id, -1) } label: {
                    Label("Move up", systemImage: "arrow.up")
                }
            }
            if index < model.jobs.count - 1 {
                Button { onMove(job.id, 1) } label: {
                    Label("Move down", systemImage: "arrow.down")
                }
            }
        }
        .accessibilityAction(named: "Move up") { onMove(job.id, -1) }
        .accessibilityAction(named: "Move down") { onMove(job.id, 1) }
    }

    private func archivedRow(_ job: JobListRow) -> some View {
        HStack(spacing: 12) {
            Text(job.name)
                .font(Theme.body(17, .semibold))
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
            Spacer(minLength: 8)
            Button("Bring back") { onRestore(job.id) }
                .font(Theme.body(16, .semibold))
                .foregroundStyle(Theme.accentInk)
                .frame(minHeight: 44)
                .accessibilityLabel("Bring back \(job.name)")
                .accessibilityIdentifier("restoreJobButton")
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 56)
    }
}

// MARK: - Shared pieces of the settings screens

/// The small grey title above a group of rows.
struct SettingHeading: View {
    let title: String

    var body: some View {
        Text(title)
            .font(Theme.body(14, .semibold))
            .foregroundStyle(Theme.muted)
            .padding(.top, 20)
            .padding(.bottom, 6)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The rounded panel a group of rows sits in.
struct SettingCard<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            content()
        }
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// One row: what the setting is on the left, what it is set to on the right.
struct SettingRowFace: View {
    let label: String
    let value: String

    var body: some View {
        HStack(spacing: 8) {
            Text(label)
                .font(Theme.body(16))
                .foregroundStyle(Theme.text)
                .lineLimit(1)
            Spacer(minLength: 8)
            Text(value)
                .font(Theme.body(16, .semibold))
                .monospacedDigit()
                .foregroundStyle(Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            SettingChevron()
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }
}

struct SettingDivider: View {
    var body: some View {
        Theme.line.frame(height: 1)
    }
}

struct SettingChevron: View {
    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(Theme.muted)
            .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview {
    SettingsLayout(
        model: SettingsScreenModel(jobs: [DemoData.previewJob()], locale: Locale(identifier: "en_GB")),
        onOpen: { _ in },
        onAdd: {},
        onMove: { _, _ in },
        onRestore: { _ in }
    )
    .preferredColorScheme(.dark)
}
#endif
