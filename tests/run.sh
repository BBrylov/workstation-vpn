#!/usr/bin/env bash
# Plain-bash tests for lib/common.sh (no bats needed). Run: tests/run.sh
set -uo pipefail
cd "$(dirname "$0")/.."
. lib/common.sh

fails=0
check() {   # check <name> <expected> <actual>
    if [[ "$2" == "$3" ]]; then echo "ok   $1"
    else echo "FAIL $1"; echo "  expected: $(printf %q "$2")"; echo "  actual:   $(printf %q "$3")"; fails=$((fails + 1)); fi
}

# --- pick_free_ip: first free host in the server /24, server and used addresses skipped
check "pick: skips server and used" "10.9.0.4" \
    "$(printf 'USED 10.9.0.2/32\nUSED 10.9.0.3/32\nUSED 10.9.0.10/32\n' | wv_pick_free_ip 10.9.0.1/24)"
check "pick: ignores addresses outside the subnet" "10.9.0.2" \
    "$(printf 'USED 10.99.0.0/24\nUSED 192.168.1.2/32\n' | wv_pick_free_ip 10.9.0.1/24)"
check "pick: rejects non-/24" "" "$(printf '' | wv_pick_free_ip 10.9.0.1/16 2>/dev/null)"
check "pick: full subnet -> nothing" "" \
    "$(for i in $(seq 2 254); do echo "USED 10.9.0.$i/32"; done | wv_pick_free_ip 10.9.0.1/24 2>/dev/null)"

# --- server info parsing
info=$'PUB c2VydmVycHVi\nADDR 10.9.0.1/24\nUSED 10.9.0.3/32\nOBF Jc = 4\nOBF H1 = 123\nPORT 51820'
check "info: pubkey" "c2VydmVycHVi" "$(wv_info_field PUB <<<"$info")"
check "info: address" "10.9.0.1/24" "$(wv_info_field ADDR <<<"$info")"
check "info: obfuscation lines" $'Jc = 4\nH1 = 123' "$(wv_info_lines OBF <<<"$info")"

# --- client config rendering
expected=$'[Interface]\n# workstation-vpn client "pc1"\nPrivateKey = PRIV\nAddress = 10.9.0.4/32\nJc = 4\nH1 = 123\n\n[Peer]\nPublicKey = SPUB\nEndpoint = 203.0.113.10:51820\nAllowedIPs = 0.0.0.0/0\nPersistentKeepalive = 25'
check "render: client conf" "$expected" \
    "$(wv_render_client_conf pc1 PRIV 10.9.0.4 SPUB 203.0.113.10:51820 0.0.0.0/0 25 $'Jc = 4\nH1 = 123')"

# --- polkit rule rendering
rule=$(wv_render_polkit alice awg-quick@awgvpn.service)
check "polkit: user" "1" "$(grep -c 'subject.user == "alice"' <<<"$rule")"
check "polkit: unit" "1" "$(grep -c '\["awg-quick@awgvpn.service"\].indexOf(action.lookup("unit")) >= 0' <<<"$rule")"

# --- config names: empty = site.env, bare id = <dir>/<id>.env, otherwise a path
check "config path: default" "$WV_CONFIG_DIR/site.env" "$(wv_config_path '')"
check "config path: id" "$WV_CONFIG_DIR/157.env" "$(wv_config_path 157)"
check "config path: file" "/x/y.env" "$(wv_config_path /x/y.env)"
check "config id" "157" "$(wv_config_id /x/157.env)"

# --- server list: sorted *.env of the config dir; resolve by id or label
cfgdir=$(mktemp -d)
printf 'SERVER_SSH=a\nSERVER_ENDPOINT=1.1.1.1:1\nVPN_NAME=awg186\nVPN_LABEL=186\n' > "$cfgdir/site.env"
printf 'SERVER_SSH=b\nSERVER_ENDPOINT=2.2.2.2:1\nVPN_NAME=awg157\nVPN_LABEL=157\n' > "$cfgdir/157.env"
touch "$cfgdir/old.env.removed"
check "list configs" "$cfgdir/157.env $cfgdir/site.env" "$(WV_CONFIG_DIR=$cfgdir wv_list_configs | tr '\n' ' ' | sed 's/ $//')"
check "resolve: by label" "$cfgdir/site.env" "$(WV_CONFIG_DIR=$cfgdir wv_resolve_server 186)"
check "resolve: by id" "$cfgdir/157.env" "$(WV_CONFIG_DIR=$cfgdir wv_resolve_server 157)"
printf "VPN_NAME=awgnl\nVPN_LABEL='NL'  # amsterdam\n" > "$cfgdir/nl1.env"
check "resolve: quoted label with comment" "$cfgdir/nl1.env" "$(WV_CONFIG_DIR=$cfgdir wv_resolve_server NL)"
rm -f "$cfgdir/nl1.env"
check "resolve: unknown" "" "$(WV_CONFIG_DIR=$cfgdir wv_resolve_server nope 2>/dev/null)"
rm -rf "$cfgdir"

