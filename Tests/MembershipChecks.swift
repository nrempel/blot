import Foundation

/// Verify target source and resource membership for buildable folders and explicit phases.
/// Use Foundation's OpenStep reader so Xcode can freely reformat the project.
func checkMembership() throws {
    typealias Record = [String: Any]
    let url = URL(fileURLWithPath: "Blot.xcodeproj/project.pbxproj")
    let data = try Data(contentsOf: url)
    let project = try PropertyListSerialization.propertyList(from: data, format: nil) as! Record
    assert(project["objectVersion"] as? String == "77", "Expected Xcode buildable-folder objectVersion 77")
    let objects = project["objects"] as! [String: Record]
    func references(_ record: Record, _ key: String) -> [Record] {
        (record[key] as? [String] ?? []).map { objects[$0]! }
    }
    func explicitMembership(_ target: Record, _ phase: String) -> [String] {
        let stages = references(target, "buildPhases").filter { $0["isa"] as? String == phase }
        assert(stages.count == 1, "Expected one \(phase)")
        return references(stages[0], "files").map { build in
            let reference = objects[build["fileRef"] as! String]!
            return reference["path"] as! String
        }.sorted()
    }
    func diskEntries(in folder: String) throws -> [String] {
        let all = try FileManager.default.subpathsOfDirectory(atPath: folder)
        var entries: [String] = []
        for relative in all.sorted() {
            if relative.split(separator: "/").contains(where: { $0.hasPrefix(".") }) { continue }
            if entries.contains(where: { $0.hasSuffix(".xcassets") && relative.hasPrefix($0 + "/") }) {
                continue
            }
            let full = folder + "/" + relative
            var isDir: ObjCBool = false
            assert(FileManager.default.fileExists(atPath: full, isDirectory: &isDir))
            if isDir.boolValue && !relative.hasSuffix(".xcassets") { continue }
            entries.append(relative)
        }
        return entries
    }
    let syncGroups = objects.filter { $0.value["isa"] as? String == "PBXFileSystemSynchronizedRootGroup" }
    assert(
        Set(syncGroups.values.compactMap { $0["path"] as? String }) == [
            "Blot", "Share", "BlotUITests", "Widgets",
        ],
        "Expected buildable folders for Blot, Share, BlotUITests and Widgets")
    func resolvedMembership(_ targetID: String, _ target: Record) throws -> (
        sources: [String], resources: [String]
    ) {
        let linked = Set(target["fileSystemSynchronizedGroups"] as? [String] ?? [])
        var sources = explicitMembership(target, "PBXSourcesBuildPhase")
        var resources: [String] = []
        if references(target, "buildPhases").contains(where: {
            $0["isa"] as? String == "PBXResourcesBuildPhase"
        }) {
            resources = explicitMembership(target, "PBXResourcesBuildPhase")
        }
        for (groupID, group) in syncGroups {
            let folder = group["path"] as! String
            let entries = try diskEntries(in: folder)
            let entrySet = Set(entries)
            var exceptions = Set<String>()
            for set in references(group, "exceptions") where set["target"] as? String == targetID {
                for item in set["membershipExceptions"] as? [String] ?? [] {
                    assert(entrySet.contains(item), "Stale membership exception \(folder)/\(item)")
                    exceptions.insert(item)
                }
            }
            let included =
                linked.contains(groupID)
                ? entries.filter { !exceptions.contains($0) }
                : entries.filter { exceptions.contains($0) }
            for relative in included {
                let path = folder + "/" + relative
                if relative.hasSuffix(".swift") {
                    sources.append(path)
                } else {
                    resources.append(path)
                }
            }
        }
        return (sources.sorted(), resources.sorted())
    }

    let root = objects[project["rootObject"] as! String]!
    let projectConfigs = objects[root["buildConfigurationList"] as! String]!
    for config in references(projectConfigs, "buildConfigurations") {
        let settings = config["buildSettings"] as! Record
        assert(settings["IPHONEOS_DEPLOYMENT_TARGET"] as? String == "26.0")
        let baseConfiguration = objects[config["baseConfigurationReference"] as! String]!
        assert(baseConfiguration["path"] as? String == "Config/Base.xcconfig")
        assert(settings["BLOT_BUNDLE_ID"] == nil)
        assert(settings["BLOT_APP_GROUP"] == nil)
    }
    let targetEntries = (root["targets"] as! [String]).map { ($0, objects[$0]!) }
    let shareEntry = targetEntries.first { $0.1["name"] as? String == "BlotShare" }!
    let shareFiles = try resolvedMembership(shareEntry.0, shareEntry.1)
    assert(
        shareFiles.resources == ["Share/Article.js"],
        "Unexpected BlotShare resources: \(shareFiles.resources)")
    assert(
        shareFiles.sources == ["Blot/ShareInbox.swift", "Share/ShareViewController.swift"],
        "Unexpected BlotShare sources: \(shareFiles.sources)")
    let shareConfigs = objects[shareEntry.1["buildConfigurationList"] as! String]!
    for item in references(shareConfigs, "buildConfigurations") {
        let settings = item["buildSettings"] as! Record
        assert(settings["PRODUCT_BUNDLE_IDENTIFIER"] as? String == "$(BLOT_BUNDLE_ID).share")
        assert(settings["CODE_SIGN_ENTITLEMENTS"] as? String == "$(BLOT_ENTITLEMENTS)")
    }

    let widgets = targetEntries.filter { $0.1["name"] as? String == "BlotWidgets" }
    assert(widgets.count == 1, "Missing or duplicate BlotWidgets target")
    let (widgetID, widgetTarget) = widgets[0]
    assert(widgetTarget["productType"] as? String == "com.apple.product-type.app-extension")
    assert(explicitMembership(widgetTarget, "PBXSourcesBuildPhase").isEmpty)
    let widgetFiles = try resolvedMembership(widgetID, widgetTarget)
    let widgetSources = try diskEntries(in: "Widgets").filter { $0.hasSuffix(".swift") }.map {
        "Widgets/" + $0
    }
    assert(
        widgetFiles.sources == ["Blot/LiveSurface.swift"] + widgetSources,
        "Unexpected BlotWidgets sources: \(widgetFiles.sources)")
    assert(widgetFiles.resources.isEmpty, "Unexpected BlotWidgets resources: \(widgetFiles.resources)")
    let widgetConfig = objects[widgetTarget["buildConfigurationList"] as! String]!
    for item in references(widgetConfig, "buildConfigurations") {
        let settings = item["buildSettings"] as! Record
        assert(settings["PRODUCT_BUNDLE_IDENTIFIER"] as? String == "$(BLOT_BUNDLE_ID).widgets")
        assert(
            settings["SWIFT_ACTIVE_COMPILATION_CONDITIONS"] as? String == "$(inherited) BLOT_WIDGET_EXTENSION"
        )
        assert(settings["INFOPLIST_FILE"] as? String == "Widgets/Info.plist")
        assert(settings["CODE_SIGN_ENTITLEMENTS"] as? String == "$(BLOT_WIDGET_ENTITLEMENTS)")
    }

    for name in ["Blot", "BlotUITests"] {
        let matches = targetEntries.filter { $0.1["name"] as? String == name }
        assert(matches.count == 1, "Missing or duplicate target \(name)")
        let (targetID, target) = matches[0]
        let paths = try FileManager.default.subpathsOfDirectory(atPath: name)
        let expected = paths.filter { $0.hasSuffix(".swift") }.map { name + "/" + $0 }.sorted()
        let resolved = try resolvedMembership(targetID, target)
        assert(
            resolved.sources == expected,
            "Check \(name) sources. Expected \(expected), found \(resolved.sources)")
        let config = objects[target["buildConfigurationList"] as! String]!
        guard name == "Blot" else {
            assert(resolved.resources.isEmpty, "Unexpected BlotUITests resources: \(resolved.resources)")
            for item in references(config, "buildConfigurations") {
                let settings = item["buildSettings"] as! Record
                assert(settings["PRODUCT_BUNDLE_IDENTIFIER"] as? String == "$(BLOT_BUNDLE_ID).uitests")
            }
            continue
        }
        assert(
            explicitMembership(target, "PBXCopyFilesBuildPhase") == ["BlotShare.appex", "BlotWidgets.appex"])
        assert(
            resolved.resources == [
                "Blot/Assets.xcassets", "Blot/Directory.json", "Blot/PrivacyInfo.xcprivacy",
            ],
            "Unexpected Blot resources: \(resolved.resources)")
        for item in references(config, "buildConfigurations") {
            let settings = item["buildSettings"] as! Record
            assert(settings["PRODUCT_BUNDLE_IDENTIFIER"] as? String == "$(BLOT_BUNDLE_ID)")
            assert(settings["CODE_SIGN_ENTITLEMENTS"] as? String == "$(BLOT_APP_ENTITLEMENTS)")
            let usage = settings["INFOPLIST_KEY_NSCalendarsFullAccessUsageDescription"] as? String
            assert(usage?.isEmpty == false, "Missing Calendar usage description")
            let reminders = settings["INFOPLIST_KEY_NSRemindersFullAccessUsageDescription"] as? String
            assert(reminders?.isEmpty == false, "Missing Reminders usage description")
        }
    }
    print("App and test source membership, bundled resources and Calendar disclosure passed")
}
