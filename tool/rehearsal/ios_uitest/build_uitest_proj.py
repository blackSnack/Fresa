#!/usr/bin/env python3
"""Generate a minimal standalone RehearsalUITests.xcodeproj for XCUITest.

Avoids touching `apps/echo_app/ios/Runner.xcodeproj` so the rehearsal harness
never conflicts with feature branches.
"""

from __future__ import annotations

import os
import sys

PBXPROJ = r"""// !$*UTF8*$!
{
	archiveVersion = 1;
	classes = {
	};
	objectVersion = 56;
	objects = {

/* Begin PBXBuildFile section */
		AA0000000000000000000001 /* RehearsalUITests.swift in Sources */ = {isa = PBXBuildFile; fileRef = AA0000000000000000000002 /* RehearsalUITests.swift */; };
/* End PBXBuildFile section */

/* Begin PBXFileReference section */
		AA0000000000000000000002 /* RehearsalUITests.swift */ = {isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = RehearsalUITests.swift; sourceTree = "<group>"; };
		AA0000000000000000000003 /* Info.plist */ = {isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = "<group>"; };
		AA0000000000000000000004 /* RehearsalUITests.xctest */ = {isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = RehearsalUITests.xctest; sourceTree = BUILT_PRODUCTS_DIR; };
/* End PBXFileReference section */

/* Begin PBXFrameworksBuildPhase section */
		AA0000000000000000000005 /* Frameworks */ = {
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
/* End PBXFrameworksBuildPhase section */

/* Begin PBXGroup section */
		AA0000000000000000000006 = {
			isa = PBXGroup;
			children = (
				AA0000000000000000000007 /* RehearsalUITests */,
				AA0000000000000000000008 /* Products */,
			);
			sourceTree = "<group>";
		};
		AA0000000000000000000007 /* RehearsalUITests */ = {
			isa = PBXGroup;
			children = (
				AA0000000000000000000002 /* RehearsalUITests.swift */,
				AA0000000000000000000003 /* Info.plist */,
			);
			path = RehearsalUITests;
			sourceTree = "<group>";
		};
		AA0000000000000000000008 /* Products */ = {
			isa = PBXGroup;
			children = (
				AA0000000000000000000004 /* RehearsalUITests.xctest */,
			);
			name = Products;
			sourceTree = "<group>";
		};
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
		AA0000000000000000000009 /* RehearsalUITests */ = {
			isa = PBXNativeTarget;
			buildConfigurationList = AA0000000000000000000010 /* Build configuration list for PBXNativeTarget "RehearsalUITests" */;
			buildPhases = (
				AA0000000000000000000011 /* Sources */,
				AA0000000000000000000005 /* Frameworks */,
				AA0000000000000000000012 /* Resources */,
			);
			buildRules = (
			);
			dependencies = (
			);
			name = RehearsalUITests;
			productName = RehearsalUITests;
			productReference = AA0000000000000000000004 /* RehearsalUITests.xctest */;
			productType = "com.apple.product-type.bundle.ui-testing";
		};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
		AA0000000000000000000013 /* Project object */ = {
			isa = PBXProject;
			attributes = {
				BuildIndependentTargetsInParallel = 1;
				LastSwiftUpdateCheck = 1500;
				LastUpgradeCheck = 1500;
			};
			buildConfigurationList = AA0000000000000000000014 /* Build configuration list for PBXProject "RehearsalUITests" */;
			compatibilityVersion = "Xcode 14.0";
			developmentRegion = en;
			hasScannedForEncodings = 0;
			knownRegions = (
				en,
				Base,
			);
			mainGroup = AA0000000000000000000006;
			productRefGroup = AA0000000000000000000008 /* Products */;
			projectDirPath = "";
			projectRoot = "";
			targets = (
				AA0000000000000000000009 /* RehearsalUITests */,
			);
		};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
		AA0000000000000000000012 /* Resources */ = {
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
		AA0000000000000000000011 /* Sources */ = {
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
				AA0000000000000000000001 /* RehearsalUITests.swift in Sources */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
/* End PBXSourcesBuildPhase section */

/* Begin XCBuildConfiguration section */
		AA0000000000000000000015 /* Debug */ = {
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
		AA0000000000000000000016 /* Debug */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				CODE_SIGN_STYLE = Automatic;
				CURRENT_PROJECT_VERSION = 1;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = RehearsalUITests/Info.plist;
				IPHONEOS_DEPLOYMENT_TARGET = 15.0;
				MARKETING_VERSION = 1.0;
				PRODUCT_BUNDLE_IDENTIFIER = app.echospeak.rehearsalUITests;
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
		AA0000000000000000000014 /* Build configuration list for PBXProject "RehearsalUITests" */ = {
			isa = XCConfigurationList;
			buildConfigurations = (
				AA0000000000000000000015 /* Debug */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Debug;
		};
		AA0000000000000000000010 /* Build configuration list for PBXNativeTarget "RehearsalUITests" */ = {
			isa = XCConfigurationList;
			buildConfigurations = (
				AA0000000000000000000016 /* Debug */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Debug;
		};
/* End XCConfigurationList section */
	};
	rootObject = AA0000000000000000000013 /* Project object */;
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
               BlueprintIdentifier = "AA0000000000000000000009"
               BuildableName = "RehearsalUITests.xctest"
               BlueprintName = "RehearsalUITests"
               ReferencedContainer = "container:RehearsalUITests.xcodeproj">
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
               BlueprintIdentifier = "AA0000000000000000000009"
               BuildableName = "RehearsalUITests.xctest"
               BlueprintName = "RehearsalUITests"
               ReferencedContainer = "container:RehearsalUITests.xcodeproj">
            </BuildableReference>
         </TestableReference>
      </Testables>
   </TestAction>
</Scheme>
"""

def main() -> int:
    if len(sys.argv) != 2:
        print("Usage: build_uitest_proj.py <dir>", file=sys.stderr)
        return 2
    target_dir = sys.argv[1]
    proj_dir = os.path.join(target_dir, "RehearsalUITests.xcodeproj")
    scheme_dir = os.path.join(proj_dir, "xcshareddata", "xcschemes")
    os.makedirs(scheme_dir, exist_ok=True)
    with open(os.path.join(proj_dir, "project.pbxproj"), "w", encoding="utf-8", newline="\n") as fh:
        fh.write(PBXPROJ)
    with open(os.path.join(scheme_dir, "RehearsalUITests.xcscheme"), "w", encoding="utf-8", newline="\n") as fh:
        fh.write(XCSCHEME)
    print(f"Wrote {os.path.join(proj_dir, 'project.pbxproj')}")
    print(f"Wrote {os.path.join(scheme_dir, 'RehearsalUITests.xcscheme')}")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
