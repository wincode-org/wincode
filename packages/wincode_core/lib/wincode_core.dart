/// Shared logic of winCode: property lists, Xcode flavor settings and the pieces of the iOS bundle.
library;

export 'src/app_snapshot.dart'
    show
        buildAppBinary,
        buildKernel,
        finishAppBinary,
        genSnapshotArguments,
        wrapInFat;
export 'src/assemble_app.dart'
    show
        AppFile,
        AppPart,
        BuildManifest,
        ManifestCheck,
        ManifestFile,
        Producer,
        assembleApp,
        checkPartLeaks,
        verifyIpaAgainstManifest,
        writeBuildOutput;
export 'src/asset_inputs.dart'
    show
        AssetCatalog,
        AssetInputs,
        AssetInputsException,
        AssetPlan,
        AssetSource,
        PlannedCatalog,
        assetInputsSha256,
        assetRecipeSha256,
        assetsContract,
        canonicalInputsText,
        planAssetInputs;
export 'src/asset_resources.dart'
    show
        AssetAssembly,
        AssetManifest,
        AssetManifestFile,
        PlacedAsset,
        assembleAssetResources,
        assetPartialInfoPlist,
        iconKeyDifferences,
        mergeAssetPartialPlist,
        placeAssetResources,
        readAssetManifest,
        verifyAssetResources;
export 'src/assets_car_format.dart' show CarIdiom, CarKind;
export 'src/assets_car_reader.dart'
    show
        AssetsCar,
        CarAsset,
        CarBitmap,
        CarColour,
        CarRendition,
        UnsupportedCarException,
        readAssetsCar;
export 'src/assets_car_writer.dart'
    show
        AppIconSet,
        CatalogImage,
        CatalogOutOfScopeException,
        CatalogSet,
        ColourSet,
        ImageSet,
        writeAssetsCar;
export 'src/build_hooks.dart'
    show
        BuildHookException,
        HookCodeAsset,
        HookPackages,
        HookPin,
        buildHookFrameworks,
        findHookPackages,
        hookCompilerWrapper,
        hookIosVersion,
        hookPackagesPubspec,
        hooksRunnerProgram,
        hooksRunnerPubspec,
        runBuildHooks,
        xcrunShim;
export 'src/build_root.dart'
    show
        BuildRoot,
        BuildRootException,
        BuildRootProblem,
        buildRootLock,
        buildRootMarker,
        linuxBuildRoot,
        windowsBuildRoot;
export 'src/build_settings.dart' show BuildSettings, resolveBuildSettings;
export 'src/catalog_compiler.dart'
    show
        CatalogMistake,
        CatalogOutOfScope,
        CatalogResult,
        CompiledCatalog,
        compileCatalog;
export 'src/catalog_producer.dart'
    show catalogCompilerVersion, compileAppCatalog;
export 'src/certificate.dart'
    show
        Certificate,
        PrivateKeyException,
        PrivateKeyProblem,
        RsaPublicKey,
        readCertificate,
        readRsaPrivateKey,
        verifyRsaSha256;
export 'src/code_signature.dart'
    show codeSignatureOf, entitlementsOfSignature, readSignedEntitlements;
export 'src/doctor.dart' show DoctorFinding, checkFlutterSdkLineEndings;
export 'src/entitlements.dart' show buildEntitlements;
export 'src/file_digest.dart' show digestsOfFile, sha256OfText;
export 'src/flutter_assets.dart'
    show
        PackageRoots,
        buildFlutterAssets,
        impellercArguments,
        impellercPath,
        shaderSource;
export 'src/info_plist.dart' show SdkKeys, applyIdentity, buildInfoPlist;
export 'src/ios_flavor.dart'
    show
        FlutterBuildChoice,
        IosFlavorInputs,
        buildConfigurationNames,
        flutterBuildChoice,
        flutterGeneratedSettings,
        readIosFlavor;
export 'src/lzfse.dart' show lzfseDecode, lzfseEncodeUncompressed;
export 'src/lzfse_encode.dart' show lzfseEncode;
export 'src/macho_check.dart' show Violation, checkAgainstSdk;
export 'src/macho_diff.dart' show diffMachO;
export 'src/macho_edit.dart' show removeRpaths, setInstallName;
export 'src/macho_inspect.dart'
    show
        BuildVersion,
        Dylib,
        DylibKind,
        Import,
        LibraryUse,
        MachO,
        libraryUse,
        readMachO;
