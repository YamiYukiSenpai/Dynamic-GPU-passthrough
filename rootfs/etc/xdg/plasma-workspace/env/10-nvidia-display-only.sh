# Sourced by Plasma before KWin starts.
# Desktop rendering + desktop apps: non-NVIDIA GPUs only.
# KWin may also light up monitors plugged into the NVIDIA GPU (scanout only, the
# frames are rendered on the primary GPU). The libvirt hook makes KWin let go of
# it before a VM takes the card, so it stays free for CUDA / VM passthrough.

# by-path links, not /dev/dri/cardN: KWin resolves them on every udev event, so the
# NVIDIA card is still recognized when it comes back from a VM with a new cardN.
# The list is ':'-separated, so the colons in PCI addresses are escaped as '\:'.
kwin_path() { printf '/dev/dri/by-path/pci-%s-card' "$(printf '%s' "$1" | sed 's/:/\\:/g')"; }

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
    kwin_cards="${kwin_cards:+$kwin_cards:}$(kwin_path "$addr")"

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
    # quits if its primary GPU is removed. Taken from the PCI bus rather than DRM, so
    # they're listed even if the driver is unloaded (a VM has the card) at login.
    for dev in /sys/bus/pci/devices/*; do
        [ "$(cat "$dev/vendor" 2>/dev/null)" = "0x10de" ] || continue
        case "$(cat "$dev/class" 2>/dev/null)" in 0x03*) ;; *) continue ;; esac   # display controllers only
        kwin_cards="$kwin_cards:$(kwin_path "${dev##*/}")"
    done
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
