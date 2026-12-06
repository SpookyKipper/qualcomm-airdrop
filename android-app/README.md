# Companion app (`com.th0rgal.razrairdrop`)

Shared by both device ports. Nothing here is device-specific: the app resolves the module
directory at runtime and reads the driver parameters for whichever chip is present.

## Signing

`.github/workflows/android-app.yml` builds `assembleDebug` and `assembleRelease`, and the release
APK is signed with **AGP's `debug` signing config** — not a private release key, because this is
sideloaded and never touches Play.

That means the debug keystore has to survive between runs. If a build signs with a fresh key,
installing it over the previous APK fails with `INSTALL_FAILED_UPDATE_INCOMPATIBLE`, and the
module's `customize.sh` has to uninstall the app first, which drops settings and transfer history.

The key lives at `~/.android/debug.keystore` and is cached under
`android-debug-keystore-v2-<repo>`. The cache previously did nothing: it pointed at the single
file, which AGP only creates *during* the build, so the post-job save reported
`Path specified in the action for caching does not exist, hence no cache is being saved` and every
run generated a new key. CI now caches the `~/.android` directory and creates the key up front.

The job summary prints the signing certificate. **If that fingerprint changes between runs, an
in-place upgrade will fail** — compare it before shipping two builds in a row.

## Local build

```sh
cd android-app && ./gradlew assembleRelease
```

`scripts/build/package_annibale_bundle.sh` picks up
`app/build/outputs/apk/release/app-release.apk` (or the CI artifact named
`poco-f8-pro-airdrop.apk`) and embeds it in the module zip.
