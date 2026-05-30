#!/usr/bin/env python3
"""Regenerate AutoCut.xcodeproj (folder-synced). Only needed after project-structure changes."""

from __future__ import annotations

from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PROJECT_DIR = ROOT / "AutoCut.xcodeproj"
SCHEME_DIR = PROJECT_DIR / "xcshareddata" / "xcschemes"

PBX = """\
// !$*UTF8*$!
{
	archiveVersion = 1;
	classes = {
	};
	objectVersion = 77;
	objects = {

/* Begin PBXBuildFile section */
		A1EC00010000000000000040 /* AutoCutCore in Frameworks */ = {isa = PBXBuildFile; productRef = A1EC00010000000000000011 /* AutoCutCore */; };
/* End PBXBuildFile section */

/* Begin PBXFileReference section */
		A1EC00010000000000000009 /* AutoCut.app */ = {isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = AutoCut.app; sourceTree = BUILT_PRODUCTS_DIR; };
/* End PBXFileReference section */

/* Begin PBXFileSystemSynchronizedRootGroup section */
		A1EC00010000000000000030 /* AutoCutSources */ = {
			isa = PBXFileSystemSynchronizedRootGroup;
			path = AutoCut/Sources/AutoCut;
			sourceTree = SOURCE_ROOT;
		};
		A1EC00010000000000000031 /* AutoCutResources */ = {
			isa = PBXFileSystemSynchronizedRootGroup;
			path = AutoCut/Resources;
			sourceTree = SOURCE_ROOT;
		};
/* End PBXFileSystemSynchronizedRootGroup section */

/* Begin PBXFrameworksBuildPhase section */
		A1EC00010000000000000004 /* Frameworks */ = {
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
				A1EC00010000000000000040 /* AutoCutCore in Frameworks */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
/* End PBXFrameworksBuildPhase section */

/* Begin PBXGroup section */
		A1EC00010000000000000008 = {
			isa = PBXGroup;
			children = (
				A1EC00010000000000000030 /* AutoCutSources */,
				A1EC00010000000000000031 /* AutoCutResources */,
				A1EC00010000000000000007 /* Products */,
			);
			sourceTree = "<group>";
		};
		A1EC00010000000000000007 /* Products */ = {
			isa = PBXGroup;
			children = (
				A1EC00010000000000000009 /* AutoCut.app */,
			);
			name = Products;
			sourceTree = "<group>";
		};
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
		A1EC00010000000000000002 /* AutoCut */ = {
			isa = PBXNativeTarget;
			buildConfigurationList = A1EC00010000000000000013 /* Build configuration list for PBXNativeTarget "AutoCut" */;
			buildPhases = (
				A1EC00010000000000000003 /* Sources */,
				A1EC00010000000000000004 /* Frameworks */,
				A1EC00010000000000000005 /* Resources */,
			);
			buildRules = (
			);
			dependencies = (
			);
			fileSystemSynchronizedGroups = (
				A1EC00010000000000000030 /* AutoCutSources */,
				A1EC00010000000000000031 /* AutoCutResources */,
			);
			name = AutoCut;
			packageProductDependencies = (
				A1EC00010000000000000011 /* AutoCutCore */,
			);
			productName = AutoCut;
			productReference = A1EC00010000000000000009 /* AutoCut.app */;
			productType = "com.apple.product-type.application";
		};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
		A1EC00010000000000000001 /* Project object */ = {
			isa = PBXProject;
			attributes = {
				BuildIndependentTargetsInParallel = 1;
				LastSwiftUpdateCheck = 1600;
				LastUpgradeCheck = 1600;
			};
			buildConfigurationList = A1EC00010000000000000012 /* Build configuration list for PBXProject "AutoCut" */;
			compatibilityVersion = "Xcode 14.0";
			developmentRegion = "zh-Hans";
			hasScannedForEncodings = 0;
			knownRegions = (
				en,
				Base,
				"zh-Hans",
			);
			mainGroup = A1EC00010000000000000008;
			minimizedProjectReferenceProxies = 1;
			packageReferences = (
				A1EC00010000000000000010 /* XCLocalSwiftPackageReference "autoCut" */,
			);
			preferredProjectObjectVersion = 77;
			productRefGroup = A1EC00010000000000000007 /* Products */;
			projectDirPath = "";
			projectRoot = "";
			targets = (
				A1EC00010000000000000002 /* AutoCut */,
			);
		};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
		A1EC00010000000000000005 /* Resources */ = {
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
		A1EC00010000000000000003 /* Sources */ = {
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		};
/* End PBXSourcesBuildPhase section */

/* Begin XCBuildConfiguration section */
		A1EC00010000000000000014 /* Debug */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				ALWAYS_SEARCH_USER_PATHS = NO;
				CLANG_ENABLE_MODULES = YES;
				COPY_PHASE_STRIP = NO;
				DEBUG_INFORMATION_FORMAT = dwarf;
				GCC_DYNAMIC_NO_PIC = NO;
				GCC_OPTIMIZATION_LEVEL = 0;
				MACOSX_DEPLOYMENT_TARGET = 14.0;
				ONLY_ACTIVE_ARCH = YES;
				SDKROOT = macosx;
				SWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG;
				SWIFT_OPTIMIZATION_LEVEL = "-Onone";
			};
			name = Debug;
		};
		A1EC00010000000000000015 /* Release */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				ALWAYS_SEARCH_USER_PATHS = NO;
				CLANG_ENABLE_MODULES = YES;
				COPY_PHASE_STRIP = NO;
				DEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";
				MACOSX_DEPLOYMENT_TARGET = 14.0;
				SDKROOT = macosx;
				SWIFT_COMPILATION_MODE = wholemodule;
			};
			name = Release;
		};
		A1EC00010000000000000016 /* Debug */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				CODE_SIGN_STYLE = Automatic;
				COMBINE_HIDPI_IMAGES = YES;
				CURRENT_PROJECT_VERSION = 1;
				ENABLE_HARDENED_RUNTIME = YES;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = AutoCut/Info.plist;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/../Frameworks",
				);
				MACOSX_DEPLOYMENT_TARGET = 14.0;
				MARKETING_VERSION = 1.0.0;
				PRODUCT_BUNDLE_IDENTIFIER = com.autocut.app;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SWIFT_EMIT_LOC_STRINGS = YES;
				SWIFT_VERSION = 5.9;
			};
			name = Debug;
		};
		A1EC00010000000000000017 /* Release */ = {
			isa = XCBuildConfiguration;
			buildSettings = {
				CODE_SIGN_STYLE = Automatic;
				COMBINE_HIDPI_IMAGES = YES;
				CURRENT_PROJECT_VERSION = 1;
				ENABLE_HARDENED_RUNTIME = YES;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = AutoCut/Info.plist;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/../Frameworks",
				);
				MACOSX_DEPLOYMENT_TARGET = 14.0;
				MARKETING_VERSION = 1.0.0;
				PRODUCT_BUNDLE_IDENTIFIER = com.autocut.app;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SWIFT_EMIT_LOC_STRINGS = YES;
				SWIFT_VERSION = 5.9;
			};
			name = Release;
		};
/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
		A1EC00010000000000000012 /* Build configuration list for PBXProject "AutoCut" */ = {
			isa = XCConfigurationList;
			buildConfigurations = (
				A1EC00010000000000000014 /* Debug */,
				A1EC00010000000000000015 /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		};
		A1EC00010000000000000013 /* Build configuration list for PBXNativeTarget "AutoCut" */ = {
			isa = XCConfigurationList;
			buildConfigurations = (
				A1EC00010000000000000016 /* Debug */,
				A1EC00010000000000000017 /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		};
/* End XCConfigurationList section */

/* Begin XCLocalSwiftPackageReference section */
		A1EC00010000000000000010 /* XCLocalSwiftPackageReference "autoCut" */ = {
			isa = XCLocalSwiftPackageReference;
			relativePath = .;
		};
/* End XCLocalSwiftPackageReference section */

/* Begin XCSwiftPackageProductDependency section */
		A1EC00010000000000000011 /* AutoCutCore */ = {
			isa = XCSwiftPackageProductDependency;
			package = A1EC00010000000000000010 /* XCLocalSwiftPackageReference "autoCut" */;
			productName = AutoCutCore;
		};
/* End XCSwiftPackageProductDependency section */
	};
	rootObject = A1EC00010000000000000001 /* Project object */;
}
"""

