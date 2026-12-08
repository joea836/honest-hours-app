import Foundation
import Testing
import PayEngine
@testable import ScreenModels

@Suite struct BackupModelTests {
    private func file() -> BackupFile {
        let week = DesignWeek()
        return BackupFile(
            exportedAt: Fix.at(week.mon.adding(days: 1), "09:15"),
            jobs: [week.record],
            shifts: week.thisWeek,
            clock: ClockBoard(sessions: [
                ClockSession(jobID: week.rules.id, start: Fix.at(week.mon.adding(days: 1), "08:00"), timeZoneID: "Europe/London"),
            ]),
            settings: ["hoursStyle": "decimal"]
        )
    }

    @Test func theFileIsNamedByTheDayItWasMade() {
        #expect(BackupText.fileName(on: Fix.day(2026, 12, 8)) == "HonestHours_Backup_2026-12-08")
    }

    @Test func itSaysWhatIsInsideInPlainWords() {
        #expect(BackupText.contents(jobs: 2, shifts: 31) == "2 jobs and 31 shifts")
        #expect(BackupText.contents(jobs: 1, shifts: 1) == "1 job and 1 shift")
        #expect(BackupText.contents(jobs: 1, shifts: 0) == "1 job and 0 shifts")
        #expect(BackupText.contents(jobs: 0, shifts: 0) == "No jobs or shifts yet")
        // Six finished shifts and one still running.
        #expect(BackupText.summary(of: file(), timeZone: Fix.london, locale: Fix.uk) == "1 job and 7 shifts, saved on 8 Dec 2026.")
    }

    @Test func aBackupSurvivesBeingWrittenAndReadBack() throws {
        let made = file()
        let read = try BackupText.read(try made.encoded()).get()
        #expect(read == made)
        #expect(read.clock.sessions.count == 1)
        #expect(read.settings["hoursStyle"] == "decimal")
    }

    @Test func aFileThatIsNotABackupIsRefusedPolitely() {
        #expect(BackupText.read(Data("hello".utf8)) == .failure(.unreadable))
        #expect(BackupText.read(Data("{\"schema\":1}".utf8)) == .failure(.unreadable))
        #expect(BackupText.read(Data()) == .failure(.unreadable))
        #expect(BackupText.problem(BackupError.unreadable).contains("Nothing on this phone was changed"))
    }

    @Test func aBackupFromANewerVersionSaysToUpdate() throws {
        let text = String(decoding: try file().encoded(), as: UTF8.self)
            .replacingOccurrences(of: "\"schema\" : 1", with: "\"schema\" : 2")
        #expect(BackupText.read(Data(text.utf8)) == .failure(.unsupportedSchema(2)))
        #expect(BackupText.problem(BackupError.unsupportedSchema(2)).contains("newer version"))
    }
}
