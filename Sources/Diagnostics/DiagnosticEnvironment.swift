import Darwin
import Foundation

/// A coarse hardware and software snapshot. Device names and unique identifiers are excluded.
package struct DiagnosticEnvironment: Codable, Sendable {
    package let appVersion: String?
    package let appBuild: String?
    package let macOS: String
    package let architecture: String
    package let model: String?
    package let processor: String?
    package let logicalCores: Int
    package let physicalCores: Int?
    package let memoryGiB: Int

    private static func sysctlString(_ key: String) -> String? {
        var size = 0
        guard sysctlbyname(key, nil, &size, nil, 0) == 0, size > 1, size <= 256 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(key, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    private static func matches(_ value: String, _ pattern: String) -> Bool {
        guard value.utf8.count <= 64, let range = value.range(of: pattern, options: .regularExpression) else { return false }
        return range == value.startIndex..<value.endIndex
    }

    package static func modelName(_ value: String) -> String? {
        matches(value, #"^(Mac|MacBook|MacBookAir|MacBookPro|Macmini|MacPro|MacStudio|iMac|iMacPro|Xserve)[0-9]+,[0-9]+$"#) ? value : nil
    }

    package static func processorName(_ value: String) -> String? {
        if matches(value, #"^Apple M[0-9]+( (Pro|Max|Ultra|Extreme))?$"#) { return value }
        if value.hasPrefix("Intel") {
            for family in ["i3", "i5", "i7", "i9"] {
                if value.contains(" " + family + "-") { return "Intel Core " + family }
            }
            if value.contains("Xeon") { return "Intel Xeon" }
            return "Intel"
        }
        if value.hasPrefix("AMD") { return "AMD" }
        return nil
    }

    private static func version(_ value: Any?) -> String? {
        guard let value = value as? String, matches(value, #"^[0-9]+(\.[0-9]+){0,3}$"#) else { return nil }
        return value
    }

    package static func current() -> Self {
        let process = ProcessInfo.processInfo
        let os = process.operatingSystemVersion
        #if arch(arm64)
        let architecture = "arm64"
        #elseif arch(x86_64)
        let architecture = "x86_64"
        #else
        let architecture = "other"
        #endif
        var physical = Int32(0)
        var size = MemoryLayout<Int32>.size
        let hasPhysical = sysctlbyname("hw.physicalcpu", &physical, &size, nil, 0) == 0 && physical > 0
        return Self(
            appVersion: version(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")),
            appBuild: version(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion")),
            macOS: "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
            architecture: architecture,
            model: sysctlString("hw.model").flatMap(modelName),
            processor: sysctlString("machdep.cpu.brand_string").flatMap(processorName),
            logicalCores: process.processorCount,
            physicalCores: hasPhysical ? Int(physical) : nil,
            memoryGiB: Int((Double(process.physicalMemory) / 1_073_741_824).rounded())
        )
    }
}
