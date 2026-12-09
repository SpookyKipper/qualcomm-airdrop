# Signing: hybrid ECDSA P-384 (APK) + ML-DSA-65 (detached)

Android cannot verify an ML-DSA signature inside an APK. The APK Signature Scheme (v2/v3/v4)
carries RSA, ECDSA or DSA in its PKCS#7 block and defines no post-quantum slot, so an ML-DSA-signed
APK is not installable. The hybrid is therefore split in two:

| Layer | Primitive | Where it lives |
|---|---|---|
| Installable package | **ECDSA P-384** | inside the APK, verified by Android |
| Post-quantum provenance | **ML-DSA-65** (Dilithium5) | `<artifact>.mldsa65.sig`, detached, next to the file |

`minSdk 31` means v1/JAR signing is off, which is what makes an EC key usable at all — v1 cannot
sign with EC.

Both layers are optional. With no secrets the build stays exactly as before: release APK signed with
the cached debug key.

## 1. APK key — ECDSA P-384

```sh
keytool -genkeypair -v \
  -keystore release.jks -storetype PKCS12 \
  -alias airdrop -keyalg EC -groupname secp384r1 \
  -validity 10000 -storepass 'CHANGE_ME' -keypass 'CHANGE_ME' \
  -dname "CN=POCO F8 Pro AirDrop, O=qualcomm-airdrop, C=HK"

keytool -list -v -keystore release.jks -storepass 'CHANGE_ME' | grep -E "Alias|Signature algorithm|Subject"
base64 -w0 release.jks > release.jks.b64
```

`Signature algorithm` must read `SHA384withECDSA`. If `apksigner` ever rejects the key, it says so at
build time and the job fails — it will not silently fall back to debug.

## 2. Post-quantum key — ML-DSA-65

```sh
python3 -m pip install dilithium-py
python3 - <<'PY'
import base64
from dilithium_py.ml_dsa import ML_DSA_65
pk, sk = ML_DSA_65.keygen()
open("mldsa65-sk.b64","w").write(base64.b64encode(sk).decode())
open("mldsa65-pk.b64","w").write(base64.b64encode(pk).decode())
print("sk bytes", len(sk), "pk bytes", len(pk))
PY
```

Keep `mldsa65-sk.b64` offline. `mldsa65-pk.b64` is public and is published with every build.

## 3. Repository configuration

Secrets (Settings → Secrets and variables → Actions → **Secrets**):

| Name | Value |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | contents of `release.jks.b64` |
| `ANDROID_KEYSTORE_PASSWORD` | store password |
| `ANDROID_KEY_ALIAS` | `airdrop` (or your alias) |
| `ANDROID_KEY_PASSWORD` | key password |
| `PQ_MLDSA65_SECRET_KEY_BASE64` | contents of `mldsa65-sk.b64` |

Variables (**Variables** tab, not secrets — it is public):

| Name | Value |
|---|---|
| `PQ_MLDSA65_PUBLIC_KEY_BASE64` | contents of `mldsa65-pk.b64` |

The public key doubles as an integrity check: `scripts/build/sign_pqc.sh` derives the public key from
the secret and **fails the build** if it does not match the variable, so a wrong or rotated secret
cannot ship silently.

## 4. What the build produces

- `dist/poco-f8-pro-airdrop.apk` — ECDSA P-384 signed, installable
- `dist/poco-f8-pro-airdrop.apk.mldsa65.sig` — detached ML-DSA-65, base64 (3 309 B)
- `work/out/<bundle>.zip.mldsa65.sig` — same for the flashable module
- `mldsa65-public-key.txt` — in each artifact set

## 5. Verifying a download

```sh
python3 -m pip install dilithium-py
python3 - <<'PY'
import base64, sys
from dilithium_py.ml_dsa import ML_DSA_65
apk, sig, pk = sys.argv[1], sys.argv[2], sys.argv[3]
ok = ML_DSA_65.verify(
    base64.b64decode(open(pk).read()),
    open(apk, "rb").read(),
    base64.b64decode(open(sig).read()),
)
print("ML-DSA-65 signature valid:", ok)
sys.exit(0 if ok else 1)
PY
```

And the classical half, independently:

```sh
apksigner verify --print-certs poco-f8-pro-airdrop.apk
```
