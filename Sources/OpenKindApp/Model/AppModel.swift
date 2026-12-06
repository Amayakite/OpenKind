import AppKit
import Observation
import OpenKindCore
import SwiftUI
import UniformTypeIdentifiers

enum Route: Hashable {
    case types(FileCategory?)
    case apps
    case schemes
    case guide
    case history
}

enum TypeScope: String, CaseIterable, Identifiable {
    case all, unset, unregistered, custom
    var id: Self { self }

    var title: String {
        switch self {
        case .all: L("全部", "All")
        case .unset: L("未设置", "Not Set")
        case .unregistered: L("系统未登记", "Unregistered")
        case .custom: L("自定义", "Custom")
        }
    }

    func includes(_ item: FileAssociation) -> Bool {
        switch self {
        case .all: true
        case .unset: item.appURL == nil
        case .unregistered: !item.isRegistered
        case .custom: item.isCustom
        }
    }
}

struct Notice: Equatable {
    let text: String
    let isError: Bool
}

struct AlertMessage: Identifiable {
    let id = UUID()
    let title: String
    let message: String
}

struct WorkProgress: Equatable {
    var done: Int
    var total: Int
}

struct AppChooserRequest: Identifiable {
    let id = UUID()
    let title: String
    let subtitle: String
    /// Apps that macOS lists for every selected type or scheme.
    let recommended: [URL]
    let current: URL?
    let onChoose: (URL) -> Void
}

struct RestorePlan: Identifiable {
    let id = UUID()
    let fileName: String
    let backup: AssociationBackup
    let items: [RestoreItem]
}

enum Sheet: Identifiable {
    case chooser(AppChooserRequest)
    case batch(URL)
    case addExtension
    case addScheme
    case restore(RestorePlan)
    /// Move an app's file types and links to other apps.
    case reassign(URL)
    /// Make an installed guide app the default for the types it suits.
    case preset(GuideApp, URL)

    var id: String {
        switch self {
        case .chooser(let request): "chooser-\(request.id)"
        case .batch(let app): "batch-\(app.path)"
        case .addExtension: "add-extension"
        case .addScheme: "add-scheme"
        case .restore(let plan): "restore-\(plan.id)"
        case .reassign(let app): "reassign-\(app.path)"
        case .preset(let guide, _): "preset-\(guide.id)"
        }
    }
}

/// The result of one action that writes defaults.
struct ApplyOutcome {
    var records: [ChangeRecord] = []
    /// Keys the user asked for that were written, in display form.
    var applied: [String] = []
    var failed: [String] = []
    var failureReason: String?
    var stopped = false
    /// Why nothing was written at all.
    var blocked: String?
}

@MainActor @Observable
final class AppModel {
    enum Keys {
        static let customExtensions = "customExtensions"
        static let customSchemes = "customURLSchemes"
        static let manualApps = "additionalApplicationPaths"
        static let refreshOnActivate = "openkind.refreshOnActivate"
        static let lastRoute = "openkind.lastRoute"
        static let scanFolders = "openkind.scanFolders"
        static let sidebarCounts = "openkind.sidebarCounts"
        static let hideAppsWithoutDocuments = "openkind.hideAppsWithoutDocuments"
        static let chooserShowsAll = "openkind.chooserShowsAll"
    }

    // MARK: Navigation

    var route: Route = .types(nil) {
        didSet {
            guard route != oldValue else { return }
            search = ""
            defaults.set(route.storageValue, forKey: Keys.lastRoute)
        }
    }
    var search = ""
    var typeScope: TypeScope = .all
    var typeSelection: Set<String> = []
    var schemeSelection: Set<String> = []
    var appSelection: URL?
    var showInspector = true
    var sheet: Sheet?
    var alert: AlertMessage?

    // MARK: Data

    private(set) var items: [FileAssociation] = []
    private(set) var schemes: [SchemeAssociation] = []
    private(set) var apps: [DiscoveredApplication] = []
    private(set) var loadingApps = false
    /// Where each installed app from the guide lives, by guide id.
    private(set) var guideLocations: [String: URL] = [:]
    private(set) var history = ChangeHistory()
    /// Changes whenever defaults are read again, so views can refresh derived data.
    private(set) var revision = 0
    private var defaultsByApp: [String: [String]] = [:]
    private var schemesByApp: [String: [String]] = [:]

    // MARK: Activity

    private(set) var isApplying = false
    private(set) var progress: WorkProgress?
    var stopRequested = false
    private(set) var notice: Notice?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    @ObservationIgnored private var started = false
    private let defaults = UserDefaults.standard

