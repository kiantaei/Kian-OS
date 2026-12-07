#!/bin/bash
# Kian OS 0.5.1 "Nightscape" — Linux-based ISO build script (KDE Plasma).
#
# Builds a bootable ISO (BIOS + UEFI) with archiso from the profile in
# archiso/kian. Requirements:
#   * an Arch Linux host (or container), or any host with mkarchiso
#   * packages: archiso grub syslinux mtools dosfstools  (CI installs them)
#
# Usage:
#   sudo ./build.sh                      # build ISO into ./build/out
#   ./build.sh --check                   # only run profile sanity checks
#   KIAN_KEEP_WORK=1 sudo ./build.sh     # keep build/work between runs
#                                        # (resume a failed build; a finished
#                                        # build's work dir makes mkarchiso
#                                        # skip everything silently)
#
# The full mkarchiso output is always saved to build/out/mkarchiso.log.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROFILE="${ROOT}/archiso/kian"
WORK="${ROOT}/build/work"
OUT="${ROOT}/build/out"
LOG="${OUT}/mkarchiso.log"

say() { printf '\033[1;34m[kian-build]\033[0m %s\n' "$*"; }
die() { printf '\033[1;31m[kian-build] ERROR:\033[0m %s\n' "$*" >&2; exit 1; }

# ---- sanity checks ----------------------------------------------------------
[[ -d "${PROFILE}" ]] || die "profile not found: ${PROFILE}"

say "checking profile scripts ..."
bash -n "${PROFILE}/profiledef.sh" || die "profiledef.sh has syntax errors"
bash -n "${ROOT}/scripts/ci-boot-test.sh" 2>/dev/null || true

if [[ "${1:-}" == "--check" ]]; then
    say "syntax checks passed (no ISO built)"
    exit 0
fi

command -v mkarchiso >/dev/null 2>&1 || die "mkarchiso not found. Install: pacman -S archiso grub syslinux (Windows: see build.ps1)"
[[ $(id -u) -eq 0 ]] || die "mkarchiso needs root: run with sudo"

# ---- remove a stale work directory ------------------------------------------
# mkarchiso's _run_once silently skips every build step whose marker file
# already exists in the work directory. A build/work left over from a
# previous finished build therefore makes the whole build phase a silent
# no-op: mkarchiso validates the profile, exits 0 and out/ stays empty.
# Wipe it on every run unless the caller explicitly wants resume mode.
if [[ -d "${WORK}" && "${KIAN_KEEP_WORK:-0}" != "1" ]]; then
    say "removing stale work directory ${WORK} (set KIAN_KEEP_WORK=1 to resume an interrupted build)"
    rm -rf -- "${WORK}"
fi

# ---- host pre-flight (WSL / fresh Arch installs) ----------------------------
# The build peaks around 10 GiB (package bootstrap + airootfs copy + squashfs
# + ISO image); fail up front instead of dying half-way in pacstrap.
free_kib="$(df -Pk -- "${ROOT}" | awk 'NR==2 {print $4}')"
if [[ ! "${free_kib}" =~ ^[0-9]+$ ]] || (( free_kib < 10*1024*1024 )); then
    die "only ${free_kib:-?} KiB free on ${ROOT} — the build needs about 10 GiB. Free some space and retry (on WSL also check the Windows drive hosting the VHDX)."
fi

# A fresh WSL Arch install often has an uninitialized pacman keyring, which
# makes pacstrap fail on every package signature. Initialize it once here.
if command -v pacman-key >/dev/null 2>&1 && ! pacman-key --list-keys >/dev/null 2>&1; then
    say "pacman keyring is not initialized — running pacman-key --init && pacman-key --populate archlinux"
    pacman-key --init || die "pacman-key --init failed"
    pacman-key --populate archlinux || die "pacman-key --populate archlinux failed"
fi

# ---- vendor the kianinstall fork -------------------------------------------
# The ISO ships Kian's own fork of archinstall pinned to a commit, vendored
# into the image at /opt/kianinstall so the installer works offline. The copy
# into the profile is build-time only: it is removed again when this script
# exits, so the git tree stays clean. (The CI workflow vendors with the same
# script before calling mkarchiso directly.)
say "vendoring the kianinstall fork (pinned commit) ..."
mkdir -p "${WORK}"
bash "${ROOT}/scripts/vendor-kianinstall.sh" "${PROFILE}" "${WORK}" \
    || say "kianinstall fork not vendored — the ISO falls back to pacman's archinstall"
say "vendoring the Apple Color Emoji font (iOS-style emojis) ..."
bash "${ROOT}/scripts/vendor-apple-emoji.sh" "${PROFILE}" "${WORK}" \
    || say "Apple Color Emoji not vendored — the ISO falls back to Noto Color Emoji"
cleanup_vendor() {
    bash "${ROOT}/scripts/vendor-kianinstall.sh" --clean "${PROFILE}"
    bash "${ROOT}/scripts/vendor-apple-emoji.sh" --clean "${PROFILE}"
}
trap cleanup_vendor EXIT

say "building Kian OS ISO (this downloads Arch packages; takes a while) ..."
mkdir -p "${OUT}"
set +e
mkarchiso -v -w "${WORK}" -o "${OUT}" "${PROFILE}" 2>&1 | tee "${LOG}"
mk_status="${PIPESTATUS[0]}"
set -e

if (( mk_status != 0 )); then
    echo >&2
    die "mkarchiso FAILED (exit code ${mk_status}). Full log: ${LOG}
Common WSL/root causes:
  - pacman keyring:  pacman-key --init && pacman-key --populate archlinux
  - clock skew:      check 'date'; on Windows run 'wsl --shutdown' and reopen,
                     or 'timedatectl set-ntp true'
  - disk space:      df -h ${ROOT} /tmp
  - stale archiso:   pacman -Syu --needed archiso"
fi

ISO="$(find "${OUT}" -maxdepth 1 -type f -name '*.iso' -print -quit 2>/dev/null || true)"
if [[ -z "${ISO}" ]]; then
    die "mkarchiso exited 0 but produced NO ISO (full log: ${LOG}).
Every build step was skipped by its work-directory marker — this happens when
build/work is left over from a finished build while KIAN_KEEP_WORK=1 was set.
Remove ${WORK} and rebuild."
fi

say "done. artifacts:"
ls -lh "${OUT}"

( cd "${OUT}" && sha256sum "$(basename "${ISO}")" > "$(basename "${ISO}").sha256" )
say "sha256: $(cat "${OUT}/"*.iso.sha256)"
