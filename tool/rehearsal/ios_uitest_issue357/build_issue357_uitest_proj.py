#!/usr/bin/env python3
"""Generate a minimal standalone Issue357KeyboardUITests.xcodeproj for XCUITest.

Mirrors `tool/rehearsal/ios_uitest/build_uitest_proj.py` so we never modify
`apps/echo_app/ios/Runner.xcodeproj` or shared CI workflows.
"""

from __future__ import annotations

import os
import sys

INFO_PLIST = r"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>en</string>
	<key>CFBundleExecutable</key>
	<string>$(EXECUTABLE_NAME)</string>
	<key>CFBundleIdentifier</key>
	<string>$(PRODUCT_BUNDLE_IDENTIFIER)</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>$(PRODUCT_NAME)</string>
	<key>CFBundlePackageType</key>
	<string>BNDL</string>
	<key>CFBundleShortVersionString</key>
	<string>1.0</string>
	<key>CFBundleVersion</key>
	<string>1</string>
</dict>
</plist>
"""

PBXPROJ = r"""// !$*UTF8*$!
{
	archiveVersion = 1;
	classes = {
	};
	objectVersion = 56;
	objects = {

/* Begin PBXBuildFile section */
		BB0000000000000000000001 /* Issue357KeyboardUITests.swift in Sources */ = {isa = PBXBuildFile; fileRef = BB0000000000000000000002 /* Issue357KeyboardUITests.swift */; };
/* End PBXBuildFile section */

/* Begin PBXFileReference section */
		BB0000000000000000000002 /* Issue357KeyboardUITests.swift */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = Issue357KeyboardUITests.swift; sourceTree = "<group>"; };
		BB0000000000000000000003 /* Info.plist */ = {isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = "<group>"; };
		BB0000000000000000000004 /* Issue357KeyboardUITests.xctest */ = {isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = Issue357KeyboardUITests.xctest; sourceTree = BUILT_PRODUCTS_DIR; };
/* End PBXFileReference section */

/* Begin PBXFrameworksBuildPhase section */
		BB0000000000000000000005 /* Frameworks */ = {
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
/* End PBXFrameworksBuildPhase section */

/* Begin PBXGroup section */
		BB0000000000000000000006 = {
			isa = PBXGroup;
			children = (
				BB0000000000000000000007 /* Issue357KeyboardUITests */,
				BB0000000000000000000008 /* Products */,
			);
			sourceTree = "<group>";
		};
		BB0000000000000000000007 /* Issue357KeyboardUITests */ = {
			isa = PBXGroup;
			children = (
				BB0000000000000000000002 /* Issue357KeyboardUITests.swift */,
				BB0000000000000000000003 /* Info.plist */,
			);
			path = Issue357KeyboardUITests;
			sourceTree = "<group>";
		};
		BB0000000000000000000008 /* Products */ = {
			isa = PBXGroup;
			children = (
				BB0000000000000000000004 /* Issue357KeyboardUITests.xctest */,
			);
			name = Products;
			sourceTree = "<group>";
		};
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
		BB0000000000000000000009 /* Issue357KeyboardUITests */ = {
			isa = PBXNativeTarget;
			buildConfigurationList = BB0000000000000000000010 /* Build configuration list for PBXNativeTarget "Issue357KeyboardUITests" */;
			buildPhases = (
				BB0000000000000000000011 /* Sources */,
				BB0000000000000000000005 /* Frameworks */,
				BB0000000000000000000012 /* Resources */,
			);
			buildRules = (
			);
			dependencies = (
			);
			name = Issue357KeyboardUITests;
			productName = Issue357KeyboardUITests;
			productReference = BB0000000000000000000004 /* Issue357KeyboardUITests.xctest */;
			productType = "com.apple.product-type.bundle.ui-testing";
		};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
		BB0000000000000000000013 /* Project object */ = {
			isa = PBXProject;
			attributes = {
				BuildIndependentTargetsInParallel = 1;
				LastSwiftUpdateCheck = 1500;
				LastUpgradeCheck = 1500;
			};
			buildConfigurationList = BB0000000000000000000014 /* Build configuration list for PBXProject "Issue357KeyboardUITests" */;
			compatibilityVersion = "Xcode 14.0";
			developmentRegion = en;
			hasScannedForEncodings = 0;
			knownRegions = (
				en,
				Base,
			);
			mainGroup = BB0000000000000000000006;
			productRefGroup = BB0000000000000000000008 /* Products */;
			projectDirPath = "";
			projectRoot = "";
			targets = (
				BB0000000000000000000009 /* Issue357KeyboardUITests */,
			);
		};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
		BB0000000000000000000012 /* Resources */ = {
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
		BB0000000000000000000011 /* Sources */ = {
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
				BB0000000000000000000001 /* Issue357KeyboardUITests.swift in Sources */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
/* End PBXSourcesBuildPhase section */

/* Begin XCBuildConfiguration section */
		BB0000000000000000000015 /* Debug */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				ALWAYS_SEARCH_USER_PATHS = NO;
				CLANG_ENABLE_MODULES = YES;
				IPHONEOS_DEPLOYMENT_TARGET = 15.0;
				ONLY_ACTIVE_ARCH = YES;
				SDKROOT = iphoneos;
				SWIFT_OPTIMIZATION_LEVEL = "-Onone";
				SWIFT_VERSION = 5.0;
			};
			name = Debug;
		};
		BB0000000000000000000016 /* Debug */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				CODE_SIGN_STYLE = Automatic;
				CURRENT_PROJECT_VERSION = 1;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = Issue357KeyboardUITests/Info.plist;
				IPHONEOS_DEPLOYMENT_TARGET = 15.0;
				MARKETING_VERSION = 1.0;
				PRODUCT_BUNDLE_IDENTIFIER = app.echospeak.issue357KeyboardUITests;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SUPPORTED_PLATFORMS = "iphonesimulator iphoneos";
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = "1,2";
				USES_XCTRUNNER = YES;
			};
			name = Debug;
		};