    static var supportDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("OpenKind", isDirectory: true)
    }
    private var historyURL: URL { Self.supportDirectory.appendingPathComponent("history.json") }

    var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    func start() {
        guard !started else { return }
        started = true
        let page = defaults.string(forKey: StartPage.key).flatMap(StartPage.init(rawValue:)) ?? .last
        if let start = page.route ?? defaults.string(forKey: Keys.lastRoute).flatMap(Route.init(storageValue:)) {
            route = start
        }
        history = HistoryFile.load(from: historyURL)
        reload()
        reloadApps()
    }

    // MARK: Reading

    func reload() {
        let custom = defaults.stringArray(forKey: Keys.customExtensions) ?? []
        items = FileCatalog.all(custom: custom).map { FileAssociation.current($0, isCustom: !FileCatalog.isBuiltIn($0)) }
        let customSchemes = defaults.stringArray(forKey: Keys.customSchemes) ?? []
        schemes = URLSchemeCatalog.all(custom: customSchemes).map {
            SchemeAssociation.current($0, isCustom: !URLSchemeCatalog.isBuiltIn($0))
        }
        var byApp: [String: [String]] = [:]
        for item in items { if let path = item.appURL?.path { byApp[path, default: []].append(item.ext) } }
        defaultsByApp = byApp
        var schemeMap: [String: [String]] = [:]
        for item in schemes { if let path = item.appURL?.path { schemeMap[path, default: []].append(item.scheme) } }
        schemesByApp = schemeMap
        typeSelection.formIntersection(items.map(\.id))
        schemeSelection.formIntersection(schemes.map(\.id))
        revision += 1
    }

    /// Picks up changes made in Finder or by other tools.
    func refreshAfterActivation() {
        guard started, !isApplying, defaults.object(forKey: Keys.refreshOnActivate) as? Bool ?? true else { return }
        reload()
    }

    func refreshAll() {
        guard !isApplying else { return }
        reload()
        reloadApps()
        show(L("已读取最新设置", "Defaults refreshed"))
    }

    func reloadApps() {
        guard !loadingApps else { return }
        loadingApps = true
        let extra = manualAppURLs + items.compactMap(\.appURL) + schemes.compactMap(\.appURL)
        let roots = ApplicationDiscovery.standardRoots + scanFolders
        Task {
            let (scanned, located) = await Task.detached(priority: .userInitiated) { () -> ([DiscoveredApplication], [String: URL]) in
                let found = ApplicationDiscovery.scan(roots: roots, extra: extra)
                return (found, Self.locateGuideApps(in: found))
            }.value
            var found = scanned
            guideLocations = located
            // Keep apps added while the scan was running.
            for app in apps where !found.contains(where: { $0.id == app.id }) && isManual(app.url) {
                found.append(app)
            }
            apps = found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            loadingApps = false
        }
    }

    private var normalizedSearch: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    func visibleTypes(in category: FileCategory?) -> [FileAssociation] {
        let term = normalizedSearch
        return items.filter { item in
            (category == nil || item.category == category) && typeScope.includes(item) && (term.isEmpty || item.matches(term))
        }
    }

    var visibleSchemes: [SchemeAssociation] {
        let term = normalizedSearch
        return term.isEmpty ? schemes : schemes.filter { $0.matches(term) }
    }

    /// `hidingAppsWithoutDocuments` leaves out apps that declare no file types
    /// and open nothing by default, unless they were added by hand.
    func visibleApps(hidingAppsWithoutDocuments: Bool) -> [DiscoveredApplication] {
        let term = normalizedSearch
        return apps.filter { app in
            (!hidingAppsWithoutDocuments || app.hasDocumentDeclarations || defaultCount(of: app.url) > 0
                || !defaultSchemes(of: app.url).isEmpty || isManual(app.url))
                && (term.isEmpty || app.name.localizedCaseInsensitiveContains(term) || (app.bundleIdentifier ?? "").localizedCaseInsensitiveContains(term))
        }
    }

    var visibleBatches: [ChangeBatch] {
        let term = normalizedSearch
        guard !term.isEmpty else { return history.batches }
        return history.batches.compactMap { batch in
            let records = batch.records.filter {
                $0.displayKey.localizedCaseInsensitiveContains(term) || $0.new.name.localizedCaseInsensitiveContains(term)
                    || ($0.previous?.name ?? "").localizedCaseInsensitiveContains(term)
            }
            return records.isEmpty ? nil : ChangeBatch(id: batch.id, records: records)
        }
    }

    func count(in category: FileCategory?) -> Int {
        category.map { category in items.reduce(0) { $0 + ($1.category == category ? 1 : 0) } } ?? items.count
    }

    func item(_ ext: String) -> FileAssociation? { items.first { $0.ext == ext } }

    var selectedTypes: [FileAssociation] { items.filter { typeSelection.contains($0.id) } }

    func defaultTypes(of app: URL) -> [FileAssociation] {
        let exts = Set(defaultsByApp[app.standardizedFileURL.path] ?? [])
        return items.filter { exts.contains($0.ext) }
    }

    func defaultSchemes(of app: URL) -> [SchemeAssociation] {
        let names = Set(schemesByApp[app.standardizedFileURL.path] ?? [])
        return schemes.filter { names.contains($0.scheme) }
    }

    func defaultCount(of app: URL) -> Int { defaultsByApp[app.standardizedFileURL.path]?.count ?? 0 }

    /// Other listed extensions that resolve to the same system type and change with it.
    func sharedExtensions(with item: FileAssociation) -> [String] {
        guard let identifier = item.type?.identifier else { return [] }
        return items.filter { $0.ext != item.ext && $0.type?.identifier == identifier }.map(\.ext)
    }

    /// The listed types and the extensions an app declares, for the batch window.
    func availableTypes(for app: URL) -> [FileAssociation] {
        var extensions = Set(items.map(\.ext))
        let documents = Bundle(url: app)?.object(forInfoDictionaryKey: "CFBundleDocumentTypes") as? [[String: Any]] ?? []
        for document in documents {
            for ext in document["CFBundleTypeExtensions"] as? [String] ?? [] {
                if let valid = FileCatalog.normalize(ext) { extensions.insert(valid) }
            }
            for identifier in document["LSItemContentTypes"] as? [String] ?? [] {
                for ext in UTType(identifier)?.tags[.filenameExtension] ?? [] {
                    if let valid = FileCatalog.normalize(ext) { extensions.insert(valid) }
                }
            }
        }
        let listed = Dictionary(items.map { ($0.ext, $0) }, uniquingKeysWith: { first, _ in first })
        let extra = extensions.subtracting(listed.keys).sorted()
        return items + extra.map { FileAssociation.current($0, isCustom: true) }
    }

    /// Types macOS says the app can open but that open elsewhere now.
    func supportedButNotDefault(for app: URL) async -> [FileAssociation] {
        let available = availableTypes(for: app).filter { $0.isRegistered && !$0.isHandled(by: app) }
        let supported = await Self.support(of: app, for: available)
        return available.filter { supported.contains($0.ext) }
    }

    /// The extensions among `items` that macOS lists `app` as able to open.
    /// Launch Services is asked once per system type, off the main thread.
    nonisolated static func support(of app: URL, for items: [FileAssociation]) async -> Set<String> {
        await Task.detached(priority: .userInitiated) {
            var byType: [String: Bool] = [:]
            var result = Set<String>()
            for item in items {
                guard let type = item.type else { continue }
                let supported = byType[type.identifier] ?? Associations.candidates(for: type).contains { Associations.sameApp($0, app) }
                byType[type.identifier] = supported
                if supported { result.insert(item.ext) }
            }
            return result
        }.value
    }

    // MARK: Choosing apps

    func chooseApp(forTypes ids: Set<String>) {
        let targets = items.filter { ids.contains($0.id) }
        let usable = targets.filter { $0.type != nil }
        guard !usable.isEmpty else {
            show(L("macOS 未识别所选类型，暂时无法设置默认应用。", "macOS does not recognize the selected types yet."), error: true)
            return
        }
        var recommended = usable[0].type.map(Associations.candidates(for:)) ?? []
        for item in usable.dropFirst() {
            guard let type = item.type else { continue }
            let paths = Set(Associations.candidates(for: type).map(\.path))
            recommended = recommended.filter { paths.contains($0.path) }
        }
        let currentApps = Set(usable.map { $0.appURL?.path ?? "" })
        let current = currentApps.count == 1 ? usable[0].appURL : nil
        let title = usable.count == 1
            ? L("选择 \(usable[0].label) 的默认应用", "Choose an app for \(usable[0].label) files")
            : L("为 \(usable.count) 种类型选择默认应用", "Choose an app for \(usable.count) types")
        let subtitle = usable.count == 1
            ? usable[0].detail
            : usable.prefix(8).map(\.label).joined(separator: " ") + (usable.count > 8 ? " …" : "")
        sheet = .chooser(AppChooserRequest(title: title, subtitle: subtitle, recommended: recommended, current: current) { [weak self] app in
            Task { await self?.setDefault(app, forTypes: usable.map(\.ext)) }
        })
    }

    func chooseApp(forSchemes ids: Set<String>) {
        let targets = schemes.filter { ids.contains($0.id) }
        guard !targets.isEmpty else { return }
        var recommended = Associations.candidates(forScheme: targets[0].scheme)
        for item in targets.dropFirst() {
            let paths = Set(Associations.candidates(forScheme: item.scheme).map(\.path))
            recommended = recommended.filter { paths.contains($0.path) }
        }
        let current = Set(targets.map { $0.appURL?.path ?? "" }).count == 1 ? targets[0].appURL : nil
        let title = targets.count == 1
            ? L("选择 \(targets[0].label) 链接的默认应用", "Choose an app for \(targets[0].label) links")
            : L("为 \(targets.count) 种链接选择默认应用", "Choose an app for \(targets.count) URL schemes")
        let subtitle = targets.count == 1 ? targets[0].detail : targets.map(\.label).joined(separator: " ")
        sheet = .chooser(AppChooserRequest(title: title, subtitle: subtitle, recommended: recommended, current: current) { [weak self] app in
            Task { await self?.setDefault(app, forSchemes: targets.map(\.scheme)) }
        })
    }

    func chooseAppForCurrentSelection() {
        switch route {
        case .types: if !typeSelection.isEmpty { chooseApp(forTypes: typeSelection) }
        case .schemes: if !schemeSelection.isEmpty { chooseApp(forSchemes: schemeSelection) }
        case .apps: if let appSelection { sheet = .batch(appSelection) }
        case .guide, .history: break
        }
    }

    // MARK: Writing

    func setDefault(_ app: URL, forTypes extensions: [String]) async {
        let targets = items.filter { extensions.contains($0.ext) }
        let name = AppReference.displayName(for: app)
        let outcome = await perform { batch in
            await self.write(targets, to: app, source: targets.count == 1 ? .single : .batch, batchID: batch)
        }
        let success = outcome.applied.count == 1
            ? L("已将 \(outcome.applied[0]) 设为由 \(name) 打开", "\(outcome.applied[0]) now opens with \(name)")
            : L("已将 \(outcome.applied.count) 种类型设为由 \(name) 打开", "\(outcome.applied.count) types now open with \(name)")
        report(outcome, success: success, nothingToDo: L("所选类型已由 \(name) 打开", "The selected types already open with \(name)"))
    }

    /// Used by the batch window, which tracks each row's result.
    func associate(_ targets: [FileAssociation], with app: URL, onResult: @escaping (String, Bool) -> Void) async -> ApplyOutcome {
        let outcome = await perform { batch in
            await self.write(targets, to: app, source: .batch, batchID: batch, onResult: onResult)
        }
        // Extensions the app declares but the list lacked stay listed after they change.
        let requested = Set(targets.map(\.ext))
        rememberExtensions(outcome.records.flatMap { [$0.key] + $0.aliases }.filter { requested.contains($0) && !FileCatalog.isBuiltIn($0) })
        let name = AppReference.displayName(for: app)
        report(outcome, success: L("已将 \(outcome.applied.count) 种类型设为由 \(name) 打开", "\(outcome.applied.count) types now open with \(name)"),
               nothingToDo: L("所选类型已由 \(name) 打开", "The selected types already open with \(name)"))
        return outcome
    }

    func setDefault(_ app: URL, forSchemes names: [String]) async {
        let targets = schemes.filter { names.contains($0.scheme) }
        let name = AppReference.displayName(for: app)
        let outcome = await perform { batch in
            await self.write(targets, to: app, source: targets.count == 1 ? .single : .batch, batchID: batch)
        }
        let success = outcome.applied.count == 1
            ? L("\(outcome.applied[0]) 链接将由 \(name) 打开", "\(outcome.applied[0]) links now open with \(name)")
            : L("已将 \(outcome.applied.count) 种链接设为由 \(name) 打开", "\(outcome.applied.count) URL schemes now open with \(name)")
        report(outcome, success: success, nothingToDo: L("所选链接已由 \(name) 打开", "The selected links already open with \(name)"))
    }

    /// Writes many types and links at once, each to its own app, as one batch
    /// in the history. Keys are extensions and scheme names. Used to move an
    /// app's defaults elsewhere and to apply a guide app's suggestions.
    func assign(types typeTargets: [String: URL], schemes schemeTargets: [String: URL]) async -> ApplyOutcome {
        let typesByApp = Dictionary(grouping: typeTargets, by: { $0.value.standardizedFileURL.path }).mapValues { Set($0.map { $0.key }) }
        let schemesByApp = Dictionary(grouping: schemeTargets, by: { $0.value.standardizedFileURL.path }).mapValues { Set($0.map { $0.key }) }
        let systemTypes = Set(typeTargets.keys.map { item($0)?.type?.identifier ?? $0 })
        let outcome = await perform { batch in
            var total = ApplyOutcome()
            progress = WorkProgress(done: 0, total: systemTypes.count + schemeTargets.count)
            for path in typesByApp.keys.sorted() {
                let keys = typesByApp[path] ?? []
                let part = await write(items.filter { keys.contains($0.ext) }, to: URL(fileURLWithPath: path), source: .batch, batchID: batch)
                merge(part, into: &total)
                if total.blocked != nil || !total.failed.isEmpty || total.stopped { return total }
            }
            for path in schemesByApp.keys.sorted() {
                let names = schemesByApp[path] ?? []
                let part = await write(schemes.filter { names.contains($0.scheme) }, to: URL(fileURLWithPath: path), source: .batch, batchID: batch)
                merge(part, into: &total)
                if total.blocked != nil || !total.failed.isEmpty || total.stopped { return total }
            }
            return total
        }
        let targets = Set(outcome.records.map { $0.new.path })
        let success = targets.count == 1
            ? L("已将 \(outcome.applied.count) 项改为由 \(outcome.records[0].new.name) 打开", "\(outcome.applied.count) items now open with \(outcome.records[0].new.name)")
            : L("已将 \(outcome.applied.count) 项改为由 \(targets.count) 个应用打开", "\(outcome.applied.count) items now open with \(targets.count) different apps")
        report(outcome, success: success, nothingToDo: L("所选项目已是这些应用打开", "The selected items already open with those apps"))
        return outcome
    }

    func requestStop() {
        if isApplying { stopRequested = true }
    }

    private func perform(_ work: (UUID) async -> ApplyOutcome) async -> ApplyOutcome {
        guard !isApplying else {
            var busy = ApplyOutcome()
            busy.blocked = L("另一项更改正在进行，请稍候。", "Another change is in progress.")
            return busy
        }
        isApplying = true
        stopRequested = false
        let outcome = await work(UUID())
        history.record(outcome.records)
        saveHistory()
        isApplying = false
        progress = nil
        reload()
        return outcome
    }

    /// Writes one app for several file types. Extensions that share a system
    /// type are written once. Stops at the first failure, because macOS may be
    /// asking the user to confirm the change.
    private func write(_ targets: [FileAssociation], to app: URL, source: ChangeSource, batchID: UUID,
                       onResult: ((String, Bool) -> Void)? = nil) async -> ApplyOutcome {
        var outcome = ApplyOutcome()
        let app = app.standardizedFileURL
        guard FileManager.default.fileExists(atPath: app.path) else {
            outcome.blocked = L("找不到 \(AppReference.displayName(for: app))，它可能已被移动或删除。", "\(AppReference.displayName(for: app)) could not be found. It may have been moved or deleted.")
            return outcome
        }
        let pending = targets.filter { $0.type != nil && !$0.isHandled(by: app) }
        // Check against the system again: the list may be older than a change made elsewhere.
        for item in pending {
            let fresh = FileAssociation.current(item.ext, isCustom: item.isCustom)
            let decision = ChangeGuard.evaluate(expectedType: item.type?.identifier ?? "", actualType: fresh.type?.identifier,
                                                expectedCurrent: item.appURL?.path, actualCurrent: fresh.appURL?.path,
                                                target: app.path, candidates: [], targetExists: true, allowUnregistered: true)
            guard decision == .allowed else {
                outcome.blocked = L("\(item.label) 的默认应用刚在别处被更改。列表已刷新，请确认后重试。",
                                    "The default for \(item.label) just changed elsewhere. The list was refreshed; check it and try again.")
                return outcome
            }
        }
        let proposals = pending.compactMap { item in
            item.type.map { ChangeProposal(fileExtension: item.ext, typeID: $0.identifier, target: app.path, current: item.appURL?.path) }
        }
        let groups: [[String]]
        do {
            groups = try ChangeGrouping.group(proposals)
        } catch {
            outcome.blocked = L("共享同一系统类型的扩展名当前设置不一致，请刷新后重试。", "Extensions sharing a system type have different defaults. Refresh and try again.")
            return outcome
        }
        let byExtension = Dictionary(pending.map { ($0.ext, $0) }, uniquingKeysWith: { first, _ in first })
        let newApp = AppReference(url: app)
        // A caller writing to several apps sets the total for all of them.
        if progress == nil { progress = WorkProgress(done: 0, total: groups.count) }
        for group in groups {
            if stopRequested { outcome.stopped = true; break }
            guard let first = group.first, let item = byExtension[first], let type = item.type else { continue }
            let error = await Associations.setDefault(app, for: type)
            guard error == nil, Associations.sameApp(Associations.defaultApp(for: type), app) else {
                outcome.failed.append(contentsOf: group.map { ".\($0)" })
                outcome.failureReason = error?.localizedDescription
                group.forEach { onResult?($0, false) }
                break
            }
            let shared = sharedExtensions(with: item).filter { !group.contains($0) }
            outcome.records.append(ChangeRecord(batchID: batchID, kind: .fileType, key: first, aliases: Array(group.dropFirst()) + shared,
                                                typeIdentifier: type.identifier, previous: item.appURL.map(AppReference.init(url:)),
                                                new: newApp, source: source))
            outcome.applied.append(contentsOf: group.map { ".\($0)" })
            group.forEach { onResult?($0, true) }
            progress?.done += 1
        }
        return outcome
    }

    private func write(_ targets: [SchemeAssociation], to app: URL, source: ChangeSource, batchID: UUID) async -> ApplyOutcome {
        var outcome = ApplyOutcome()
        let app = app.standardizedFileURL
        guard FileManager.default.fileExists(atPath: app.path) else {
            outcome.blocked = L("找不到 \(AppReference.displayName(for: app))。", "\(AppReference.displayName(for: app)) could not be found.")
            return outcome
        }
        let pending = targets.filter { !Associations.sameApp($0.appURL, app) }
        for item in pending where !Associations.sameApp(Associations.defaultApp(forScheme: item.scheme), item.appURL) {
            outcome.blocked = L("\(item.label) 的默认应用刚在别处被更改。列表已刷新，请确认后重试。",
                                "The default for \(item.label) just changed elsewhere. The list was refreshed; check it and try again.")
            return outcome
        }
        let newApp = AppReference(url: app)
        if progress == nil { progress = WorkProgress(done: 0, total: pending.count) }
        for item in pending {
            if stopRequested { outcome.stopped = true; break }
            let error = await Associations.setDefault(app, forScheme: item.scheme)
            guard error == nil, Associations.sameApp(Associations.defaultApp(forScheme: item.scheme), app) else {
                outcome.failed.append(item.label)
                outcome.failureReason = error?.localizedDescription
                break
            }
            outcome.records.append(ChangeRecord(batchID: batchID, kind: .urlScheme, key: item.scheme, typeIdentifier: nil,
                                                previous: item.appURL.map(AppReference.init(url:)), new: newApp, source: source))
            outcome.applied.append(item.label)
            progress?.done += 1
        }
        return outcome
    }

    private func report(_ outcome: ApplyOutcome, success: String, nothingToDo: String) {
        if let blocked = outcome.blocked {
            alert = AlertMessage(title: L("没有进行更改", "No changes were made"), message: blocked)
        } else if !outcome.failed.isEmpty {
            let failed = outcome.failed.prefix(6).joined(separator: L("、", ", "))
            let reason = outcome.failureReason ?? L("macOS 拒绝了更改或没有保存", "macOS declined or did not save the change")
            alert = AlertMessage(
                title: L("部分更改未完成", "Some changes were not made"),
                message: L("\(failed) 未能更改：\(reason)。已完成 \(outcome.applied.count) 项，后续项目已停止；已完成的更改可在变更记录中撤销。",
                           "\(failed) could not be changed: \(reason). \(outcome.applied.count) completed; the rest were skipped. Completed changes can be undone in Change History."))
        } else if outcome.stopped {
            show(L("已停止，已完成 \(outcome.applied.count) 项", "Stopped after \(outcome.applied.count) changes"))
        } else if outcome.applied.isEmpty {
            show(nothingToDo)
        } else {
            show(success)
        }
    }

    // MARK: Undo

    func undo(_ records: [ChangeRecord]) async {
        var skipped: [String] = []
        let outcome = await perform { batch in
            var outcome = ApplyOutcome()
            progress = WorkProgress(done: 0, total: records.count)
            for record in records {
                if stopRequested { outcome.stopped = true; break }
                let type = record.typeIdentifier.flatMap { UTType($0) } ?? UTType(filenameExtension: record.key)
                let current = record.kind == .fileType ? type.flatMap(Associations.defaultApp(for:)) : Associations.defaultApp(forScheme: record.key)
                let previous = record.previous.flatMap(Associations.resolve)
                let currentPath = Associations.sameApp(current, record.new.url) ? record.new.path : current?.path
                switch UndoPlanner.decide(record, currentPath: currentPath, previousResolvedPath: previous?.path) {
                case .ready:
                    guard let previous else { continue }
                    let error: Error?
                    let confirmed: Bool
                    if record.kind == .fileType, let type {
                        error = await Associations.setDefault(previous, for: type)
                        confirmed = Associations.sameApp(Associations.defaultApp(for: type), previous)
                    } else {
                        error = await Associations.setDefault(previous, forScheme: record.key)
                        confirmed = Associations.sameApp(Associations.defaultApp(forScheme: record.key), previous)
                    }
                    guard error == nil, confirmed else {
                        outcome.failed.append(record.displayKey)
                        outcome.failureReason = error?.localizedDescription
                        return outcome
                    }
                    history.markUndone(record.id)
                    outcome.records.append(ChangeRecord(batchID: batch, kind: record.kind, key: record.key, aliases: record.aliases,
                                                        typeIdentifier: record.typeIdentifier, previous: record.new,
                                                        new: AppReference(url: previous), source: .undo))
                    outcome.applied.append(record.displayKey)
                case .alreadyUndone:
                    continue
                case .noPrevious:
                    skipped.append(L("\(record.displayKey)：原来没有默认应用", "\(record.displayKey): there was no default before"))
                case .changedSince:
                    skipped.append(L("\(record.displayKey)：之后又被更改过", "\(record.displayKey): changed again since"))
                case .previousMissing:
                    skipped.append(L("\(record.displayKey)：找不到 \(record.previous?.name ?? "")", "\(record.displayKey): \(record.previous?.name ?? "the app") is missing"))
                }
                progress?.done += 1
            }
            return outcome
        }
        if !skipped.isEmpty && outcome.blocked == nil && outcome.failed.isEmpty {
            alert = AlertMessage(
                title: outcome.applied.isEmpty ? L("无法撤销", "Could not undo") : L("已撤销 \(outcome.applied.count) 项，部分已跳过", "Undid \(outcome.applied.count), skipped some"),
                message: skipped.prefix(8).joined(separator: "\n"))
            return
        }
        report(outcome, success: outcome.applied.count == 1 ? L("已撤销 \(outcome.applied[0]) 的更改", "Undid the change to \(outcome.applied[0])")
                                                             : L("已撤销 \(outcome.applied.count) 项更改", "Undid \(outcome.applied.count) changes"),
               nothingToDo: L("没有可撤销的更改", "Nothing to undo"))
    }

    func undoLatest() async {
        guard let batch = history.latestUndoableBatch else {
            show(L("没有可撤销的更改", "Nothing to undo"))
            return
        }
        await undo(batch.undoable)
    }

    func clearHistory() {
        history.removeAll()
        saveHistory()
        show(L("变更记录已清空", "Change history cleared"))
    }

    private func saveHistory() {
        do {
            try HistoryFile.save(history, to: historyURL)
        } catch {
            show(L("无法保存变更记录：\(error.localizedDescription)", "Could not save change history: \(error.localizedDescription)"), error: true)
        }
    }

    // MARK: Custom types, schemes and apps

    @discardableResult
    func addExtension(_ value: String) -> String? {
        guard let ext = FileCatalog.normalize(value) else { return nil }
        rememberExtensions([ext])
        return ext
    }

    func rememberExtensions(_ extensions: [String]) {
        var custom = defaults.stringArray(forKey: Keys.customExtensions) ?? []
        for ext in extensions where !FileCatalog.isBuiltIn(ext) && !custom.contains(ext) { custom.append(ext) }
        defaults.set(custom, forKey: Keys.customExtensions)
        reload()
    }

    func removeCustomExtensions(_ extensions: Set<String>) {
        let custom = (defaults.stringArray(forKey: Keys.customExtensions) ?? []).filter { !extensions.contains($0) }
        defaults.set(custom, forKey: Keys.customExtensions)
        reload()
        show(L("已移除 \(extensions.count) 种自定义类型；它们的系统默认应用保持不变", "Removed \(extensions.count) custom types; their system defaults are unchanged"))
    }

    @discardableResult
    func addScheme(_ value: String) -> String? {
        guard let scheme = URLSchemeCatalog.normalize(value) else { return nil }
        var custom = defaults.stringArray(forKey: Keys.customSchemes) ?? []
        if !URLSchemeCatalog.isBuiltIn(scheme) && !custom.contains(scheme) { custom.append(scheme) }
        defaults.set(custom, forKey: Keys.customSchemes)
        reload()
        return scheme
    }

    func removeCustomSchemes(_ names: Set<String>) {
        let custom = (defaults.stringArray(forKey: Keys.customSchemes) ?? []).filter { !names.contains($0) }
        defaults.set(custom, forKey: Keys.customSchemes)
        reload()
    }

    /// Folders the user added to the app scan, besides the standard ones.
    var scanFolders: [URL] {
        (defaults.stringArray(forKey: Keys.scanFolders) ?? []).map { URL(fileURLWithPath: $0, isDirectory: true).standardizedFileURL }
    }

    func addScanFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = L("添加", "Add")
        panel.message = L("OpenKind 会在这些文件夹及其子文件夹中查找应用。", "OpenKind looks for apps in these folders and the folders inside them.")
        guard panel.runModal() == .OK else { return }
        var paths = defaults.stringArray(forKey: Keys.scanFolders) ?? []
        let standard = Set(ApplicationDiscovery.standardRoots.map(\.standardizedFileURL.path))
        for url in panel.urls {
            let path = url.standardizedFileURL.path
            if !paths.contains(path) && !standard.contains(path) { paths.append(path) }
        }
        defaults.set(paths, forKey: Keys.scanFolders)
        reloadApps()
    }

    func removeScanFolder(_ folder: URL) {
        let path = folder.standardizedFileURL.path
        defaults.set((defaults.stringArray(forKey: Keys.scanFolders) ?? []).filter { $0 != path }, forKey: Keys.scanFolders)
        reloadApps()
    }

    /// Finds each guide app among the scanned apps, then anywhere Launch
    /// Services knows of, such as Archive Utility inside CoreServices.
    nonisolated static func locateGuideApps(in apps: [DiscoveredApplication]) -> [String: URL] {
        var result: [String: URL] = [:]
        for guide in AppGuide.apps {
            if let app = apps.first(where: { guide.hasBundleIdentifier($0.bundleIdentifier) }) {
                result[guide.id] = app.url
                continue
            }
            for identifier in guide.bundleIdentifiers {
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: identifier) {
                    result[guide.id] = url.standardizedFileURL
                    break
                }
            }
        }
        return result
    }

    /// Files dropped on the window select their types and ask for an app;
    /// dropped apps join the app list.
    @discardableResult
    func handleDrop(_ urls: [URL]) -> Bool {
        guard !isApplying, sheet == nil, !urls.isEmpty else { return false }
        let droppedApps = urls.filter { $0.pathExtension.lowercased() == "app" }
        let files = urls.filter { $0.pathExtension.lowercased() != "app" && !$0.hasDirectoryPath }
        droppedApps.forEach(include)
        guard !files.isEmpty else { return !droppedApps.isEmpty }
        let extensions = Set(files.compactMap { FileCatalog.normalize($0.pathExtension) })
        guard !extensions.isEmpty else {
            show(L("拖入的文件没有扩展名，无法按类型设置打开方式。", "The dropped files have no extension, so there is no type to set."), error: true)
            return !droppedApps.isEmpty
        }
        let unknown = extensions.filter { item($0) == nil }
        if !unknown.isEmpty { rememberExtensions(unknown.sorted()) }
        typeScope = .all
        route = .types(nil)
        typeSelection = extensions
        chooseApp(forTypes: extensions)
        return true
    }

    private var manualAppURLs: [URL] {
        (defaults.stringArray(forKey: Keys.manualApps) ?? []).map { URL(fileURLWithPath: $0).standardizedFileURL }
    }

    func isManual(_ app: URL) -> Bool {
        manualAppURLs.contains { $0.path == app.standardizedFileURL.path }
    }

    func chooseApplicationToInclude() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.canChooseDirectories = false
        panel.prompt = L("添加", "Add")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        include(url)
    }

    func include(_ url: URL) {
        let app = DiscoveredApplication(url: url)
        var paths = defaults.stringArray(forKey: Keys.manualApps) ?? []
        if !paths.contains(app.url.path) {
            paths.append(app.url.path)
            defaults.set(paths, forKey: Keys.manualApps)
        }
        if !apps.contains(where: { $0.id == app.id }) {
            apps.append(app)
            apps.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        for guide in AppGuide.apps where guideLocations[guide.id] == nil && guide.hasBundleIdentifier(app.bundleIdentifier) {
            guideLocations[guide.id] = app.url
        }
        route = .apps
        appSelection = app.url
    }

    func removeManual(_ app: URL) {
        let path = app.standardizedFileURL.path
        defaults.set((defaults.stringArray(forKey: Keys.manualApps) ?? []).filter { $0 != path }, forKey: Keys.manualApps)
        apps.removeAll { $0.url.path == path }
        if appSelection?.path == path { appSelection = nil }
    }

    // MARK: Backup

    func makeBackup() -> AssociationBackup {
        AssociationBackup(
            appVersion: appVersion,
            fileTypes: items.compactMap { item in
                item.appURL.map { AssociationBackup.Entry(key: item.ext, typeIdentifier: item.type?.identifier, app: AppReference(url: $0)) }
            },
            urlSchemes: schemes.compactMap { item in
                item.appURL.map { AssociationBackup.Entry(key: item.scheme, typeIdentifier: nil, app: AppReference(url: $0)) }
            },
            customExtensions: (defaults.stringArray(forKey: Keys.customExtensions) ?? []).sorted(),
            customSchemes: (defaults.stringArray(forKey: Keys.customSchemes) ?? []).sorted())
    }

    func exportBackup() {
        reload()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        let date = Date().formatted(.iso8601.year().month().day())
        panel.nameFieldStringValue = L("OpenKind 备份 \(date).json", "OpenKind Backup \(date).json")
        panel.prompt = L("导出", "Export")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let backup = makeBackup()
            try backup.encoded().write(to: url, options: .atomic)
            show(L("已导出 \(backup.fileTypes.count) 种类型和 \(backup.urlSchemes.count) 种链接", "Exported \(backup.fileTypes.count) types and \(backup.urlSchemes.count) URL schemes"))
        } catch {
            alert = AlertMessage(title: L("无法导出备份", "Could not export the backup"), message: error.localizedDescription)
        }
    }

    func importBackup() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.canChooseDirectories = false
        panel.prompt = L("打开", "Open")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let backup = try AssociationBackup.decode(Data(contentsOf: url))
            sheet = .restore(plan(for: backup, fileName: url.lastPathComponent))
        } catch BackupError.newerFormat {
            alert = AlertMessage(title: L("无法读取备份", "Could not read the backup"),
                                 message: L("这个备份来自更新版本的 OpenKind，请先更新 OpenKind。", "This backup was made by a newer OpenKind. Update OpenKind first."))
        } catch {
            alert = AlertMessage(title: L("无法读取备份", "Could not read the backup"),
                                 message: L("文件不是有效的 OpenKind 备份。", "The file is not a valid OpenKind backup."))
        }
    }

    private func plan(for backup: AssociationBackup, fileName: String) -> RestorePlan {
        let items = RestorePlanner.plan(
            backup,
            currentPath: { kind, key in
                kind == .fileType
                    ? UTType(filenameExtension: key).flatMap(Associations.defaultApp(for:))?.path
                    : Associations.defaultApp(forScheme: key)?.path
            },
            resolve: { Associations.resolve($0)?.path },
            recognizes: { key in UTType(filenameExtension: key).map { !$0.isDynamic } ?? false })
        return RestorePlan(fileName: fileName, backup: backup, items: items)
    }

    func restore(_ plan: RestorePlan, selected: Set<String>) async {
        // Bring back the custom entries first, so restored rows are visible.
        rememberExtensions(plan.backup.customExtensions)
        var customSchemes = defaults.stringArray(forKey: Keys.customSchemes) ?? []
        for scheme in plan.backup.customSchemes where !URLSchemeCatalog.isBuiltIn(scheme) && !customSchemes.contains(scheme) {
            customSchemes.append(scheme)
        }
        defaults.set(customSchemes, forKey: Keys.customSchemes)
        reload()

        let chosen = plan.items.filter { selected.contains($0.id) && $0.canApply }
        let outcome = await perform { batch in
            var total = ApplyOutcome()
            let fileItems = chosen.filter { $0.kind == .fileType }
            let byApp = Dictionary(grouping: fileItems) { $0.resolvedPath ?? "" }
            for (path, group) in byApp where !path.isEmpty {
                let keys = Set(group.map(\.key))
                let targets = keys.map { key in items.first { $0.ext == key } ?? FileAssociation.current(key, isCustom: true) }
                let part = await write(targets, to: URL(fileURLWithPath: path), source: .restore, batchID: batch)
                merge(part, into: &total)
                if total.blocked != nil || !total.failed.isEmpty || total.stopped { return total }
            }
            let schemeItems = chosen.filter { $0.kind == .urlScheme }
            for (path, group) in Dictionary(grouping: schemeItems, by: { $0.resolvedPath ?? "" }) where !path.isEmpty {
                let names = Set(group.map(\.key))
                let targets = names.map { name in schemes.first { $0.scheme == name } ?? SchemeAssociation.current(name, isCustom: true) }
                let part = await write(targets, to: URL(fileURLWithPath: path), source: .restore, batchID: batch)
                merge(part, into: &total)
                if total.blocked != nil || !total.failed.isEmpty || total.stopped { return total }
            }
            return total
        }
        report(outcome, success: L("已从备份恢复 \(outcome.applied.count) 项", "Restored \(outcome.applied.count) defaults from the backup"),
               nothingToDo: L("当前设置已与备份一致", "Your defaults already match the backup"))
    }

    private func merge(_ part: ApplyOutcome, into total: inout ApplyOutcome) {
        total.records += part.records
        total.applied += part.applied
        total.failed += part.failed
        total.failureReason = part.failureReason ?? total.failureReason
        total.stopped = total.stopped || part.stopped
        total.blocked = part.blocked ?? total.blocked
    }

    // MARK: Notices

    func show(_ text: String, error: Bool = false) {
        noticeTask?.cancel()
        withAnimation(.easeOut(duration: 0.15)) { notice = Notice(text: text, isError: error) }
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(error ? 10 : 6))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.25)) { self?.notice = nil }
        }
    }
}
