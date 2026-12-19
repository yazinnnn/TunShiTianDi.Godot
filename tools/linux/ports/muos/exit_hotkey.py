#!/usr/bin/env python3
"""Close TunShiTianDi when a muOS exit combo is pressed on the physical pad."""
import glob
import os
import select
import signal
import struct
import time

DEV_NAME = "muOS-Input-Source"
GAME = b"TunShiTianDi.arm64"
EV_KEY = 1
EVENT_FMT = "<qqHHi"
EVENT_SIZE = struct.calcsize(EVENT_FMT)

# Linux input key codes on muOS-Input-Source.
COMBOS = (
    {0x13A, 0x13B},               # SELECT + START
    {0x13C, 0x13B},               # MENU + START
    {0x139, 0x13A, 0x131},        # R2 + SELECT + B (muOS Force Quit)
)


def find_device():
    for path in glob.glob("/sys/class/input/event*/device/name"):
        try:
            with open(path, "r", encoding="utf-8", errors="ignore") as fh:
                if fh.read().strip() == DEV_NAME:
                    return "/dev/input/" + path.split("/")[4]
        except OSError:
            pass
    return None


def find_game_pids():
    pids = []
    for path in glob.glob("/proc/[0-9]*/cmdline"):
        try:
            with open(path, "rb") as fh:
                exe = fh.read().split(b"\0", 1)[0]
        except OSError:
            continue
        if exe.endswith(GAME):
            try:
                pids.append(int(path.split("/")[2]))
            except ValueError:
                pass
    return pids


def close_game():
    pids = find_game_pids()
    if not pids:
        return False
    for pid in pids:
        try:
            os.kill(pid, signal.SIGTERM)
        except OSError:
            pass
    return True


def main():
    parent = os.getppid()
    fd = None
    down = set()

    while os.getppid() == parent:
        if fd is None:
            dev = find_device()
            if dev is None:
                time.sleep(0.5)
                continue
            try:
                fd = os.open(dev, os.O_RDONLY | os.O_NONBLOCK)
            except OSError:
                time.sleep(0.5)
                continue
            down.clear()

        try:
            ready, _, _ = select.select([fd], [], [], 0.5)
        except (OSError, ValueError):
            fd = None
            continue
        if not ready:
            continue

        try:
            data = os.read(fd, EVENT_SIZE * 64)
        except BlockingIOError:
            continue
        except OSError:
            try:
                os.close(fd)
            except OSError:
                pass
            fd = None
            continue

        for off in range(0, len(data) - EVENT_SIZE + 1, EVENT_SIZE):
            _, _, ev_type, code, value = struct.unpack_from(EVENT_FMT, data, off)
            if ev_type != EV_KEY:
                continue
            if value == 1:
                down.add(code)
            elif value == 0:
                down.discard(code)

        for combo in COMBOS:
            if combo.issubset(down):
                if close_game():
                    return 0
                break
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
