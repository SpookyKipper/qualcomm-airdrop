# Signing: APK Signature Scheme v3.2 (ECDSA P-384 + ML-DSA-65 hybrid)

Android 17 / build-tools 37 added **APK Signature Scheme v3.2**, the first signature
scheme that carries a post-quantum key. One APK, one signing block: a classical
signer and an ML-DSA signer side by side. Current devices verify the classical
half; a device that understands v3.2 verifies both, so the APK cannot be forged
by a future quantum computer that can break ECDSA alone.

| Scheme | Block id | Who uses it |
|---|---|---|
| v3.0 | `0xf05368c0` | Android 9 … 12 (API 28–32) |
| v3.1 | `0x1b93ad61` | Android 13+ when the key was rotated |
| **v3.2** | **`0x70e1c89f`** | the first v3.2-capable platform (API 37 / Android 17) |

The build emits **v3.0 and v3.2 together**: everything from Android 9 up still
installs through the v3.0 block, and Android 17 additionally checks the hybrid
block. No v3.1 block is produced, because no key rotation is recorded for the
classical signer itself.

`minSdk 31` keeps v1 (JAR) signing off. That matters: v1 cannot sign with an EC
key at all.

## 1. Requirements

* **build-tools 37.0.0** or newer — the first release whose `apksigner` knows
  `--hybrid-signer-role` and `--hybrid-min-sdk-version`.
* **JDK 24 or newer** (25 recommended) for both `keytool` and `apksigner`. An
  ML-DSA key cannot even be *read* on JDK 21 — `apksigner verify` fails with
  `ML-DSA KeyFactory not available`. Gradle/AGP stay on JDK 17; CI installs 25
  only for the signing steps.
* Gradle/AGP cannot produce a v3.2 block at all. The release APK is therefore
  built as usual and **re-signed** with `apksigner`, which strips whatever
  Gradle wrote.

## 2. The keystore: three entries, one file

`scripts/build/sign_apk_hybrid.sh` signs from a **single PKCS#12 keystore**. Two
entries are required, the third is optional:

| Alias (default name) | Key | Role |
|---|---|---|
| `hybrid-classical` | EC `secp384r1` (or RSA-4096) | the classical signer; also the ordinary v3.0 signer |
| `hybrid-pqc` | `ML-DSA-65` | the post-quantum signer |
| `rotation-root` | EC `secp384r1` | *optional* throwaway ancestor shared by both rotation lineages |