export 'src/native_assets.dart'
    show
        buildNativeAssetFramework,
        nativeAssetFrameworkInfoPlist,
        nativeAssetFrameworkName,
        nativeAssetsManifest;
export 'src/openstep.dart' show parseOpenStep;
export 'src/package_pins.dart'
    show
        PackagePin,
        PinsAction,
        PinsDecision,
        packageResolvedPath,
        readPackageResolved,
        settlePins;
export 'src/plugin_discovery.dart' show DiscoveredPlugin, discoverSwiftPlugins;
export 'src/path_leak.dart'
    show
        LeakFinding,
        LeakKind,
        LeakWord,
        PathLeakException,
        PathLeakReport,
        checkPathLeaks,
        pcLeakWords,
        readLeakWordList,
        requireNoPathLeaks;
export 'src/process.dart' show RunProcess, runProcess;
export 'src/provisioning_profile.dart'
    show ProvisioningProfile, readProvisioningProfile;
export 'src/pc_build.dart'
    show
        PcBuildInputs,
        PcBuildRequest,
        PcBuildResult,
        buildPcLane,
        checkPcBuild,
        pcSwiftVersion;
export 'src/pc_build_steps.dart'
    show
        ArtifactHashes,
        PcBuildException,
        PcBuildFolders,
        RecordedPatch,
        actoolStandIn,
        applyRecordedPatches,
        bundlesNeedingCatalogs,
        catalogCompilesOf,
        copyCommit,
        flutterArtifacts,
        isEmptyCatalog,
        pcAssetInputsSha256,
        prepareBuildRoot,
        provideEngineArtifact,
        recordedPatches,
        removePreviewBlocks,
        requireCatalogsDelivered,
        requireGitPackagesWithLf,
        unzipOnce;
export 'src/plist.dart'
    show PlistMap, parsePlist, parsePlistBytes, writePlist, writePlistBinary;
export 'src/png.dart'
    show
        PngImage,
        PngOutOfScopeException,
        RgbaImage,
        decodePng,
        downscalePng,
        encodePng;
export 'src/resource_bundle.dart'
    show
        declaredIosTarget,
        normalizeResourceBundle,
        resourceBundleIdentifier,
        resourceBundleInfo,
        swiftPackageIdentity;
export 'src/resource_bundle_inputs.dart'
    show
        ResourceBundleInput,
        SwiftPackage,
        dumpSwiftPackage,
        findResourceBundles,
        resourceBundleInputs;
export 'src/resources_phase.dart'
    show
        ResourceEntry,
        ResourceKind,
        readResourcesPhase,
        readSourcesPhase,
        requireSupportedResources;
export 'src/root_files.dart'
    show
        appFrameworkInfoBinary,
        appFrameworkInfoPlist,
        pkgInfo,
        rootResourceFiles;
export 'src/runner.dart'
    show
        SwiftPlugin,
        buildRunner,
        flutterFrameworkPackageManifest,
        generatedPluginPackageManifest,
        generatedPluginRegistrant,
        runnerPackageManifest,
        sceneDelegateBase,
        sdkVersion,
        writeRunnerPackage;
export 'src/sdk_stubs.dart' show Hidden, LibraryStub, Previous, readLibraryStub;
export 'src/signature_check.dart'
    show
        SignatureCheck,
        checkSignedIpa,
        nestedCodeOf,
        plistEquals,
        signerCertificateOf;
export 'src/store_rules.dart'
    show
        ProjectDeclarations,
        StoreFinding,
        StoreProject,
        StoreStatus,
        checkStore,
        projectDeclarations,
        verdictOf;
export 'src/swift_build.dart'
    show SwiftBuild, buildSwiftPackage, swiftBuildCommand;
export 'src/wsl.dart' show toWslPath, wslRunner;
export 'src/xcconfig.dart'
    show
        ReadProjectFile,
        XcconfigEntry,
        normalizeProjectPath,
        readXcconfig,
        readXcconfigIn;
export 'src/zip.dart' show ZipArchive, ZipLimits;
export 'src/zip_writer.dart'
    show ZipWriter, zipExecutableMode, zipFileMode, zipFolderMode;
