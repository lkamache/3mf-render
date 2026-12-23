#!/bin/zsh
# Compila o app "3MF Render.app" sem precisar do Xcode (apenas Command Line Tools).
# Compila para a arquitetura desta máquina (ou as de ARCHS, ex.: ARCHS="arm64" ./build.sh).
# Inclui a extensão de Quick Look em Contents/PlugIns.
set -e
cd "$(dirname "$0")"
APP="build/3MF Render.app"
ARCHS=(${=ARCHS:-$(uname -m)})
SDK=$(xcrun --show-sdk-path)
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/PlugIns" build/obj

bins=()
for arch in $ARCHS; do
    swiftc -O -swift-version 5 -target "$arch-apple-macos13.0" \
        -o "build/obj/3MFRender-$arch" Sources/*.swift
    bins+="build/obj/3MFRender-$arch"
done
lipo -create $bins -output "$APP/Contents/MacOS/3MFRender"

# Extensão Quick Look (barra de espaço no Finder). Precisa de NSExtensionMain e sandbox.
QL_NAME="3MFPreview"
APPEX="$APP/Contents/PlugIns/${QL_NAME}.appex"
mkdir -p "$APPEX/Contents/MacOS"
qlbins=()
for arch in $ARCHS; do
    swiftc -O -swift-version 5 -target "$arch-apple-macos13.0" -sdk "$SDK" \
        -application-extension -parse-as-library -module-name ThreeMFPreview \
        -Xlinker -e -Xlinker _NSExtensionMain \
        -framework AppKit -framework SceneKit -framework QuickLookUI -framework UniformTypeIdentifiers \
        -o "build/obj/${QL_NAME}-$arch" \
        Sources/ZipArchive.swift Sources/FastXML.swift Sources/ThreeMFLoader.swift \
        Sources/SceneBuilder.swift QuickLook/PreviewProvider.swift
    qlbins+="build/obj/${QL_NAME}-$arch"
done
lipo -create $qlbins -output "$APPEX/Contents/MacOS/$QL_NAME"
cp QuickLook/Info.plist "$APPEX/Contents/Info.plist"
codesign --force --sign - --entitlements QuickLook/Preview.entitlements "$APPEX" >/dev/null 2>&1 || true

cp Info.plist "$APP/Contents/Info.plist"
[ -f Icon/AppIcon.icns ] || Icon/make_icns.sh
cp Icon/AppIcon.icns "$APP/Contents/Resources/"
codesign --force --sign - "$APP" >/dev/null 2>&1 || true
echo "OK: $APP ($(lipo -archs "$APP/Contents/MacOS/3MFRender"))"
