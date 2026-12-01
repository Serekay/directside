import Foundation

struct RegisteredAppID:Decodable,Identifiable {
    var id:String {identifier}
    let identifier:String
    let name:String
    let parent_name:String?
    let expires_at:String?
    var displayName:String {["ShareExtension":"Teilen","LaunchAppExtension":"App-Start","LiveProcess":"App-Ausführung","AltWidgetExtension":"Widget"][name] ?? name}
    var expiration:Date? {expires_at.flatMap{ISO8601DateFormatter().date(from:$0)}}
}

struct SourceCatalog: Codable, Identifiable {
    var name: String
    var identifier: String?
    var subtitle: String?
    var description: String?
    var iconURL: URL?
    var headerURL: URL?
    var website: URL?
    var tintColor: String?
    var featuredApps: [String]?
    var news: [SourceNews]?
    var apps: [CatalogApp]
    var sourceURL: URL?
    var refreshedAt: Date?
    var id: String { sourceURL?.absoluteString ?? identifier ?? name }
}

struct CatalogApp: Codable, Identifiable {
    var name: String
    var bundleIdentifier: String
    var developerName: String?
    var subtitle: String?
    var localizedDescription: String?
    var iconURL: URL?
    var tintColor: String?
    var category: String?
    var screenshots: AppScreenshots?
    var appPermissions: AppPermissions?
    var versions: [CatalogVersion]?
    var version: String?
    var buildVersion: String?
    var marketingVersion: String?
    var downloadURL: URL?
    var id: String { bundleIdentifier }
    var latest: CatalogVersion? {
        let compatible=versions?.filter { $0.beta != true && $0.isCompatible } ?? []
        if let newest=compatible.max(by:{CatalogUpdates.compare($0, $1) == .orderedAscending}) {return newest}
        return downloadURL.map { CatalogVersion(version: version ?? "?", downloadURL: $0, beta: false, buildVersion:buildVersion,marketingVersion:marketingVersion) }
    }
}

struct CatalogVersion: Codable {
    var version: String
    var downloadURL: URL
    var beta: Bool?
    var buildVersion: String?
    var marketingVersion: String?
    var date: String?
    var localizedDescription: String?
    var size: Int64?
    var minOSVersion: String?
    var maxOSVersion: String?
    var displayVersion: String { (marketingVersion ?? version) + (buildVersion.map { " (\($0))" } ?? "") }
    var isCompatible: Bool {
        let os=ProcessInfo.processInfo.operatingSystemVersion
        let current="\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
        if let minOSVersion, current.compare(minOSVersion,options:.numeric) == .orderedAscending { return false }
        if let maxOSVersion, current.compare(maxOSVersion,options:.numeric) == .orderedDescending { return false }
        return true
    }
}

struct ManagedApp: Codable, Identifiable {
    var id: String
    var name: String
    var cachedIPA: String
    var installedAt: Date
    var version: String?
    var buildVersion: String?
    var sourceID: String?
    var iconURL: URL?
    var expiresAt: Date?
    var installedBundleID: String?
}

enum RenewalPackage {
    static let liveContainerID="com.kdt.livecontainer"
    static func isLiveContainer(_ id:String)->Bool {
        if id==liveContainerID {return true}
        guard id.hasPrefix(liveContainerID+".") else {return false}
        let suffix=id.dropFirst(liveContainerID.count+1)
        return suffix.utf8.count==10 && suffix.utf8.allSatisfy{(48...57).contains($0) || (65...90).contains($0)}
    }
    /// Data-container paths can change after restore/reinstallation. Resolve only
    /// the saved filename inside this app's current support directory, never an
    /// arbitrary stale absolute path or a symlink outside the sandbox directory.
    static func cachedURL(_ path:String,support:URL)->URL? {
        guard !path.isEmpty else {return nil}
        let old=URL(fileURLWithPath:path)
        guard old.pathExtension.lowercased()=="ipa" else {return nil}
        let file=support.appendingPathComponent(old.lastPathComponent)
        guard file.resolvingSymlinksInPath().deletingLastPathComponent()==support.resolvingSymlinksInPath(),
              let values=try? file.resourceValues(forKeys:[.isRegularFileKey]),values.isRegularFile==true else {return nil}
        return file
    }
    static func resolve(_ app:ManagedApp,support:URL,downloadLiveContainer:() async throws->URL) async throws->URL {
        if let file=cachedURL(app.cachedIPA,support:support) {return file}
        if isLiveContainer(app.id) {return try await downloadLiveContainer()}
        throw DirectSideError.message("Das Installationspaket für \(app.name) fehlt. Die IPA erneut importieren oder die App aus ihrer Quelle laden. Die installierte App nicht löschen.")
    }
}

struct DeviceApp:Decodable,Identifiable {
    let id:String
    let name:String
    let developer:Bool
    var version:String?
    var buildVersion:String?
}

