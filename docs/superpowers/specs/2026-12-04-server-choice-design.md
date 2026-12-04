# Choosing the VPN server (one tunnel at a time)

## Intent
This machine can connect to one of several AmneziaWG servers (now 186 and 157), only one at a time,
picked from the tray. No changes to the servers themselves.

## Goals / non-goals
- Goal: several servers configured; tray shows the active (or last chosen) server and switches between them.
- Goal: 157 is provisioned with its own `awg-users` (its rules forbid `awg set` / editing awg0.conf).
- Non-goal: two tunnels up at once; per-server routing metrics.
- Anti-goal: breaking the existing 186 setup or touching the 157 server config.

## Approaches
- A (picked): one config per server in `~/.config/workstation-vpn/*.env`, install.sh learns
  `SERVER_TOOL=awg-users`, one tray with a server list, vpn-switch takes a server name.
- B: same, but 157's config copied by hand — every next machine needs manual steps, uninstall must be guarded.
- C: a tray process per server — more autostart/pkill plumbing, nothing gained.

## Design
- Configs: every `*.env` in the config dir is a server; `site.env` (186) stays as is, `157.env` added.
  Name on the command line = `VPN_LABEL` or the file name without `.env`.
- Selection: last chosen server in `~/.local/share/workstation-vpn/selected` (default: `site`).
- `vpn-switch on [NAME]` stops any other workstation-vpn tunnel, starts NAME (or the selected one),
  remembers it; `off` stops whichever is up; `toggle`; `status`; `list`.
- Tray: one icon labelled with the active server (or the selected one, grey when off). Menu:
  state line, one item per server (● active/selected, ○ other; click = connect to it), Turn on/off.
  Middle click toggles the selected server.
- polkit: one rule (`50-workstation-vpn.rules`) allowing start/stop/restart of the units of all configs.
- Icons per tunnel: `icons/<VPN_NAME>-on|off.svg`.
- `SERVER_TOOL=awg-users`: install runs `awg-users add CLIENT_NAME file` on the server, reads
  `clients/CLIENT_NAME.conf`, drops `DNS`, sets `AllowedIPs = $ALLOWED_IPS`; then the usual routing
  block (ROUTE_METRIC=40, same as 186) and polkit. Uninstall in this mode runs `awg-users del`.
  (The client key is generated on the server — that is how awg-users works.)
- `uninstall --config NAME` removes one server; shared files (bin, tray, data, route helper) go only with the last one.

## Left to the builder
Exact tray item wording; tests for the new pure helpers in tests/run.sh.