# --- awg-users client config -> awg-quick config here
users_conf=$'[Interface]\nPrivateKey = PRIV\nAddress = 10.8.5.3/32, fd00::3/128\nDNS = 1.1.1.1, 1.0.0.1\nJc = 6\nH1 = 123\n\n[Peer]\nPublicKey = SPUB\nEndpoint = 157.0.0.1:51820\nAllowedIPs = 0.0.0.0/0, ::/0\nPersistentKeepalive = 25'
check "adapt users conf" $'[Interface]\n# workstation-vpn client "pc1" (awg-users)\nPrivateKey = PRIV\nAddress = 10.8.5.3/32, fd00::3/128\nJc = 6\nH1 = 123\n\n[Peer]\nPublicKey = SPUB\nEndpoint = 157.0.0.1:51820\nAllowedIPs = 0.0.0.0/0\nPersistentKeepalive = 25' \
    "$(wv_adapt_users_conf pc1 0.0.0.0/0 <<<"$users_conf")"

# --- polkit rule for several units
rule=$(wv_render_polkit alice awg-quick@awg186.service awg-quick@awg157.service)
check "polkit: units list" "1" "$(grep -c '\["awg-quick@awg186.service", "awg-quick@awg157.service"\].indexOf(action.lookup("unit")) >= 0' <<<"$rule")"

# --- routing block for an existing client config
check "route block" $'# workstation-vpn routing (metric 40): default route in the main table, endpoint pinned to the physical gateway\nTable = off\nPostUp = /usr/local/lib/workstation-vpn/vpn-route up %i 203.0.113.10 40\nPostDown = /usr/local/lib/workstation-vpn/vpn-route down %i 203.0.113.10 40' \
    "$(wv_render_route_block 40 203.0.113.10)"

# --- vpn-route: physical gateway detection (ip mocked)
mock=$(mktemp -d)
cat > "$mock/ip" <<'MOCK'
#!/usr/bin/env bash
if [[ "$*" == "-4 route show default" ]]; then
    echo "default dev awg186 scope link metric 40"
    echo "default via 10.8.0.1 dev tun0 proto static metric 50"
    echo "default via 192.168.1.1 dev eth0 proto dhcp metric 100"
else echo "ip $*" >> "$MOCK_LOG"; fi
MOCK
chmod +x "$mock/ip"
MOCK_LOG="$mock/log" PATH="$mock:$PATH" bin/vpn-route up awg186 203.0.113.10 40
check "vpn-route up: endpoint via physical gw" "ip route replace 203.0.113.10/32 via 192.168.1.1 dev eth0" "$(sed -n 1p "$mock/log")"
check "vpn-route up: default via tunnel" "ip route replace default dev awg186 metric 40" "$(sed -n 2p "$mock/log")"
rm -rf "$mock"

# --- vpn-switch: one server at a time (systemctl, curl, notify-send mocked)
sw=$(mktemp -d)
mkdir -p "$sw/bin" "$sw/cfg/workstation-vpn" "$sw/data" "$sw/state"
printf 'SERVER_SSH=a\nSERVER_ENDPOINT=1.1.1.1:1\nVPN_NAME=awg186\nVPN_LABEL=186\n' > "$sw/cfg/workstation-vpn/site.env"
printf 'SERVER_SSH=b\nSERVER_ENDPOINT=2.2.2.2:1\nVPN_NAME=awg157\nVPN_LABEL=157\n' > "$sw/cfg/workstation-vpn/157.env"
cat > "$sw/bin/systemctl" <<'MOCK'
#!/usr/bin/env bash
st="$SW_STATE"; unit="${@: -1}"
case "$1" in
    is-active) [[ -e "$st/$unit" ]] && { [[ "$2" == -q ]] || echo active; exit 0; } || { [[ "$2" == -q ]] || echo inactive; exit 3; } ;;
    start) echo "start $unit" >> "$st/log"; [[ -e "$st/fail-$unit" ]] && exit 1; touch "$st/$unit" ;;
    stop) echo "stop $unit" >> "$st/log"; rm -f "$st/$unit" ;;
