import Foundation
import PayEngine

/// A shift while it is being typed in: a date and two clock times, not yet exact moments.
public struct ShiftDraft: Hashable, Sendable, Identifiable {
    public var id: UUID
    public var jobID: UUID
    public var timeZoneID: String
    /// The day the shift starts.
    public var date: LocalDate
    /// Minutes since midnight: 1320 is 22:00.
    public var startMinute: Int
    public var endMinute: Int
    /// Total unpaid break, in minutes.
    public var breakMinutes: Int
    /// A rate for this shift only. Nil uses the job's rate.
    public var rateOverride: Decimal?
    public var note: String
    /// On the night the clocks go back, a time like 01:30 happens twice. True picks the second one.
    public var useSecondStart = false
    public var useSecondEnd = false

    /// The saved shift being edited. Nil for a new shift.
    public private(set) var original: ShiftInput?
    private var firstDate: LocalDate
    private var firstStartMinute: Int
    private var firstEndMinute: Int
    private var firstBreakMinutes: Int

    public var isNew: Bool { original == nil }

    /// A new shift, pre-filled with the job's usual times and break. Never defaults to the evening.
    public static func new(job: JobRecord, date: LocalDate, timeZoneID: String) -> ShiftDraft {
        ShiftDraft(
            id: UUID(),
            jobID: job.rules.id,
            timeZoneID: timeZoneID,
            date: date,
            startMinute: job.defaultStartMinute ?? 9 * 60,
            endMinute: job.defaultEndMinute ?? 17 * 60,
            breakMinutes: max(0, job.defaultBreakMinutes),
            rateOverride: nil,
            note: "",
            original: nil
        )
    }

    /// Opens a saved shift for editing.
    public init(editing shift: ShiftInput) {
        let zone = TimeZone(identifier: shift.timeZoneID) ?? TimeZone(identifier: "UTC")!
        let clocked = shift.breaks.filter { !$0.isPaid }.reduce(0) { $0 + $1.seconds }
        self.init(
            id: shift.id,
            jobID: shift.jobID,
            timeZoneID: shift.timeZoneID,
            date: LocalDate(shift.start, in: zone),
            startMinute: TimeText.minuteOfDay(shift.start, in: zone),
            endMinute: TimeText.minuteOfDay(shift.end, in: zone),
            breakMinutes: shift.unpaidBreakMinutes + (clocked + 30) / 60,
            rateOverride: shift.rateOverride,
            note: shift.note,
            original: shift
        )
    }

    private init(
        id: UUID,
        jobID: UUID,
        timeZoneID: String,
        date: LocalDate,
        startMinute: Int,
        endMinute: Int,
        breakMinutes: Int,
        rateOverride: Decimal?,
        note: String,
        original: ShiftInput?
    ) {
        self.id = id
        self.jobID = jobID
        self.timeZoneID = timeZoneID
        self.date = date
        self.startMinute = startMinute
        self.endMinute = endMinute
        self.breakMinutes = breakMinutes
        self.rateOverride = rateOverride
        self.note = note
        self.original = original
        firstDate = date
        firstStartMinute = startMinute
        firstEndMinute = endMinute
        firstBreakMinutes = breakMinutes
    }

    /// The −15 and +15 buttons. Times wrap round midnight.
    public mutating func nudgeStart(by minutes: Int) {
        startMinute = Self.wrap(startMinute + minutes)
    }

    public mutating func nudgeEnd(by minutes: Int) {
        endMinute = Self.wrap(endMinute + minutes)
    }

    private static func wrap(_ minute: Int) -> Int {
        ((minute % 1440) + 1440) % 1440
    }

    /// An end time the same as or earlier than the start means the shift ends the next day.
    public var endsNextDay: Bool { endMinute <= startMinute }

    public var endDate: LocalDate { endsNextDay ? date.adding(days: 1) : date }

    public struct Built: Hashable, Sendable {
        public var shift: ShiftInput
        public var startResolution: WallClock.Resolution
        public var endResolution: WallClock.Resolution
    }

