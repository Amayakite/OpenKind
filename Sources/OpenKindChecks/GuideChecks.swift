import Foundation
import OpenKindCore

private func ensure(_ condition: @autoclosure () -> Bool, _ text: String) {
    if !condition() { fputs("FAIL: \(text)\n", stderr); exit(1) }
}

func runGuideChecks() {
    let apps = AppGuide.apps
    ensure(Set(apps.map(\.id)).count == apps.count, "guide ids are unique")
    for app in apps {
        ensure(!app.bundleIdentifiers.isEmpty && app.bundleIdentifiers.allSatisfy { !$0.isEmpty }, "\(app.id) has a bundle identifier")
        ensure(!app.categories.isEmpty, "\(app.id) has a category")
        ensure(!app.chineseSummary.isEmpty && !app.englishSummary.isEmpty, "\(app.id) has both summaries")
        ensure(!app.extensions.isEmpty || !app.schemes.isEmpty, "\(app.id) suggests something")
        // The apply sheet only offers what OpenKind lists, so every suggestion must be listed.
        for ext in app.extensions {
            ensure(FileCatalog.normalize(ext) == ext && FileCatalog.isBuiltIn(ext), "\(app.id) suggests listed extension .\(ext)")
        }
        ensure(Set(app.extensions).count == app.extensions.count, "\(app.id) repeats no extension")
        for scheme in app.schemes {
            ensure(URLSchemeCatalog.isBuiltIn(scheme), "\(app.id) suggests listed scheme \(scheme):")
        }
        if let website = app.website {
            ensure(website.scheme == "https" && website.host != nil, "\(app.id) links to an https website")
        } else {
            ensure(app.cost == .builtIn, "\(app.id) without a website ships with macOS")
        }
    }
    let identifiers = apps.flatMap(\.bundleIdentifiers).map { $0.lowercased() }
    ensure(Set(identifiers).count == identifiers.count, "no bundle identifier belongs to two guide entries")
    for category in GuideCategory.allCases {
        ensure(AppGuide.apps(in: category).count >= 2, "\(category.rawValue) offers a choice")
        ensure(!category.advice.isEmpty && !category.title.isEmpty, "\(category.rawValue) explains itself")
    }
    let iina = apps.first { $0.id == "iina" }
    ensure(iina?.matches(".mkv") == true && iina?.matches("MKV") == true, "guide search finds extensions with or without a dot")
    ensure(apps.first { $0.id == "mail" }?.matches("mailto:") == true, "guide search finds schemes with a colon")
    ensure(apps.first { $0.id == "sublime" }?.hasBundleIdentifier("COM.SUBLIMETEXT.3") == true, "bundle identifiers match without case")
    ensure(apps.first { $0.id == "sublime" }?.hasBundleIdentifier(nil) == false, "a missing bundle identifier matches nothing")
    print("App guide checks passed")
}

func runReassignmentChecks() {
    func app(_ name: String, _ id: String?) -> AppReference {
        AppReference(path: "/Applications/\(name).app", bundleIdentifier: id, name: name)
    }
    let code = app("Visual Studio Code", "com.microsoft.VSCode")
    let textEdit = app("TextEdit", "com.apple.TextEdit")
    let xcode = app("Xcode", "com.apple.dt.Xcode")
    let sublime = app("Sublime Text", "com.sublimetext.4")
    let zed = app("Zed", "dev.zed.Zed")
    let all = [code, zed, xcode, sublime, textEdit]

    ensure(Reassignment.suggestion(from: all, replacing: code) == textEdit, "reassign prefers the system's own fallback")
    ensure(Reassignment.suggestion(from: [code, xcode, zed], replacing: code) == xcode, "reassign ranks Apple's apps by fallback order")
    ensure(Reassignment.suggestion(from: [code, zed, sublime], replacing: code) == sublime, "reassign falls back to names")
    ensure(Reassignment.suggestion(from: all, replacing: code, previous: zed) == zed, "reassign returns to the app used before")
    ensure(Reassignment.suggestion(from: [code, textEdit], replacing: code, previous: code) == textEdit, "the app being replaced is never the previous choice")
    let moved = AppReference(path: "/Users/me/Applications/Zed.app", bundleIdentifier: "dev.zed.Zed", name: "Zed")
    ensure(Reassignment.suggestion(from: all, replacing: code, previous: moved) == zed, "the previous app matches a candidate by bundle identifier")
    ensure(Reassignment.suggestion(from: [code], replacing: code) == nil, "nothing is suggested when only the app itself can open it")
    ensure(Reassignment.suggestion(from: [code, textEdit], replacing: app("Code Copy", "COM.MICROSOFT.VSCODE")) == textEdit,
           "a copy of the app elsewhere counts as the same app")
    ensure(code.isSameApp(as: AppReference(path: "/Applications/Visual Studio Code.app/", bundleIdentifier: nil, name: "Code")),
           "the same path is the same app")
    ensure(!code.isSameApp(as: app("Other", nil)), "different paths without identifiers are different apps")
    print("Reassignment checks passed")
}

