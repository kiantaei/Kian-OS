# Kian OS 0.5.1 — Verification checklist

The migration requirements define 11 checks. Kian OS verifies them in two
ways: **automated CI evidence** (real QEMU boot test, logs and screenshots are
uploaded as artifacts) and **manual VM verification** (VMware is the primary
target). This file maps every requirement to its evidence and states honestly
what is verified where.

## Automated evidence (every commit, on every branch)

Three workflows in `.github/workflows`:

- `build-iso.yml` — builds the ISO with archiso in an `archlinux:base-devel`
  container, runs the real disk-install test and publishes the ISO to Releases
  (rolling `latest` + per-tag). Runs on every commit, every tag, every PR.
- `check-login.yml` — starts automatically on each of those builds, boots the
  ISO it produced in QEMU, logs in over the serial console as `kian` / `kian`,
  waits for SDDM + Plasma, runs `/usr/local/share/kian-ci/verify-commands.sh`
  inside the booted OS, captures desktop screenshots, and prints
  **LOGIN AND DESKTOP WORK** / **LOGIN AND DESKTOP DO NOT WORK** in the run
  summary. The run is red when login does not work.
- `cleanup-artifacts.yml` — daily cron at 03:00 UTC; deletes Actions
  artifacts older than 7 days, always keeping the newest 6 and the newest per
  workflow. Release assets (the published ISOs) are never deleted.

Artifacts per run: `kian-os-0.5.1-x86_64.iso`, `.sha256`, serial transcript,
boot-test summary, login verdict, desktop screenshots.

## The 11-point checklist

| # | Requirement | Evidence |
|---|---|---|
| 1 | Boots into a real Linux kernel (not a lookalike) | CI: QEMU reaches the serial `kian-os login:` prompt; `uname -r` printed inside the booted system; GRUB (UEFI) / syslinux (BIOS) menus ship in the ISO |
| 2 | Login screen with a real user account | CI: real PAM login `kian`/`kian` over serial; LightDM greeter on logout (manual); root account locked |
| 3 | Desktop starts (real X session) | CI: `systemctl is-active lightdm`, `pgrep Xorg`, `pgrep xfce4-session` + desktop screenshot |
| 4 | Taskbar works | CI: live xfconf check proves the panel is docked bottom (`p=12`) and the desktop **screenshot** (CI artifact) shows the 44px Kian taskbar with the Start button, systray and clock; manual: click = focus/minimize, right-click menu, calendar flyout |
| 5 | Terminal runs real commands | CI: `bash --version`, GNU coreutils used throughout the verify script inside the booted OS |
| 6 | pacman really installs packages | CI: `pacman -Sy` + real `pacman -S tree` over the network inside the booted OS (`CHECK_PASS`/`CHECK_NET_FAIL` honestly reported) |
| 7 | GCC compiles and runs code | CI: compiles + executes a C program and a C++ program inside the booted OS |
| 8 | Python executes | CI: `python3 -c 'print(6*7)'` → `42` inside the booted OS |
| 9 | Real filesystem hierarchy | CI: `/home/kian/Desktop`, `Documents`, `Downloads` exist; write/read test in the home directory; `/`, `/etc`, `/usr`, `/var` present |
| 10 | Applications launch from the desktop | CI screenshot shows the desktop with registered apps; manual: Xenox, Terminal, Files, Notepad, Calculator, Settings, Task Manager launch via .desktop entries |
| 11 | Shutdown & reboot work | CI: `sudo systemctl poweroff` cleanly exits QEMU; manual: XFCE power actions (reboot/shutdown) for the active session |

## Known limits (honest)

- The CI boot test runs under TCG emulation (no KVM on runners) — it proves
  correctness, not boot speed.
- The pacman network check can legitimately report `CHECK_NET_FAIL` if the
  Arch mirrors are unreachable from the runner; the rest of the checks are
  network-independent.
- Deep GUI interaction (drag, per-app dialogs) is not automatable in CI;
  the desktop screenshot plus service checks are the automated evidence, and
  the rest is a 2-minute manual pass in VMware.