    /// Turns the draft into exact moments. Anything the user didn't touch on a saved shift
    /// (including the seconds of a clocked time and its clocked breaks) is kept exactly as it was.
    public func build() -> Built {
        let zone = TimeZone(identifier: timeZoneID) ?? TimeZone(identifier: "UTC")!
        let resolved = WallClock.shift(
            on: date,
            startMinute: startMinute,
            endMinute: endMinute,
            in: zone,
            preferSecondStart: useSecondStart,
            preferSecondEnd: useSecondEnd
        )
        var start = resolved.start
        var end = resolved.end
        var manualBreak = breakMinutes
        var breaks: [BreakInput] = []

        if let original {
            let startUntouched = date == firstDate && startMinute == firstStartMinute && !useSecondStart
            let endUntouched = startUntouched && endMinute == firstEndMinute && !useSecondEnd
            if startUntouched { start = original.start }
            if endUntouched {
                end = original.end
            } else if !useSecondEnd,
                      LocalDate(end, in: zone) == LocalDate(original.end, in: zone),
                      TimeText.minuteOfDay(end, in: zone) == TimeText.minuteOfDay(original.end, in: zone) {
                end = original.end
            }
            if breakMinutes == firstBreakMinutes {
                manualBreak = original.unpaidBreakMinutes
                breaks = original.breaks
            } else {
                // The break was retyped: it replaces any clocked unpaid breaks.
                breaks = original.breaks.filter(\.isPaid)
            }
        }

        let shift = ShiftInput(
            id: id,
            jobID: jobID,
            start: start,
            end: end,
            timeZoneID: timeZoneID,
            unpaidBreakMinutes: manualBreak,
            breaks: breaks,
            rateOverride: rateOverride,
            multiplierOverride: original?.multiplierOverride,
            note: note.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        return Built(shift: shift, startResolution: resolved.startResolution, endResolution: resolved.endResolution)
    }
}

/// One of the quick break buttons.
public struct BreakChoice: Hashable, Sendable, Identifiable {
    public var minutes: Int
    /// "None" or the number of minutes.
    public var label: String
    public var isSelected: Bool
    /// "No break" or "30 minute break", for VoiceOver.
    public var spoken: String

    public var id: Int { minutes }
}

public struct ShiftEditorInput: Sendable {
    public var draft: ShiftDraft
    public var job: JobRecord
    /// Every finished shift of this job. Needed so overtime in the live result is right.
    public var otherShifts: [ShiftInput]
    public var locale: Locale
    public var hoursStyle: HoursStyle

    public init(
        draft: ShiftDraft,
        job: JobRecord,
        otherShifts: [ShiftInput],
        locale: Locale,
        hoursStyle: HoursStyle = .clock
    ) {
        self.hoursStyle = hoursStyle
        self.draft = draft
        self.job = job
        self.otherShifts = otherShifts
        self.locale = locale
    }
}

/// Everything the shift form shows, including the live result at the bottom.
public struct ShiftEditorModel: Hashable, Sendable {
    public static let standardBreaks = [0, 15, 20, 30, 45, 60]

    /// "New shift" or "Edit shift".
    public var title: String
    public var jobName: String
    public var jobColour: JobColour
    public var dateText: String
    public var startText: String
    public var endText: String
    public var isOvernight: Bool
    /// "Ends Wed 9 Dec (+1 day)" or "Ends the same day".
    public var endsLine: String
    /// Plain-language notes about the nights the clocks change.
    public var notices: [String]
    /// Set on the night the clocks go back: "Use the second 01:30".
    public var secondStartLabel: String?
    public var secondEndLabel: String?
    public var breakChoices: [BreakChoice]
    /// "£12.71 an hour" or "No rate set".
    public var rateText: String
    /// "job rate" or "this shift only".
    public var rateNote: String
    public var hasOwnRate: Bool

    /// "8:00 worked"
    public var workedText: String
    /// "7:30 paid"
    public var paidText: String
    /// Just the number: "7:30"
    public var paidHours: String
    /// "£95.33". Nil when there is no rate.
    public var payText: String?
    /// "Includes 2:00 of overtime"
    public var overtimeText: String?

