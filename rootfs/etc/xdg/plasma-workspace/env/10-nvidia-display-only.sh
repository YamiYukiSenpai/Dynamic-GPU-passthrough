# Sourced by Plasma before KWin starts.
# Desktop rendering + desktop apps: non-NVIDIA GPUs only.
# KWin may also light up monitors plugged into the NVIDIA GPU (scanout only, the
# frames are rendered on the primary GPU). The libvirt hook makes KWin let go of
# it before a VM takes the card, so it stays free for CUDA / VM passthrough.

# Plain /dev/dri/cardN paths only - no /dev/dri/by-path links. KWin keeps each card's
# handle under the exact path given here, but on a udev "remove" it looks it up by the
# device's own /dev/dri/cardN name, so a card listed by any other path is never closed.

kwin_cards=""
render_node=""
render_vendor=""
for card in /sys/class/drm/card[0-9]*; do
    case "${card##*/}" in *-*) continue ;; esac          # skip connectors (card1-DP-1)
    [ -r "$card/device/vendor" ] || continue
    vendor="$(cat "$card/device/vendor")"
    [ "$vendor" = "0x10de" ] && continue   # NVIDIA
    addr="$(basename "$(readlink -f "$card/device")")"
    case "$addr" in *:*) ;; *) continue ;; esac          # skip non-PCI (simpledrm)
    kwin_cards="${kwin_cards:+$kwin_cards:}/dev/dri/${card##*/}"

    # First non-NVIDIA render node, for video decoding
    if [ -z "$render_node" ]; then
        for r in "$card"/device/drm/renderD*; do
            [ -e "$r" ] && render_node="/dev/dri/${r##*/}" && render_vendor="$vendor" && break
        done
    fi
done

# Only restrict if a non-NVIDIA GPU exists - otherwise keep a usable desktop
if [ -n "$kwin_cards" ]; then
    # NVIDIA cards go after the rest: KWin's primary GPU is the first entry, and KWin
    # quits if its primary GPU is removed. The NVIDIA card's number changes when its
    # driver reloads after a VM (card1 -> card0), and KWin only takes back a card whose
    # path is listed - so list every cardN that isn't a non-NVIDIA card. Numbers that
    # don't exist at login are skipped by KWin; the card is picked up when it appears.
    if grep -qs '^0x10de$' /sys/bus/pci/devices/*/vendor; then
        n=0
        while [ $n -le 15 ]; do
            c="/sys/class/drm/card$n"
            if [ ! -e "$c" ] || [ "$(cat "$c/device/vendor" 2>/dev/null)" = "0x10de" ]; then
                kwin_cards="$kwin_cards:/dev/dri/card$n"
            fi
            n=$((n + 1))
        done
    fi
    export KWIN_DRM_DEVICES="$kwin_cards"

    # Filter Vulkan drivers by manifest name instead of listing absolute paths
    # snaps see their own /usr, so host paths leave them with zero drivers ("Failed to create surface for any enabled backend")
    export VK_LOADER_DRIVERS_DISABLE='*nvidia*'

    # EGL can't exclude by name, so build a per-session folder of the
    # non-NVIDIA vendor files and point __EGL_VENDOR_LIBRARY_DIRS at it.
    # Not __EGL_VENDOR_LIBRARY_FILENAMES: it overrides the folder that snap
    # launchers set, and its host paths don't exist inside snaps ("No provider
    # of eglGetPlatformDisplayEXT found").
    if [ -n "$XDG_RUNTIME_DIR" ]; then
        egl_dir="$XDG_RUNTIME_DIR/egl_vendor.d"
        rm -rf "$egl_dir" && mkdir -p "$egl_dir"
        for f in /usr/share/glvnd/egl_vendor.d/*.json; do
            [ -e "$f" ] || continue
            case "${f##*/}" in *nvidia*) continue ;; esac
            ln -s "$f" "$egl_dir/"
        done
        export __EGL_VENDOR_LIBRARY_DIRS="$egl_dir"
    fi

    export __GLX_VENDOR_LIBRARY_NAME=mesa

    # Video decoding (VA-API/VDPAU). Firefox-based browsers otherwise use the
    # first render node, which can be the NVIDIA card (their "RDD Process").
    if [ -n "$render_node" ]; then
        export MOZ_DRM_DEVICE="$render_node"
        case "$render_vendor" in
            0x1002) export LIBVA_DRIVER_NAME=radeonsi VDPAU_DRIVER=radeonsi ;;   # AMD
            0x8086) export LIBVA_DRIVER_NAME=iHD ;;                              # Intel
        esac
    fi
fi
