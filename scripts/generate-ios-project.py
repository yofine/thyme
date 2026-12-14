from pathlib import Path
import hashlib
root = Path(__file__).resolve().parents[1] / 'ios'
project = root / 'Starlight.xcodeproj'
project.mkdir(exist_ok=True)
def ident(name): return hashlib.sha1(name.encode()).hexdigest()[:24].upper()
files = sorted((root/'Starlight').glob('*.swift'))
refs = '\n'.join(f'{ident("ref:"+f.name)} = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = "{f.name}"; sourceTree = "<group>"; }};' for f in files)
builds = '\n'.join(f'{ident("build:"+f.name)} = {{isa = PBXBuildFile; fileRef = {ident("ref:"+f.name)}; }};' for f in files)
settings = '''ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon; ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES = "Leaves Branch Bloom"; CODE_SIGN_STYLE = Automatic; CURRENT_PROJECT_VERSION = 1; GENERATE_INFOPLIST_FILE = YES; INFOPLIST_FILE = Starlight/Info.plist; INFOPLIST_KEY_UIApplicationSceneManifest_Generation = YES; INFOPLIST_KEY_UILaunchScreen_Generation = YES; IPHONEOS_DEPLOYMENT_TARGET = 17.0; MARKETING_VERSION = 0.1.0; PRODUCT_BUNDLE_IDENTIFIER = app.starlight.ios; PRODUCT_NAME = thyme; SDKROOT = iphoneos; SUPPORTED_PLATFORMS = "iphoneos iphonesimulator"; SWIFT_VERSION = 5.0; TARGETED_DEVICE_FAMILY = "1,2";'''
test_settings = 'GENERATE_INFOPLIST_FILE = YES; IPHONEOS_DEPLOYMENT_TARGET = 17.0; PRODUCT_BUNDLE_IDENTIFIER = app.starlight.ios.uitests; PRODUCT_NAME = ThymeUITests; SDKROOT = iphoneos; SWIFT_VERSION = 5.0; TARGETED_DEVICE_FAMILY = "1,2"; TEST_TARGET_NAME = Starlight;'
obj = f'''// !$*UTF8*$!
{{ archiveVersion = 1; classes = {{}}; objectVersion = 56;
objects = {{
{ident('tests')} = {{isa = PBXNativeTarget; buildConfigurationList = {ident('tests-config')}; buildPhases = ({ident('test-source')}); buildRules = (); dependencies = ({ident('test-link')}); name = ThymeUITests; productName = ThymeUITests; productReference = {ident('test-product')}; productType = "com.apple.product-type.bundle.ui-testing"; }};
{ident('test-link')} = {{isa = PBXTargetDependency; target = {ident('target')}; targetProxy = {ident('test-proxy')}; }};
{ident('test-proxy')} = {{isa = PBXContainerItemProxy; containerPortal = {ident('project')}; proxyType = 1; remoteGlobalIDString = {ident('target')}; remoteInfo = Starlight; }};
{ident('test-product')} = {{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; path = ThymeUITests.xctest; sourceTree = BUILT_PRODUCTS_DIR; }};
{ident('test-ref')} = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = ThymeUITests/Flows.swift; sourceTree = SOURCE_ROOT; }};
{ident('test-build')} = {{isa = PBXBuildFile; fileRef = {ident('test-ref')}; }};
{ident('test-source')} = {{isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = ({ident('test-build')}); runOnlyForDeploymentPostprocessing = 0; }};
{ident('tests-config')} = {{isa = XCConfigurationList; buildConfigurations = ({ident('tests-debug')},{ident('tests-release')}); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; }};
{ident('tests-debug')} = {{isa = XCBuildConfiguration; name = Debug; buildSettings = {{{test_settings}}}; }};
{ident('tests-release')} = {{isa = XCBuildConfiguration; name = Release; buildSettings = {{{test_settings}}}; }};
{refs}
{builds}
{ident('markdown-package')} = {{isa = XCRemoteSwiftPackageReference; repositoryURL = "https://github.com/gonzalezreal/swift-markdown-ui"; requirement = {{kind = exactVersion; version = 2.4.1; }}; }};
{ident('markdown-product')} = {{isa = XCSwiftPackageProductDependency; package = {ident('markdown-package')}; productName = MarkdownUI; }};
{ident('markdown-build')} = {{isa = PBXBuildFile; productRef = {ident('markdown-product')}; }};
{ident('name-en')} = {{isa = PBXFileReference; lastKnownFileType = text.plist.strings; name = en; path = en.lproj/InfoPlist.strings; sourceTree = "<group>"; }};
{ident('name-zh')} = {{isa = PBXFileReference; lastKnownFileType = text.plist.strings; name = "zh-Hans"; path = "zh-Hans.lproj/InfoPlist.strings"; sourceTree = "<group>"; }};
{ident('localized-name')} = {{isa = PBXVariantGroup; children = ({ident('name-en')},{ident('name-zh')}); name = InfoPlist.strings; sourceTree = "<group>"; }};
{ident('localized-name-build')} = {{isa = PBXBuildFile; fileRef = {ident('localized-name')}; }};
{ident('app')} = {{ isa = PBXFileReference; explicitFileType = wrapper.application; path = thyme.app; sourceTree = BUILT_PRODUCTS_DIR; }};
{ident('runtime')} = {{isa = PBXFileReference; lastKnownFileType = archive.gzip; path = "agent-runtime.tar.gz"; sourceTree = "<group>"; }};
{ident('runtime-build')} = {{isa = PBXBuildFile; fileRef = {ident('runtime')}; }};
{ident('assets')} = {{isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = Assets.xcassets; sourceTree = "<group>"; }};
{ident('assets-build')} = {{isa = PBXBuildFile; fileRef = {ident('assets')}; }};
{ident('sources')} = {{isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = ({','.join(ident('build:'+f.name) for f in files)}); runOnlyForDeploymentPostprocessing = 0; }};
{ident('resources')} = {{isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = ({ident('runtime-build')},{ident('assets-build')},{ident('localized-name-build')}); runOnlyForDeploymentPostprocessing = 0; }};
{ident('frameworks')} = {{isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = ({ident('markdown-build')}); runOnlyForDeploymentPostprocessing = 0; }};
{ident('source-group')} = {{isa = PBXGroup; children = ({','.join(ident('ref:'+f.name) for f in files)},{ident('runtime')},{ident('assets')},{ident('localized-name')}); path = Starlight; sourceTree = "<group>"; }};
{ident('products')} = {{isa = PBXGroup; children = ({ident('app')},{ident('test-product')}); name = Products; sourceTree = "<group>"; }};
{ident('main-group')} = {{isa = PBXGroup; children = ({ident('test-ref')},{ident('source-group')},{ident('products')}); sourceTree = "<group>"; }};
{ident('target')} = {{isa = PBXNativeTarget; buildConfigurationList = {ident('target-configs')}; buildPhases = ({ident('sources')},{ident('frameworks')},{ident('resources')}); buildRules = (); dependencies = (); packageProductDependencies = ({ident('markdown-product')}); name = Starlight; productName = Starlight; productReference = {ident('app')}; productType = "com.apple.product-type.application"; }};
{ident('project')} = {{isa = PBXProject; attributes = {{LastSwiftUpdateCheck = 1600; LastUpgradeCheck = 1600; }}; buildConfigurationList = {ident('project-configs')}; compatibilityVersion = "Xcode 14.0"; developmentRegion = en; hasScannedForEncodings = 0; knownRegions = (en, Base, "zh-Hans"); mainGroup = {ident('main-group')}; productRefGroup = {ident('products')}; packageReferences = ({ident('markdown-package')}); projectDirPath = ""; projectRoot = ""; targets = ({ident('target')},{ident('tests')}); }};
{ident('project-debug')} = {{isa = XCBuildConfiguration; name = Debug; buildSettings = {{CLANG_ENABLE_MODULES = YES; SWIFT_OPTIMIZATION_LEVEL = "-Onone"; DEBUG_INFORMATION_FORMAT = dwarf; }}; }};
{ident('project-release')} = {{isa = XCBuildConfiguration; name = Release; buildSettings = {{CLANG_ENABLE_MODULES = YES; SWIFT_OPTIMIZATION_LEVEL = "-O"; DEBUG_INFORMATION_FORMAT = "dwarf-with-dsym"; }}; }};
{ident('target-debug')} = {{isa = XCBuildConfiguration; name = Debug; buildSettings = {{{settings} ONLY_ACTIVE_ARCH = YES; SWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG; }}; }};
{ident('target-release')} = {{isa = XCBuildConfiguration; name = Release; buildSettings = {{{settings}}}; }};
{ident('project-configs')} = {{isa = XCConfigurationList; buildConfigurations = ({ident('project-debug')},{ident('project-release')}); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; }};
{ident('target-configs')} = {{isa = XCConfigurationList; buildConfigurations = ({ident('target-debug')},{ident('target-release')}); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; }};
}}; rootObject = {ident('project')}; }}
'''
(project/'project.pbxproj').write_text(obj)
scheme=project/'xcshareddata/xcschemes';scheme.mkdir(parents=True,exist_ok=True)
b=f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{ident("target")}" BuildableName="thyme.app" BlueprintName="Starlight" ReferencedContainer="container:Starlight.xcodeproj"/>'
(scheme/'Starlight.xcscheme').write_text(f'''<?xml version="1.0" encoding="UTF-8"?><Scheme LastUpgradeVersion="1600" version="1.3"><BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{b}</BuildActionEntry></BuildActionEntries></BuildAction><TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES"><Testables><TestableReference skipped="NO" parallelizable="NO"><BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{ident('tests')}" BuildableName="ThymeUITests.xctest" BlueprintName="ThymeUITests" ReferencedContainer="container:Starlight.xcodeproj"/></TestableReference></Testables></TestAction><LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0">{b}</BuildableProductRunnable></LaunchAction><ProfileAction buildConfiguration="Release"><BuildableProductRunnable runnableDebuggingMode="0">{b}</BuildableProductRunnable></ProfileAction><AnalyzeAction buildConfiguration="Debug"/><ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/></Scheme>''')
print(project)
