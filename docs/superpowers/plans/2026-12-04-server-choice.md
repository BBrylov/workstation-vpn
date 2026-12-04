# Server choice Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** pick one of several AmneziaWG servers (186, 157) from the tray / vpn-switch; one tunnel up at a time.

**Architecture:** every `~/.config/workstation-vpn/*.env` is a server. lib/common.sh gets pure helpers for the
config list, name resolution and a multi-unit polkit rule; vpn-switch/vpn-tray iterate over configs; install.sh
learns `SERVER_TOOL=awg-users`.

**Tech Stack:** bash, Python 3 + PyGObject/AppIndicator, awg-quick, polkit, systemd.

**Spec:** `docs/superpowers/specs/2026-12-04-server-choice-design.md`

## Global Constraints
- Existing `site.env` (186) keeps working unchanged; no changes to any server except `awg-users add/del` on 157.
- polkit file stays `/etc/polkit-1/rules.d/50-workstation-vpn.rules`, grants only start/stop/restart of our units to $USER.
- Selection file: `~/.local/share/workstation-vpn/selected`, content = config id (file name without `.env`), default `site`.
- Icons: `~/.local/share/workstation-vpn/icons/<VPN_NAME>-on.svg|-off.svg`.
- awg-users conf: drop `DNS =`, `AllowedIPs = $ALLOWED_IPS`; ROUTE_METRIC=40 for 157.

## Review Focus
- `vpn-switch on 157` while 186 is up → 186 stopped first, then 157 started (never both up).
- Unknown server name → error listing known names, exit 2, nothing stopped.
- `selected` file missing or naming a deleted config → falls back to `site` (or first config).
- `install.sh --config 157` re-run → keeps existing `/etc/.../awg157.conf`, does not call `awg-users` again.
- Tray started with a config dir containing a `*.env` that is not installed yet → still listed, start just fails with a notification.

---

### Task 1: common.sh helpers
**Files:** Modify `lib/common.sh`, `tests/run.sh`
**Produces:**
- `wv_config_path ARG` → file (empty = site.env, bare id = `<dir>/<id>.env`, else path)
- `wv_config_id FILE` → basename without `.env`
- `wv_list_configs` → sorted `*.env` paths in `$WV_CONFIG_DIR` (I/O)
- `wv_adapt_users_conf NAME ALLOWED` (stdin→stdout)
- `wv_render_polkit USER UNIT...` (several units)
- `wv_load_config` also sets `SERVER_TOOL`, `WV_ICON_ON/OFF`, `WV_ID`; `WV_POLKIT_RULE` unchanged path
- [ ] Tests: adapt conf (DNS gone, AllowedIPs replaced, marker after `[Interface]`, obfuscation kept);
      polkit with 2 units contains both unit names; config_path for "", "157", "/x/y.env"; config_id.
- [ ] Implement, run `tests/run.sh` → all passed. Commit.

### Task 2: vpn-switch with server choice
**Files:** Modify `bin/vpn-switch`
**Consumes:** Task 1. Name resolution: match id or `VPN_LABEL` across `wv_list_configs`.
- [ ] `on [NAME]`: stop other active units of our configs, start NAME, write `selected`, notify/egress check as now.
- [ ] `off`: stop every active unit of ours. `toggle`: off if any up, else on selected. `status`: active server + egress.
      `list`: `id label unit state` lines, `*` on selected.
- [ ] Unknown NAME → stderr `unknown server NAME (known: ...)`, exit 2.
- [ ] Syntax test passes; manual: `vpn-switch list`. Commit.

### Task 3: tray with server list
**Files:** Modify `bin/vpn-tray`
- [ ] One indicator; poll active unit among configs; label/icon of active or selected server.
- [ ] Menu: state line, separator, `● label`/`○ label` per server (click → `vpn-switch on <id>`), separator, Turn on/off (→ `vpn-switch toggle`). Rebuild labels on state change; middle click = toggle.
- [ ] py_compile passes. Commit.

### Task 4: install/uninstall
**Files:** Modify `install.sh`, `uninstall.sh`, `site.example.env`, `README.md`
- [ ] install: `SERVER_TOOL=awg-users` branch in install_tunnel (ssh `awg-users add NAME file >/dev/null; cat clients/NAME.conf`; dry-run uses `show`/prints would-add); polkit rendered for units of all configs; icons for all configs; config outside config dir copied in under its own name (not over site.env); remove legacy `vpn-on/off.svg`.
- [ ] uninstall: awg-users mode → `awg-users del`; remove this server's conf and icons, rewrite polkit for the rest; shared files only when no other configs; config renamed to `.env.removed`.
- [ ] Create `~/.config/workstation-vpn/157.env`; `./install.sh --config 157 --dry-run` shows the adapted conf (key hidden). Commit.

### Task 5: hand-off
- [ ] `./install.sh --user-only`, restart tray; user runs `./install.sh --config 157` (sudo).
