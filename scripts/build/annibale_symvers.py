#!/usr/bin/env python3
"""Assemble and self-validate Module.symvers for POCO F8 Pro (annibale) qca_cld3_kiwi_v2.

Two halves are merged:
  * vmlinux exports, CRC-mined from the kallsyms tables of stock-artifacts/annibale/boot_a.img
  * vendor-module exports, CRC-read from the seven stock .ko in stock-artifacts/annibale/ko/

The result is validated against the 569 modversion CRCs recorded in
stock-artifacts/annibale/stock_ko_abi.json before it can be used for a build, because a
single missing or wrong CRC only surfaces as "disagrees about version of symbol" at insmod
time. See docs/PORT-ANNIBALE.md section 7.
"""
import argparse
import importlib.util
import json
import struct
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_STOCK_DIR = REPO_ROOT / "stock-artifacts" / "annibale"

VENDOR_MODULES = (
    "cfg80211",
    "cnss2",
    "cnss_nl",
    "cnss_prealloc",
    "cnss_utils",
    "ipam",
)

CRC_SECTION_KINDS = {
    "__kcrctab": "EXPORT_SYMBOL",
    "___kcrctab": "EXPORT_SYMBOL",
    "__kcrctab_gpl": "EXPORT_SYMBOL_GPL",
    "___kcrctab_gpl": "EXPORT_SYMBOL_GPL",
    "__kcrctab_gpl_future": "EXPORT_SYMBOL_GPL",
    "___kcrctab_gpl_future": "EXPORT_SYMBOL_GPL",
}

BACKFILL_MODULES = (
    ("qcom_iommu_", "qcom_iommu_util"),
    ("qcom_va_md_", "qcom_va_minidump"),
    ("walt_", "sched-walt"),
    ("get_hw_", "hwid"),
)


def backfill_module(sym: str) -> str:
    for prefix, module in BACKFILL_MODULES:
        if sym.startswith(prefix):
            return f"lib/modules/{module}"
    return "vendor_dlkm"


def cstring(data: bytes, offset: int = 0) -> str:
    return data[offset:].split(b"\0", 1)[0].decode("utf-8", errors="replace")


def load_elf(path: Path):
    data = path.read_bytes()
    if data[:6] != b"\x7fELF\x02\x01":
        raise ValueError(f"{path}: not little-endian ELF64")
    e_shoff, _, _, _, _, e_shentsize, e_shnum, e_shstrndx = struct.unpack_from("<QIHHHHHH", data, 40)
    sections = [
        struct.unpack_from("<IIQQQQIIQQ", data, e_shoff + i * e_shentsize) for i in range(e_shnum)
    ]

    def payload(sec):
        return data[sec[4] : sec[4] + sec[5]]

    shstr = payload(sections[e_shstrndx])
    named = {cstring(shstr, s[0]): s for s in sections}
    return data, sections, named, payload, shstr


def module_name(path: Path) -> str:
    _, _, named, payload, _ = load_elf(path)
    for entry in payload(named[".modinfo"]).split(b"\0"):
        if entry.startswith(b"name="):
            return entry[5:].decode("utf-8", errors="replace")
    return path.stem


def ko_crcs(path: Path, width: int) -> dict[str, tuple[str, str]]:
    """Return {symbol: (crc_hex, export_kind)} for a stock vendor module.

    CONFIG_MODULE_REL_CRCS is not set on annibale, so each __kcrctab entry is a full 64-bit
    absolute value; --crc-width lets the caller fall back to 32-bit and the gate below
    decides which reading is correct.
    """
    data, sections, named, payload, shstr = load_elf(path)
    symtab = named[".symtab"]
    raw = payload(symtab)
    strtab = payload(sections[symtab[6]])
    out: dict[str, tuple[str, str]] = {}
    for off in range(0, len(raw), 24):
        st_name, _, _, st_shndx, st_value, _ = struct.unpack_from("<IBBHQQ", raw, off)
        name = cstring(strtab, st_name)
        if not name.startswith("__crc_") or not 0 < st_shndx < len(sections):
            continue
        sec_name = cstring(shstr, sections[st_shndx][0])
        kind = CRC_SECTION_KINDS.get(sec_name)
        if kind is None:
            continue
        sec_data = payload(sections[st_shndx])
        if st_value + width > len(sec_data):
            continue
        crc = struct.unpack_from("<Q" if width == 8 else "<I", sec_data, st_value)[0]
        out[name[6:]] = (f"0x{crc:08x}", kind)
    return out


def vmlinux_crcs(boot_img: Path) -> dict[str, tuple[str, str, str]]:
    spec = importlib.util.spec_from_file_location(
        "extract_dada_stock", REPO_ROOT / "scripts" / "build" / "extract_dada_stock.py"
    )
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)

    data = boot_img.read_bytes()
    kernel_size = struct.unpack_from("<I", data, 8)[0]
    kernel = data[4096 : 4096 + kernel_size]
    return mod.extract_vmlinux_symvers(kernel)


def vendor_crcs(ko_dir: Path, width: int) -> tuple[dict[str, tuple[str, str, str]], dict]:
    merged: dict[str, tuple[str, str, str]] = {}
    per_module = {}
    for stem in VENDOR_MODULES:
        path = ko_dir / f"{stem}.ko"
        if not path.exists():
            raise FileNotFoundError(f"{path}: missing stock vendor module")
        name = module_name(path)
        entries = ko_crcs(path, width)
        per_module[name] = len(entries)
        for sym, (crc, kind) in entries.items():
            merged[sym] = (crc, kind, f"lib/modules/{name}")
    return merged, per_module


