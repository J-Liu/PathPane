#!/bin/bash

# Build script for PathPane
# Creates a properly signed .app bundle

set -e

APP_NAME="PathPane"
BUILD_DIR=".build/release"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CONTENTS="$APP_BUNDLE/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"
FRAMEWORKS="$CONTENTS/Frameworks"

# Get the version from git tag or use default
if git describe --tags --exact-match 2>/dev/null; then
    VERSION=$(git describe --tags --exact-match | sed 's/^v//')
else
    VERSION="0.1.0"
fi

BUILD_NUMBER=$(git rev-list --count HEAD 2>/dev/null || echo "1")

echo "Building $APP_NAME version $VERSION (build $BUILD_NUMBER)"

# Build with Swift
echo "Building release configuration..."
swift build -c release

# Create app bundle structure
echo "Creating app bundle structure..."
mkdir -p "$MACOS"
mkdir -p "$RESOURCES"
mkdir -p "$FRAMEWORKS"

# Copy main executable
echo "Copying executable..."
cp "$BUILD_DIR/$APP_NAME" "$MACOS/"

# Copy Info.plist
echo "Copying Info.plist..."
if [ -f "Resources/Info.plist" ]; then
    cp "Resources/Info.plist" "$CONTENTS/"
else
    # Create Info.plist if not exists
    cat > "$CONTENTS/Info.plist" << EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>$APP_NAME</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.jliu.PathPane</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>$APP_NAME</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$VERSION</string>
    <key>CFBundleVersion</key>
    <string>$BUILD_NUMBER</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSPrincipalClass</key>
    <string>NSApplication</string>
    <key>SUEnableInstallerLauncherService</key>
    <true/>
    <key>SUFeedURL</key>
    <string>https://raw.githubusercontent.com/J-Liu/PathPane/main/docs/appcast.xml</string>
    <key>SUPublicEDKey</key>
    <string></string>
</dict>
</plist>
EOF
fi

# Update version in Info.plist
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$CONTENTS/Info.plist" 2>/dev/null || \
    /usr/libexec/PlistBuddy -c "Add :CFBundleShortVersionString string $VERSION" "$CONTENTS/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$CONTENTS/Info.plist" 2>/dev/null || \
    /usr/libexec/PlistBuddy -c "Add :CFBundleVersion string $BUILD_NUMBER" "$CONTENTS/Info.plist"

# Copy icon files
echo "Copying resources..."
if [ -f "Resources/Assets.car" ]; then
    cp "Resources/Assets.car" "$RESOURCES/"
fi
if [ -f "Resources/AppIcon.icns" ]; then
    cp "Resources/AppIcon.icns" "$RESOURCES/"
fi

# Copy Sparkle.framework if it exists
if [ -d "Frameworks/Sparkle.framework" ]; then
    echo "Copying Sparkle.framework..."
    cp -R "Frameworks/Sparkle.framework" "$FRAMEWORKS/"

    # Sign Sparkle framework
    codesign --force --sign - "$FRAMEWORKS/Sparkle.framework/Versions/A"
fi

# Add rpath for frameworks
echo "Adding rpath..."
install_name_tool -add_rpath @executable_path/../Frameworks "$MACOS/$APP_NAME" 2>/dev/null || true

# Sign the app
echo "Signing application..."
codesign --force --deep --sign - "$APP_BUNDLE"

echo "Build complete: $APP_BUNDLE"
echo "Version: $VERSION (build $BUILD_NUMBER)"