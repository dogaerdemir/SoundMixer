//
//  AppResolver.swift
//  SoundMixer
//
//  Created by Doğa Erdemir on 11.12.2026.
//

import AppKit
import Darwin

private typealias ResponsiblePIDFunction = @convention(c) (pid_t) -> pid_t

private let responsiblePIDFunction: ResponsiblePIDFunction? = {
    guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid") else { return nil }
    return unsafeBitCast(symbol, to: ResponsiblePIDFunction.self)
}()

struct ResolvedAudioApp: Hashable, Sendable {
    let stableID: String
    let displayName: String
    let bundleURL: URL?
    let iconFileURL: URL?
    let isSystem: Bool
}

@MainActor
enum AppResolver {
    static var systemDisplayName = String(localized: "System Sounds")
    static let systemStableID = "system"

    private static var iconCache: [String: NSImage] = [:]

    private static let userFacingSystemBundleIDs: Set<String> = [
        "com.apple.finder",
        "com.apple.Siri",
        "com.apple.VoiceOver",
        "com.apple.controlcenter"
    ]

    private static let daemonOwners: [String: String] = [
        "avconferenced": "com.apple.FaceTime",
        "callservicesd": "com.apple.FaceTime",
        "assistantd": "com.apple.Siri",
        "corespeechd": "com.apple.Siri",
        "siriactionsd": "com.apple.Siri",
        "sirittsd": "com.apple.Siri",
        "SiriNCService": "com.apple.Siri"
    ]

    private static let canonicalBundleIDs: [String: String] = [
        "com.apple.campo": "com.apple.Siri",
        "com.apple.siri.launcher": "com.apple.Siri"
    ]

    private static let cryptexRoots = [
        "/System/Volumes/Preboot/Cryptexes/Incoming/OS",
        "/System/Volumes/Preboot/Cryptexes/OS",
        "/System/Volumes/Preboot/Cryptexes/App",
        "/System/Cryptexes/OS",
        "/System/Cryptexes/App"
    ]

    private static let systemPathPrefixes = [
        "/System/Library/",
        "/System/iOSSupport/",
        "/Library/Apple/",
        "/Library/Developer/PrivateFrameworks/",
        "/usr/libexec/",
        "/usr/sbin/",
        "/usr/bin/",
        "/sbin/",
        "/bin/"
    ]

    private static let userFacingSystemPathPrefixes = [
        "/System/Library/CoreServices/Applications/"
    ]

    private static let simulatorHostBundleIDs = [
        "com.apple.iphonesimulator",
        "com.apple.dt.Devices",
        "com.apple.dt.Xcode"
    ]

    static func invalidateIcons() {
        iconCache.removeAll()
    }

    static func resolve(pid: pid_t, audioBundleID: String?) -> ResolvedAudioApp? {
        guard parentPID(of: pid) != nil else {
            return resolveDead(audioBundleID: audioBundleID)
        }
        return compute(pid: pid)
    }

    static func icon(for app: ResolvedAudioApp, pointSize: CGFloat = 32) -> NSImage {
        let key = "\(app.stableID)@\(Int(pointSize))"
        if let hit = iconCache[key] { return hit }
        let image: NSImage
        if app.isSystem {
            let candidates = ["/System/Library/ExtensionKit/Extensions/Sound.appex", "/System/Library/CoreServices/Finder.app"]
            let source = candidates.first(where: FileManager.default.fileExists(atPath:)) ?? "/"
            image = NSWorkspace.shared.icon(forFile: source)
        } else if let url = app.iconFileURL {
            image = NSWorkspace.shared.icon(forFile: url.path)
        } else {
            image = NSWorkspace.shared.icon(for: .unixExecutable)
        }
        image.size = NSSize(width: pointSize, height: pointSize)
        iconCache[key] = image
        return image
    }

    private static func compute(pid: pid_t) -> ResolvedAudioApp {
        let originPath = executablePath(pid)
        if let originPath, originPath.contains("/CoreSimulator") || originPath.contains(".simruntime/"),
           let host = simulatorHostBundleIDs.lazy.compactMap({ NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }).first {
            return bundled(host.resolvingSymlinksInPath(), forceUser: true)
        }

        var fallbackBundle: URL?
        var visited = Set<pid_t>()
        var current = pid
        var hops = 0

        while current > 1, hops < 24, visited.insert(current).inserted {
            hops += 1
            let path = executablePath(current)
            let running = NSRunningApplication(processIdentifier: current)

            if let running, running.activationPolicy == .regular {
                if let url = running.bundleURL, url.pathExtension.lowercased() == "app" {
                    return bundled(url.resolvingSymlinksInPath(), forceUser: true, runningName: running.localizedName, runningID: running.bundleIdentifier)
                }
                if let path {
                    return unbundled(path: path, name: running.localizedName, forceUser: true)
                }
            }

            if let running, running.activationPolicy == .accessory, let path,
               let url = running.bundleURL?.resolvingSymlinksInPath(), url.pathExtension.lowercased() == "app",
               enclosingApps(of: path).first?.path == url.path, isPresentable(url) {
                return bundled(url, forceUser: false, runningName: running.localizedName, runningID: running.bundleIdentifier)
            }

            let responsible = responsiblePIDFunction?(current) ?? -1
            if responsible > 1, responsible != current, !visited.contains(responsible), parentPID(of: responsible) != nil {
                if let path, fallbackBundle == nil { fallbackBundle = enclosingApps(of: path).first }
                current = responsible
                continue
            }

            if let path {
                let apps = enclosingApps(of: path)
                if let presentable = apps.first(where: isPresentable) {
                    return bundled(presentable, forceUser: false)
                }
                if fallbackBundle == nil { fallbackBundle = apps.first }
            }

            guard let parent = parentPID(of: current) else { break }
            current = parent
        }

        if let owner = daemonOwner(path: originPath) {
            return bundled(owner, forceUser: true)
        }
        if let fallbackBundle {
            return bundled(fallbackBundle, forceUser: false)
        }
        if let originPath {
            return unbundled(path: originPath, name: nil, forceUser: false)
        }
        return system()
    }

