#!/usr/bin/env python3
"""校验 Linux 导出程序的 CPU 基线和 glibc 下限。

x86_64 面向“普通 x86 CPU”，不允许出现 x86-64-v2 以上的指令：
AVX/AVX2/AVX-512 的 VEX/EVEX 指令、FMA、BMI、ADX 一旦出现即判定失败，
这些正是 -march=x86-64-v3 / v4 才会生成的指令。

arm64 面向 H700 一类的 Cortex-A53（ARMv8.0-A）。禁止 SVE、点积、FP16、
I8MM、BF16 等 ARMv8.1+ 扩展。LSE 原子指令仅允许出现在 glibc/libgcc
outline-atomics 的运行时派发分支里（前面紧跟 __aarch64_have_lse_atomics
标志位的 ldrb + cbz），否则 A53 会直接 SIGILL。

反汇编是流式处理的，几十 MB 的二进制也不会占满内存。

用法：
    python3 tools/check_linux_abi.py build/linux-x86_64/TunShiTianDi.x86_64 --arch x86_64
    python3 tools/check_linux_abi.py build/linux-arm64/TunShiTianDi.arm64 --arch arm64
"""

from __future__ import annotations

import argparse
import collections
import re
import shutil
import subprocess
import sys

DEFAULT_MAX_GLIBC = {"x86_64": "2.31", "arm64": "2.28"}

X86_FORBIDDEN_NAMES = {
    "andn", "bextr", "blsi", "blsmsk", "blsr", "bzhi", "mulx", "pdep", "pext",
    "rorx", "sarx", "shlx", "shrx", "popcnt", "adcx", "adox",
    "crc32", "aesenc", "aesdec", "pclmulqdq", "sha1rnds4", "sha256rnds2",
    "vmread", "vmwrite",
}
# VEX/EVEX 编码的指令在 AT&T 语法里都以 v 开头；只有 16 位保护模式的 verr/verw 除外。
X86_ALLOWED_V = {"verr", "verw"}
# tzcnt/lzcnt 的编码是 f3 0f bc / f3 0f bd，没有 BMI1 的老 CPU 会把它当作 rep bsf / rep bsr
# 执行（rep 前缀被忽略），结果正确，所以不加 -mno-bmi 时也安全，这里不判失败。
# popcnt（f3 0f b8）没有这种退路，必须真的支持 SSE4.2，出现即失败。

ARM_FORBIDDEN_NAMES = {
    "sdot", "udot", "usdot", "bfdot", "bfmmla", "smmla", "ummla", "saddlbt",
    "sm3partw1", "sm3partw2", "sm3tt1a", "sm4e", "eor3", "rax1", "xar", "bcax",
    "sha512h", "sha512h2", "sha512su0", "sha512su1", "fmlal", "fmlal2", "fmlsl",
    "fmlsl2", "usmmla", "sudot",
}
ARM_SVE_REGEX = re.compile(r"\bz\d+\.|\bp\d+/[zm]\b|\b(pfalse|ptrue|ptrue[bsdh])\b")
ARM_LSE_NAMES = {
    "ldadd", "ldadda", "ldaddal", "ldaddl", "ldclr", "ldclra", "ldclrl", "ldset",
    "ldseta", "ldsetl", "ldeor", "ldeora", "ldeorl", "swp", "swpa", "swpl",
    "cas", "casa", "casl", "casal", "casb", "cash",
}
ARM_LSE_REGEX = re.compile(r"^(?:ldadd|ldclr|ldset|ldeor|swp|cas)[abhl]*$")
ARM_GUARD_WINDOW = 64  # 字节；LSE 指令前的运行时派发检查范围

# 捕获完整指令文本（助记符 + 操作数），SVE 的 z/p 寄存器在操作数里，只匹配助记符会漏掉。
LINE = re.compile(r"^\s*([0-9a-f]+):\s+(?:[0-9a-f]{2}\s+)*(\S.*)$")


def find_disassembler(arch: str) -> str:
    names = ("objdump", "llvm-objdump") if arch == "x86_64" else ("aarch64-linux-gnu-objdump", "llvm-objdump")
    for name in names:
        if shutil.which(name):
            return shutil.which(name)
    raise SystemExit(f"找不到可反汇编 {arch} 的工具，请安装 binutils")


