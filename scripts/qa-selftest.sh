#!/bin/bash
# Kian OS — repository self-test, runnable anywhere (CI and locally).
#
# Covers the failures that shipped dead before: non-executable entry points,
# the invalid panel containment id, the desktop guard's repair/seed paths and
# the login-verdict gate. No ISO, no QEMU, no network: every case is a temp
# directory and a fixture transcript. Run: bash scripts/qa-selftest.sh
set -uo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT" || exit 1
AIR=archiso/kian/airootfs
GUARD=$AIR/usr/local/bin/kian-desktop-guard
SKEL=$AIR/etc/skel/.config/plasma-org.kde.plasma.desktop-appletsrc
VERDICT=scripts/ci-login-verdict.sh
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
fails=0
pass() { printf 'ok   %s\n' "$1"; }
fail() { printf 'FAIL %s\n' "$1"; fails=$((fails + 1)); }

echo "== entry points =="
while IFS=' ' read -r mode path; do
    [ "$mode" = 100755 ] && pass "git mode 755: $path" \
        || fail "git mode $mode (want 100755): $path"
done < <(git ls-files -s "$AIR/usr/local/bin/" | awk '{print $1, $4}')
for d in "$AIR"/etc/xdg/autostart/*.desktop; do
    for p in $(grep -hoE '^(Exec|TryExec)=[^ ]*' "$d" | cut -d= -f2); do
        case $p in
            /*) [ -x "$AIR$p" ] && pass "$(basename "$d") -> $p" \
                    || fail "$(basename "$d") runs $p, missing or not executable" ;;
        esac
    done
done

echo "== plasma layout =="
grep -qE '^plugin=org\.kde\.panel$' "$SKEL" \
    && pass "skel has panel containment plugin=org.kde.panel" \
    || fail "skel has no plugin=org.kde.panel"
grep -qE '^plugin=org\.kde\.plasma\.private\.panel' "$SKEL" \
    && fail "skel still carries the invalid containment id" \
    || pass "skel carries no invalid containment id"

echo "== desktop guard =="
mkdir -p "$TMP/plasmoids/org.kde.plasma.icontasks" "$TMP/plasmoids/org.kde.plasma.digitalclock"
for p in "$TMP"/plasmoids/*/; do echo '{"Id":"x"}' > "$p/metadata.json"; done
guard() {
    HOME="$1" KIAN_DESKTOP_GUARD_DELAY=0 KIAN_DESKTOP_GUARD_SETTLE=0 \
        KIAN_SKEL_APPLETSRC="${2:-$SKEL}" KIAN_PLASMOIDS_DIR="$TMP/plasmoids" \
        bash "$GUARD" >"$TMP/guard.log" 2>&1
}
layout() {
    mkdir -p "$1/.config"
    cat >"$1/.config/plasma-org.kde.plasma.desktop-appletsrc"
}

mkdir -p "$TMP/bad"
layout "$TMP/bad" <<'EOF'
[Containments][1]
plugin=org.kde.plasma.folder

[Containments][2]
plugin=org.kde.plasma.private.panel

[Containments][2][Applets][3]
plugin=org.kde.plasma.icontasks

[Containments][2][Applets][5]
plugin=org.kde.plasma.goneapplet

[Containments][2][Applets][6]
plugin=org.kde.plasma.digitalclock

[Containments][2][General]
AppletOrder=3;5;6
EOF
guard "$TMP/bad"
bad=$TMP/bad/.config/plasma-org.kde.plasma.desktop-appletsrc
panel=$(awk '/^\[Containments\]\[2\]$/{f=1;next} /^\[/{f=0} f&&/^plugin=/{print;exit}' "$bad")
[ "$panel" = "plugin=org.kde.panel" ] \
    && pass "guard repairs the panel containment id" \
    || fail "guard did not repair the panel containment id (got: ${panel:-none})"
grep -q 'goneapplet' "$bad" \
    && fail "guard left an applet with no installed package" \
    || pass "guard prunes the applet with no installed package"
grep -qx 'AppletOrder=3;6' "$bad" \
    && pass "guard removes the pruned applet from AppletOrder" \
    || fail "AppletOrder not cleaned (got: $(grep AppletOrder "$bad"))"

