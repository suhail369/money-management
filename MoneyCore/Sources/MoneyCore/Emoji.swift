import Foundation

public enum Emoji {
    /// The last emoji in `text`, which is the newest one typed. Letters, digits and signs don't count.
    public static func last(in text: String) -> String? { text.last(where: isEmoji).map(String.init) }

    /// Takes an emoji typed in front of a name apart from it, such as "🏠 Home".
    public static func split(_ text: String) -> (emoji: String, name: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = text.first else { return ("", text) }
        let name = text.dropFirst().trimmingCharacters(in: .whitespacesAndNewlines)
        if isEmoji(first) { return (String(first), name) }
        // Other apps leave out the invisible mark that asks for a picture. Everything from here on in Unicode is a picture anyway.
        guard let scalar = first.unicodeScalars.first, scalar.value >= 0x1F000, scalar.properties.isEmoji else { return ("", text) }
        return ("\(first)\u{FE0F}", name)
    }

    /// Unicode counts plain digits and signs as emoji too, so one part must also ask to be drawn as a picture.
    static func isEmoji(_ character: Character) -> Bool {
        let parts = character.unicodeScalars
        return parts.first?.properties.isEmoji == true && parts.contains { $0.properties.isEmojiPresentation || $0.value == 0xFE0F }
    }
}

/// Emoji to pick from, grouped by what people spend on, with everyday words for searching.
public struct EmojiCatalog: Sendable {
    public struct Group: Identifiable, Sendable {
        public let title: String
        public let emoji: [String]
        public var id: String { title }
    }

    public static let groups = [
        group("Food and drink", "🍔 🛒 🍽️ ☕️ 🍕 🍟 🌮 🌯 🥪 🍜 🍛 🍚 🥘 🍲 🥗 🍗 🥩 🍣 🥟 🍞 🥐 🧇 🥞 🧀 🥚 🍳 🥛 🍎 🍌 🍇 🍉 🍓 🥭 🍍 🍊 🥥 🍅 🥔 🥕 🌽 🥦 🧅 🧄 🌶️ 🍰 🎂 🧁 🍩 🍪 🍫 🍬 🍭 🍦 🍿 🥜 🍯 🫖 🍵 🧃 🥤 🧋 🍺 🍷 🍹 🥂 🧂 🍴"),
        group("Home and bills", "🏠 🏡 🏢 🔑 💡 🛜 🔌 🔋 💧 🚿 🛁 🚽 🧻 🧼 🧽 🧹 🧺 🪣 🛋️ 🛏️ 🪑 🚪 🪟 🪞 🖼️ 🕯️ 🔥 ❄️ 🌡️ 🔧 🔨 🪛 🪚 🧰 🧯 🗑️ 📦 📬 🪴 ⏰ 📺 ☎️ 📡"),
        group("Transport and travel", "🚕 🚗 🚙 🚌 🚆 🚇 🚊 🚲 🛵 🏍️ 🛺 🛴 🚐 🚚 🚑 ⛽️ 🅿️ 🚦 🛞 ✈️ 🛫 🚁 🚢 ⛵️ 🚀 🧳 🎫 🗺️ 🧭 🏨 🏖️ 🏝️ ⛰️ 🏕️ ⛺️ 🏰 🗼 🎡 🌍"),
        group("Shopping and style", "🛍️ 👕 👖 👗 👔 🧥 🥻 🩳 👙 🧦 🧤 🧣 👟 👞 👠 🩴 👜 🎒 👛 👓 🕶️ 🧢 👒 💍 💎 ⌚️ 💄 💅 💇 💈 🪒 🧴 🪥 🌂"),
        group("Health and sport", "💊 💉 🩺 🩹 🩻 🏥 🦷 🧠 🫀 👁️ 🧘 🏋️ 🏃 🚴 🏊 ⚽️ 🏏 🏀 🎾 🏸 🏓 🏐 🥊 🥋 ⛳️ 🎳 🛹 ⛸️ 🎿 🏆 🥇"),
        group("Fun", "🎬 🎮 🕹️ 🎧 🎵 🎤 🎸 🎹 🥁 🎨 🧵 🧶 📷 🎥 🎭 🎪 🎟️ 🎲 🧩 ♟️ 🎯 🎉 🎈 🎁 🎆 🪔 🎄 🎃 🪁 🧸 🎣"),
        group("Work and study", "💼 💻 🖥️ ⌨️ 🖱️ 🖨️ 📱 📚 📖 📓 📝 ✏️ 🖊️ 📎 📌 📐 ✂️ 📁 📅 📊 📰 🏫 🎓 🔬 🔭 🧪 🧮 ✉️ 📧 📣 🤝"),
        group("Money", "💰 💵 💸 🪙 💳 🧾 🏦 📈 📉 🏧 🛡️ ⚖️ 🏛️ 🐷 🔒 🔄 ♻️"),
        group("People and family", "👶 🧒 👦 👧 👩 👨 🧓 👵 👴 👪 👫 💑 👰 🤰 🍼 🙏 💪 🧑‍🍳 🧑‍🏫 🧑‍⚕️ 🧑‍🔧 🧑‍🌾 😀 😍 😎 🥳 😴 🤒 😇 🤔 🙈"),
        group("Animals and nature", "🐶 🐱 🐾 🦴 🐰 🐹 🐦 🦜 🐠 🐢 🐴 🐮 🐔 🐝 🦋 🌳 🌱 🌿 🍀 🌸 🌹 🌻 💐 🍂 ☀️ 🌙 ⭐️ 🌈 ☔️ ⚡️ 🌊"),
        group("Symbols", "❤️ 🧡 💛 💚 💙 💜 🖤 🤍 💔 ✨ ✅ ❌ ❗️ ❓ ⚠️ 🚫 🔔 🏷️ 🔖 📍 🚩 🔴 🟠 🟡 🟢 🔵 🟣 ⚫️ 🕌 🛕 ⛪️ 🕉️ ☪️ ✝️ 🚬"),
    ]

