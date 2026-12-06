#!/bin/bash
# Kian OS CI — turn the serial transcript of scripts/ci-boot-test.sh into a
# plain verdict: does login (and the KDE desktop) actually work on this ISO?
#
# Usage: bash scripts/ci-login-verdict.sh <transcript> [<boot-test-summary>]
# Writes a Markdown report to stdout (the workflow appends it to
# $GITHUB_STEP_SUMMARY) and exits 0 when login works, 1 when it does not.
# Every line below is derived from markers the boot test really printed —
# nothing is assumed.
set -uo pipefail

TRANSCRIPT="${1:-}"
SUMMARY="${2:-}"

if [[ -z "$TRANSCRIPT" || ! -s "$TRANSCRIPT" ]]; then
    echo "## Kian OS login check"
    echo
    echo "**Verdict: NOT CHECKED** — the serial transcript is missing or empty,"
    echo "so nothing about login can be claimed."
    exit 1
fi

has() { grep -q -- "$1" "$TRANSCRIPT"; }

stage_boot=FAIL
stage_login=FAIL
stage_desktop=FAIL
stage_shell=FAIL
verify_exit=""

has "=== BOOT_OK" && stage_boot=PASS
has "=== LOGIN_OK" && stage_login=PASS
has "=== DESKTOP_OK" && stage_desktop=PASS
has "=== POWEROFF_OK" && stage_shell=PASS
verify_exit="$(sed -n 's/.*=== VERIFY_COMMANDS_EXIT: \([0-9]*\) ===.*/\1/p' "$TRANSCRIPT" | tail -1)"
[[ "$verify_exit" == "0" ]] || stage_shell=FAIL

fail_reason=""
has "=== BOOT_FAIL" && fail_reason="the ISO never reached the serial login prompt"
[[ -z "$fail_reason" ]] && has "LOGIN_FAIL" && fail_reason="the login prompt appeared but the kian shell session never started"
[[ -z "$fail_reason" ]] && has "=== DESKTOP_FAIL" && fail_reason="login worked but the graphical session (sddm/Plasma) did not come up"
[[ -z "$fail_reason" ]] && [[ "$verify_exit" != "0" ]] && fail_reason="login worked but the in-system verification failed (exit ${verify_exit:-?})"

verdict_ok=0
if [[ "$stage_boot" == PASS && "$stage_login" == PASS && "$stage_desktop" == PASS && "$stage_shell" == PASS ]]; then
    verdict_ok=1
fi

{
    echo "## Kian OS login check"
    echo
    if [[ "$verdict_ok" -eq 1 ]]; then
        echo "**Verdict: LOGIN AND DESKTOP WORK** — the ISO booted, kian logged in on the serial console, sddm and plasmashell came up, and every in-system check passed."
    else
        echo "**Verdict: LOGIN AND DESKTOP DO NOT WORK** — ${fail_reason:-one of the stages below failed}."
    fi
    echo
    echo "| Stage | Result | What it means |"
    echo "| --- | --- | --- |"
    echo "| Boot to login prompt | ${stage_boot} | the kernel and systemd bring up the live system |"
    echo "| Serial login as kian | ${stage_login} | kian/kian gets a real bash session |"
    echo "| Graphical session | ${stage_desktop} | sddm is active and Plasma is running |"
    echo "| In-system checks | ${stage_shell} | verify-commands.sh exit ${verify_exit:-?} (identity, tools, desktop layout, shutdown) |"
    echo
    if [[ -n "$SUMMARY" && -s "$SUMMARY" ]]; then
        echo "Boot test summary:"
        echo '```'
        cat "$SUMMARY"
        echo '```'
    fi
    desktop_fails="$(grep -E 'CHECK_FAIL: desktop:' "$TRANSCRIPT" | sed 's/^[[:space:]]*//' | head -12)"
    if [[ -n "$desktop_fails" ]]; then
        echo
        echo "Desktop layout failures (the \"Error loading Applet\" class of bug):"
        echo '```'
        printf '%s\n' "$desktop_fails"
        echo '```'
    fi
} | tee "${KIAN_VERDICT_OUT:-/dev/null}"

if [[ "$verdict_ok" -eq 1 ]]; then
    exit 0
fi
exit 1