func runBetaFeedChecks() throws {
    func release(_ tag: String, prerelease: Bool = false, draft: Bool = false, image: Bool = true) -> String {
        let asset = image ? #"{"name": "OpenKind-\#(tag)-macOS-universal.dmg", "size": 1, "browser_download_url": "https://example.com/\#(tag).dmg"}"# : ""
        return """
        {"tag_name": "\(tag)", "html_url": "https://example.com/\(tag)", "body": "", "draft": \(draft), "prerelease": \(prerelease),
         "published_at": "2026-12-01T08:00:00Z", "assets": [\(asset)]}
        """
    }
    let list = "\n  [" + [release("v0.9.0", draft: true), release("v0.8.1-beta.1", prerelease: true, image: false),
                          release("v0.8.0-beta.2", prerelease: true), release("v0.7.0"), release("v0.7.1")].joined(separator: ",") + "]"
    let data = Data(list.utf8)
    // `try` can't go inside ensure's autoclosure, so parse first.
    let stable = try ReleaseFeed.parseList(data, includePrereleases: false)
    let beta = try ReleaseFeed.parseList(data, includePrereleases: true)
    let anyList = try ReleaseFeed.parseAny(data, includePrereleases: true)
    let anySingle = try ReleaseFeed.parseAny(Data(release("v0.7.1").utf8), includePrereleases: true)
    ensure(stable.version == "0.7.1", "stable channel takes the newest stable release")
    ensure(beta.version == "0.8.0-beta.2", "beta channel takes the newest usable prerelease")
    ensure(anyList.version == "0.8.0-beta.2", "a test feed may hold a list")
    ensure(anySingle.version == "0.7.1", "a test feed may hold one release")
    do {
        _ = try ReleaseFeed.parseList(Data("[]".utf8), includePrereleases: true)
        ensure(false, "an empty list has no release")
    } catch ReleaseFeedError.notPublished {}
    do {
        _ = try ReleaseFeed.parseList(Data("[\(release("v0.8.0", image: false))]".utf8), includePrereleases: false)
        ensure(false, "a list without disk images has no release")
    } catch ReleaseFeedError.noDiskImage {}

    let suite = "openkind-checks-\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: suite) else { ensure(false, "make a defaults suite"); return }
    defer { defaults.removePersistentDomain(forName: suite) }
    AppLanguage.applyToSystemMenus(.english, defaults: defaults)
    ensure(defaults.persistentDomain(forName: suite)?[AppLanguage.appleLanguagesKey] as? [String] == ["en"], "English menus are requested")
    AppLanguage.applyToSystemMenus(.simplifiedChinese, defaults: defaults)
    ensure(defaults.persistentDomain(forName: suite)?[AppLanguage.appleLanguagesKey] as? [String] == ["zh-Hans"], "Chinese menus are requested")
    AppLanguage.applyToSystemMenus(.system, defaults: defaults)
    ensure(defaults.persistentDomain(forName: suite)?[AppLanguage.appleLanguagesKey] == nil, "system language clears the override")
    print("Beta feed and language checks passed")
}
