"""Generate a dependency-free Xcode project. Run with Python 3."""
from pathlib import Path
import hashlib
import json
import plistlib

ROOT = Path(__file__).resolve().parent.parent
objects = {}
def uid(name): return hashlib.sha256(name.encode()).hexdigest()[:24].upper()
def add(identifier, isa, **values):
    key = uid(identifier)
    objects[key] = {"isa": isa, **values}
    return key
def ref(path, kind):
    return add("file:" + path, "PBXFileReference", lastKnownFileType=kind, path=path, sourceTree="SOURCE_ROOT")
def build(path, kind): return add("build:" + path, "PBXBuildFile", fileRef=ref(path, kind))
app_sources = sorted([*ROOT.glob("Core/*.swift"), *ROOT.glob("App/*.swift")])
widget_sources = sorted(ROOT.glob("Widget/*.swift"))
app_files = [p.relative_to(ROOT).as_posix() for p in app_sources]
widget_files = [p.relative_to(ROOT).as_posix() for p in widget_sources]
app_product = add("product-app", "PBXFileReference", explicitFileType="wrapper.application", path="Moliu.app", sourceTree="BUILT_PRODUCTS_DIR")
widget_product = add("product-widget", "PBXFileReference", explicitFileType="wrapper.app-extension", path="MoliuCapture.appex", sourceTree="BUILT_PRODUCTS_DIR")
app_src = add("sources-app", "PBXSourcesBuildPhase", buildActionMask=2147483647, files=[build(p, "sourcecode.swift") for p in app_files], runOnlyForDeploymentPostprocessing=0)
widget_src = add("sources-widget", "PBXSourcesBuildPhase", buildActionMask=2147483647, files=[build(p, "sourcecode.swift") for p in widget_files], runOnlyForDeploymentPostprocessing=0)
resources = [build("Resources/Assets.xcassets", "folder.assetcatalog"), build("Resources/PrivacyInfo.xcprivacy", "text.xml")]
app_res = add("resources-app", "PBXResourcesBuildPhase", buildActionMask=2147483647, files=resources, runOnlyForDeploymentPostprocessing=0)
widget_res = add("resources-widget", "PBXResourcesBuildPhase", buildActionMask=2147483647, files=[], runOnlyForDeploymentPostprocessing=0)
signing = ref("Resources/Signing.xcconfig", "text.xcconfig")
embed_file = add("embed-widget-file", "PBXBuildFile", fileRef=widget_product, settings={"ATTRIBUTES": ["RemoveHeadersOnCopy"]})
embed = add("embed-widget", "PBXCopyFilesBuildPhase", buildActionMask=2147483647, dstPath="", dstSubfolderSpec=13, files=[embed_file], name="Embed App Extensions", runOnlyForDeploymentPostprocessing=0)
products = add("products", "PBXGroup", children=[app_product, widget_product], name="Products", sourceTree="<group>")
main = add("main", "PBXGroup", children=[uid("file:" + p) for p in app_files + widget_files] + [uid("file:Resources/Assets.xcassets"), uid("file:Resources/PrivacyInfo.xcprivacy"), signing, products], sourceTree="<group>")

def configs(name, settings):
    result = []
    for mode in ["Debug", "Release"]:
        values = dict(settings)
        values.update({"SWIFT_OPTIMIZATION_LEVEL": "-Onone" if mode == "Debug" else "-O", "DEBUG_INFORMATION_FORMAT": "dwarf" if mode == "Debug" else "dwarf-with-dsym"})
        if mode == "Debug": values["SWIFT_ACTIVE_COMPILATION_CONDITIONS"] = "DEBUG $(inherited)"
        config = {"buildSettings": values, "name": mode}
        if name in ("app", "widget"): config["baseConfigurationReference"] = signing
        result.append(add(name + mode, "XCBuildConfiguration", **config))
    return add(name + "configs", "XCConfigurationList", buildConfigurations=result, defaultConfigurationIsVisible=0, defaultConfigurationName="Release")

