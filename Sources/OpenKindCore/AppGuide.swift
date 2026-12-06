import Foundation

/// The tasks the app guide groups apps by, in the order it shows them.
public enum GuideCategory: String, CaseIterable, Identifiable, Sendable {
    case text, code, browsers, pdf, images, media, office, archives, internet

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .text: L("文本与写作", "Text & Writing")
        case .code: L("编程开发", "Coding")
        case .browsers: L("浏览器", "Browsers")
        case .pdf: L("PDF 与电子书", "PDF & Books")
        case .images: L("图片与设计", "Images & Design")
        case .media: L("音频与视频", "Audio & Video")
        case .office: L("办公文档", "Office Documents")
        case .archives: L("压缩包", "Archives")
        case .internet: L("邮件与远程连接", "Mail & Remote")
        }
    }

    public var symbol: String {
        switch self {
        case .text: "text.alignleft"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .browsers: "globe"
        case .pdf: "book.pages"
        case .images: "photo"
        case .media: "play.rectangle"
        case .office: "doc.richtext"
        case .archives: "archivebox"
        case .internet: "envelope"
        }
    }

    /// What to know before choosing an app for this kind of file.
    public var advice: String {
        switch self {
        case .text:
            L("纯文本、日志和配置文件最好交给启动快的编辑器。文本编辑会把部分文件当作富文本打开，不适合改代码或配置。",
              "Give plain text, logs and config files to a fast editor. TextEdit opens some files as rich text, which is risky for code and config.")
        case .code:
            L("把代码文件统一交给你每天用的编辑器。大型 IDE 启动慢，更适合打开整个项目，而不是双击单个文件。",
              "Send code files to the editor you use every day. Large IDEs start slowly and suit whole projects better than single files.")
        case .browsers:
            L("默认浏览器由 http 和 https 两种链接决定，更改时 macOS 会请你确认。HTML 文件可以单独交给另一个浏览器。",
              "Your default browser is whichever app opens http and https links, and macOS asks you to confirm the change. HTML files can go to a different browser.")
        case .pdf:
            L("预览足够日常阅读、标注和签名；需要填写复杂表单或大量批注时，再换成专门的 PDF 工具。",
              "Preview is enough for reading, marking up and signing. Switch to a dedicated PDF app for complex forms or heavy annotation.")
        case .images:
            L("看图用预览最快。PSD、AI 这类工程文件交给制作它们的设计软件，普通图片仍可留给预览。",
              "Preview is the quickest viewer. Send project files such as PSD and AI to the design app that made them, and keep ordinary pictures in Preview.")
        case .media:
            L("QuickTime Player 只能播放 MOV、MP4 等少数格式，MKV、AVI 需要第三方播放器。用音乐 App 打开音频会把文件导入资料库。",
              "QuickTime Player plays only a few formats such as MOV and MP4; MKV and AVI need another player. Opening audio with Music imports it into your library.")
        case .office:
            L("选一套办公软件统一打开 Word、Excel 和 PowerPoint 格式，同一种文件就不会时而在这个、时而在那个应用里打开。",
              "Pick one office suite for Word, Excel and PowerPoint files, so the same kind of document always opens in the same app.")
        case .archives:
            L("归档实用工具打不开 RAR 和 7Z，部分中文文件名也可能乱码。The Unarchiver 或 Keka 可以接管所有常见压缩格式。",
              "Archive Utility can’t open RAR or 7Z and may garble some file names. The Unarchiver or Keka can take over every common archive format.")
        case .internet:
            L("mailto 决定点击邮箱地址时打开哪个邮件应用；ssh、ftp 和 sftp 链接可以交给终端或文件传输工具。",
              "mailto decides which mail app opens when you click an email address. ssh, ftp and sftp links can go to a terminal or a file transfer app.")
        }
    }
}

/// A well-known Mac app, what it is good for, and the file types and links
/// people usually give it.
public struct GuideApp: Identifiable, Hashable, Sendable {
    public enum Cost: String, Sendable {
        case builtIn, free, freemium, paid

        public var title: String {
            switch self {
            case .builtIn: L("系统自带", "Built In")
            case .free: L("免费", "Free")
            case .freemium: L("基础免费", "Freemium")
            case .paid: L("付费", "Paid")
            }
        }
    }

