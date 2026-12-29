import Foundation

enum AppLanguage: String, CaseIterable, Sendable {
    case en, simplified = "zh-Hans", traditional = "zh-Hant", ja, ko, de, fr, es
    case brazilian = "pt-BR", it, ru

    // Each option stays readable even if the wrong language was chosen.
    var name: String {
        switch self {
        case .en: "English"
        case .simplified: "简体中文"
        case .traditional: "繁體中文"
        case .ja: "日本語"
        case .ko: "한국어"
        case .de: "Deutsch"
        case .fr: "Français"
        case .es: "Español"
        case .brazilian: "Português (Brasil)"
        case .it: "Italiano"
        case .ru: "Русский"
        }
    }

    static func preferred(_ preferences: [String] = Locale.preferredLanguages) -> Self {
        let matches = Bundle.preferredLocalizations(from: allCases.map(\.rawValue), forPreferences: preferences)
        return matches.first.flatMap(Self.init(rawValue:)) ?? .en
    }
}

enum StringKey: String, CaseIterable, Sendable {
    case installAccess, repairAccess, removeAccess, installPrompt, removePrompt, unavailable, authorized, removed, setupFailed
    case language, automatic, showTimes, reload, quit, more, retry, ac, battery, ups
    case display, mac, blockers, displayNow, displayHelp, apply, applied
    case holdDisplay, holdFailed
    case never, minutes, minuteTime, hourTime, shortMinute, shortHour, summary
    case customHelp, customHint, presets, displayInput, macInput, displayPresets, macPresets
    case waiting, readFailed, invalid, displayLimit, changed, cancelled, failed, mismatch, displayFailed
    case back, listTitle, refresh, listFailed, empty, sleep, screen, elapsed, system, reading
    case preventsSleep, preventsScreen, heldBy, grouped
    case audioBoth, audioIn, audioOut, interaction, media, displayOn, handoff, contacts, audio
    case command, backup, airplay, airdrop, sharing, download, web, keepScreen, keepAwake
    case powerService, sharingService, audioService, appService, contactsService, timeMachine
}

struct Strings: Sendable {
    let language: AppLanguage
    private let bundle: Bundle

    init(_ selection: AppLanguage? = nil) {
        language = selection ?? .preferred()
        let url = Bundle.main.url(forResource: language.rawValue, withExtension: "lproj")
        bundle = url.flatMap(Bundle.init(url:)) ?? .main
    }

    subscript(_ key: StringKey) -> String {
        bundle.localizedString(forKey: key.rawValue, value: nil, table: nil)
    }

    func format(_ key: StringKey, _ arguments: String...) -> String {
        String(format: self[key], arguments: arguments)
    }

    func time(_ value: Int, short: Bool = false) -> String {
        if value == 0 { return short ? "∞" : self[.never] }
        if value.isMultiple(of: 60) { return format(short ? .shortHour : .hourTime, String(value / 60)) }
        return format(short ? .shortMinute : .minuteTime, String(value))
    }

    func summary(_ times: Times, short: Bool = false) -> String {
        format(.summary, time(times.display, short: short), time(times.mac, short: short))
    }
}
