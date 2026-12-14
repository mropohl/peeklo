#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
output="$(mktemp -d)"
trap 'rm -rf -- "$output"' EXIT

xcrun swiftc -parse-as-library Peeklo/CaptureSetupStep.swift Peeklo/WindowToolbarLayout.swift Peeklo/ScreenshotDetailLayout.swift \
    Peeklo/CaptureThumbnailLayout.swift Peeklo/CaptureAvatarBlink.swift Peeklo/ScreenshotNavigation.swift Peeklo/PresentationLayout.swift Peeklo/LayoutStore.swift Peeklo/WorkflowData.swift \
    Tests/LayoutChecks.swift -o "$output/layout"
"$output/layout"

xcrun swiftc -parse-as-library Peeklo/WindowToolbarLayout.swift Peeklo/GlassControls.swift \
    Peeklo/GallerySearchBar.swift Peeklo/GalleryWindow.swift Peeklo/ScreenshotNavigation.swift \
    Tests/SearchFocusSmoke.swift -o "$output/search"
"$output/search"

xcrun swiftc -parse-as-library Peeklo/CaptureThumbnailLayout.swift Peeklo/CaptureAvatarBlink.swift Peeklo/CaptureThumbnail.swift \
    Peeklo/CaptureClipboard.swift Peeklo/PeekloAvatarView.swift Peeklo/PeekloError.swift \
    Tests/CaptureThumbnailSmoke.swift -o "$output/thumbnail"
"$output/thumbnail"

xcrun swiftc -parse-as-library Peeklo/WorkflowData.swift Peeklo/MarkupRender.swift Peeklo/PeekloError.swift \
    Peeklo/PresentationLayout.swift Peeklo/PresentationRender.swift Peeklo/LayoutStore.swift \
    Tests/MarkupExportSmoke.swift -o "$output/markup-export"
"$output/markup-export"
