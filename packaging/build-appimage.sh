#!/usr/bin/env bash
# Build a self-contained x86_64 AppImage for Kabs.
#
# What it does:
#   1. Uses the already-built binary in ../build/kabs (run `make build` first).
#   2. Creates a standard AppDir with the binary, desktop file, icon, the Qt
#      QML modules used by Kabs, Qt plugins, Breeze action/status icons, and
#      all non-system shared libraries found by ldd (Qt6, KF6, QtKeychain,
#      FFmpeg, ICU, and other dependencies).
#   3. Writes an AppRun launcher that sets LD_LIBRARY_PATH, QT_PLUGIN_PATH,
#      QML2_IMPORT_PATH/QML_IMPORT_PATH, and XDG_DATA_DIRS to the bundle.
#   4. Downloads appimagetool on first use and creates
#      ../dist/Kabs-<version>-x86_64.AppImage.
#
# Usage: ./packaging/build-appimage.sh
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$ROOT/build-appimage"
APPDIR="$WORK/Kabs.AppDir"
TOOLS="$WORK/tools"
BINARY="$ROOT/build/kabs"
OUTDIR="$ROOT/dist"

# Read the version from the latest git tag (or fall back to 0.0.0).
VERSION="$(git -C "$ROOT" describe --tags --abbrev=0 2>/dev/null \
    | sed 's/^[vV]//' || true)"
VERSION="${VERSION:-0.0.0}"
OUT="$OUTDIR/Kabs-${VERSION}-x86_64.AppImage"

if [ ! -x "$BINARY" ]; then
    echo "error: $BINARY not found. Run 'make build' first." >&2
    exit 1
fi

QMLROOT="$(qtpaths6 --query QT_INSTALL_QML 2>/dev/null || echo /usr/lib64/qt6/qml)"
PLUGROOT="$(qtpaths6 --query QT_INSTALL_PLUGINS 2>/dev/null || echo /usr/lib64/qt6/plugins)"
ICONROOT="${XDG_DATA_DIRS:-/usr/share}"

rm -rf "$APPDIR"
mkdir -p "$APPDIR/usr/bin" "$APPDIR/usr/lib" "$APPDIR/usr/plugins" \
    "$APPDIR/usr/qml" "$APPDIR/usr/share/icons/hicolor/scalable/apps" \
    "$APPDIR/usr/share/applications" "$TOOLS" "$OUTDIR"

# App entry files. The root copies are required by the AppImage spec; the
# usr/share copies let the runtime install them on the host when asked.
install -m 755 "$BINARY" "$APPDIR/usr/bin/kabs"
install -m 644 "$ROOT/resources/kabs.svg" "$APPDIR/kabs.svg"
install -m 644 "$ROOT/resources/kabs.svg" \
    "$APPDIR/usr/share/icons/hicolor/scalable/apps/kabs.svg"
install -m 644 "$ROOT/resources/kabs.desktop" "$APPDIR/kabs.desktop"
install -m 644 "$ROOT/resources/kabs.desktop" \
    "$APPDIR/usr/share/applications/kabs.desktop"

# QML modules imported by Kabs (QtQuick includes Controls/Layouts/Dialogs).
for mod in QtQuick QtQml QtMultimedia QtCore org/kde/kirigami; do
    mkdir -p "$APPDIR/usr/qml/$(dirname "$mod")"
    cp -a "$QMLROOT/$mod" "$APPDIR/usr/qml/$mod"
done

# Qt plugins needed on desktop: windowing (X11/Wayland), images, icons,
# network TLS, input methods, and the FFmpeg multimedia backend.
for plug in platforms generic iconengines imageformats multimedia \
    networkinformation platforminputcontexts tls xcbglintegrations \
    wayland-decoration-client wayland-graphics-integration-client \
    wayland-shell-integration; do
    if [ -d "$PLUGROOT/$plug" ]; then
        cp -a "$PLUGROOT/$plug" "$APPDIR/usr/plugins/$plug"
    fi
done