enum CatalogUpdates {
    static func matchesInstalledID(_ installed:String,bundle:String)->Bool {
        if installed==bundle {return true}
        guard installed.hasPrefix(bundle+".") else {return false}
        let suffix=installed.dropFirst(bundle.count+1)
        return suffix.utf8.count==10 && suffix.utf8.allSatisfy{(48...57).contains($0) || (65...90).contains($0)}
    }
    private static func normalized(_ value:String?)->String? {
        guard var value=value?.trimmingCharacters(in:.whitespacesAndNewlines),!value.isEmpty,value != "?" else {return nil}
        if value.lowercased().hasPrefix("v") {value.removeFirst()}
        var parts=value.split(separator:".").map(String.init)
        if parts.allSatisfy({Int($0) != nil}) {
            while parts.count>1 && Int(parts.last!)==0 {parts.removeLast()}
            value=parts.joined(separator:".")
        }
        return value
    }
    static func compare(_ lhs:CatalogVersion,_ rhs:CatalogVersion)->ComparisonResult {
        let version=(normalized(lhs.version) ?? "").compare(normalized(rhs.version) ?? "",options:[.numeric,.caseInsensitive])
        if version != .orderedSame {return version}
        return (normalized(lhs.buildVersion) ?? "").compare(normalized(rhs.buildVersion) ?? "",options:[.numeric,.caseInsensitive])
    }
    static func isNewer(_ candidate:CatalogVersion,than installed:ManagedApp)->Bool {
        isNewer(version:candidate.version,buildVersion:candidate.buildVersion,than:installed)
    }
    static func isNewer(version:String,buildVersion:String?,than installed:ManagedApp)->Bool {
        guard let next=normalized(version),let current=normalized(installed.version) else {return false}
        let order=next.compare(current,options:[.numeric,.caseInsensitive])
        if order != .orderedSame {return order == .orderedDescending}
        guard let nextBuild=normalized(buildVersion) else {return false}
        guard let currentBuild=normalized(installed.buildVersion) else {return false}
        return nextBuild.compare(currentBuild,options:[.numeric,.caseInsensitive]) == .orderedDescending
    }
    static func entry(for installed:ManagedApp,in sources:[SourceCatalog])->(app:CatalogApp,source:SourceCatalog)? {
        let candidates=sources.filter{installed.sourceID == nil || $0.id==installed.sourceID}.flatMap{source in
            source.apps.filter{$0.id==installed.id}.map{(app:$0,source:source)}
        }
        // Imported IPAs can be linked when their bundle ID identifies one source.
        // Never silently switch between competing sources for the same app.
        return candidates.count==1 ? candidates.first:nil
    }
}

struct SourceNews: Codable,Identifiable {
    var title:String
    var identifier:String
    var caption:String?
    var date:String?
    var imageURL:URL?
    var url:URL?
    var appID:String?
    var id:String { identifier }
}

struct AppScreenshot: Codable,Identifiable {
    var imageURL:URL
    var width:Double?
    var height:Double?
    var id:String { imageURL.absoluteString }
    var aspectRatio:Double { guard let width,let height,height>0 else { return 393/852 }; return width/height }
    init(from decoder:Decoder) throws {
        let c=try decoder.singleValueContainer()
        if let raw=try? c.decode(String.self),let url=URL(string:raw) { imageURL=url;return }
        let o=try decoder.container(keyedBy:Keys.self)
        imageURL=try o.decode(URL.self,forKey:.imageURL); width=try o.decodeIfPresent(Double.self,forKey:.width); height=try o.decodeIfPresent(Double.self,forKey:.height)
    }
    enum Keys:String,CodingKey { case imageURL,width,height }
}
struct AppScreenshots: Codable {
    var iphone:[AppScreenshot]=[]
    var ipad:[AppScreenshot]=[]
    var all:[AppScreenshot] { iphone.isEmpty ? ipad:iphone }
    init(from decoder:Decoder) throws {
        let c=try decoder.singleValueContainer()
        if let flat=try? c.decode([AppScreenshot].self) { iphone=flat;return }
        let o=try decoder.container(keyedBy:Keys.self)
        iphone=try o.decodeIfPresent([AppScreenshot].self,forKey:.iphone) ?? []
        ipad=try o.decodeIfPresent([AppScreenshot].self,forKey:.ipad) ?? []
    }
    enum Keys:String,CodingKey { case iphone,ipad }
}
struct AppPermissions: Codable {
    var privacy:[String:String]?
    var entitlements:[String]?
    init(from decoder:Decoder) throws {
        let c=try decoder.container(keyedBy:Keys.self)
        privacy=(try? c.decode([String:String].self,forKey:.privacy)) ?? [:]
        entitlements=(try? c.decode([String].self,forKey:.entitlements)) ?? []
    }
    enum Keys:String,CodingKey { case privacy,entitlements }
}

struct Bootstrap: Codable { let udid: String; let name: String }

enum DirectSideError: LocalizedError {
    case message(String)
    var errorDescription: String? { if case .message(let message) = self { return message }; return nil }
}