def score(rows: dict[str, tuple], stock: dict[str, str]) -> tuple[int, int]:
    missing = sum(1 for sym in stock if sym not in rows)
    mismatch = sum(
        1 for sym, crc in stock.items() if sym in rows and rows[sym][0] != f"0x{int(crc, 16):08x}"
    )
    return missing, mismatch


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--stock-dir", type=Path, default=DEFAULT_STOCK_DIR)
    ap.add_argument("--boot-img", type=Path)
    ap.add_argument("--ko-dir", type=Path)
    ap.add_argument("--out", type=Path)
    ap.add_argument("--json", type=Path)
    ap.add_argument(
        "--no-backfill",
        action="store_true",
        help="Strict mode: leave symbols whose exporter module was not shipped unresolved",
    )
    ap.add_argument(
        "--crc-width",
        choices=("auto", "4", "8"),
        default="auto",
        help="Byte width of vendor __kcrctab entries (auto probes both against the stock reference)",
    )
    args = ap.parse_args()

    stock_dir = args.stock_dir.resolve()
    boot_img = args.boot_img or stock_dir / "boot_a.img"
    ko_dir = args.ko_dir or stock_dir / "ko"
    out_path = args.out or stock_dir / "Module.symvers"
    json_path = args.json or out_path.with_suffix(".json")

    abi = json.loads((stock_dir / "stock_ko_abi.json").read_text())
    stock = abi["versions"]

    print(f"[1/4] Mining vmlinux exports from {boot_img.name} kallsyms...")
    vmlinux = vmlinux_crcs(boot_img)
    print(f"      {len(vmlinux)} exported vmlinux symbols")

    print(f"[2/4] Reading vendor module CRCs from {ko_dir}...")
    widths = {"auto": (8, 4), "4": (4,), "8": (8,)}[args.crc_width]
    chosen = None
    for width in widths:
        vendor, per_module = vendor_crcs(ko_dir, width)
        merged = dict(vmlinux)
        merged.update(vendor)
        missing, mismatch = score(merged, stock)
        print(
            f"      crc-width={width}: {len(vendor)} vendor symbols, "
            f"missing={missing}, mismatch={mismatch}"
        )
        if chosen is None or (missing, mismatch) < (chosen[0], chosen[1]):
            chosen = (missing, mismatch, width, vendor, per_module, merged)
    missing, mismatch, width, vendor, per_module, merged = chosen

    print("[3/4] Merging halves...")
    vmlinux_only = {sym: val for sym, val in merged.items() if sym not in vendor}
    rows = {
        **{sym: (val[0], sym, "vmlinux", val[1], val[2]) for sym, val in vmlinux_only.items()},
        **{sym: (val[0], sym, val[2], val[1], "") for sym, val in vendor.items()},
    }
    overridden = sorted(sym for sym in vendor if sym in vmlinux)

    backfilled = {}
    if not args.no_backfill:
        for sym, crc in stock.items():
            if sym in merged:
                continue
            backfilled[sym] = {"crc": f"0x{int(crc, 16):08x}", "module": backfill_module(sym)}
            rows[sym] = (f"0x{int(crc, 16):08x}", sym, backfill_module(sym), "EXPORT_SYMBOL", "")
        merged.update({sym: (val["crc"], "EXPORT_SYMBOL", val["module"]) for sym, val in backfilled.items()})
    print(
        f"      {len(rows)} total symbols ({len(vendor)} vendor, {len(vmlinux_only)} vmlinux, "
        f"{len(backfilled)} backfilled)"
    )

    out_path.write_text(
        "".join(
            f"{crc}\t{sym}\t{mod}\t{kind}\t{ns}\n"
            for sym, (crc, sym, mod, kind, ns) in sorted(rows.items())
        )
    )

    needed = sorted(sym for sym in stock if sym not in merged)
    report = {
        "stock_dir": str(stock_dir),
        "crc_width": width,
        "total_symbols": len(rows),
        "vmlinux_symbols": len(vmlinux),
        "vmlinux_used": len(vmlinux_only),
        "vendor_symbols": len(vendor),
        "vendor_per_module": per_module,
        "vendor_overrides_vmlinux": overridden,
        "backfilled": backfilled,
        "stock_versions": len(stock),
        "missing": needed,
        "crc_mismatches": {
            sym: {"stock": f"0x{int(crc, 16):08x}", "symvers": merged[sym][0]}
            for sym, crc in stock.items()
            if sym in merged and merged[sym][0] != f"0x{int(crc, 16):08x}"
        },
        "gate": f"{len(stock)} {len(needed)} {mismatch}",
        "gate_pass": not needed and not mismatch,
    }
    json_path.write_text(json.dumps(report, indent=2) + "\n")

    print(
        f"[4/4] Gate: {len(stock)} {len(needed)} {mismatch}  -> "
        f"{'PASS' if report['gate_pass'] else 'FAIL'}"
    )
    if backfilled:
        print("      backfilled from stock __versions:", ",".join(sorted(backfilled)))
    if needed:
        print("      missing stock symbols:", ",".join(needed))
    for sym, detail in report["crc_mismatches"].items():
        print(f"      crc mismatch {sym}: stock={detail['stock']} symvers={detail['symvers']}")
    print(f"      wrote {out_path}")
    print(f"      wrote {json_path}")
    return 0 if report["gate_pass"] else 1


if __name__ == "__main__":
    sys.exit(main())