esac
MOCK
printf '#!/bin/sh\necho 203.0.113.1\n' > "$sw/bin/curl"
printf '#!/bin/sh\nexit 0\n' > "$sw/bin/notify-send"
chmod +x "$sw/bin/"*
vsw() { SW_STATE="$sw/state" XDG_CONFIG_HOME="$sw/cfg" XDG_DATA_HOME="$sw/data" PATH="$sw/bin:$PATH" bin/vpn-switch "$@"; }
touch "$sw/state/awg-quick@awg186.service"
vsw on 157 >/dev/null
check "switch: on 157 stops 186 first" $'stop awg-quick@awg186.service\nstart awg-quick@awg157.service' "$(cat "$sw/state/log")"
check "switch: remembers 157" "157" "$(cat "$sw/data/workstation-vpn/selected")"
: > "$sw/state/log"
vsw on nope >/dev/null 2>&1; check "switch: unknown name exits 2" "2" "$?"
check "switch: unknown name stops nothing" "" "$(cat "$sw/state/log")"
vsw off >/dev/null
check "switch: off stops the active one" "stop awg-quick@awg157.service" "$(cat "$sw/state/log")"
: > "$sw/state/log"; vsw toggle >/dev/null
check "switch: toggle starts the selected one" "start awg-quick@awg157.service" "$(cat "$sw/state/log")"
vsw off >/dev/null; rm -f "$sw/data/workstation-vpn/selected"; : > "$sw/state/log"; vsw on >/dev/null
check "switch: no selection -> site" "start awg-quick@awg186.service" "$(cat "$sw/state/log")"
echo gone > "$sw/data/workstation-vpn/selected"; vsw off >/dev/null; : > "$sw/state/log"; vsw on >/dev/null
check "switch: stale selection -> site" "start awg-quick@awg186.service" "$(cat "$sw/state/log")"
check "switch: list" $'  157\t157\tawg-quick@awg157.service\tinactive\n* site\t186\tawg-quick@awg186.service\tactive' "$(vsw list)"
vsw off >/dev/null; echo site > "$sw/data/workstation-vpn/selected"; vsw on >/dev/null; : > "$sw/state/log"
touch "$sw/state/fail-awg-quick@awg157.service"
vsw on 157 >/dev/null 2>&1; check "switch: failed start exits 1" "1" "$?"
check "switch: failed start brings the previous one back" $'stop awg-quick@awg186.service\nstart awg-quick@awg157.service\nstart awg-quick@awg186.service' "$(cat "$sw/state/log")"
check "switch: failed start keeps the previous selection" "site" "$(cat "$sw/data/workstation-vpn/selected")"
rm -rf "$sw"

# --- icon label font size shrinks with label length
check "icon: 3 chars" "6.6" "$(wv_icon_font_size 186)"
check "icon: 4 chars" "5.2" "$(wv_icon_font_size VPN1)"
check "icon: 2 chars" "8" "$(wv_icon_font_size NL)"

# --- client name validation (goes into a remote command and a config comment)
wv_valid_name "pc-1.home_2" && r=ok || r=bad; check "name: valid" ok "$r"
wv_valid_name 'pc; rm -rf /' && r=ok || r=bad; check "name: invalid" bad "$r"

# --- syntax of the shipped programs
for f in bin/vpn-switch bin/vpn-route install.sh uninstall.sh; do
    bash -n "$f" 2>/dev/null && r=ok || r=bad; check "syntax: $f" ok "$r"
done
python3 -m py_compile bin/vpn-tray 2>/dev/null && r=ok || r=bad; check "syntax: bin/vpn-tray" ok "$r"
python3 -B tests/tray_test.py > /dev/null 2>&1 && r=ok || r=bad; check "tray: tests/tray_test.py" ok "$r"

echo; [[ $fails -eq 0 ]] && echo "all passed" || { echo "$fails failed"; exit 1; }
