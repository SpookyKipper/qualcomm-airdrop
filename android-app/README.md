# Companion app (`com.spookysrv.annibale_airdrop`)

Shared by both device ports. Nothing here is device-specific: the app resolves the module
directory at runtime and reads the driver parameters for whichever chip is present.

## Signing

`.github/workflows/android-app.yml` builds `assembleDebug` and `assembleRelease`. The **debug**
APK is shipped as built; the **release** APK is re-signed afterwards with
**APK Signature Scheme v3.2** — ECDSA P-384 for the classical half plus ML-DSA-65 for the
post-quantum half, in one signature block, with a v3.0 block underneath so devices older than
the first v3.2-capable platform still install it.

Gradle cannot do this. AGP only emits v1 / v2 / v3.0, so
`scripts/build/sign_apk_hybrid.sh` strips whatever Gradle signed and signs again with
`apksigner` from build-tools 37. The signing step needs JDK 24+ (for ML-DSA); Gradle itself
stays on JDK 17. Full recipe, keystore layout and verification commands live in
[`docs/SIGNING.md`](../docs/SIGNING.md).

## Version

Both fields are **derived from `poco-f8-pro-airdrop/module.prop`** at configuration time:
`version=` becomes `versionName` and `versionCode=` becomes `versionCode`, so the app installed
from a module reports the same package version the KernelSU/SukiSU module list shows. There is
no version to edit here, and a build fails with an explicit message if that file is missing or
its `versionCode` is not an integer.

The consequence worth knowing: an app-only change still needs a `module.prop` bump to change the
app version, and the `dada` bundle ships the same APK, so its copy will also report the
`annibale` module version. Both are fine while `annibale` is the shipping target.

Without `ANDROID_KEYSTORE_BASE64` the job still succeeds and the release APK keeps the CI debug
signature, which means it **will not install over a previous build**
(`INSTALL_FAILED_UPDATE_INCOMPATIBLE`) and the module's `customize.sh` has to uninstall first,
dropping settings and transfer history. Configure the keystore secrets and that stops happening,
because the classical certificate is then stable across runs.

The debug key itself lives at `~/.android/debug.keystore`, cached under
`android-debug-keystore-v2-<repo>`. Caching the `~/.android` **directory** and creating the key up
front fixed the saving half of the old bug (the first cache pointed at a file AGP only creates
*during* the build, so nothing was ever saved); AGP still mints a fresh key for the debug variant
regardless of that file, which is another reason not to rely on it.

## Local build

```sh
cd android-app && ./gradlew assembleRelease

# then sign it the release way
ANDROID_KEYSTORE_PASSWORD=... \
ANDROID_CLASSICAL_ALIAS=hybrid-classical \
ANDROID_PQC_ALIAS=hybrid-pqc \
  ../scripts/build/sign_apk_hybrid.sh \
    app/build/outputs/apk/release/app-release.apk /tmp/signed.apk
```

`scripts/build/package_annibale_bundle.sh` picks up
`app/build/outputs/apk/release/app-release.apk` (or the CI artifact named
`poco-f8-pro-airdrop.apk`) and embeds it in the module zip.
