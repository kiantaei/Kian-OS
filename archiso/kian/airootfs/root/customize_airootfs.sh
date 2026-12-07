#!/bin/bash
# Kian OS — chroot customization run by mkarchiso AFTER the packages are
# installed (deprecated-but-supported archiso hook: files placed here can
# patch package-owned files, which the plain airootfs overlay cannot — the
# overlay is copied BEFORE pacstrap).
set -e

# 1) Keep the ISO under GitHub Releases' hard 2 GiB asset cap.
#    The package list intentionally omits linux-firmware, but pacman still
#    pulls it into the airootfs through the dependency closure. Virtual
#    machines (VMware is the primary target, QEMU the CI runner) need none of
#    these blobs; the INSTALLED system gets full linux-firmware from
#    kian-install's own package list. Delete it from the live root only.
if [ -d /usr/lib/firmware ]; then
    echo "[kian-customize] removing /usr/lib/firmware from the live root (size; installed systems install it via kian-install)"
    rm -rf /usr/lib/firmware
fi

# 2) More live-root slimming for the same 2 GiB cap: man pages, package
#    docs, localized KDE help and non-English locales are dead weight on a
#    live medium (the installed system installs everything normally via
#    kian-install's pacstrap, which is not affected by any of this).
echo "[kian-customize] stripping man pages, docs, localized help and non-English locales from the live root"
rm -rf /usr/share/man/* /usr/share/doc/* /usr/share/gtk-doc \
       /usr/share/help/* /usr/share/qt6/translations/* 2>/dev/null || true
if [ -d /usr/share/locale ]; then
    find /usr/share/locale -mindepth 1 -maxdepth 1 -type d ! -name 'en*' \
        -exec rm -rf {} + 2>/dev/null || true
fi
if [ -d /usr/lib/chromium/locales ]; then
    find /usr/lib/chromium/locales -name '*.pak' ! -name 'en-US.pak' \
        ! -name '*.pak.info' -delete 2>/dev/null || true
    echo "[kian-customize] Chromium: non-English locale packs removed"
fi

# 3) Purple Kian SDDM greeter: the Plasma 6 breeze theme's background is a
#    package-owned file, so it is patched here (after pacstrap) instead of
#    being overlaid (which pacstrap would overwrite).
SDDM_CONF=/usr/share/sddm/themes/breeze/theme.conf
KIAN_WALLPAPER=/usr/share/backgrounds/kian/kian-wallpaper.png
if [ -f "$SDDM_CONF" ] && [ -f "$KIAN_WALLPAPER" ]; then
    if grep -q '^background=' "$SDDM_CONF"; then
        sed -i "s|^background=.*|background=$KIAN_WALLPAPER|" "$SDDM_CONF"
    else
        printf '\nbackground=%s\n' "$KIAN_WALLPAPER" >>"$SDDM_CONF"
    fi
    echo "[kian-customize] SDDM breeze theme now shows the Kian Nightscape wallpaper"
fi

exit 0
