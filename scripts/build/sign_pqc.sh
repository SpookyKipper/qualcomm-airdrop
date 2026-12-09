#!/usr/bin/env bash
# Detached ML-DSA-65 signature for release artifacts.
#
# Android cannot verify ML-DSA inside an APK (the APK Signature Scheme only
# carries RSA/ECDSA/DSA), so the post-quantum half of the hybrid lives here:
# each artifact gets <name>.mldsa65.sig next to it, plus the public key, and
# anyone can check it without trusting this build.
set -euo pipefail

SK_B64="${PQ_MLDSA65_SECRET_KEY_BASE64:-}"
if [[ -z "$SK_B64" ]]; then
  echo "PQ_MLDSA65_SECRET_KEY_BASE64 is not set: skipping detached PQC signing" >&2
  exit 0
fi
if [[ "$#" -eq 0 ]]; then
  echo "usage: sign_pqc.sh <file> [file...]" >&2
  exit 2
fi

python3 -m pip install --quiet --disable-pip-version-check dilithium-py

export PQ_SK_B64="$SK_B64"
export PQ_MLDSA65_PUBLIC_KEY_BASE64="${PQ_MLDSA65_PUBLIC_KEY_BASE64:-}"
python3 - "$@" <<'PY'
import base64
import hashlib
import os
import pathlib
import sys

from dilithium_py.ml_dsa import ML_DSA_65

sk = base64.b64decode(os.environ["PQ_SK_B64"])
pk = ML_DSA_65.pk_from_sk(sk)

expected = os.environ.get("PQ_MLDSA65_PUBLIC_KEY_BASE64", "").strip()
derived = base64.b64encode(pk).decode()
if expected and expected != derived:
    sys.exit("derived public key does not match PQ_MLDSA65_PUBLIC_KEY_BASE64")

key_file = pathlib.Path("mldsa65-public-key.txt")
key_file.write_text(base64.b64encode(pk).decode() + "\n")

for name in sys.argv[1:]:
    path = pathlib.Path(name)
    if not path.is_file():
        sys.exit(f"missing artifact: {name}")
    data = path.read_bytes()
    sig = ML_DSA_65.sign(sk, data)
    out = path.with_name(path.name + ".mldsa65.sig")
    out.write_text(base64.b64encode(sig).decode() + "\n")
    if not ML_DSA_65.verify(pk, data, sig):
        sys.exit(f"self-verification failed for {name}")
    print(f"{name}: sha256={hashlib.sha256(data).hexdigest()} sig={out.name} ({len(sig)} B)")
PY

echo "public key: $(cat mldsa65-public-key.txt)"