    /// Emoji matching every word of `text`. Whole words come before beginnings, and everyday words before formal names.
    /// Any emoji inside `text` comes first, so one that isn't listed can still be used.
    public static func search(_ text: String) -> [String] {
        let typed = text.filter(Emoji.isEmoji).map(String.init)
        let wanted = words(in: text)
        guard !wanted.isEmpty else { return typed }
        var ranked = [[String]](repeating: [], count: 4)
        for (emoji, everyday, all) in index {
            let rank = [
                wanted.allSatisfy(everyday.contains),
                wanted.allSatisfy(all.contains),
                wanted.allSatisfy { part in everyday.contains { $0.hasPrefix(part) } },
                wanted.allSatisfy { part in all.contains { $0.hasPrefix(part) } },
            ].firstIndex(of: true)
            if let rank { ranked[rank].append(emoji) }
        }
        return typed + ranked.joined()
    }

    private static func group(_ title: String, _ emoji: String) -> Group { Group(title: title, emoji: emoji.split(separator: " ").map(String.init)) }

    private static func words(in text: String) -> [String] { text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init) }

    private static let index: [(emoji: String, everyday: [String], all: [String])] = groups.flatMap { group in
        group.emoji.map { emoji in
            let everyday = words(in: everydayWords[emoji] ?? "")
            return (emoji, everyday, everyday + emoji.unicodeScalars.filter { $0.properties.isEmoji }.flatMap { words(in: $0.properties.name ?? "") })
        }
    }

    /// Unicode names are formal, such as "automobile" for a car.
    private static let everydayWords = [
        "🍔": "burger food junk lunch", "🛒": "grocery groceries supermarket shopping", "🍽️": "eating out dining restaurant dinner lunch food",
        "☕️": "coffee cafe tea chai", "🍕": "pizza", "🍟": "fries snacks junk", "🍜": "noodles", "🍛": "curry meal thali", "🍚": "rice", "🥗": "salad healthy diet",
        "🍗": "chicken meat", "🥩": "meat mutton", "🍞": "bread bakery", "🥚": "eggs", "🥛": "milk dairy", "🍎": "fruit apple", "🥦": "vegetables veg", "🥕": "vegetables carrot",
        "🎂": "birthday cake", "🍦": "ice cream dessert", "🍿": "popcorn snacks movie", "🍵": "tea chai", "🥤": "drinks juice soda", "🍺": "beer alcohol drinks", "🍷": "wine alcohol",
        "🏠": "home house household", "🏡": "home garden house", "🏢": "office building maintenance society", "🔑": "rent key", "💡": "electricity light power bill",
        "🛜": "wifi internet broadband", "🔌": "electricity plug electronics", "💧": "water bill", "🧹": "cleaning maid household", "🧺": "laundry", "🧼": "soap cleaning toiletries",
        "🛋️": "furniture sofa", "🔥": "gas cylinder cooking", "❄️": "ac cooling", "🔧": "repair maintenance plumber", "🔨": "repair", "🧰": "repair tools", "📦": "parcel delivery online order",
        "📺": "tv television cable streaming subscription", "🪴": "plants garden", "🗑️": "waste garbage",
        "🚕": "taxi cab transport uber ride", "🚗": "car transport", "🚙": "car", "🚌": "bus transport", "🚆": "train rail transport", "🚇": "metro subway", "🚲": "cycle bike bicycle",
        "🛵": "scooter bike two wheeler", "🏍️": "bike motorbike", "🛺": "auto rickshaw", "⛽️": "petrol fuel diesel gas", "🅿️": "parking", "✈️": "flight travel trip plane",
        "🧳": "travel trip luggage holiday vacation", "🏨": "hotel stay", "🏖️": "beach holiday vacation trip", "🎫": "ticket", "🛞": "tyre tire car service",
        "🛍️": "shopping bags mall", "👕": "clothes clothing shirt", "👖": "jeans clothes pants", "👗": "dress clothes", "👟": "shoes", "👜": "bag handbag", "💍": "jewellery jewelry ring",
        "⌚️": "watch", "💄": "makeup beauty cosmetics", "💇": "haircut salon grooming hair", "💈": "barber haircut grooming", "🪒": "shaving grooming", "🧴": "skincare lotion toiletries",
        "💊": "medicine health pharmacy pills", "🩺": "doctor health checkup", "🏥": "hospital health medical", "🦷": "dentist teeth", "🧘": "yoga meditation", "🏋️": "gym fitness workout",
        "🏃": "running fitness", "🏊": "swimming", "⚽️": "football sports", "🏏": "cricket sports", "🏸": "badminton sports",
        "🎬": "movie film cinema entertainment", "🎮": "games gaming", "🎧": "music headphones", "🎵": "music songs", "🎨": "art hobby culture", "🎭": "theatre culture drama", "🎉": "party celebration",
        "🎁": "gift present", "🪔": "diwali festival", "🎄": "christmas festival", "🧸": "toys kids", "🎟️": "ticket event",
        "💼": "work job business", "💻": "laptop computer", "📱": "phone mobile recharge", "📚": "books education study", "🏫": "school fees education", "🎓": "college tuition education",
        "✏️": "stationery", "📰": "newspaper", "🤝": "deal lending friends",
        "💰": "salary money savings income", "💵": "cash money", "💸": "spending money loan", "🪙": "coins change savings", "💳": "card credit emi", "🧾": "bill bills receipt tax", "🏦": "bank interest",
        "📈": "investment stocks mutual fund sip shares", "🛡️": "insurance", "🏛️": "tax government", "🐷": "savings piggy bank", "🔄": "refund subscription emi", "♻️": "recycle refund", "⚖️": "legal lawyer",
        "👶": "baby kids child", "👪": "family", "👵": "grandmother parents", "👴": "grandfather parents", "🍼": "baby", "🙏": "donation charity temple", "🧑‍🍳": "cook", "🧑‍🏫": "tuition teacher",
        "🐶": "dog pet pets", "🐱": "cat pet pets", "🐾": "pet pets vet", "🦴": "pet food dog", "🐠": "fish pet aquarium", "💐": "flowers",
        "❤️": "love charity", "🛕": "temple donation", "🕌": "mosque donation", "⛪️": "church donation", "🚬": "smoking cigarettes", "🏷️": "other misc label", "📍": "other", "⭐️": "favourite",
    ]
}
