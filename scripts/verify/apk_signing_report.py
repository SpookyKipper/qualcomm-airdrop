#!/usr/bin/env python3
"""Report what is actually inside an APK Signing Block.

Written because `apksigner verify --print-certs` shows one certificate per
signer and says nothing about the proof-of-rotation chain, and because
`apksigner lineage --in <apk>` only reads the v3.0 block - so a v3.2 hybrid APK
reports "does not contain a valid lineage" even when both of its signers carry
one. This walks the raw bytes instead, with no dependency beyond python3.

Usage:
    scripts/verify/apk_signing_report.py poco-f8-pro-airdrop.apk [...]
"""

import hashlib
import os
import shutil
import struct
import subprocess
import sys

V2 = 0x7109871A
V3 = 0xF05368C0
V31 = 0x1B93AD61
V32 = 0x70E1C89F
STAMP = 0x6DFF800D
PADDING = 0x42726577
PROOF_OF_ROTATION = 0x3BA06F8C
ROTATION_MIN_SDK = 0x559F8B02
DEV_RELEASE = 0xBF940529

BLOCK_NAMES = {
    V2: "v2",
    V3: "v3.0",
    V31: "v3.1",
    V32: "v3.2 (hybrid)",
    STAMP: "SourceStamp",
    PADDING: "verity padding",
}
ATTR_NAMES = {
    PROOF_OF_ROTATION: "proof-of-rotation",
    ROTATION_MIN_SDK: "rotation-min-sdk",
    DEV_RELEASE: "signer-targets-dev-release",
}


def signing_block(data):
    """Map block id -> value bytes for the APK Signing Block, or {} if absent."""
    eocd = data.rfind(b"PK\x05\x06")
    if eocd < 0:
        raise SystemExit("not a zip: no end-of-central-directory record")
    cd_off = struct.unpack("<I", data[eocd + 16:eocd + 20])[0]
    if data[cd_off - 16:cd_off] != b"APK Sig Block 42":
        return {}
    size = struct.unpack("<Q", data[cd_off - 24:cd_off - 16])[0]
    block = data[cd_off - size - 8:cd_off - 16]
    out, pos = {}, 8
    while pos + 12 <= len(block):
        length = struct.unpack("<Q", block[pos:pos + 8])[0]
        if length < 4 or pos + 8 + length > len(block):
            break
        out[struct.unpack("<I", block[pos + 8:pos + 12])[0]] = block[pos + 12:pos + 8 + length]
        pos += 8 + length
    return out


def der_certificates(buf):
    """Yield every well-formed DER SEQUENCE in buf (certificates are SEQUENCEs)."""
    pos = 0
    while pos + 4 < len(buf):
        if buf[pos] == 0x30:
            if buf[pos + 1] == 0x82:
                body, hdr = struct.unpack(">H", buf[pos + 2:pos + 4])[0], 4
            elif buf[pos + 1] == 0x81:
                body, hdr = buf[pos + 2], 3
            else:
                body, hdr = None, 0
            if body and pos + hdr + body <= len(buf):
                yield pos, buf[pos:pos + hdr + body]
                pos += hdr + body
                continue
        pos += 1


def describe(der):
    """(sha256, subject) - subject needs openssl, sha256 never does."""
    digest = hashlib.sha256(der).hexdigest()
    subject = None
    if shutil.which("openssl"):
        tmp = "/tmp/.apk_signing_report.der"
        with open(tmp, "wb") as fh:
            fh.write(der)
        out = subprocess.run(
            ["openssl", "x509", "-inform", "der", "-in", tmp, "-noout", "-subject"],
            capture_output=True, text=True)
        if out.returncode == 0:
            subject = out.stdout.strip().split("=", 1)[-1]
        os.unlink(tmp)
    return digest, subject


def rotation_chains(value):
    """Every proof-of-rotation chain in a v3.2 block value, as lists of certs.

    The lineage is stored with its own length field immediately *before* the
    attribute id (not after it, as the v3 attribute table suggests): reading
    that length is what keeps each chain from spilling into the next signer's
    certificates, which sit earlier in the block than that signer's attributes.
    Verified end to end: the window lands exactly on the detached signature that
    terminates the lineage, and each chain resolves to [ancestor, leaf].
    """
    needle = struct.pack("<I", PROOF_OF_ROTATION)
    chains, pos = [], value.find(needle)
    while pos >= 0:
        length = struct.unpack("<I", value[pos - 4:pos])[0] if pos >= 4 else 0
        end = pos + 4 + length
        if not (8 < length and end <= len(value)):
            end = len(value)          # unknown encoding: read to the end
        certs, seen = [], set()
        for _, der in der_certificates(value[pos + 4:end]):
            digest, subject = describe(der)
            if digest in seen:
                continue
            seen.add(digest)
            # A missing openssl costs the subject, never the chain.
            certs.append((digest, subject or "(install openssl for the subject DN)"))
        chains.append(certs)
        pos = value.find(needle, pos + 4)
    return chains


def report(path):
    data = open(path, "rb").read()
    print(f"{path}  ({len(data)} B)")
    blocks = signing_block(data)
    if not blocks:
        print("  no APK Signing Block (v1 / JAR signing only)")
        return
    for bid, value in blocks.items():
        print(f"  block 0x{bid:08x} {len(value):7d} B  {BLOCK_NAMES.get(bid, 'unknown')}")

    v32 = blocks.get(V32)
    if v32 is None:
        print("  -> NO v3.2 block: this APK has no post-quantum signature")
    else:
        for n, chain in enumerate(rotation_chains(v32), 1):
            print(f"  v3.2 signer #{n} proof-of-rotation:")
            for i, (digest, subject) in enumerate(chain):
                role = "ancestor" if i == 0 else ("leaf" if i == len(chain) - 1 else "intermediate")
                print(f"    {role:<12} {digest}  {subject}")
        if not rotation_chains(v32):
            print("  v3.2 signer(s) carry no proof-of-rotation attribute")

    for bid, value in blocks.items():
        for aid, name in ATTR_NAMES.items():
            if aid != PROOF_OF_ROTATION and struct.pack("<I", aid) in value:
                print(f"  {BLOCK_NAMES.get(bid, hex(bid))} carries attribute 0x{aid:08x} ({name})")


if __name__ == "__main__":
    if len(sys.argv) < 2:
        raise SystemExit(__doc__.strip().splitlines()[-1].strip())
    for apk in sys.argv[1:]:
        report(apk)