SCHEME = """\
<?xml version="1.0" encoding="UTF-8"?>
<Scheme
   LastUpgradeVersion = "1600"
   version = "1.7">
   <BuildAction
      parallelizeBuildables = "YES"
      buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "YES"
            buildForProfiling = "YES"
            buildForArchiving = "YES"
            buildForAnalyzing = "YES">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "A1EC00010000000000000002"
               BuildableName = "AutoCut.app"
               BlueprintName = "AutoCut"
               ReferencedContainer = "container:AutoCut.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <LaunchAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      launchStyle = "0"
      useCustomWorkingDirectory = "NO"
      ignoresPersistentStateOnLaunch = "NO"
      debugDocumentVersioning = "YES"
      debugServiceExtension = "internal"
      allowLocationSimulation = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "A1EC00010000000000000002"
            BuildableName = "AutoCut.app"
            BlueprintName = "AutoCut"
            ReferencedContainer = "container:AutoCut.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction
      buildConfiguration = "Release"
      shouldUseLaunchSchemeArgsEnv = "YES"
      savedToolIdentifier = ""
      useCustomWorkingDirectory = "NO"
      debugDocumentVersioning = "YES"
      debugServiceExtension = "internal"
      launchStyle = "0">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "A1EC00010000000000000002"
            BuildableName = "AutoCut.app"
            BlueprintName = "AutoCut"
            ReferencedContainer = "container:AutoCut.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction
      buildConfiguration = "Debug">
   </AnalyzeAction>
   <ArchiveAction
      buildConfiguration = "Release"
      revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
"""


def main() -> None:
    import shutil

    if PROJECT_DIR.exists():
        shutil.rmtree(PROJECT_DIR)
    SCHEME_DIR.mkdir(parents=True, exist_ok=True)
    (PROJECT_DIR / "project.pbxproj").write_text(PBX)
    (SCHEME_DIR / "AutoCut.xcscheme").write_text(SCHEME)
    print(f"Generated {PROJECT_DIR}")


if __name__ == "__main__":
    main()