/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
		BB0000000000000000000014 /* Build configuration list for PBXProject "Issue357KeyboardUITests" */ = {
			isa = XCConfigurationList;
			buildConfigurations = (
				BB0000000000000000000015 /* Debug */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Debug;
		};
		BB0000000000000000000010 /* Build configuration list for PBXNativeTarget "Issue357KeyboardUITests" */ = {
			isa = XCConfigurationList;
			buildConfigurations = (
				BB0000000000000000000016 /* Debug */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Debug;
		};
/* End XCConfigurationList section */
	};
	rootObject = BB0000000000000000000013 /* Project object */;
}
"""

XCSCHEME = r"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme
   LastUpgradeVersion = "1500"
   version = "1.7">
   <BuildAction
      parallelizeBuildables = "YES"
      buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "NO"
            buildForProfiling = "NO"
            buildForArchiving = "NO"
            buildForAnalyzing = "NO">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "BB0000000000000000000009"
               BuildableName = "Issue357KeyboardUITests.xctest"
               BlueprintName = "Issue357KeyboardUITests"
               ReferencedContainer = "container:Issue357KeyboardUITests.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
         <TestableReference
            skipped = "NO">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "BB0000000000000000000009"
               BuildableName = "Issue357KeyboardUITests.xctest"
               BlueprintName = "Issue357KeyboardUITests"
               ReferencedContainer = "container:Issue357KeyboardUITests.xcodeproj">
            </BuildableReference>
         </TestableReference>
      </Testables>
   </TestAction>
</Scheme>
"""


def main() -> int:
    if len(sys.argv) != 2:
        print("Usage: build_issue357_uitest_proj.py <dir>", file=sys.stderr)
        return 2
    target_dir = sys.argv[1]
    src_dir = os.path.join(target_dir, "Issue357KeyboardUITests")
    proj_dir = os.path.join(target_dir, "Issue357KeyboardUITests.xcodeproj")
    scheme_dir = os.path.join(proj_dir, "xcshareddata", "xcschemes")
    os.makedirs(src_dir, exist_ok=True)
    os.makedirs(scheme_dir, exist_ok=True)
    with open(os.path.join(src_dir, "Info.plist"), "w", encoding="utf-8", newline="\n") as fh:
        fh.write(INFO_PLIST)
    with open(os.path.join(proj_dir, "project.pbxproj"), "w", encoding="utf-8", newline="\n") as fh:
        fh.write(PBXPROJ)
    with open(os.path.join(scheme_dir, "Issue357KeyboardUITests.xcscheme"), "w", encoding="utf-8", newline="\n") as fh:
        fh.write(XCSCHEME)
    print(f"Wrote {os.path.join(proj_dir, 'project.pbxproj')}")
    print(f"Wrote {os.path.join(scheme_dir, 'Issue357KeyboardUITests.xcscheme')}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
