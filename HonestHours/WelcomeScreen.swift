import HoursStore
import PayEngine
import ScreenModels
import SwiftData
import SwiftUI

/// First run: one question, no account, no sign-up.
struct WelcomeScreen: View {
    @Environment(\.modelContext) private var context
    @Environment(\.locale) private var locale
    @State private var rateText = ""
    @State private var jobName = ""
    @FocusState private var focus: Field?

    private enum Field {
        case rate
        case name
    }

    /// Set when the currency is picked by hand. Until then it is the phone's own.
    @State private var pickedCurrency: String?

    private var currencyCode: String {
        pickedCurrency ?? locale.currency?.identifier ?? "GBP"
    }

    private var currencySymbol: String {
        if pickedCurrency == nil, let symbol = locale.currencySymbol {
            return symbol
        }
        return CurrencyChoice.option(currencyCode).symbol
    }

    private var currencies: [CurrencyChoice.Option] {
        CurrencyChoice.options(current: currencyCode, phone: locale.currency?.identifier)
    }

    /// The typed rate, or nil if it is empty or not a sensible number.
    private var rate: Decimal? {
        let text = rateText
            .trimmingCharacters(in: .whitespaces)
            .replacingOccurrences(of: ",", with: ".")
        let dots = text.filter { $0 == "." }.count
        guard !text.isEmpty, dots <= 1, text.allSatisfy({ $0.isASCII && ($0.isNumber || $0 == ".") }) else {
            return nil
        }
        guard let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")),
              value > 0, value < 100_000 else {
            return nil
        }
        return value
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    Circle()
                        .fill(Theme.accent)
                        .frame(width: 12, height: 12)
                    Text("HONEST HOURS")
                        .font(Theme.display(20))
                        .tracking(3)
                        .foregroundStyle(Theme.text)
                }
                .padding(.top, 8)
                .accessibilityElement(children: .combine)

                Text("What’s your hourly rate?")
                    .font(Theme.display(52))
                    .foregroundStyle(Theme.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 24)
                    .accessibilityAddTraits(.isHeader)

                Text("That’s all we need to start. No account and no sign-up.")
                    .font(Theme.body(17))
                    .foregroundStyle(Theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)

                Text("Hourly rate")
                    .font(Theme.body(14, .semibold))
                    .foregroundStyle(Theme.muted)
                    .padding(.top, 24)

                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Menu {
                        ForEach(currencies) { item in
                            Button { pickedCurrency = item.code } label: {
                                if item.code == currencyCode.uppercased() {
                                    Label(item.title, systemImage: "checkmark")
                                } else {
                                    Text(item.title)
                                }
                            }
                        }
                    } label: {
                        // The sign sits on the same line as the digits beside it.
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(currencySymbol)
                                .font(Theme.display(72))
                                .foregroundStyle(Theme.text)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(Theme.muted)
                                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 22 }
                        }
                        .frame(minWidth: 44)
                        .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Currency")
                    .accessibilityValue(CurrencyChoice.option(currencyCode).title)
                    .accessibilityIdentifier("currencyButton")
                    TextField("", text: $rateText, prompt: Text("0.00").foregroundColor(Theme.muted.opacity(0.5)))
                        .font(Theme.display(72))
                        .monospacedDigit()
                        .foregroundStyle(Theme.text)
                        .keyboardType(.decimalPad)
                        .focused($focus, equals: .rate)
                        .accessibilityLabel("Hourly rate")
                        .accessibilityIdentifier("rateField")
                    Text("an hour")
                        .font(Theme.body(17))
                        .foregroundStyle(Theme.muted)
                        .fixedSize()
                }
                .padding(.bottom, 6)
                .overlay(alignment: .bottom) {
                    Rectangle()
                        .fill(Theme.accent)
                        .frame(height: 3)
                }
                .padding(.top, 4)

                Text("Job name (you can skip this)")
                    .font(Theme.body(14, .semibold))
                    .foregroundStyle(Theme.muted)
                    .padding(.top, 20)

                TextField("", text: $jobName, prompt: Text("My job").foregroundColor(Theme.muted.opacity(0.6)))
                    .font(Theme.body(17, .medium))
                    .foregroundStyle(Theme.text)
                    .textInputAutocapitalization(.words)
                    .submitLabel(.done)
                    .focused($focus, equals: .name)
                    .padding(.horizontal, 16)
                    .frame(height: 52)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .padding(.top, 6)
                    .accessibilityLabel("Job name")
                    .accessibilityIdentifier("jobNameField")

                VStack(alignment: .leading, spacing: 12) {
                    promise("Your hours stay on your phone")
                    promise("No adverts and no tracking")
                    promise("Overtime and night shifts worked out for you")
                }
                .padding(.top, 24)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
        .scrollDismissesKeyboard(.interactively)
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 8) {
                Button {
                    finish(rate: rate ?? 0)
                } label: {
                    BigButtonLabel(title: "START")
                }
                .buttonStyle(PressStyle())
                .disabled(rate == nil)
                .opacity(rate == nil ? 0.4 : 1)
                .accessibilityIdentifier("startButton")

                Button {
                    finish(rate: 0)
                } label: {
                    Text("Skip and just track hours")
                        .font(Theme.body(16, .medium))
                        .foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressStyle())
                .accessibilityIdentifier("skipButton")
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 8)
            .background(Theme.ground)
        }
        .background(Theme.ground.ignoresSafeArea())
    }

    private func promise(_ text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(Theme.accentInk)
                .accessibilityHidden(true)
            Text(text)
                .font(Theme.body(16, .medium))
                .foregroundStyle(Theme.text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func finish(rate: Decimal) {
        let calendar = Calendar.current
        let name = jobName.trimmingCharacters(in: .whitespacesAndNewlines)
        let job = Job()
        job.name = name.isEmpty ? "My job" : name
        job.hourlyRate = rate
        job.currencyCode = currencyCode
        job.colourHex = "#E8FF3A"
        job.weekStartsOn = calendar.firstWeekday
        job.payPeriodAnchor = LocalDate(AppClock.now(), in: .current).startOfWeek(weekStartsOn: calendar.firstWeekday)
        context.insert(job)
        try? context.save()
        focus = nil
    }
}
