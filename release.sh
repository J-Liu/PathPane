#!/bin/bash

# Release script for PathPane
# This script prepares a new release by:
# 1. Checking the repository is clean and on main branch
# 2. Incrementing the version number
# 3. Updating Info.plist
# 4. Creating a git tag and pushing

set -e

APP_NAME="PathPane"
INFO_PLIST="Resources/Info.plist"

# Check if we're on main branch
CURRENT_BRANCH=$(git rev-parse --abbrev-ref HEAD)
if [ "$CURRENT_BRANCH" != "main" ]; then
    echo "Error: Not on main branch. Current branch: $CURRENT_BRANCH"
    exit 1
fi

# Check for uncommitted changes
if [ -n "$(git status --porcelain)" ]; then
    echo "Error: You have uncommitted changes. Please commit or stash them first."
    git status --short
    exit 1
fi

# Check if we're up to date with remote
git fetch origin
LOCAL=$(git rev-parse @)
REMOTE=$(git rev-parse @{u})
if [ "$LOCAL" != "$REMOTE" ]; then
    echo "Error: Local branch is not up to date with remote. Please pull or push first."
    exit 1
fi

# Get current version
CURRENT_VERSION=$(git describe --tags --abbrev=0 2>/dev/null || echo "v0.0.0")
echo "Current version: $CURRENT_VERSION"

# Calculate new version (increment patch)
if [[ $CURRENT_VERSION == v* ]]; then
    # Parse version
    IFS='.' read -ra PARTS <<< "${CURRENT_VERSION:1}"
    MAJOR=${PARTS[0]:-0}
    MINOR=${PARTS[1]:-0}
    PATCH=${PARTS[2]:-0}

    # Increment patch
    NEW_PATCH=$((PATCH + 1))
    NEW_VERSION="v$MAJOR.$MINOR.$NEW_PATCH"
else
    NEW_VERSION="v0.1.0"
fi

echo "New version will be: $NEW_VERSION"

# Ask for confirmation
read -p "Create release $NEW_VERSION? (y/n) " -n 1 -r
echo
if [[ ! $REPLY =~ ^[Yy]$ ]]; then
    echo "Cancelled."
    exit 0
fi

# Get build number
BUILD_NUMBER=$(git rev-list --count HEAD)
NEW_BUILD_NUMBER=$((BUILD_NUMBER + 1))

# Update Info.plist
if [ -f "$INFO_PLIST" ]; then
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${NEW_VERSION:1}" "$INFO_PLIST"
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $NEW_BUILD_NUMBER" "$INFO_PLIST"
    echo "Updated $INFO_PLIST"
else
    echo "Warning: $INFO_PLIST not found. Skipping version update."
fi

# Commit the version change
git add "$INFO_PLIST" 2>/dev/null || true
git commit -m "Bump version to $NEW_VERSION" 2>/dev/null || true

# Create tag
git tag -a "$NEW_VERSION" -m "Release $NEW_VERSION"

# Push
git push origin main
git push origin "$NEW_VERSION"

echo ""
echo "Release $NEW_VERSION created successfully!"
echo "GitHub Actions will now build and publish the release."
echo "Check progress at: https://github.com/J-Liu/PathPane/actions"