If `rotation-root` is absent the script **mints one into a scratch keystore** in
`$TMPDIR` for the run and leaves your file untouched, so a two-entry keystore is a
perfectly valid configuration — see [§3](#3-why-a-third-alias-rotation-lineages).
Adding it by hand only makes the lineages byte-stable across builds, which is a
nicety, not a requirement.

```sh
P='CHANGE_ME'   # PKCS12 keeps the key password equal to the store password

keytool -genkeypair -v -keystore release.p12 -storetype PKCS12 -storepass "$P" \
  -alias hybrid-classical -keyalg EC -groupname secp384r1 -validity 10000 \
  -dname "CN=POCO F8 Pro AirDrop, O=qualcomm-airdrop, C=HK"

keytool -genkeypair -v -keystore release.p12 -storetype PKCS12 -storepass "$P" \
  -alias hybrid-pqc -keyalg ML-DSA -groupname ML-DSA-65 -validity 10000 \
  -dname "CN=POCO F8 Pro AirDrop PQC, O=qualcomm-airdrop, C=HK"

# Never signs an APK; it only makes the two rotation lineages agree.
keytool -genkeypair -v -keystore release.p12 -storetype PKCS12 -storepass "$P" \
  -alias rotation-root -keyalg EC -groupname secp384r1 -validity 10000 \
  -dname "CN=POCO F8 Pro AirDrop rotation root, O=qualcomm-airdrop, C=HK"

keytool -list -v -keystore release.p12 -storepass "$P" | grep -E 'Alias|Signature algorithm|Subject Public Key'
base64 -w0 release.p12 > release.p12.b64
```

`Signature algorithm` must read `SHA384withECDSA` for `hybrid-classical` and
`ML-DSA-65` for `hybrid-pqc`.

`ML-DSA-87` works the same way and is the safer choice if you can afford the
larger signature. `ML-DSA-44` does sign and verify with build-tools 37, but it is
the lowest security level and buys nothing here.

### Format: PKCS12, not JKS

Both work — a JKS with the same three aliases signs an identical v3.2 APK, which
was verified end to end. PKCS12 is still the right choice:

| | PKCS12 (`.p12`) | JKS (`.jks`) |
|---|---|---|
| ML-DSA-65 key | yes | yes |
| Per-key password | no — `keytool` warns `Different store and key passwords not supported for PKCS12 KeyStores. Ignoring user-specified -keypass value.` | yes, which is a trap: one password is fed to every signer, so a mixed JKS fails with `Wrong password?` / `Failed to load signer` |
| Private-key protection | AES-256 + PBKDF2 (modern JDK) | legacy SHA-1 based `KeyProtector` |
| Other tooling | `openssl pkcs12`, Android Studio, every secret store | none |
| `keytool` output | quiet | prints a *"proprietary format, migrate to PKCS12"* warning on every command |

One password for the whole file is exactly what this pipeline assumes, so PKCS12
and the script agree by construction.

If you already built a JKS:

```sh
keytool -importkeystore \
  -srckeystore release.jks -srcstoretype JKS -srcstorepass "$P" \
  -destkeystore release.p12 -deststoretype PKCS12 -deststorepass "$P"
```

A JKS *is* usable as-is provided every entry shares one key password; supply it as
the optional `ANDROID_KEY_PASSWORD` secret (`scripts/build/sign_apk_hybrid.sh`
otherwise reuses the store password, which is the PKCS12 behaviour). The file
extension means nothing to `apksigner` or to the script — only to `keytool`, which
needs `-storetype JKS` when reading one.

## 3. Why a third alias (rotation lineages)

`apksigner` refuses to write a v3.2 block unless **both** hybrid signers carry
`--signer-lineage`, and it then rejects the pair unless the two lineages share
their whole history except the last certificate
(`SigningCertificateLineage.containsSameHistory` compares every entry but the
leaf). Since the two leaves are necessarily different keys, the only structure
that satisfies this is a shared ancestor:

```
rotation-root ──► hybrid-classical     (lineage for the classical signer)
rotation-root ──► hybrid-pqc           (lineage for the PQC signer)
```

Both histories are `[rotation-root]` plus a different leaf, so they match, and
each chain is a genuine signed rotation. The root key never signs an APK; losing
it does not affect installs, only the ability to regenerate the lineages.

`scripts/build/sign_apk_hybrid.sh` derives both lineages from the keystore on
every run with `apksigner rotate`, so they never have to be stored or backed up.
Two lineages rooted at *different* ancestors fail with:

```
IllegalStateException: The signers in the hybrid signer config do not have the same signing history
```

### The ancestor cannot be one of the two signing keys

Reusing `hybrid-pqc` as the parent of both chains does **not** work, and this is
worth knowing before trying to shrink the keystore:

* a leaf used as its own parent produces a lineage containing the same
  certificate twice, and apksigner refuses it outright —
  `Encountered duplicate entries in SigningCertificateLineage at certificate #2.
  All signing certificates should be unique`;
* so a genuinely separate key is mandatory, and the minimum keystore really is
  two signing keys plus an ancestor.

Because the ancestor is throwaway, the script mints one when the keystore does not
have `$ANDROID_ROOT_ALIAS`: a fresh EC P-384 keypair in `$TMPDIR/rotation-root.p12`,
deleted with the rest of the scratch directory. That is safe — an APK's signing
identity is the *leaf* certificate, which does not change between runs, and a
lineage is only consulted when the leaf itself changes (i.e. on a real key
rotation). The operator keystore is opened read-only; the script never adds
entries to it.

A stable ancestor is still nice to have, so if you can add the third alias, do.
It also makes `apksigner verify --print-certs` output reproducible.

### Inert here: this is not a key rotation

The lineage mechanism exists for one job — migrating *already installed* apps
when a signing key is replaced. The new APK carries a chain from the old
certificate to the new one; the platform accepts the update because the old
signer appears in that chain. That is `apksigner rotate`, whose `--old-signer`
must be the existing leaf "so that the existing signing certificate history may
be extended".

None of that is happening in this repository. `44e7d213…` is the app's only
signing identity and it has never changed, so Android never walks the chain: with
an unchanged leaf certificate it takes the same-certificate path and the lineage
is inert bytes. The ancestor is present only because v3.2 insists the two hybrid
*chains* share their history except the leaf, and EC ≠ ML-DSA means no single key
can play both parts.

If you ever rotate the classical key for real, the chain becomes load-bearing and
the flow is:

```sh
apksigner rotate --in previous-lineage.bin \
  --old-signer --ks release.p12 --ks-key-alias <old> \
  --new-signer --ks release.p12 --ks-key-alias <new> \
  --out next-lineage.bin
```

`--in` also accepts a previously signed APK — except a v3.2 hybrid one, which it
cannot read (see §6), so keep the lineage file or regenerate it from the old key
plus the ancestor.

## 4. Repository configuration

**Secrets** (Settings → Secrets and variables → Actions → *Secrets*):

| Name | Value |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | contents of `release.p12.b64` |
| `ANDROID_KEYSTORE_PASSWORD` | the PKCS#12 store password (also the key password) |
| `ANDROID_CLASSICAL_ALIAS` | `hybrid-classical` |
| `ANDROID_PQC_ALIAS` | `hybrid-pqc` |
| `ANDROID_ROOT_ALIAS` | `rotation-root` (optional; this is the default). If no such entry exists one is minted for the run |
| `ANDROID_KEY_PASSWORD` | only for a JKS whose key password differs from the store password |

Nothing else is required. With `ANDROID_KEYSTORE_BASE64` unset the job still
builds, and the release APK simply keeps the CI debug signature.

Because a real key replaces the per-run debug key, CI builds finally have a
**stable signer**: a new APK installs over the previous one instead of failing
with `INSTALL_FAILED_UPDATE_INCOMPATIBLE`, so app settings and transfer history
survive upgrades.

## 5. What the build produces

* `dist/poco-f8-pro-airdrop.apk` — v3.0 + v3.2 hybrid signed; the copy that
  `scripts/build/package_annibale_bundle.sh` embeds in the module zip
* `dist/razrairdrop-release.apk` — byte-identical copy for humans
* `dist/razrairdrop-debug.apk` — untouched `assembleDebug` output
* `dist/SHA256SUMS.txt`

The flashable module zip is a plain zip and carries no APK signature scheme;
`package_annibale_bundle.sh` publishes `SHA256SUMS` for it instead.

## 6. Verifying a download

```sh
"$ANDROID_HOME/build-tools/37.0.0/apksigner" verify -v --print-certs \
  poco-f8-pro-airdrop.apk
```

Expected, with JDK 24+ on `PATH`:

```
Verifies
Verified using v1 scheme (JAR signing): false
Verified using v2 scheme (APK Signature Scheme v2): false
Verified using v3 scheme (APK Signature Scheme v3): true
Verified using v3.1 scheme (APK Signature Scheme v3.1): false
Verified using v3.2 scheme (APK Signature Scheme v3.2): true
Number of signers: 1
V3.2 Hybrid Classical Signer: … certificate DN: CN=POCO F8 Pro AirDrop, …
V3.2 Hybrid PQC Signer: … certificate DN: CN=POCO F8 Pro AirDrop PQC, …
```

`Number of signers: 1` is correct: the v3.0 block has one signer and the v3.2
block is one signature *block* containing the hybrid pair.

### "My apksigner shows no v3.2 line at all"

`apksigner` only reports the schemes it understands. Anything older than
build-tools 37 prints the v3.0 block, formats the signer as `Signer #1 …`, and
warns about the one attribute it cannot name:

```
Verified using v3 scheme (APK Signature Scheme v3): true
Verified using v3.1 scheme (APK Signature Scheme v3.1): false
Number of signers: 1
Signer #1 certificate DN: O=Spooky Services, CN=AirDrop - annibale
Signer #1 key algorithm: EC
WARNING: APK Signature Scheme v3 signer #1: Unknown additional attribute: ID 0xbf940529
```

That output is **not** a PQC-less APK. `0xbf940529` is
`SIGNER_TARGETS_DEV_RELEASE`, an attribute that shipped together with v3.2
support (it is how `--hybrid-min-sdk-version 37` is encoded, since API 37 is
still reported as 36 by pre-final platforms), and block id `0x70e1c89f` — the
v3.2 block — is simply skipped because the tool does not know it. Skipping is
exactly the behaviour every pre-37 device has too, and it is why the v3.0 block
is emitted underneath.

Verify with `build-tools/37.0.0/apksigner` (the CI step does, and fails the
job if v3.2 is missing), or read the bytes yourself with
`scripts/verify/apk_signing_report.py`, which needs nothing but `python3`:

```sh
python3 scripts/verify/apk_signing_report.py poco-f8-pro-airdrop.apk
```

```
poco-f8-pro-airdrop.apk  (23456789 B)
  block 0x7109871a     845 B  v2
  block 0x70e1c89f   19153 B  v3.2 (hybrid)
  block 0xf05368c0     857 B  v3.0
  block 0x42726577    3640 B  verity padding
  v3.2 signer #1 proof-of-rotation:
    ancestor     3076a904…3b88  <dname of your rotation-root>
    leaf         44e7d213…7beb  O=Spooky Services, CN=AirDrop - annibale
  v3.2 signer #2 proof-of-rotation:
    ancestor     3076a904…3b88  <dname of your rotation-root>
    leaf         40d0bf4c…b741  O=Spooky Services, CN=AirDrop - annibale
  v3.0 carries attribute 0xbf940529 (signer-targets-dev-release)
```

The ancestor's DN is whatever you generated it with — `CN=Rotation root`,
`CN=AirDrop Rotation Root`, anything. Nothing compares it: apksigner only checks
that the two chains carry the *same* certificates and that no certificate
repeats within a chain, so the DN is cosmetic. The SHA-256 is the identity. In
the example above both leaves happen to share a DN, which is legal and why the
digest — not the DN — is the thing to compare.

### Where is the rotation root?

Not a signer, so `apksigner verify --print-certs` never mentions it. The
ancestor is embedded inside each hybrid signer's **proof-of-rotation chain**
(attribute `0x3ba06f8c`): both chains carry the identical ancestor certificate
and differ only in the leaf, which is exactly the `containsSameHistory`
condition v3.2 demands. That is what the report above prints, and the ancestor's
SHA-256 is the same value `keytool -list -alias rotation-root` shows, so the two
can be compared directly.

`apksigner lineage --in <apk> --print-certs` is *not* usable here: it reads the
lineage from the v3.0 block only, so a v3.2 hybrid APK answers
`The provided APK does not contain a valid lineage` even though both signers
carry one.

The measured layout of a `--hybrid-min-sdk-version 37` APK:

```
id 0x7109871a     845 B  v2
id 0x70e1c89f  19085 B  v3.2   two signers, each with PROOF_OF_ROTATION, minSdk 36 (dev)
id 0xf05368c0     857 B  v3.0   one signer, minSdk from the manifest … MAX
id 0x42726577    3709 B  verity padding
```

One encoding detail the report relies on: in the v3.2 block the lineage is
stored with its length field immediately **before** the attribute id, not after
it, and without that length each chain bleeds into the neighbouring signer's
certificates (which appear earlier in the block than that signer's attributes).

## 7. Known wrinkles

* **Dev-release encoding.** `--hybrid-min-sdk-version 37` is normalised to
  `minSdkVersion=36 (dev release=true)`. That is the documented AOSP convention
  while API 37 is still reported as 36 by pre-final platform builds: the signer
  attribute `SIGNER_TARGETS_DEV_RELEASE_ATTR_ID` marks it. Passing anything
  below 37 is rejected outright:
  `The provided minSdkVersion, 36, is less than the first SDK version with v3.2 support, 37`.
* **Devices below 37 never look at the hybrid block** — they verify v3.0, so the
  extra ML-DSA signature costs them nothing but APK size.
* **The lineage is rewritten on every run** because EC signatures are randomised,
  so the APK is not byte-reproducible. The *signing certificates* are stable,
  which is what matters for upgrades.

## 8. Troubleshooting

| `apksigner` says | What it means |
|---|---|
| `entry "rotation-root" does not contain a key` | the alias exists but holds a certificate, not a private key — or the keystore behind the secret is not the one you think. The script now notices this and mints a scratch ancestor instead of failing. |
| `No key with alias` / `does not contain a key` for a signing alias | `ANDROID_CLASSICAL_ALIAS` / `ANDROID_PQC_ALIAS` do not match the aliases in the uploaded keystore. They are secrets, case-sensitive, and have to be updated whenever the keystore is replaced. |
| `keystore password was incorrect` | `ANDROID_KEYSTORE_PASSWORD` is wrong, or `ANDROID_KEYSTORE_BASE64` is a truncated export. The script now fails on this before touching any signer. |
| `The signers in the hybrid signer config do not have the same signing history` | the two lineages were not rooted at the same ancestor — only possible if you hand-craft them; the script derives both itself. |
| `All signing certificates should be unique` | an ancestor was reused as a leaf. Pick a third, distinct key. |
| `Failed to determine APK's minimum supported platform version` | the input APK is not a valid APK (empty or corrupt `AndroidManifest.xml`) — an upstream build problem, not a signing one. |

The script prints the resolved keystore path and all three alias names up front, and
dumps `keytool -list` whenever a signer fails to load, so a failing run names the
aliases it actually found:

```
sign_apk_hybrid: keystore='/home/runner/work/_temp/release.p12' classical='classical-8' pqc='pq-9' ancestor='rotation-root'
sign_apk_hybrid: entries in '/home/runner/work/_temp/release.p12':
  Your keystore contains 3 entries
  classical-8, Dec 9, 2026, PrivateKeyEntry,
  pq-9, Dec 9, 2026, PrivateKeyEntry,
  rotation-root, Dec 9, 2026, PrivateKeyEntry,
```

GitHub redacts every literal secret value in a log, so an alias that *is* the
secret prints as `***`; an entry whose name differs from the secrets - the usual
signature of a stale `ANDROID_KEYSTORE_BASE64` - prints in full, and the entry
count and type column (`PrivateKeyEntry` vs `trustedCertEntry`) are never
redacted. That is the combination worth reading when a run fails.
