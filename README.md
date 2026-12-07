# workstation-vpn

A one-click AmneziaWG client for a Linux desktop: a tray icon that shows whether the tunnel is up
and toggles it, without `sudo` after the one-time setup. Several servers can be configured; the tray
menu picks one, and only one tunnel is up at a time. The installer registers the machine as a
peer on your own AmneziaWG server over SSH, so adding another computer is a single command.

- **Tray icon** (StatusNotifierItem / AppIndicator): green shield = tunnel up, grey outline = down.
  It polls the real unit state every 3 s, so it stays right when the tunnel is switched from a
  terminal or drops on its own. Click → menu with the state and *Turn on / Turn off*;
  middle click toggles.
- **Several servers**: each is `~/.config/workstation-vpn/<id>.env` (`site.env` = id `site`). The menu lists
  them (● = active or last chosen); picking one stops the current tunnel and starts that one.
- **`vpn-switch on [NAME]|off|toggle|status|list`** — the same from a terminal (NAME = id or label);
  after switching it checks the public IP and shows a desktop notification.
- **No sudo for switching**: a polkit rule allows *your user* to `start`/`stop`/`restart`
  *only* the `awg-quick@<VPN_NAME>.service` units of the configured servers. Nothing else is granted.
- Other VPNs (e.g. NetworkManager OpenVPN) are left alone. With another VPN up, the AmneziaWG tunnel wins
  (awg-quick policy routing, or the lower `ROUTE_METRIC`).

UI strings are Russian when `LANG=ru*`, English otherwise.

## How it works

```
your machine                                             AmneziaWG server
------------                                             ----------------
install.sh ── ssh ──> reads: server public key, address, used peer IPs,
                             obfuscation params (Jc, Jmin, Jmax, S*, H*, I*)
                             (filtered on the server: its private key and
                              PostUp/PostDown never leave it)
           ── generates a key pair locally (private key never leaves this machine)
           ── picks the first free address in the server /24
           ── /etc/amnezia/amneziawg/<VPN_NAME>.conf          (root, 600)
           ── ssh ──> awg set <if> peer <pub> allowed-ips <ip>/32   (live, no restart)
                      + [Peer] block appended to <if>.conf    (backup kept)
           ── /etc/polkit-1/rules.d/50-workstation-vpn.rules
           ── ~/.local/bin/{vpn-switch,vpn-tray}, ~/.local/share/workstation-vpn/,
              ~/.config/autostart/vpn-tray.desktop
```

Routing is plain `awg-quick`: with `AllowedIPs = 0.0.0.0/0` it adds a fwmark rule, table 51820 and
`suppress_prefixlength 0`, so more specific routes in the main table (your LAN, any bypass routes)
still go direct. DNS is not touched (the config has no `DNS =` line).

**Default route in the main table.** By default the default route stays untouched and awg-quick's policy
routing overrides it. Set `ROUTE_METRIC=40` in `site.env` (lower than any other default, e.g. an OpenVPN `tun0`
at 50) and re-run `./install.sh`: the client config gets `Table = off` plus a root-owned hook
(`/usr/local/lib/workstation-vpn/vpn-route`) that adds `default dev <if> metric 40` and pins the server
endpoint to the physical gateway (no loop, and the tunnel does not ride inside another VPN). More specific
routes (LAN, bypass lists) still win. Restart the tunnel to apply.

The tunnel is **not** enabled at boot; it is switched from the tray. To make it permanent:
`sudo systemctl enable awg-quick@<VPN_NAME>`.

## Requirements

- An AmneziaWG server managed with `awg-quick`, config at `/etc/amnezia/amneziawg/<if>.conf`,
  a /24 client subnet, and root SSH access to it.
- On the desktop: AmneziaWG (`awg`, `awg-quick`, kernel module or `amneziawg-go`), `curl`,
  `notify-send`, Python 3 with PyGObject and an AppIndicator typelib, polkit, systemd.
  - Arch: `yay -S amneziawg-dkms amneziawg-tools` (plus `linux-headers`); `python-gobject`,
    `libappindicator` (KDE has both).
  - Debian/Ubuntu: `ppa:amnezia/ppa` → `amneziawg`; `python3-gi`, `gir1.2-ayatanaappindicator3-0.1`.
  - GNOME needs the *AppIndicator and KStatusNotifierItem Support* extension to show tray icons.

## Install

