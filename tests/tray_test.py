"""Pure parts of bin/vpn-tray: server list and which server the icon shows. Run: python3 tests/tray_test.py"""
import importlib.machinery
import importlib.util
import sys
import tempfile
from pathlib import Path

root = Path(__file__).resolve().parent.parent
loader = importlib.machinery.SourceFileLoader("vpn_tray", str(root / "bin" / "vpn-tray"))
spec = importlib.util.spec_from_loader("vpn_tray", loader)
tray = importlib.util.module_from_spec(spec)
loader.exec_module(tray)

fails = 0


def check(name, expected, actual):
    global fails
    if expected == actual:
        print(f"ok   {name}")
    else:
        fails += 1
        print(f"FAIL {name}\n  expected: {expected!r}\n  actual:   {actual!r}")


with tempfile.TemporaryDirectory() as d:
    cfg = Path(d)
    (cfg / "site.env").write_text("VPN_NAME=awg186\nVPN_LABEL=186\n")
    (cfg / "157.env").write_text("VPN_NAME=awg157\nVPN_LABEL='157'  # moscow\n")
    (cfg / "old.env.removed").write_text("VPN_NAME=x\n")
    servers = tray.load_servers(cfg)
    check("servers: ids", ["157", "site"], [s.id for s in servers])
    check("servers: label", "157", servers[0].label)
    check("servers: unit", "awg-quick@awg186.service", servers[1].unit)

    s157, s186 = servers
    check("current: active wins", (s157, True), tray.current(servers, {s157.unit}, "site"))
    check("current: selected when off", (s157, False), tray.current(servers, set(), "157"))
    check("current: stale selection -> site", (s186, False), tray.current(servers, set(), "gone"))
    check("current: no selection -> site", (s186, False), tray.current(servers, set(), ""))

print()
print("all passed" if fails == 0 else f"{fails} failed")
sys.exit(1 if fails else 0)