    /// Why the shift can't be saved, in plain words. Nil when it can.
    public var problem: String?
    /// Something worth a second look that doesn't stop saving.
    public var warning: String?
    public var canSave: Bool { problem == nil }

    /// The shift to save. Nil while there is a problem.
    public var shiftToSave: ShiftInput?
}

extension ShiftEditorModel {
    public init(_ input: ShiftEditorInput) {
        let draft = input.draft
        let rules = input.job.rules
        let locale = input.locale
        let built = draft.build()
        let shift = built.shift

        func money(_ amount: Decimal) -> String {
            MoneyText.string(amount, currencyCode: rules.currencyCode, locale: locale)
        }
        func clock(_ minute: Int) -> String {
            TimeText.time(minuteOfDay: minute, locale: locale)
        }
        func hm(_ seconds: Int) -> String {
            input.hoursStyle.text(seconds, locale: locale)
        }

        title = draft.isNew ? "New shift" : "Edit shift"
        jobName = rules.name
        jobColour = JobColour(hex: input.job.colourHex)
        dateText = TimeText.shortDate(draft.date, locale: locale)
        startText = clock(draft.startMinute)
        endText = clock(draft.endMinute)
        isOvernight = draft.endsNextDay
        endsLine = draft.endsNextDay
            ? "Ends " + TimeText.shortDate(draft.endDate, locale: locale) + " (+1 day)"
            : "Ends the same day"

        // The two nights a year the clocks change.
        var notes: [String] = []
        let zone = TimeZone(identifier: shift.timeZoneID) ?? TimeZone(identifier: "UTC")!
        func explain(_ resolution: WallClock.Resolution, typed: Int, used: Date) -> (note: String?, offer: String?) {
            switch resolution {
            case .exact:
                return (nil, nil)
            case .skippedForward:
                let actual = TimeText.time(used, in: zone, locale: locale)
                return ("The clocks went forward that night, so \(clock(typed)) didn’t happen. \(actual) is used instead.", nil)
            case .repeatedFirst, .repeatedSecond:
                return ("The clocks went back that night, so \(clock(typed)) happened twice.", "Use the second \(clock(typed))")
            }
        }
        let startNote = explain(built.startResolution, typed: draft.startMinute, used: shift.start)
        let endNote = explain(built.endResolution, typed: draft.endMinute, used: shift.end)
        if let note = startNote.note { notes.append(note) }
        if let note = endNote.note, note != startNote.note { notes.append(note) }
        notices = notes
        secondStartLabel = startNote.offer
        secondEndLabel = endNote.offer

        // Break buttons. A break that isn't one of the usual lengths gets its own button.
        var lengths = Self.standardBreaks
        if !lengths.contains(draft.breakMinutes) {
            lengths.append(draft.breakMinutes)
            lengths.sort()
        }
        breakChoices = lengths.map { minutes in
            BreakChoice(
                minutes: minutes,
                label: minutes == 0 ? "None" : "\(minutes)",
                isSelected: minutes == draft.breakMinutes,
                spoken: minutes == 0 ? "No break" : "\(minutes) minute break"
            )
        }

        // Rate
        let rate = draft.rateOverride ?? rules.hourlyRate
        rateText = rate > 0 ? money(rate) + " an hour" : "No rate set"
        rateNote = draft.rateOverride == nil ? "job rate" : "this shift only"
        hasOwnRate = draft.rateOverride != nil

        // Can it be saved?
        var trouble: String?
        do {
            try PayEngine.validate(shift, roundingMinutes: rules.roundingMinutes)
        } catch ShiftValidationError.longerThan24Hours {
            trouble = "A shift can’t be longer than 24 hours. Save it as two shifts instead."
        } catch ShiftValidationError.breakLongerThanShift {
            trouble = "The break is longer than the shift."
        } catch ShiftValidationError.endNotAfterStart {
            trouble = "The end needs to be after the start."
        } catch {
            trouble = "These times can’t be saved. Please check them."
        }
        problem = trouble
        shiftToSave = trouble == nil ? shift : nil

        // Live result, worked out with the rest of the week so overtime is right.
        let others = input.otherShifts.filter { $0.jobID == rules.id && $0.id != shift.id }
        let weekStart = LocalDate(shift.start, in: zone).startOfWeek(weekStartsOn: rules.weekStartsOn)
        let week = DateRange(from: weekStart.adding(days: -1), through: weekStart.adding(days: 7))
        let result = PayEngine.calculate(jobs: [rules], shifts: others + [shift], range: week)
        let row = result.jobs.first?.shifts.first { $0.shiftID == shift.id }
        let paysMoney = rate > 0
        if let row, trouble == nil {
            workedText = hm(row.workedSeconds) + " worked"
            paidHours = hm(row.paidSeconds)
            paidText = paidHours + " paid"
            payText = paysMoney ? money(row.pay) : nil
            let extra = row.overtimeSeconds + row.doubleSeconds
            overtimeText = extra >= 60 ? "Includes " + hm(extra) + " of overtime" : nil
        } else {
            workedText = "0:00 worked"
            paidHours = "0:00"
            paidText = "0:00 paid"
            payText = paysMoney ? money(0) : nil
            overtimeText = nil
        }

        // Entered twice by mistake?
        if let clash = others.first(where: { $0.start < shift.end && shift.start < $0.end }),
           let clashZone = TimeZone(identifier: clash.timeZoneID) {
            let day = TimeText.shortDate(LocalDate(clash.start, in: clashZone), locale: locale)
            let from = TimeText.time(clash.start, in: clashZone, locale: locale)
            let to = TimeText.time(clash.end, in: clashZone, locale: locale)
            warning = "This overlaps the shift you already have on \(day), \(from) to \(to)."
        } else {
            warning = nil
        }
    }
}

/// Copying shifts to other days. The copy keeps the clock times, break and rate, and gets a new identity.
public enum ShiftCopy {
    /// One copy per date. Copying to 5 dates makes exactly 5 shifts.
    public static func copy(_ shift: ShiftInput, to dates: [LocalDate]) -> [ShiftInput] {
        guard let zone = TimeZone(identifier: shift.timeZoneID) else { return [] }
        let startMinute = TimeText.minuteOfDay(shift.start, in: zone)
        let endMinute = TimeText.minuteOfDay(shift.end, in: zone)
        let dayGap = LocalDate(shift.end, in: zone).dayNumber - LocalDate(shift.start, in: zone).dayNumber
        let clocked = shift.breaks.filter { !$0.isPaid }.reduce(0) { $0 + $1.seconds }
        return dates.map { date in
            let resolved = WallClock.shift(
                on: date,
                startMinute: startMinute,
                endMinute: endMinute,
                endDate: date.adding(days: dayGap),
                in: zone
            )
            return ShiftInput(
                jobID: shift.jobID,
                start: resolved.start,
                end: resolved.end,
                timeZoneID: shift.timeZoneID,
                unpaidBreakMinutes: shift.unpaidBreakMinutes + (clocked + 30) / 60,
                rateOverride: shift.rateOverride
            )
        }
    }

    /// Copies every shift that starts in one week to the same days of the next week.
    /// A shift that is already there (same start time) is not copied again, so doing it twice is harmless.
    public static func copyWeek(startingOn weekStart: LocalDate, shifts: [ShiftInput], jobID: UUID) -> [ShiftInput] {
        let own = shifts.filter { $0.jobID == jobID }
        let taken = Set(own.map(\.start))
        var copies: [ShiftInput] = []
        for shift in own.sorted(by: { $0.start < $1.start }) {
            guard let zone = TimeZone(identifier: shift.timeZoneID) else { continue }
            let day = LocalDate(shift.start, in: zone)
            guard day >= weekStart, day <= weekStart.adding(days: 6) else { continue }
            for copy in copy(shift, to: [day.adding(days: 7)]) where !taken.contains(copy.start) {
                copies.append(copy)
            }
        }
        return copies
    }
}