    public let id: String
    public let name: String
    public let chineseName: String?
    /// The first identifier is the current one; later ones are older or other editions.
    public let bundleIdentifiers: [String]
    public let categories: [GuideCategory]
    public let cost: Cost
    public let chineseSummary: String
    public let englishSummary: String
    public let extensions: [String]
    public let schemes: [String]
    public let website: URL?

    public var displayName: String { L(chineseName ?? name, name) }
    public var summary: String { L(chineseSummary, englishSummary) }

    public func matches(_ term: String) -> Bool {
        let bare = term.trimmingCharacters(in: CharacterSet(charactersIn: ".:"))
        return name.localizedCaseInsensitiveContains(term) || (chineseName ?? "").localizedCaseInsensitiveContains(term)
            || summary.localizedCaseInsensitiveContains(term)
            || extensions.contains { $0.caseInsensitiveCompare(bare) == .orderedSame }
            || schemes.contains { $0.caseInsensitiveCompare(bare) == .orderedSame }
    }

    public func hasBundleIdentifier(_ identifier: String?) -> Bool {
        guard let identifier else { return false }
        return bundleIdentifiers.contains { $0.caseInsensitiveCompare(identifier) == .orderedSame }
    }
}

public enum AppGuide {
    public static func apps(in category: GuideCategory) -> [GuideApp] {
        apps.filter { $0.categories.contains(category) }
    }

    private static let code = "js jsx mjs cjs ts tsx mts cts vue svelte astro css scss sass less json jsonc jsonl yaml yml toml xml md py go rs java kt swift c h cpp hpp cs php rb sh bash zsh ps1 lua dart sql graphql proto dockerfile tf hcl env ini log"
    private static let video = "mp4 mov m4v mkv avi webm"
    private static let audio = "mp3 m4a aac wav flac ogg"
    private static let pages = "html htm xhtml"
    private static let office365 = URL(string: "https://www.microsoft.com/microsoft-365")

