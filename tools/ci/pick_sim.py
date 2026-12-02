"""Печатает UDID самого нового доступного симулятора iPhone (предпочтительно Pro, не Max).

Использование: xcrun simctl list devices available -j | python3 tools/ci/pick_sim.py
"""
import json
import re
import sys


def main() -> None:
    data = json.load(sys.stdin)
    best = None
    for runtime, devices in data.get("devices", {}).items():
        match = re.search(r"iOS-(\d+)-(\d+)", runtime)
        if not match:
            continue
        version = (int(match.group(1)), int(match.group(2)))
        for device in devices:
            if not device.get("isAvailable", True):
                continue
            name = device.get("name", "")
            if not name.startswith("iPhone"):
                continue
            pro = 1 if ("Pro" in name and "Max" not in name) else 0
            score = (version, pro, name)
            if best is None or score > best[0]:
                best = (score, device["udid"], name)
    if best is None:
        sys.exit("no iPhone simulator available")
    print(best[1])
    print(f"picked {best[2]} on iOS {best[0][0][0]}.{best[0][0][1]}", file=sys.stderr)


if __name__ == "__main__":
    main()
