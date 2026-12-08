import Foundation
import PayEngine

/// The words on the Backup screen: what a backup holds, and what went wrong when one can't be read.
public enum BackupText {
    /// "HonestHours_Backup_2026-12-08", with no ending.
    public static func fileName(on day: LocalDate) -> String {
        "HonestHours_Backup_" + day.description
    }

    /// "2 jobs and 31 shifts", "1 job and 1 shift", "No jobs or shifts yet".
    public static func contents(jobs: Int, shifts: Int) -> String {
        if jobs == 0 && shifts == 0 { return "No jobs or shifts yet" }
        return count(jobs, "job") + " and " + count(shifts, "shift")
    }

    /// What is in a backup file, for the question before it replaces everything:
    /// "2 jobs and 31 shifts, saved on 8 Dec 2026."
    public static func summary(of file: BackupFile, timeZone: TimeZone, locale: Locale) -> String {
        // A shift that was still running when the backup was made counts as a shift.
        let shifts = file.shifts.count + file.clock.sessions.count
        var style = Date.FormatStyle().day().month(.abbreviated).year()
        style.timeZone = timeZone
        style.locale = locale
        return contents(jobs: file.jobs.count, shifts: shifts) + ", saved on " + file.exportedAt.formatted(style) + "."
    }

    /// A plain sentence for a file that can't be used.
    public static func problem(_ error: Error) -> String {
        switch error as? BackupError {
        case .unsupportedSchema?:
            return "This backup was made by a newer version of Honest Hours. Update the app, then try again."
        case .unreadable?, nil:
            return "That file isn’t an Honest Hours backup. Nothing on this phone was changed."
        }
    }

    /// Reads a backup file's bytes.
    public static func read(_ data: Data) -> Result<BackupFile, BackupError> {
        do {
            return .success(try BackupFile.decode(data))
        } catch let error as BackupError {
            return .failure(error)
        } catch {
            return .failure(.unreadable)
        }
    }

    private static func count(_ number: Int, _ word: String) -> String {
        "\(number) \(word)" + (number == 1 ? "" : "s")
    }
}
