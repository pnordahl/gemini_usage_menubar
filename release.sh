#!/bin/bash -e

VERSION="1.2.1"
ZIP="GeminiUsageBar-v${VERSION}-macos-arm64.zip"

# 1. Bump version in UpdateChecker.swift and build.sh
sed -i '' "s/currentVersion = \".*\"/currentVersion = \"${VERSION}\"/" Sources/GeminiUsageBar/UpdateChecker.swift
sed -i '' "s|<string>[0-9.]*</string>|<string>${VERSION}</string>|g" build.sh

# 2. Build /Applications/GeminiUsageBar.app and package it cleanly
./build.sh
ditto -c -k --keepParent /Applications/GeminiUsageBar.app "./${ZIP}"

# 3. Commit, tag, and push to your fork
git add -A
git commit -m "Release v${VERSION}"
git tag "v${VERSION}"
git push origin main --tags

# 4. Create the GitHub release and attach the .zip asset
gh release create "v${VERSION}" "./${ZIP}" \
  --repo pnordahl/gemini_usage_menubar \
  --title "v${VERSION}" \
  --generate-notes

# 5. Clean up local zip (optional)
rm -f "./${ZIP}"
