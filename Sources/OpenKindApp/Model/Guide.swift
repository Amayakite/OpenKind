import AppKit
import OpenKindCore

extension AppModel {
    /// How many of a guide app's suggested types and links it already opens.
    func coverage(of guide: GuideApp, at app: URL?) -> (done: Int, total: Int) {
        let types = items.filter { guide.extensions.contains($0.ext) }
        let links = schemes.filter { guide.schemes.contains($0.scheme) }
        let total = types.count + links.count
        guard let app else { return (0, total) }
        let done = types.filter { $0.isHandled(by: app) }.count + links.filter { Associations.sameApp($0.appURL, app) }.count
        return (done, total)
    }

    /// The guide entry for an installed app, if the guide knows it.
    func guide(for app: DiscoveredApplication) -> GuideApp? {
        AppGuide.apps.first { $0.hasBundleIdentifier(app.bundleIdentifier) }
    }

    var installedGuideCount: Int { guideLocations.count }

    func presentPreset(_ guide: GuideApp) {
        guard !isApplying, let app = guideLocations[guide.id] else { return }
        sheet = .preset(guide, app)
    }

    func presentReassign(_ app: URL) {
        guard !isApplying else { return }
        sheet = .reassign(app)
    }
}
