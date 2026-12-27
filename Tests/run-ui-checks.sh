#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
output="$(mktemp -d)"
trap 'rm -rf -- "$output"' EXIT

xcrun swiftc -parse-as-library Peeklo/Library.swift Peeklo/LibraryBackup.swift Peeklo/WorkflowData.swift \
    Peeklo/LayoutStore.swift Peeklo/PresentationLayout.swift Peeklo/PeekloError.swift \
    Tests/BackupChecks.swift -o "$output/backups"
"$output/backups"

xcrun swiftc -parse-as-library Peeklo/CaptureSetupStep.swift Peeklo/WindowToolbarLayout.swift Peeklo/ScreenshotDetailLayout.swift \
    Peeklo/CaptureThumbnailLayout.swift Peeklo/CaptureAvatarBlink.swift Peeklo/ScreenshotNavigation.swift Peeklo/PresentationLayout.swift Peeklo/LayoutStore.swift Peeklo/WorkflowData.swift \
    Tests/LayoutChecks.swift -o "$output/layout"
"$output/layout"

xcrun swiftc -parse-as-library Peeklo/WindowToolbarLayout.swift Peeklo/PeekloPalette.swift Peeklo/GlassControls.swift \
    Peeklo/GallerySearchBar.swift Peeklo/GalleryWindow.swift Peeklo/ScreenshotNavigation.swift \
    Peeklo/Library.swift Peeklo/WorkflowData.swift Peeklo/PeekloError.swift \
    Tests/SearchFocusSmoke.swift -o "$output/search"
"$output/search"

xcrun swiftc -parse-as-library Peeklo/CaptureThumbnailLayout.swift Peeklo/CaptureAvatarBlink.swift Peeklo/CaptureThumbnail.swift \
    Peeklo/CaptureClipboard.swift Peeklo/PeekloPalette.swift Peeklo/PeekloAvatarView.swift Peeklo/PeekloError.swift \
    Tests/CaptureThumbnailSmoke.swift -o "$output/thumbnail"
"$output/thumbnail"

xcrun swiftc -parse-as-library Peeklo/WorkflowData.swift Peeklo/MarkupRender.swift Peeklo/PeekloError.swift \
    Peeklo/PresentationLayout.swift Peeklo/PresentationRender.swift Peeklo/LayoutStore.swift \
    Tests/MarkupExportSmoke.swift -o "$output/markup-export"
"$output/markup-export"

sources=()
for source in Peeklo/*.swift; do
    if [[ "$source" != Peeklo/Desktop.swift ]]; then sources+=("$source"); fi
done
xcrun swiftc -parse-as-library "${sources[@]}" Tests/FolderChecks.swift -o "$output/folders"
"$output/folders"

xcrun swiftc -parse-as-library Peeklo/LoginItem.swift Tests/LoginItemChecks.swift -o "$output/login"
"$output/login"
