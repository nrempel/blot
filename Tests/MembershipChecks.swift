import Foundation

/// A file can be visible in the navigator while missing from Compile Sources.
/// Use Foundation's OpenStep reader so Xcode can freely reformat the project.
func checkMembership() throws {
    typealias Record = [String: Any]
    let url = URL(fileURLWithPath: "Blot.xcodeproj/project.pbxproj")
    let data = try Data(contentsOf: url)
    let project = try PropertyListSerialization.propertyList(from: data, format: nil) as! Record
    let objects = project["objects"] as! [String: Record]
    func references(_ record: Record, _ key: String) -> [Record] {
        (record[key] as! [String]).map { objects[$0]! }
    }
    func membership(_ target: Record, _ phase: String) -> [String] {
        let stages = references(target, "buildPhases").filter { $0["isa"] as? String == phase }
        assert(stages.count == 1, "Expected one \(phase)")
        return references(stages[0], "files").map { build in
            let reference = objects[build["fileRef"] as! String]!
            return reference["path"] as! String
        }.sorted()
    }
    let root = objects[project["rootObject"] as! String]!
    let projectConfigs = objects[root["buildConfigurationList"] as! String]!
    for config in references(projectConfigs, "buildConfigurations") {
        let settings = config["buildSettings"] as! Record
        assert(settings["IPHONEOS_DEPLOYMENT_TARGET"] as? String == "26.0")
        assert(settings["BLOT_APP_GROUP"] as? String == "group.$(BLOT_BUNDLE_ID)")
    }
    let share = references(root, "targets").first { $0["name"] as? String == "BlotShare" }!
    assert(membership(share, "PBXResourcesBuildPhase") == ["Share/Article.js"])
    assert(
        membership(share, "PBXSourcesBuildPhase") == [
            "Blot/ShareInbox.swift", "Share/ShareViewController.swift",
        ])
    let widgets = references(root, "targets").filter { $0["name"] as? String == "BlotWidgets" }
    assert(
        widgets.count == 1 && widgets[0]["productType"] as? String == "com.apple.product-type.app-extension")
    assert(
        membership(widgets[0], "PBXSourcesBuildPhase") == [
            "Blot/LiveSurface.swift", "Widgets/BlotWidgets.swift",
        ])
    let widgetConfig = objects[widgets[0]["buildConfigurationList"] as! String]!
    for item in references(widgetConfig, "buildConfigurations") {
        let settings = item["buildSettings"] as! Record
        assert(
            settings["SWIFT_ACTIVE_COMPILATION_CONDITIONS"] as? String == "$(inherited) BLOT_WIDGET_EXTENSION"
        )
        assert(settings["INFOPLIST_FILE"] as? String == "Widgets/Info.plist")
        assert(settings["CODE_SIGN_ENTITLEMENTS"] as? String == "Widgets/BlotWidgets.entitlements")
    }
    for name in ["Blot", "BlotUITests"] {
        let targets = references(root, "targets").filter { $0["name"] as? String == name }
        assert(targets.count == 1, "Missing or duplicate target \(name)")
        let target = targets[0]
        let paths = try FileManager.default.subpathsOfDirectory(atPath: name)
        let expected = paths.filter { $0.hasSuffix(".swift") }.map { name + "/" + $0 }.sorted()
        let actual = membership(target, "PBXSourcesBuildPhase")
        assert(actual == expected, "Check \(name) sources. Expected \(expected), found \(actual)")
        guard name == "Blot" else { continue }
        assert(membership(target, "PBXCopyFilesBuildPhase") == ["BlotShare.appex", "BlotWidgets.appex"])
        let resources = membership(target, "PBXResourcesBuildPhase")
        for path in ["Blot/Assets.xcassets", "Blot/PrivacyInfo.xcprivacy"] {
            assert(resources.filter { $0 == path }.count == 1, "Missing or duplicate resource \(path)")
        }
        let config = objects[target["buildConfigurationList"] as! String]!
        for item in references(config, "buildConfigurations") {
            let settings = item["buildSettings"] as! Record
            let usage = settings["INFOPLIST_KEY_NSCalendarsFullAccessUsageDescription"] as? String
            assert(usage?.isEmpty == false, "Missing Calendar usage description")
        }
    }
    print("App and test source membership, bundled resources and Calendar disclosure passed")
}
