#!/bin/bash
# Vendor the Apple Color Emoji font (iOS-style emojis) into an archiso
# profile's airootfs so the whole Kian OS desktop renders emojis like iOS.
#
# The font is not in any pacman repository (it is Apple-proprietary, built
# for Linux by the samuelngs/apple-emoji-ttf project). It is therefore
# DOWNLOADED AT BUILD TIME from a pinned release (like the kianinstall
# vendoring) and never committed to this repository.
#
#   scripts/vendor-apple-emoji.sh <profile-dir> <work-dir>   # vendor
#   scripts/vendor-apple-emoji.sh --clean <profile-dir>      # remove the copy
#
# Honest degradation: on any download/checksum failure the script warns and
# exits 0 — the ISO then falls back to Noto Color Emoji (noto-fonts-emoji)
# through the same fontconfig rules. Callers do not need to treat this as
# fatal.
set -uo pipefail

FONT_TAG="macos-26-20260722-484daf4e"
FONT_URL_PINNED="https://github.com/samuelngs/apple-emoji-ttf/releases/download/${FONT_TAG}/AppleColorEmoji-Linux.ttf"
FONT_URL_LATEST="https://github.com/samuelngs/apple-emoji-ttf/releases/latest/download/AppleColorEmoji-Linux.ttf"
# sha256 of AppleColorEmoji-Linux.ttf at the pinned release (verified when
# the build was wired up; a mismatch means the asset changed — refuse it).
FONT_SHA256="e37c7af6265ac4a0af6d57bc65e86109a776d9966e8343334557f63da482516f"
FONT_DST_REL="usr/share/fonts/TTF/AppleColorEmoji.ttf"

say() { printf '\033[1;34m[kian-vendor-emoji]\033[0m %s\n' "$*"; }

ACTION=""
PROFILE=""
WORK=""
if [[ "${1:-}" == "--clean" ]]; then
    ACTION="--clean"
    PROFILE="${2:-}"
else
    PROFILE="${1:-}"
    WORK="${2:-}"
fi

if [[ "$ACTION" == "--clean" ]]; then
    [[ -n "$PROFILE" ]] || { echo "usage: $0 --clean <profile-dir>" >&2; exit 1; }
    rm -f "${PROFILE}/airootfs/${FONT_DST_REL}"
    exit 0
fi

[[ -n "$PROFILE" && -n "$WORK" ]] || { echo "usage: $0 <profile-dir> <work-dir>" >&2; exit 1; }
[[ -d "$PROFILE" ]] || { echo "profile not found: $PROFILE" >&2; exit 1; }

FONT_DST="${PROFILE}/airootfs/${FONT_DST_REL}"
FONT_CACHE_DIR="${WORK}/apple-emoji-cache"
FONT_CACHE="${FONT_CACHE_DIR}/AppleColorEmoji-${FONT_TAG}.ttf"

mkdir -p "${FONT_CACHE_DIR}" "$(dirname "${FONT_DST}")"

# Reuse the cached download when it is intact.
if [[ -f "${FONT_CACHE}" ]] && echo "${FONT_SHA256}  ${FONT_CACHE}" | sha256sum --check --status 2>/dev/null; then
    say "using the cached Apple Color Emoji font"
else
    ok=0
    for url in "${FONT_URL_PINNED}" "${FONT_URL_LATEST}"; do
        say "downloading Apple Color Emoji (${FONT_TAG}) ..."
        if curl -fsSL --retry 2 -o "${FONT_CACHE}.part" "$url" 2>/dev/null \
           && echo "${FONT_SHA256}  ${FONT_CACHE}.part" | sha256sum --check --status 2>/dev/null; then
            mv -f "${FONT_CACHE}.part" "${FONT_CACHE}"
            ok=1
            break
        fi
        say "download failed from $url — trying the next source"
    done
    if [[ "$ok" -ne 1 ]]; then
        rm -f "${FONT_CACHE}.part"
        say "WARNING: Apple Color Emoji could not be downloaded — the ISO falls back to Noto Color Emoji"
        exit 0
    fi
fi

cp -f "${FONT_CACHE}" "${FONT_DST}"
say "vendored Apple Color Emoji font into ${FONT_DST_REL}"
exit 0