    public static let apps: [GuideApp] = [
        // Text & writing
        entry("textedit", "TextEdit", zh: "文本编辑", ids: ["com.apple.TextEdit"], [.text], .builtIn, site: nil, types: "txt rtf",
              "系统自带，适合快速记一段文字或编辑 RTF。它可能把 HTML 等文件当作富文本显示，改代码或配置时请换用编辑器。",
              "Built in and fine for quick notes and RTF. It may render HTML and similar files as rich text, so use an editor for code and config."),
        entry("coteditor", "CotEditor", ids: ["com.coteditor.CotEditor"], [.text], .free, site: "https://coteditor.com",
              types: "txt md log csv tsv json jsonc yaml yml toml xml ini cfg cnf properties env",
              "免费开源的原生文本编辑器，启动快、能正确识别编码，适合日志、配置和各种纯文本。",
              "A free, open-source native editor that starts fast and detects encodings well. Good for logs, config and any plain text."),
        entry("bbedit", "BBEdit", ids: ["com.barebones.bbedit"], [.text, .code], .freemium, site: "https://www.barebones.com/products/bbedit/",
              types: "txt md log xml json yaml yml csv sh py",
              "老牌专业文本编辑器，擅长打开大文件、正则搜索和批量替换。不付费也能长期使用基础功能。",
              "A long-standing professional editor that handles huge files, regular expressions and multi-file replace. The basic features stay free."),
        entry("sublime", "Sublime Text", ids: ["com.sublimetext.4", "com.sublimetext.3"], [.text, .code], .paid, site: "https://www.sublimetext.com",
              types: "txt md log json jsonc yaml yml toml xml ini js ts py go rs c cpp h sh lua sql",
              "速度极快的编辑器，打开大文件也流畅，适合作为代码和文本的通用打开方式。可无限期试用。",
              "A very fast editor that stays smooth with big files; a good catch-all for code and text. The evaluation has no time limit."),
        entry("typora", "Typora", ids: ["abnerworks.Typora"], [.text], .paid, site: "https://typora.io", types: "md",
              "所见即所得的 Markdown 编辑器，写文档和笔记时看不到标记符号，适合把 .md 交给它。",
              "A what-you-see-is-what-you-get Markdown editor that hides the markup while you write. A natural home for .md files."),

        // Coding
        entry("vscode", "Visual Studio Code", ids: ["com.microsoft.VSCode"], [.code], .free, site: "https://code.visualstudio.com", types: code,
              "最常用的免费代码编辑器，扩展覆盖几乎所有语言。适合把各类代码和配置文件都交给它。",
              "The most widely used free code editor, with extensions for nearly every language. A good home for all code and config files."),
        entry("cursor", "Cursor", ids: ["com.todesktop.230313mzl4w4u92"], [.code], .freemium, site: "https://cursor.com", types: code,
              "基于 VS Code 的 AI 编辑器，操作和扩展与 VS Code 相同，可以导入 VS Code 的设置。",
              "An AI editor built on VS Code. It works like VS Code, runs the same extensions and can import your VS Code settings."),
        entry("zed", "Zed", ids: ["dev.zed.Zed"], [.code], .free, site: "https://zed.dev", types: code,
              "原生的高性能编辑器，启动和打开文件都很快，适合日常查看和编辑代码。",
              "A native, high-performance editor that starts and opens files quickly; good for everyday code editing."),
        entry("xcode", "Xcode", ids: ["com.apple.dt.Xcode"], [.code], .free, site: "https://developer.apple.com/xcode/",
              types: "swift m mm h c cc cpp cxx hpp hxx",
              "Apple 官方开发工具，适合 Swift 和 Objective-C 项目。它体积大、启动慢，不建议用来打开零散的文本或 JSON。",
              "Apple’s developer tool for Swift and Objective-C projects. It is large and slow to start, so avoid it for stray text or JSON files."),
        entry("intellij", "IntelliJ IDEA", ids: ["com.jetbrains.intellij", "com.jetbrains.intellij.ce"], [.code], .freemium,
              site: "https://www.jetbrains.com/idea/", types: "java kt kts",
              "Java 和 Kotlin 的首选 IDE。适合打开整个项目；只想看一眼单个文件时，轻量编辑器更快。",
              "The leading IDE for Java and Kotlin. Best for whole projects; a lighter editor is quicker for glancing at one file."),
        entry("pycharm", "PyCharm", ids: ["com.jetbrains.pycharm", "com.jetbrains.pycharm.ce"], [.code], .freemium,
              site: "https://www.jetbrains.com/pycharm/", types: "py pyi pyw",
              "专注 Python 的 IDE，调试和虚拟环境管理完善。注意：把 .py 交给它后双击脚本只会打开，不会运行。",
              "A Python-focused IDE with strong debugging and environment tools. Double-clicking a .py file will open it there, not run it."),
        entry("tableplus", "TablePlus", ids: ["com.tinyapp.TablePlus"], [.code], .freemium, site: "https://tableplus.com", types: "sqlite sql",
              "原生数据库客户端，支持 SQLite、MySQL、PostgreSQL 等，适合直接双击打开 SQLite 数据库。",
              "A native database client for SQLite, MySQL, PostgreSQL and more. Double-click a SQLite file to browse it."),
        entry("sqlitebrowser", "DB Browser for SQLite", ids: ["net.sourceforge.sqlitebrowser"], [.code], .free,
              site: "https://sqlitebrowser.org", types: "sqlite",
              "免费开源的 SQLite 查看和编辑工具，适合偶尔打开 .sqlite 文件。",
              "A free, open-source viewer and editor for SQLite; handy for the occasional .sqlite file."),

        // Browsers
        entry("safari", "Safari", zh: "Safari 浏览器", ids: ["com.apple.Safari"], [.browsers], .builtIn, site: nil, types: pages, schemes: "http https",
              "系统自带，最省电，与 iCloud 钥匙串、标签页和其他 Apple 设备同步最好。",
              "Built in, the most power-efficient, and best at syncing passwords and tabs with your other Apple devices."),
        entry("chrome", "Google Chrome", ids: ["com.google.Chrome"], [.browsers], .free, site: "https://www.google.com/chrome/",
              types: pages, schemes: "http https",
              "扩展最丰富，适合 Web 开发和常用 Google 服务的人。",
              "The largest extension library; suits web developers and people who live in Google services."),
        entry("firefox", "Firefox", ids: ["org.mozilla.firefox"], [.browsers], .free, site: "https://www.mozilla.org/firefox/",
              types: pages, schemes: "http https",
              "注重隐私的开源浏览器，有独立的浏览器内核和完善的跟踪保护。",
              "A privacy-minded, open-source browser with its own engine and strong tracking protection."),
        entry("edge", "Microsoft Edge", ids: ["com.microsoft.edgemac"], [.browsers], .free, site: "https://www.microsoft.com/edge",
              types: pages, schemes: "http https",
              "基于 Chromium，可使用 Chrome 扩展，适合使用 Microsoft 365 和工作账户的人。",
              "Chromium-based and compatible with Chrome extensions; suits people who work in Microsoft 365."),
        entry("brave", "Brave", ids: ["com.brave.Browser"], [.browsers], .free, site: "https://brave.com",
              types: pages, schemes: "http https",
              "内置广告和跟踪拦截的 Chromium 浏览器，可使用 Chrome 扩展。",
              "A Chromium browser with built-in ad and tracker blocking that also runs Chrome extensions."),

        // PDF & books, images
        entry("preview", "Preview", zh: "预览", ids: ["com.apple.Preview"], [.pdf, .images], .builtIn, site: nil,
              types: "pdf jpg jpeg png gif webp heic tiff bmp ico",
              "系统自带，打开 PDF 和图片最快，还能标注、签名、合并页面和转换图片格式。",
              "Built in and the fastest way to open PDFs and pictures. It also marks up, signs, combines pages and converts image formats."),
        entry("acrobat", "Adobe Acrobat", ids: ["com.adobe.Acrobat.Pro", "com.adobe.Reader"], [.pdf], .freemium,
              site: "https://www.adobe.com/acrobat/pdf-reader.html", types: "pdf",
              "PDF 格式的制定者，填写复杂表单、处理电子签名和特殊 PDF 时兼容性最好。阅读器免费。",
              "From the makers of PDF. The most compatible with complex forms, e-signatures and unusual files. The Reader is free."),
        entry("pdfexpert", "PDF Expert", ids: ["com.readdle.PDFExpert-Mac"], [.pdf], .freemium, site: "https://pdfexpert.com", types: "pdf",
              "流畅的 PDF 阅读和编辑工具，适合大量批注、修改文字和整理页面。",
              "A smooth PDF reader and editor for heavy annotation, text edits and page organization."),
        entry("skim", "Skim", ids: ["net.sourceforge.skim-app.skim"], [.pdf], .free, site: "https://skim-app.sourceforge.io", types: "pdf",
              "免费开源的 PDF 阅读器，适合读论文：高亮、笔记、演示模式和 LaTeX 同步。",
              "A free, open-source PDF reader for papers, with highlights, notes, a presentation mode and LaTeX sync."),
        entry("books", "Books", zh: "图书", ids: ["com.apple.iBooksX"], [.pdf], .builtIn, site: nil, types: "epub",
              "系统自带，阅读 EPUB 电子书并在 iPhone 和 iPad 之间同步进度。打开时会把书加入图书资料库。",
              "Built in. Reads EPUB books and syncs your place with iPhone and iPad. Opening a book adds it to your library."),
        entry("calibre", "calibre", ids: ["net.kovidgoyal.calibre"], [.pdf], .free, site: "https://calibre-ebook.com", types: "epub",
              "免费的电子书管理和格式转换工具，适合整理大量电子书。",
              "A free e-book manager and converter, good for large collections."),
        entry("pixelmator", "Pixelmator Pro", ids: ["com.pixelmatorteam.pixelmator.x"], [.images], .paid,
              site: "https://www.pixelmator.com/pro/", types: "psd png jpg jpeg heic webp tiff svg",
              "原生的专业修图和设计工具，可以打开 PSD。适合想用一个应用编辑所有图片的人。",
              "A native pro photo editor and design tool that opens PSD files; suits people who want one app for editing every image."),
        entry("photoshop", "Adobe Photoshop", ids: ["com.adobe.Photoshop"], [.images], .paid,
              site: "https://www.adobe.com/products/photoshop.html", types: "psd",
              "修图行业标准。一般只把 PSD 交给它，普通图片用预览查看更快。",
              "The industry standard for photo editing. Usually only PSD files go to it; Preview is quicker for ordinary pictures."),
        entry("illustrator", "Adobe Illustrator", ids: ["com.adobe.illustrator"], [.images], .paid,
              site: "https://www.adobe.com/products/illustrator.html", types: "ai",
              "矢量设计行业标准，适合打开 AI 文件。",
              "The industry standard for vector design; the right home for AI files."),

        // Audio & video
        entry("quicktime", "QuickTime Player", ids: ["com.apple.QuickTimePlayerX"], [.media], .builtIn, site: nil,
              types: "mov mp4 m4v mp3 m4a aac wav",
              "系统自带，播放 MOV、MP4，还能剪辑和录屏。想听一下音频又不想导入音乐 App 时，也可以交给它。",
              "Built in. Plays MOV and MP4, trims clips and records the screen. Also good for hearing audio without importing it into Music."),
        entry("iina", "IINA", ids: ["com.colliderli.iina"], [.media], .free, site: "https://iina.io", types: "\(video) \(audio)",
              "基于 mpv 的现代播放器，几乎什么格式都能播放，界面原生。推荐把所有视频格式交给它。",
              "A modern player built on mpv that plays nearly any format in a native interface. A good default for every video format."),
        entry("vlc", "VLC", ids: ["org.videolan.vlc"], [.media], .free, site: "https://www.videolan.org/vlc/", types: "\(video) \(audio)",
              "老牌全能播放器，格式支持最全，也能播放损坏或不完整的文件。",
              "The veteran all-format player; also copes with damaged or incomplete files."),
        entry("music", "Music", zh: "音乐", ids: ["com.apple.Music"], [.media], .builtIn, site: nil, types: "mp3 m4a aac wav",
              "系统自带的音乐资料库。注意：用它打开音频会把文件导入资料库，只想试听时请选 QuickTime Player 或 IINA。",
              "The built-in music library. Opening audio here imports it into your library; choose QuickTime Player or IINA just to listen."),

        // Office
        entry("pages", "Pages", zh: "Pages 文稿", ids: ["com.apple.iWork.Pages"], [.office], .free, site: "https://www.apple.com/pages/",
              types: "pages doc docx dot dotx rtf",
              "Apple 的免费文字处理应用，能打开和导出 Word 文档；复杂排版的 Word 文件可能有差异。",
              "Apple’s free word processor. It opens and exports Word documents, though complex layouts may shift."),
        entry("numbers", "Numbers", zh: "Numbers 表格", ids: ["com.apple.iWork.Numbers"], [.office], .free, site: "https://www.apple.com/numbers/",
              types: "numbers xls xlsx csv tsv",
              "Apple 的免费电子表格，适合做清单和简单计算；大型 Excel 文件和宏不受支持。",
              "Apple’s free spreadsheet app for lists and light calculation. Large Excel files and macros aren’t supported."),
        entry("keynote", "Keynote", zh: "Keynote 讲演", ids: ["com.apple.iWork.Keynote"], [.office], .free, site: "https://www.apple.com/keynote/",
              types: "key ppt pptx",
              "Apple 的免费演示应用，能打开 PowerPoint 文件，动画效果更出色。",
              "Apple’s free presentation app. It opens PowerPoint files and has excellent animations."),
        entry("word", "Microsoft Word", ids: ["com.microsoft.Word"], [.office], .paid, site: office365?.absoluteString,
              types: "doc docx dot dotx rtf odt",
              "Word 格式兼容性最好，适合需要与他人来回修改的文档。需要 Microsoft 365 订阅才能编辑。",
              "The most faithful for Word files, especially documents you edit back and forth with others. Editing needs Microsoft 365."),
        entry("excel", "Microsoft Excel", ids: ["com.microsoft.Excel"], [.office], .paid, site: office365?.absoluteString,
              types: "xls xlsx xlsm xlsb xltx csv ods",
              "表格和公式最完整，支持宏和大型文件。CSV 也可以交给它，但要注意编码和前导零。",
              "The most complete for spreadsheets, macros and big files. CSV can go here too; watch encodings and leading zeros."),
        entry("powerpoint", "Microsoft PowerPoint", ids: ["com.microsoft.Powerpoint"], [.office], .paid, site: office365?.absoluteString,
              types: "ppt pptx pptm potx ppsx odp",
              "PowerPoint 格式兼容性最好，适合要在 Windows 电脑上放映的演示文稿。",
              "The most faithful for PowerPoint files, especially decks that will be shown on Windows PCs."),
        entry("wps", "WPS Office", ids: ["com.kingsoft.wpsoffice.mac"], [.office], .freemium, site: "https://www.wps.com",
              types: "doc docx dot dotx xls xlsx xlsm csv ppt pptx pptm pdf",
              "一个应用同时处理文字、表格、演示和 PDF，兼容 Microsoft Office 格式，基础功能免费。",
              "One app for documents, spreadsheets, slides and PDFs, compatible with Microsoft Office formats. The basics are free."),
        entry("libreoffice", "LibreOffice", ids: ["org.libreoffice.script"], [.office], .free, site: "https://www.libreoffice.org",
              types: "odt ods odp doc docx xls xlsx ppt pptx rtf",
              "免费开源的办公套件，原生支持 ODT、ODS、ODP 等开放格式，也能打开 Office 文件。",
              "A free, open-source office suite built around ODT, ODS and ODP that also opens Office files."),

        // Archives
        entry("archiveutility", "Archive Utility", zh: "归档实用工具", ids: ["com.apple.archiveutility"], [.archives], .builtIn, site: nil,
              types: "zip tar gz",
              "系统自带，双击即可解压 ZIP、TAR 和 GZ，但打不开 RAR 和 7Z。",
              "Built in. Double-click to expand ZIP, TAR and GZ, but it can’t open RAR or 7Z."),
        entry("unarchiver", "The Unarchiver", ids: ["com.macpaw.site.theunarchiver", "cx.c3.theunarchiver"], [.archives], .free,
              site: "https://theunarchiver.com", types: "zip rar 7z tar gz",
              "免费，能解压 RAR、7Z 等几乎所有格式，并能正确识别 Windows 上压缩的中文文件名。",
              "Free. Expands RAR, 7Z and almost every other format, and gets file names from Windows archives right."),
        entry("keka", "Keka", ids: ["com.aone.keka"], [.archives], .free, site: "https://www.keka.io", types: "zip rar 7z tar gz",
              "免费开源的压缩和解压工具，可以创建 7Z、加密压缩包和分卷压缩包。",
              "A free, open-source archiver that also creates 7Z, encrypted and split archives."),

        // Mail & remote
        entry("mail", "Mail", zh: "邮件", ids: ["com.apple.mail"], [.internet], .builtIn, site: nil, types: "", schemes: "mailto",
              "系统自带，点击网页上的邮箱地址时打开它写新邮件。",
              "Built in. Opens a new message when you click an email address on a web page."),
        entry("outlook", "Microsoft Outlook", ids: ["com.microsoft.Outlook"], [.internet], .freemium,
              site: "https://www.microsoft.com/microsoft-365/outlook", types: "", schemes: "mailto",
              "适合使用 Exchange 或 Microsoft 365 工作邮箱的人，把 mailto 交给它即可从网页直接写邮件。",
              "For people on Exchange or Microsoft 365 mail; give it mailto to start messages from web pages."),
        entry("terminal", "Terminal", zh: "终端", ids: ["com.apple.Terminal"], [.internet], .builtIn, site: nil, types: "", schemes: "ssh",
              "系统自带，可以处理 ssh:// 链接。不建议把 .sh 等脚本的默认打开方式设为终端：那样双击会直接运行脚本。",
              "Built in and able to open ssh:// links. Avoid making it the default for .sh and other scripts: double-clicking would run them."),
        entry("iterm2", "iTerm2", ids: ["com.googlecode.iterm2"], [.internet], .free, site: "https://iterm2.com", types: "", schemes: "ssh",
              "功能丰富的免费终端，可以接管 ssh:// 链接，在新标签页中连接服务器。",
              "A free, feature-rich terminal that can take over ssh:// links and connect in a new tab."),
        entry("cyberduck", "Cyberduck", ids: ["ch.sudo.cyberduck"], [.internet], .free, site: "https://cyberduck.io",
              types: "", schemes: "ftp sftp",
              "免费的 FTP、SFTP 和云存储客户端，可以处理 ftp:// 和 sftp:// 链接。",
              "A free FTP, SFTP and cloud storage client that can handle ftp:// and sftp:// links."),
        entry("transmit", "Transmit", ids: ["com.panic.Transmit"], [.internet], .paid, site: "https://panic.com/transmit/",
              types: "", schemes: "ftp sftp",
              "Panic 出品的文件传输工具，界面精致，可以处理 ftp:// 和 sftp:// 链接。",
              "Panic’s polished file transfer app; it can handle ftp:// and sftp:// links."),
    ]

    private static func entry(_ id: String, _ name: String, zh: String? = nil, ids: [String], _ categories: [GuideCategory],
                              _ cost: GuideApp.Cost, site: String?, types: String, schemes: String = "",
                              _ chinese: String, _ english: String) -> GuideApp {
        GuideApp(id: id, name: name, chineseName: zh, bundleIdentifiers: ids, categories: categories, cost: cost,
                 chineseSummary: chinese, englishSummary: english,
                 extensions: types.split(separator: " ").map(String.init),
                 schemes: schemes.split(separator: " ").map(String.init),
                 website: site.flatMap(URL.init(string:)))
    }
}
