#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT=$(realpath "$(dirname "${BASH_SOURCE[0]}")/../..")
QT_ROOT=${QT_ROOT:?Set QT_ROOT to the Qt gcc_64 installation prefix}
OUTPUT_DIR=${OUTPUT_DIR:-"${TMPDIR:-/tmp}/scrabble3d-artifacts"}
SMOKE_TEST=${SMOKE_TEST:-1}
TOOLS_DIR=${TOOLS_DIR:-}

VERSION=$(awk '
    /#define VERSION_MAJOR/ { major = $3 }
    /#define VERSION_MINOR/ { minor = $3 }
    /#define VERSION_BUILD/ { build = $3 }
    END {
        if (major == "" || minor == "" || build == "")
            exit 1
        print major "." minor "." build
    }
' "$REPO_ROOT/version.h")

WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/scrabble3d-appimage.XXXXXX")
trap 'rm -rf -- "$WORK_DIR"' EXIT
mkdir -p "$OUTPUT_DIR" "$WORK_DIR/build"

download_checked() {
    local url=$1
    local destination=$2
    local expected_sha256=$3
    local filename
    filename=$(basename "$destination")

    if [[ -n "$TOOLS_DIR" && -f "$TOOLS_DIR/$filename" ]]; then
        cp "$TOOLS_DIR/$filename" "$destination"
    else
        curl -fL --retry 3 --output "$destination" "$url"
    fi
    if ! printf '%s  %s\n' "$expected_sha256" "$destination" | sha256sum --check; then
        printf 'Checksum verification failed for %s\n' "$url" >&2
        exit 1
    fi
    chmod +x "$destination"
}

download_checked \
    https://github.com/linuxdeploy/linuxdeploy/releases/download/continuous/linuxdeploy-x86_64.AppImage \
    "$WORK_DIR/linuxdeploy-x86_64.AppImage" \
    36afdc02a991409fc418c110ecc23b1d0e89b792b437551d64a165c585efb0a1
download_checked \
    https://github.com/linuxdeploy/linuxdeploy-plugin-qt/releases/download/continuous/linuxdeploy-plugin-qt-x86_64.AppImage \
    "$WORK_DIR/linuxdeploy-plugin-qt-x86_64.AppImage" \
    cfc1055b2b9dbc08412b579f20990b7b41a17b61beaa5847dc9477c96c9e9617
download_checked \
    https://github.com/AppImage/appimagetool/releases/download/continuous/appimagetool-x86_64.AppImage \
    "$WORK_DIR/appimagetool-x86_64.AppImage" \
    e8c1169c4af66c3184d7ee110713d4be04befe671fa358e2c1591ee840553b03
download_checked \
    https://github.com/AppImage/type2-runtime/releases/download/continuous/runtime-x86_64 \
    "$WORK_DIR/runtime-x86_64" \
    617aa77314d57c8b8e4fae9c3f0b35af7b30d5529cb69e98f64f92510ed98a46

if [[ ! -x "$QT_ROOT/bin/qmake" ]]; then
    printf 'qmake not found under QT_ROOT=%s\n' "$QT_ROOT" >&2
    exit 1
fi
if [[ ! -d "$QT_ROOT/qml/QtQuick3D" ]]; then
    printf 'Qt Quick3D is missing under QT_ROOT=%s\n' "$QT_ROOT" >&2
    exit 1
fi
for library in libQt6Quick3D.so.6 libQt6ShaderTools.so.6 libQt6QuickTimeline.so.6; do
    if [[ ! -f "$QT_ROOT/lib/$library" ]]; then
        printf 'Required Qt library %s is missing under QT_ROOT=%s; install the qtquick3d, qtshadertools and qtquicktimeline modules\n' "$library" "$QT_ROOT" >&2
        exit 1
    fi
done
if [[ -n $(find -L "$QT_ROOT/qml" -type l -print -quit 2>/dev/null) ]]; then
    printf 'Qt QML files contain broken symbolic links; reinstall Qt under QT_ROOT=%s\n' "$QT_ROOT" >&2
    exit 1
fi

export LD_LIBRARY_PATH="$QT_ROOT/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
"$QT_ROOT/bin/qmake" -o "$WORK_DIR/build/Makefile" "$REPO_ROOT/QScrabble.pro"
make -C "$WORK_DIR/build" -j2

export QMAKE="$QT_ROOT/bin/qmake"
export QML_SOURCES_PATHS="$REPO_ROOT"
export LINUXDEPLOY_PLUGIN_PATH="$WORK_DIR"
APPDIR="$WORK_DIR/AppDir"
DEPLOY_LOG="$OUTPUT_DIR/Scrabble3D-$VERSION-Linux-deploy.log"
if ! "$WORK_DIR/linuxdeploy-x86_64.AppImage" --appimage-extract-and-run \
    --verbosity=3 \
    --plugin=qt \
    --appdir "$APPDIR" \
    --executable "$WORK_DIR/build/Scrabble3D" \
    --desktop-file "$REPO_ROOT/packaging/linux/Scrabble3D.desktop" \
    --icon-file "$REPO_ROOT/packaging/linux/Scrabble3D.png" >"$DEPLOY_LOG" 2>&1; then
    tail -n 100 "$DEPLOY_LOG" >&2
    printf 'linuxdeploy failed; full log: %s\n' "$DEPLOY_LOG" >&2
    exit 1
fi
if grep -q 'Could not find dependency' "$DEPLOY_LOG"; then
    grep -m 50 'Could not find dependency' "$DEPLOY_LOG" >&2
    printf 'linuxdeploy reported unresolved dependencies; full log: %s\n' "$DEPLOY_LOG" >&2
    exit 1
fi

if [[ ! -x "$APPDIR/usr/bin/Scrabble3D" ]]; then
    printf 'linuxdeploy did not stage the application executable\n' >&2
    exit 1
fi
if [[ -z $(find "$APPDIR/usr" -path '*/plugins/platforms/libqxcb.so' -print -quit) ]]; then
    printf 'linuxdeploy did not stage the Qt xcb platform plugin\n' >&2
    exit 1
fi
if [[ -z $(find "$APPDIR/usr" -path '*/qml/QtQuick3D/qmldir' -print -quit) ]]; then
    printf 'linuxdeploy did not stage the Qt Quick3D QML module\n' >&2
    exit 1
fi
for library in libQt6Quick3D.so.6 libQt6Quick3DRuntimeRender.so.6 libQt6Quick3DUtils.so.6 libQt6ShaderTools.so.6 libQt6QuickTimeline.so.6; do
    if [[ -z $(find "$APPDIR/usr" -name "$library" -print -quit) ]]; then
        printf 'linuxdeploy did not stage required Qt library %s\n' "$library" >&2
        exit 1
    fi
done

DOC_DIR="$APPDIR/usr/share/doc/scrabble3d"
mkdir -p "$DOC_DIR"
cp "$REPO_ROOT/LICENSE" "$REPO_ROOT/README.md" "$DOC_DIR/"
SOURCE_REPOSITORY=${SOURCE_REPOSITORY:-$(git -C "$REPO_ROOT" remote get-url origin)}
SOURCE_COMMIT=${SOURCE_COMMIT:-$(git -C "$REPO_ROOT" rev-parse HEAD)}
{
    printf 'Source repository: %s\n' "$SOURCE_REPOSITORY"
    printf 'Source commit: %s\n' "$SOURCE_COMMIT"
    printf 'License: GNU GPL version 3; see LICENSE.\n'
    if [[ -n $(git -C "$REPO_ROOT" status --porcelain) ]]; then
        printf 'Working tree: dirty; this is a local test artifact.\n'
    fi
} > "$DOC_DIR/SOURCE.txt"

ARTIFACT="$OUTPUT_DIR/Scrabble3D-$VERSION-Linux-x86_64.AppImage"
env -u LD_LIBRARY_PATH ARCH=x86_64 \
    "$WORK_DIR/appimagetool-x86_64.AppImage" --appimage-extract-and-run \
    --runtime-file "$WORK_DIR/runtime-x86_64" \
    "$APPDIR" "$ARTIFACT"
ARTIFACT_HASH=$(sha256sum "$ARTIFACT" | awk '{print $1}')
printf '%s  %s\n' "$ARTIFACT_HASH" "$(basename "$ARTIFACT")" > "$ARTIFACT.sha256"

if [[ "$SMOKE_TEST" == "1" ]]; then
    SMOKE_HOME="$WORK_DIR/smoke-home"
    mkdir -p "$SMOKE_HOME" \
        "$WORK_DIR/xdg-config/Scrabble3D/4" \
        "$WORK_DIR/xdg-data" \
        "$WORK_DIR/xdg-cache"
    printf '[program]\nlastupdate=%s\nconfirmlogout=true\n' "$(date -Iseconds)" \
        > "$WORK_DIR/xdg-config/Scrabble3D/4/Scrabble3D.ini"

    SMOKE_ENV=(
        env -u LD_LIBRARY_PATH -u QML_IMPORT_PATH -u QML2_IMPORT_PATH -u QT_PLUGIN_PATH
        "HOME=$SMOKE_HOME"
        "XDG_CONFIG_HOME=$WORK_DIR/xdg-config"
        "XDG_DATA_HOME=$WORK_DIR/xdg-data"
        "XDG_CACHE_HOME=$WORK_DIR/xdg-cache"
        QT_QPA_PLATFORM=xcb
        QSG_RHI_BACKEND=opengl
        LIBGL_ALWAYS_SOFTWARE=1
    )

    set +e
    if command -v xvfb-run >/dev/null 2>&1; then
        xvfb-run -a timeout 20s "${SMOKE_ENV[@]}" \
            "$ARTIFACT" --appimage-extract-and-run > "$WORK_DIR/smoke.log" 2>&1
        SMOKE_RC=$?
    elif [[ -n ${DISPLAY:-} ]]; then
        timeout 20s "${SMOKE_ENV[@]}" "DISPLAY=$DISPLAY" \
            "$ARTIFACT" --appimage-extract-and-run > "$WORK_DIR/smoke.log" 2>&1
        SMOKE_RC=$?
    else
        printf 'Smoke test requires xvfb-run or DISPLAY\n' >&2
        exit 1
    fi
    set -e

    if [[ $SMOKE_RC -ne 124 ]]; then
        cat "$WORK_DIR/smoke.log" >&2
        printf 'Application exited before the smoke-test timeout (code %s)\n' "$SMOKE_RC" >&2
        exit 1
    fi
    if grep -E 'QQmlApplicationEngine failed|is not installed|Cannot mix incompatible Qt library|[Ff]ailed to load|[Cc]annot load library|[Cc]annot open shared object file|Type [A-Za-z0-9_]+ unavailable|qrc:/.*([Ee]rror|not ready)' "$WORK_DIR/smoke.log"; then
        cat "$WORK_DIR/smoke.log" >&2
        printf 'Application logged a QML or deployment error\n' >&2
        exit 1
    fi
    cp "$WORK_DIR/smoke.log" "$OUTPUT_DIR/Scrabble3D-$VERSION-Linux-smoke.log"
fi

printf 'Created %s\n' "$ARTIFACT"