common = {"SDKROOT": "iphoneos", "IPHONEOS_DEPLOYMENT_TARGET": "17.0", "SWIFT_VERSION": "5.0", "TARGETED_DEVICE_FAMILY": "1", "CODE_SIGN_STYLE": "Automatic", "CURRENT_PROJECT_VERSION": "19", "MARKETING_VERSION": "1.13.0", "SUPPORTED_PLATFORMS": "iphoneos iphonesimulator", "SUPPORTS_MACCATALYST": "NO", "SWIFT_EMIT_LOC_STRINGS": "YES"}
app_settings = {**common, "PRODUCT_NAME": "Moliu", "PRODUCT_BUNDLE_IDENTIFIER": "im.levitan.moliu", "INFOPLIST_FILE": "Resources/App-Info.plist", "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon", "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor", "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks"]}
widget_settings = {**common, "PRODUCT_NAME": "MoliuCapture", "PRODUCT_BUNDLE_IDENTIFIER": "im.levitan.moliu.capture", "INFOPLIST_FILE": "Resources/Widget-Info.plist", "SKIP_INSTALL": "YES", "APPLICATION_EXTENSION_API_ONLY": "YES", "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks", "@executable_path/../../Frameworks"]}
widget = add("target-widget", "PBXNativeTarget", buildConfigurationList=configs("widget", widget_settings), buildPhases=[widget_src, widget_res], buildRules=[], dependencies=[], name="MoliuCapture", productName="MoliuCapture", productReference=widget_product, productType="com.apple.product-type.app-extension")
proxy = add("proxy-widget", "PBXContainerItemProxy", containerPortal=uid("project"), proxyType=1, remoteGlobalIDString=widget, remoteInfo="MoliuCapture")
dependency = add("dependency-widget", "PBXTargetDependency", target=widget, targetProxy=proxy)
app = add("target-app", "PBXNativeTarget", buildConfigurationList=configs("app", app_settings), buildPhases=[app_src, app_res, embed], buildRules=[], dependencies=[dependency], name="Moliu", productName="Moliu", productReference=app_product, productType="com.apple.product-type.application")
project = add("project", "PBXProject", attributes={"BuildIndependentTargetsInParallel": "YES", "LastUpgradeCheck": "1600", "TargetAttributes": {app: {"CreatedOnToolsVersion": "16.0"}, widget: {"CreatedOnToolsVersion": "16.0"}}}, buildConfigurationList=configs("project", {"CLANG_ENABLE_MODULES": "YES", "CLANG_ENABLE_OBJC_ARC": "YES", "ENABLE_USER_SCRIPT_SANDBOXING": "YES"}), compatibilityVersion="Xcode 14.0", developmentRegion="zh-Hans", hasScannedForEncodings=0, knownRegions=["zh-Hans", "en", "Base"], mainGroup=main, productRefGroup=products, projectDirPath="", projectRoot="", targets=[app, widget])
def encode(value, level=0):
    if isinstance(value, dict):
        return "{\n" + "".join("\t" * (level + 1) + json.dumps(k) + " = " + encode(v, level + 1) + ";\n" for k, v in value.items()) + "\t" * level + "}"
    if isinstance(value, list): return "(" + ", ".join(encode(v, level + 1) for v in value) + (")" if not value else ",)")
    if isinstance(value, int): return str(value)
    return json.dumps(value, ensure_ascii=False)
directory = ROOT / "Moliu.xcodeproj"
directory.mkdir(exist_ok=True)
(directory / "project.pbxproj").write_text("// !$*UTF8*$!\n" + encode({"archiveVersion": 1, "classes": {}, "objectVersion": 56, "objects": objects, "rootObject": project}) + "\n", encoding="utf-8")
schemes = directory / "xcshareddata/xcschemes"
schemes.mkdir(parents=True, exist_ok=True)
(schemes / "Moliu.xcscheme").write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="1600" version="1.3">
  <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES"><BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{app}" BuildableName="Moliu.app" BlueprintName="Moliu" ReferencedContainer="container:Moliu.xcodeproj"/></BuildActionEntry></BuildActionEntries></BuildAction>
  <LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0"><BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{app}" BuildableName="Moliu.app" BlueprintName="Moliu" ReferencedContainer="container:Moliu.xcodeproj"/></BuildableProductRunnable></LaunchAction>
  <ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0"><BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{app}" BuildableName="Moliu.app" BlueprintName="Moliu" ReferencedContainer="container:Moliu.xcodeproj"/></BuildableProductRunnable></ProfileAction>
  <AnalyzeAction buildConfiguration="Debug"/>
  <ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>
''', encoding="utf-8")
base = {"CFBundleDevelopmentRegion": "zh_CN", "CFBundleExecutable": "$(EXECUTABLE_NAME)", "CFBundleIdentifier": "$(PRODUCT_BUNDLE_IDENTIFIER)", "CFBundleInfoDictionaryVersion": "6.0", "CFBundleName": "$(PRODUCT_NAME)", "CFBundleShortVersionString": "$(MARKETING_VERSION)", "CFBundleVersion": "$(CURRENT_PROJECT_VERSION)"}
app_info = {**base, "CFBundleDisplayName": "墨流", "CFBundlePackageType": "APPL", "LSRequiresIPhoneOS": True, "UILaunchScreen": {}, "UIApplicationSceneManifest": {"UIApplicationSupportsMultipleScenes": False}, "UISupportedInterfaceOrientations": ["UIInterfaceOrientationPortrait"], "CFBundleURLTypes": [{"CFBundleURLName": "im.levitan.moliu", "CFBundleURLSchemes": ["moliu"]}], "NSLocalNetworkUsageDescription": "连接你在局域网中部署的 Memos 服务。", "NSAppTransportSecurity": {"NSAllowsLocalNetworking": True}}
widget_info = {**base, "CFBundleDisplayName": "记一条", "CFBundlePackageType": "XPC!", "NSExtension": {"NSExtensionPointIdentifier": "com.apple.widgetkit-extension"}}
for name, content in [("App-Info.plist", app_info), ("Widget-Info.plist", widget_info)]:
    (ROOT / "Resources" / name).write_bytes(plistlib.dumps(content))
(ROOT / "Resources/PrivacyInfo.xcprivacy").write_bytes(plistlib.dumps({"NSPrivacyTracking": False, "NSPrivacyCollectedDataTypes": [], "NSPrivacyAccessedAPITypes": [{"NSPrivacyAccessedAPIType": "NSPrivacyAccessedAPICategoryUserDefaults", "NSPrivacyAccessedAPITypeReasons": ["CA92.1"]}]}))
print("Generated Moliu.xcodeproj")