```bash
mkdir -p ~/.config/workstation-vpn
cp site.example.env ~/.config/workstation-vpn/site.env
chmod 600 ~/.config/workstation-vpn/site.env
$EDITOR ~/.config/workstation-vpn/site.env

./install.sh --dry-run     # reads the server, prints the config it would install; changes nothing
./install.sh               # asks for sudo once
```

Several servers on one computer: see [Several servers](#several-servers).

`~/.local/bin` must be in your `PATH` for `vpn-switch` in a terminal (fish: `fish_add_path ~/.local/bin`).

Another computer: clone the repo there, copy `site.env` (set a different `CLIENT_NAME`), run
`./install.sh`. Each machine gets its own key and address — never copy the tunnel `.conf` between
machines: two clients with one key knock each other off the server.

Re-running is safe: an existing tunnel config keeps its key and server peer; only the polkit rule
and the user files are refreshed. `./install.sh --user-only` refreshes just the user files (no sudo).

## Several servers

One computer can know any number of servers, but only one tunnel is up at a time.

**One file per server** in `~/.config/workstation-vpn/`: the file name without `.env` is the server *id*
(`site.env` = id `site`, `157.env` = id `157`). Each has its own `VPN_NAME` (tunnel/interface, must differ),
`VPN_LABEL` (text on the tray icon, up to 4 characters; also usable as a name) and `CLIENT_NAME` (login on that server).

```bash
# ~/.config/workstation-vpn/157.env   (chmod 600)
SERVER_SSH=root@203.0.113.20
SSH_KEY=~/.ssh/id_ed25519
SERVER_TOOL=awg-users              # the server manages clients with awg-users (see below); omit otherwise
SERVER_ENDPOINT=203.0.113.20:51820
VPN_NAME=awg157                    # unique per server
VPN_LABEL=157
EXPECT_IP=198.51.100.7             # public IP expected through this server (checked after switching on)
CLIENT_NAME=mypc157                # login name on the server: one device = one login
ROUTE_METRIC=40
```

**Add a server:** write its `<id>.env`, check with `./install.sh --config <id> --dry-run`, then
`./install.sh --config <id>` (sudo once). The polkit rule is rewritten for the units of all servers, the tray
gets the new item. Existing servers are not touched.

**Switch:** tray menu (● = active or last chosen, ○ = other; click an item to connect to it), or:

```bash
vpn-switch list            # id, label, unit, state; * = last chosen
vpn-switch on 157          # connect to 157 (id or label); any other server is stopped first
vpn-switch on              # connect to the last chosen server (the first run: site)
vpn-switch off             # stop whichever is up
vpn-switch toggle          # off if one is up, otherwise on (last chosen); middle click on the tray icon
vpn-switch status          # active server and public IP
```

Switching never leaves two tunnels up. If the new server does not start, the previous one is brought back and the
choice is not changed. The last chosen server is remembered in `~/.local/share/workstation-vpn/selected`.

**Servers managed with [awg-users](https://github.com/BBrylov/awg-users)** (`SERVER_TOOL=awg-users`): such
servers forbid `awg set` and hand edits of their config, so the installer runs `awg-users add CLIENT_NAME`
over SSH and installs the config the server made (key generated on the server; its `DNS` line is dropped,
`AllowedIPs` is taken from `ALLOWED_IPS`, the obfuscation parameters are kept). Re-running keeps the installed
tunnel and does not call `awg-users` again. `./uninstall.sh --config <id>` runs `awg-users del`.

**Remove one server:**

```bash
./uninstall.sh --config 157                # stops it, removes the login/peer on the server, its tunnel config and icons
./uninstall.sh --config 157 --keep-peer    # same, but leaves the peer/login on the server (e.g. the server is gone)
```

The polkit rule is rewritten for the remaining servers; the shared parts (`vpn-switch`, tray, route hook) go away
only with the last one. The config is kept as `<id>.env.removed`.

**Another computer, several servers:** copy the `*.env` files, give each a new `CLIENT_NAME`, run
`./install.sh --config <id>` for each. A login (key) belongs to one device only.

## Uninstall

```bash
./uninstall.sh                 # the default server (site.env): stops it, removes its peer from the server, local files and the rule
./uninstall.sh --config 157    # one of several servers (see "Several servers")
./uninstall.sh --keep-peer     # leave the peer on the server
```

## Tests

```bash
tests/run.sh
```

Plain bash plus Python, no dependencies: address picking, server-info parsing, config/polkit/icon rendering,
server list and name resolution, `vpn-switch` with mocked `systemctl`, tray server selection, name validation,
syntax of the shipped scripts.
