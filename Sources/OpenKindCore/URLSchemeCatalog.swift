import Foundation

public enum URLSchemeCatalog {
    /// Common schemes people want to route to a specific app.
    public static let builtIn: [(scheme: String, chinese: String, english: String)] = [
        ("http", "网页（HTTP）", "Web pages (HTTP)"),
        ("https", "网页（HTTPS）", "Web pages (HTTPS)"),
        ("mailto", "电子邮件", "Email"),
        ("ftp", "FTP 服务器", "FTP servers"),
        ("sftp", "SFTP 服务器", "SFTP servers"),
        ("ssh", "SSH 远程登录", "SSH sessions"),
        ("smb", "SMB 文件共享", "SMB file sharing"),
        ("vnc", "屏幕共享", "Screen sharing"),
        ("tel", "电话", "Phone calls"),
        ("sms", "短信", "Text messages"),
        ("facetime", "FaceTime", "FaceTime"),
        ("webcal", "日历订阅", "Calendar subscriptions"),
        ("feed", "RSS 订阅", "News feeds"),
        ("magnet", "磁力链接", "Magnet links"),
        ("irc", "IRC 聊天", "IRC chat"),
    ]

    public static var builtInSchemes: [String] { builtIn.map(\.scheme) }

    public static func isBuiltIn(_ scheme: String) -> Bool { builtInSchemes.contains(scheme) }

    /// Accepts `mailto`, `mailto:` or `MAILTO://` and returns `mailto`.
    /// `file` is refused: it is not something an app can take over.
    public static func normalize(_ value: String) -> String? {
        var scheme = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        for suffix in ["://", ":"] where scheme.hasSuffix(suffix) {
            scheme = String(scheme.dropLast(suffix.count))
            break
        }
        guard !scheme.isEmpty, scheme.count <= 40, scheme != "file",
              scheme.range(of: "^[a-z][a-z0-9+.-]*$", options: .regularExpression) != nil else { return nil }
        return scheme
    }

    /// Built-in schemes keep their order; custom ones follow alphabetically.
    public static func all(custom: [String]) -> [String] {
        let extra = Set(custom.compactMap(normalize)).subtracting(builtInSchemes).sorted()
        return builtInSchemes + extra
    }

    public static func description(for scheme: String) -> String? {
        builtIn.first { $0.scheme == scheme }.map { L($0.chinese, $0.english) }
    }
}