    private static func resolveDead(audioBundleID: String?) -> ResolvedAudioApp? {
        guard var id = audioBundleID, !id.isEmpty else { return nil }
        while true {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                let real = url.resolvingSymlinksInPath()
                let outer = enclosingApps(of: real.appendingPathComponent("Contents/MacOS/x").path).first(where: isPresentable) ?? real
                return bundled(outer, forceUser: false)
            }
            guard let dot = id.lastIndex(of: "."), id[..<dot].contains(".") else { return nil }
            id = String(id[..<dot])
        }
    }

    private static func bundled(_ url: URL, forceUser: Bool, runningName: String? = nil, runningID: String? = nil) -> ResolvedAudioApp {
        let info = CFBundleCopyInfoDictionaryInDirectory(url as CFURL) as? [String: Any]
        let bundleID = (runningID ?? info?["CFBundleIdentifier"] as? String).map { canonicalBundleIDs[$0] ?? $0 }
        if !forceUser, isSystemLocation(url.path), !(bundleID.map(userFacingSystemBundleIDs.contains) ?? false) {
            if let owner = daemonOwner(path: url.path) {
                return bundled(owner, forceUser: true)
            }
            return system()
        }
        var name = FileManager.default.displayName(atPath: url.path)
        if name.lowercased().hasSuffix(".app") { name = String(name.dropLast(4)) }
        if name.isEmpty { name = runningName ?? url.deletingPathExtension().lastPathComponent }
        return ResolvedAudioApp(stableID: bundleID ?? "path:\(url.path)", displayName: name, bundleURL: url, iconFileURL: url, isSystem: false)
    }

    private static func unbundled(path: String, name: String?, forceUser: Bool) -> ResolvedAudioApp {
        if !forceUser, isSystemLocation(path) { return system() }
        let url = URL(fileURLWithPath: path)
        return ResolvedAudioApp(stableID: "exec:\(path)", displayName: name ?? url.lastPathComponent, bundleURL: nil, iconFileURL: url, isSystem: false)
    }

    private static func system() -> ResolvedAudioApp {
        ResolvedAudioApp(stableID: systemStableID, displayName: systemDisplayName, bundleURL: nil, iconFileURL: nil, isSystem: true)
    }

    private static func daemonOwner(path: String?) -> URL? {
        guard let path else { return nil }
        var name = URL(fileURLWithPath: path).lastPathComponent
        if name.lowercased().hasSuffix(".app") || name.lowercased().hasSuffix(".xpc") { name = String(name.dropLast(4)) }
        guard let owner = daemonOwners[name] else { return nil }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: owner)?.resolvingSymlinksInPath()
    }

    private static func isSystemLocation(_ rawPath: String) -> Bool {
        var path = rawPath
        if let root = cryptexRoots.first(where: { rawPath.hasPrefix($0 + "/") }) { path = String(rawPath.dropFirst(root.count)) }
        if userFacingSystemPathPrefixes.contains(where: path.hasPrefix) { return false }
        return systemPathPrefixes.contains(where: path.hasPrefix)
    }

    private static func isPresentable(_ url: URL) -> Bool {
        guard let info = CFBundleCopyInfoDictionaryInDirectory(url as CFURL) as? [String: Any] else { return false }
        if flag(info["LSBackgroundOnly"]) { return false }
        return info["CFBundleIconFile"] != nil || info["CFBundleIconName"] != nil || info["CFBundleIcons"] != nil
    }

    private static func flag(_ value: Any?) -> Bool {
        if let number = value as? NSNumber { return number.boolValue }
        if let string = value as? String { return ["1", "true", "yes"].contains(string.lowercased()) }
        return false
    }

    private static func enclosingApps(of path: String) -> [URL] {
        var result: [URL] = []
        var accumulated = URL(fileURLWithPath: "/")
        for component in URL(fileURLWithPath: path).pathComponents.dropFirst() {
            accumulated.appendPathComponent(component)
            if component.lowercased().hasSuffix(".app") { result.append(accumulated) }
        }
        return result
    }

    private static func executablePath(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
    }

    private static func parentPID(of pid: pid_t) -> pid_t? {
        guard pid > 0 else { return nil }
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var proc = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        guard sysctl(&mib, 4, &proc, &size, nil, 0) == 0, size > 0, proc.kp_proc.p_pid == pid else { return nil }
        if proc.kp_proc.p_stat == SZOMB { return nil }
        return proc.kp_eproc.e_ppid
    }
}
