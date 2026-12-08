import Foundation

/// The currencies a job can be paid in, for the pickers on the first screen and in a job's settings.
public enum CurrencyChoice {
    public struct Option: Hashable, Sendable, Identifiable {
        /// "GBP".
        public var code: String
        /// "Pounds (£)".
        public var title: String
        /// The short sign drawn beside a rate: "£", "$", "kr".
        public var symbol: String

        public var id: String { code }
    }

    private static let known: [Option] = [
        Option(code: "GBP", title: "Pounds (£)", symbol: "£"),
        Option(code: "USD", title: "US dollars ($)", symbol: "$"),
        Option(code: "EUR", title: "Euros (€)", symbol: "€"),
        Option(code: "CAD", title: "Canadian dollars ($)", symbol: "$"),
        Option(code: "AUD", title: "Australian dollars ($)", symbol: "$"),
        Option(code: "NZD", title: "New Zealand dollars ($)", symbol: "$"),
        Option(code: "INR", title: "Indian rupees (₹)", symbol: "₹"),
        Option(code: "ZAR", title: "South African rand (R)", symbol: "R"),
        Option(code: "CHF", title: "Swiss francs (CHF)", symbol: "CHF"),
        Option(code: "SEK", title: "Swedish kronor (kr)", symbol: "kr"),
        Option(code: "NOK", title: "Norwegian kroner (kr)", symbol: "kr"),
        Option(code: "DKK", title: "Danish kroner (kr)", symbol: "kr"),
        Option(code: "PLN", title: "Polish złoty (zł)", symbol: "zł"),
        Option(code: "SGD", title: "Singapore dollars ($)", symbol: "$"),
        Option(code: "HKD", title: "Hong Kong dollars ($)", symbol: "$"),
        Option(code: "AED", title: "UAE dirhams (AED)", symbol: "AED"),
        Option(code: "MXN", title: "Mexican pesos ($)", symbol: "$"),
        Option(code: "BRL", title: "Brazilian reais (R$)", symbol: "R$"),
        Option(code: "PHP", title: "Philippine pesos (₱)", symbol: "₱"),
        Option(code: "JPY", title: "Japanese yen (¥)", symbol: "¥"),
    ]

    /// What is known about a currency. One not on the list is shown by its three letters.
    public static func option(_ code: String) -> Option {
        let code = code.uppercased()
        return known.first { $0.code == code } ?? Option(code: code, title: code, symbol: code)
    }

    /// True for three plain letters, the shape every currency code has.
    public static func isCode(_ text: String) -> Bool {
        text.count == 3 && text.allSatisfy { $0.isASCII && $0.isLetter }
    }

    /// The list to pick from: this phone's own currency first, then the rest in a fixed order.
    /// The currency in use is always on it, even if it is an unusual one.
    public static func options(current: String, phone: String?) -> [Option] {
        var list: [Option] = []
        for code in [phone, current].compactMap({ $0 }) + known.map(\.code) where isCode(code) {
            let item = option(code)
            if !list.contains(item) {
                list.append(item)
            }
        }
        return list
    }
}