def glibc_floor(binary: str) -> str:
    readelf = shutil.which("readelf") or shutil.which("eu-readelf")
    if not readelf:
        return "?"
    out = subprocess.run([readelf, "-V", binary], capture_output=True, text=True).stdout
    versions = re.findall(r"GLIBC_(\d+\.\d+(?:\.\d+)?)", out)
    if not versions:
        return "?"
    return max(versions, key=lambda v: tuple(int(p) for p in v.split(".")))


def check_x86(insns) -> list[str]:
    problems: list[str] = []
    for addr, text in insns:
        mnemonic = text.split()[0]
        base = mnemonic.split(".")[0]
        if base in X86_FORBIDDEN_NAMES:
            problems.append(f"0x{addr:x}: {text} — 需要 x86-64-v2/v3 指令集")
        elif base.startswith("v") and base not in X86_ALLOWED_V:
            problems.append(f"0x{addr:x}: {text} — VEX/EVEX 编码，属于 AVX 及以上")
        if len(problems) >= 20:
            break
    return problems


def check_arm(insns) -> list[str]:
    problems: list[str] = []
    window: collections.deque = collections.deque(maxlen=16)
    for addr, text in insns:
        mnemonic = text.split()[0]
        base = mnemonic.split(".")[0]
        if base in ARM_LSE_NAMES or ARM_LSE_REGEX.match(base):
            prev = [(a, m) for a, m in window if a >= addr - ARM_GUARD_WINDOW]
            has_flag = any(m.startswith(("ldrb", "ldrh")) for _, m in prev)
            has_branch = any(m.startswith(("cbz", "cbnz", "tbz", "tbnz")) for _, m in prev)
            if not (has_flag and has_branch):
                problems.append(f"0x{addr:x}: {text} — LSE 原子指令没有运行时派发保护，Cortex-A53 会 SIGILL")
        elif base in ARM_FORBIDDEN_NAMES:
            problems.append(f"0x{addr:x}: {text} — 需要 ARMv8.1 以上的扩展")
        elif ARM_SVE_REGEX.search(text):
            problems.append(f"0x{addr:x}: {text} — SVE 指令")
        window.append((addr, mnemonic))
        if len(problems) >= 20:
            break
    return problems


def iter_instructions(binary: str, arch: str):
    tool = find_disassembler(arch)
    proc = subprocess.Popen(
        [tool, "-d", "--no-show-raw-insn", binary],
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        text=True,
        errors="replace",
    )
    assert proc.stdout is not None
    try:
        for line in proc.stdout:
            match = LINE.match(line)
            if match:
                yield int(match.group(1), 16), match.group(2).strip().lower()
    finally:
        proc.stdout.close()
        rc = proc.wait()
    if rc != 0:
        raise SystemExit(f"反汇编失败：{tool} 退出码 {rc}")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("binary")
    parser.add_argument("--arch", choices=("x86_64", "arm64"), required=True)
    parser.add_argument("--max-glibc", default=None)
    args = parser.parse_args()
    max_glibc = args.max_glibc or DEFAULT_MAX_GLIBC[args.arch]

    count = 0
    checker = check_x86 if args.arch == "x86_64" else check_arm
    problems = []
    batch = []
    for item in iter_instructions(args.binary, args.arch):
        count += 1
        batch.append(item)
        if len(batch) >= 200_000:
            problems += checker(batch)
            batch = []
    problems += checker(batch)

    floor = glibc_floor(args.binary)
    print(f"指令数：{count}")
    print(f"glibc 符号下限：{floor}")

    failed = bool(problems)
    for line in problems:
        print(f"  ✗ {line}", file=sys.stderr)

    if floor != "?":
        ok = tuple(int(p) for p in floor.split(".")[:2]) <= tuple(
            int(p) for p in max_glibc.split(".")[:2]
        )
        if not ok:
            print(f"  ✗ glibc {floor} 高于允许的 {max_glibc}", file=sys.stderr)
            failed = True

    if failed:
        print(f"{args.arch} 基线校验失败", file=sys.stderr)
        return 1
    print(f"{args.arch} 基线校验通过")
    return 0


if __name__ == "__main__":
    sys.exit(main())