enum Paths {
    static var documents: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }
    static var support: URL {
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("DirectSide", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    static var pairing: URL { support.appendingPathComponent("pairing.plist") }
    static var bootstrap: URL { support.appendingPathComponent("bootstrap.json") }
    static var original: URL { support.appendingPathComponent("DirectSide-original.ipa") }
    static var signing: URL { support.appendingPathComponent("signing-import.json") }
    static var sessionImport: URL {FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0].appendingPathComponent("DirectSide-session-import.json")}
    static func importBootstrap() throws {
        for (source, target) in [("DirectSide-pairing.plist",pairing),("DirectSide-bootstrap.json",bootstrap),("DirectSide-original.ipa",original),("DirectSide-signing.json",signing)] {
            let from = documents.appendingPathComponent(source)
            guard FileManager.default.fileExists(atPath: from.path) else { continue }
            let bytes = try Data(contentsOf: from)
            try bytes.write(to: target, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            try FileManager.default.removeItem(at: from)
        }
    }
}

enum SourceURL {
    static func request(_ url:URL)->URLRequest {
        var request=URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:20)
        request.setValue("no-cache",forHTTPHeaderField:"Cache-Control")
        return request
    }
    static func isCancellation(_ error:Error)->Bool {
        if error is CancellationError {return true}
        let ns=error as NSError
        return (ns.domain==NSURLErrorDomain && ns.code==NSURLErrorCancelled) || ns.domain=="Swift.CancellationError"
    }
    static func parse(_ raw: String) throws -> URL {
        guard let components = URLComponents(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)) else { throw DirectSideError.message("Ungültige Quellen-Adresse.") }
        if ["directside", "altstore", "sidestore"].contains(components.scheme?.lowercased() ?? ""),
           let wrapped = components.queryItems?.first(where: { $0.name == "url" })?.value {
            return try parse(wrapped)
        }
        guard ["https","http"].contains(components.scheme?.lowercased() ?? ""), let host=components.host, !host.isEmpty,
              components.user == nil, components.password == nil, let url = components.url else {
            throw DirectSideError.message("Bitte eine HTTP- oder HTTPS-Adresse für die Quelle verwenden.")
        }
        return url
    }
}

enum SignatureStatus {
    static func days(until date:Date?,now:Date=Date())->Int? {
        date.map{max(0,Int(ceil($0.timeIntervalSince(now)/86400)))}
    }
    static func tone(days:Int?)->String {
        guard let days else {return "unknown"}
        return days<=1 ? "critical":days<=3 ? "warning":"ok"
    }
}

/// Apply only complete, successful native-app snapshots; failed reads never call this.
enum InstalledAppInventory {
    static func device(for app:ManagedApp,in apps:[DeviceApp])->DeviceApp? {
        if let id=app.installedBundleID,let exact=apps.first(where:{$0.id==id}) {return exact}
        let matches=apps.filter{CatalogUpdates.matchesInstalledID($0.id,bundle:app.id)}
        return matches.count==1 ? matches.first:nil
    }
    static func reconcile(_ managed:[ManagedApp],with apps:[DeviceApp])->[ManagedApp] {
        managed.compactMap {saved in
            if saved.id=="com.directside.app" {return saved}
            guard let actual=device(for:saved,in:apps) else {return nil}
            var updated=saved;updated.installedBundleID=actual.id
            updated.version=actual.version ?? saved.version;updated.buildVersion=actual.buildVersion ?? saved.buildVersion
            return updated
        }
    }
    static func hasLiveContainer(apps:[DeviceApp],managed:[ManagedApp],verified:Bool,urlAvailable:Bool)->Bool {
        if verified {return apps.contains{RenewalPackage.isLiveContainer($0.id)}}
        return urlAvailable || apps.contains{RenewalPackage.isLiveContainer($0.id)} || managed.contains{RenewalPackage.isLiveContainer($0.id)}
    }
}

/// Keep a separate handoff copy: the receiving app may read it after the share
/// controller reports completion. Never remove the selected original here.
enum ImportedIPATransfer {
    static func prepare(_ original:URL,in directory:URL,now:Date=Date()) throws->URL {
        guard original.pathExtension.lowercased()=="ipa" else {throw DirectSideError.message("Bitte eine IPA-Datei auswählen.")}
        let fm=FileManager.default
        try fm.createDirectory(at:directory,withIntermediateDirectories:true)
        for file in try fm.contentsOfDirectory(at:directory,includingPropertiesForKeys:[.contentModificationDateKey,.isRegularFileKey,.isSymbolicLinkKey]) where file.pathExtension.lowercased()=="ipa" {
            let values=try file.resourceValues(forKeys:[.contentModificationDateKey,.isRegularFileKey,.isSymbolicLinkKey])
            if values.isRegularFile==true,values.isSymbolicLink != true,let date=values.contentModificationDate,now.timeIntervalSince(date)>86400 {try? fm.removeItem(at:file)}
        }
        let file=directory.appendingPathComponent(UUID().uuidString+".ipa")
        try fm.copyItem(at:original,to:file)
        try fm.setAttributes([.modificationDate:now],ofItemAtPath:file.path)
        return file
    }
}
