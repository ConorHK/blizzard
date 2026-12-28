{ inputs, lib, ... }:
{
  perSystem =
    { pkgs, system, ... }:
    lib.optionalAttrs (system == "x86_64-linux") {
      packages.revolut-share =
        let
          buildToolsVersion = "37.0.0";
          platform = "37.0";
          minSdk = "26";

          # Kept out of the global allowlist, whose names would match far more than the SDK.
          androidPkgs = import inputs.nixpkgs {
            inherit system;
            config = {
              android_sdk.accept_license = true;
              allowUnfreePredicate =
                pkg:
                builtins.elem (lib.removePrefix "android-sdk-" (lib.getName pkg)) [
                  "build-tools"
                  "cmake"
                  "cmdline-tools"
                  "platforms"
                  "platform-tools"
                  "tools"
                ];
            };
          };
          sdk = "${
            (androidPkgs.androidenv.composeAndroidPackages {
              platformVersions = [ platform ];
              buildToolsVersions = [ buildToolsVersion ];
              includeNDK = false;
              includeEmulator = false;
              includeSystemImages = false;
            }).androidsdk
          }/libexec/android-sdk";
          buildTools = "${sdk}/build-tools/${buildToolsVersion}";
          androidJar = "${sdk}/platforms/android-${platform}/android.jar";

          apk = pkgs.stdenvNoCC.mkDerivation {
            pname = "revolut-share-apk";
            version = "0.2.0";
            src = lib.fileset.toSource {
              root = ./revolut-share;
              fileset = lib.fileset.difference ./revolut-share ./revolut-share/revolut-share-install.sh;
            };
            nativeBuildInputs = [
              pkgs.jdk21_headless
              pkgs.zip
            ];
            buildPhase = ''
              runHook preBuild
              ${buildTools}/aapt2 link -o base.apk --manifest AndroidManifest.xml \
                -I ${androidJar} --min-sdk-version ${minSdk} --target-sdk-version 34 \
                --version-code 2 --version-name $version
              javac --release 17 -classpath ${androidJar} -d classes $(find src -name '*.java')
              ${buildTools}/d8 --release --min-api ${minSdk} --lib ${androidJar} \
                --output . $(find classes -name '*.class')
              zip -j base.apk classes.dex
              runHook postBuild
            '';
            installPhase = ''
              runHook preInstall
              mkdir -p $out
              ${buildTools}/zipalign -p -f 4 base.apk $out/revolut-share-unsigned.apk
              runHook postInstall
            '';
          };
        in
        # Signing with the local debug key keeps reinstalls working without a key in git.
        pkgs.writeShellApplication {
          name = "revolut-share-install";
          runtimeInputs = [
            pkgs.android-tools
            pkgs.jdk21_headless
          ];
          runtimeEnv = {
            APKSIGNER = "${buildTools}/apksigner";
            UNSIGNED_APK = "${apk}/revolut-share-unsigned.apk";
          };
          text = builtins.readFile ./revolut-share/revolut-share-install.sh;
          passthru = { inherit apk; };
        };
    };
}