# Breeze icons so Kirigami action icons still work on desktops that do not
# ship the Breeze theme. Copy the lightweight actions/status groups only.
for theme in breeze breeze-dark; do
    src="/usr/share/icons/$theme"
    if [ -d "$src" ]; then
        mkdir -p "$APPDIR/usr/share/icons/$theme"
        [ -f "$src/index.theme" ] && \
            cp "$src/index.theme" "$APPDIR/usr/share/icons/$theme/"
        for sub in actions status; do
            [ -d "$src/$sub" ] && \
                cp -a "$src/$sub" "$APPDIR/usr/share/icons/$theme/$sub"
        done
    fi
done

# Copy all shared-library dependencies of the binary, plugins, and QML
# modules, except libraries that must come from the host system (glibc,
# graphics drivers/GL, X11/xcb, Wayland, audio servers, systemd, dbus).
# The loop repeats because copied libraries have their own dependencies.
EXCLUDE_RE='^(ld-linux.*|libc\.so.*|libm\.so.*|libdl\.so.*|libpthread\.so.*|librt\.so.*|libresolv\.so.*|libutil\.so.*|libnsl\.so.*|libanl\.so.*|libBrokenLocale.*|libthread_db.*|libnss_.*|libmvec\.so.*|libGL.*|libEGL.*|libOpenGL.*|libGLX.*|libGLdispatch.*|libGLU.*|libdrm.*|libgbm.*|libvulkan.*|libglapi.*|libX11.*|libxcb.*|libXext.*|libXau.*|libXdmcp.*|libXrender.*|libXrandr.*|libXi.*|libXcursor.*|libXfixes.*|libXinerama.*|libXcomposite.*|libXdamage.*|libXtst.*|libXxf86vm.*|libxshmfence.*|libXss.*|libXpresent.*|libXRes.*|libwayland.*|libpulse.*|libasound.*|libpipewire.*|libspa.*|libsystemd.*|libudev.*|libdbus-1.*)$'

collect_libs() {
    local copied=0
    while IFS= read -r sofile; do
        while IFS= read -r libpath; do
            [ -z "$libpath" ] && continue
            local name
            name="$(basename "$libpath")"
            # Skip host-only libraries.
            if [[ "$name" =~ $EXCLUDE_RE ]]; then
                continue
            fi
            if [ ! -e "$APPDIR/usr/lib/$name" ]; then
                cp -L "$libpath" "$APPDIR/usr/lib/$name"
                copied=$((copied + 1))
            fi
        done < <(ldd "$sofile" 2>/dev/null | awk '{ for (i = 1; i <= NF; i++) if ($i ~ /^\//) print $i }' | sort -u)
    done < <(find "$APPDIR" -type f \( -name '*.so' -o -name '*.so.*' -o -path '*/usr/bin/kabs' \))
    echo "$copied"
}

while :; do
    n="$(collect_libs)"
    [ "$n" = "0" ] && break
done

# AppRun launcher: make the bundled libraries, plugins, QML modules, and icon
# themes take priority, then start Kabs and pass through all arguments.
cat > "$APPDIR/AppRun" <<'APPRUN'
#!/bin/sh
HERE="$(dirname "$(readlink -f "$0")")"
export PATH="$HERE/usr/bin:$PATH"
export LD_LIBRARY_PATH="$HERE/usr/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
export QT_PLUGIN_PATH="$HERE/usr/plugins"
export QML_IMPORT_PATH="$HERE/usr/qml"
export QML2_IMPORT_PATH="$HERE/usr/qml"
export XDG_DATA_DIRS="$HERE/usr/share:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
exec "$HERE/usr/bin/kabs" "$@"
APPRUN
chmod 755 "$APPDIR/AppRun"

# Fetch appimagetool once. It is extracted so the script works without FUSE.
TOOL="$TOOLS/appimagetool"
if [ ! -x "$TOOL" ]; then
    echo "Downloading appimagetool..."
    curl -fL --retry 3 -o "$TOOLS/appimagetool.AppImage" \
        "https://github.com/AppImage/AppImageKit/releases/download/continuous/appimagetool-x86_64.AppImage"
    chmod +x "$TOOLS/appimagetool.AppImage"
    (cd "$TOOLS" && ./appimagetool.AppImage --appimage-extract >/dev/null)
    ln -sf "squashfs-root/AppRun" "$TOOL"
fi

# Build the AppImage with xz compression.
ARCH=x86_64 "$TOOL" --no-appstream --comp xz "$APPDIR" "$OUT"
echo "Built: $OUT"