cp "$bad" "$TMP/before"
guard "$TMP/bad"
cmp -s "$TMP/before" "$bad" \
    && pass "guard is idempotent on a repaired layout" \
    || fail "guard rewrote a layout that was already good"

mkdir -p "$TMP/fresh"
guard "$TMP/fresh"
grep -qE '^plugin=org\.kde\.panel$' "$TMP/fresh/.config/plasma-org.kde.plasma.desktop-appletsrc" 2>/dev/null \
    && pass "guard seeds a home that has no ~/.config yet" \
    || fail "guard did not seed a home with no ~/.config"

mkdir -p "$TMP/keep/.config"
layout "$TMP/keep" <<'EOF'
[Containments][1]
plugin=org.kde.plasma.folder

[Containments][2]
plugin=org.kde.panel
EOF
cp "$TMP/keep/.config/plasma-org.kde.plasma.desktop-appletsrc" "$TMP/keep.before"
printf '[Containments][1]\nplugin=org.kde.plasma.folder\n' >"$TMP/broken-skel"
guard "$TMP/keep" "$TMP/broken-skel"
cmp -s "$TMP/keep.before" "$TMP/keep/.config/plasma-org.kde.plasma.desktop-appletsrc" \
    && pass "guard refuses to re-seed from an unusable layout" \
    || fail "guard replaced a good layout with an unusable one"

echo "== login verdict =="
verdict() { bash "$VERDICT" "$1" >"$TMP/v.out" 2>&1; echo $?; }
printf '=== BOOT_OK ===\n=== LOGIN_OK ===\n=== DESKTOP_OK ===\n=== VERIFY_COMMANDS_EXIT: 0 ===\n=== POWEROFF_OK ===\n' >"$TMP/good.txt"
[ "$(verdict "$TMP/good.txt")" -eq 0 ] \
    && pass "verdict: complete pass -> exit 0" \
    || fail "verdict: complete pass did not exit 0"
grep -q 'LOGIN AND DESKTOP WORK' "$TMP/v.out" \
    && pass "verdict: prints LOGIN AND DESKTOP WORK" \
    || fail "verdict: did not print the WORK verdict"
printf '=== BOOT_OK ===\n=== LOGIN_OK ===\n=== DESKTOP_FAIL ===\n=== VERIFY_COMMANDS_EXIT: 3 ===\n' >"$TMP/deskfail.txt"
[ "$(verdict "$TMP/deskfail.txt")" -ne 0 ] \
    && pass "verdict: desktop failure -> non-zero" \
    || fail "verdict: desktop failure exited 0"
printf '=== BOOT_OK ===\n=== LOGIN_OK ===\n=== DESKTOP_OK ===\n=== POWEROFF_OK ===\n' >"$TMP/noverify.txt"
[ "$(verdict "$TMP/noverify.txt")" -ne 0 ] \
    && pass "verdict: missing in-system result -> non-zero" \
    || fail "verdict: missing in-system result exited 0"
: >"$TMP/empty.txt"
[ "$(verdict "$TMP/empty.txt")" -ne 0 ] \
    && pass "verdict: empty transcript -> non-zero" \
    || fail "verdict: empty transcript exited 0"
[ "$(verdict "$TMP/absent.txt")" -ne 0 ] \
    && pass "verdict: missing transcript -> non-zero" \
    || fail "verdict: missing transcript exited 0"

echo "== workflow syntax =="
for f in .github/workflows/*.yml; do
    python3 -c 'import sys, yaml; yaml.safe_load(open(sys.argv[1]))' "$f" 2>/dev/null \
        && pass "yaml parses: $f" || fail "yaml broken: $f"
done
for f in scripts/*.sh "$AIR"/usr/local/bin/* "$AIR"/usr/local/share/kian-ci/verify-commands.sh; do
    bash -n "$f" 2>/dev/null && pass "bash -n: $f" || fail "bash -n: $f"
done

echo
[ "$fails" -eq 0 ] && { echo "PASS: all self-tests passed"; exit 0; }
echo "FAIL: $fails self-test(s) failed"
exit 1
