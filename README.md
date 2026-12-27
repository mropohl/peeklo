<img src="docs/assets/peeklo.png" alt="" width="88">

# Peeklo for Mac

Capture a region, find it later by text or color, and share an edited PNG. Peeklo is a free, open-source native Mac app. Your library stays on your Mac.

**[Download Peeklo 0.12.1](https://github.com/mropohl/peeklo/releases/download/v0.12.1/Peeklo-0.12.1-macOS-Apple-silicon.zip)** · [Watch the 40-second walkthrough](https://mropohl.github.io/peeklo/assets/peeklo-demo.mp4) · [Website](https://mropohl.github.io/peeklo/) · [Release notes and checksum](https://github.com/mropohl/peeklo/releases/tag/v0.12.1)

Apple silicon · macOS 26 or later · [First launch instructions](#install-or-update) · [Contribute](#contributing) · [MIT License](LICENSE)

> [!IMPORTANT]
> **First launch on macOS** — Peeklo 0.12.1 isn’t notarized by Apple. Try opening the app first. If macOS can’t verify it and you trust the download, go to **System Settings → Privacy & Security**, scroll down to **Open Anyway** next to Peeklo, then confirm with **Open**. [Apple’s guide](https://support.apple.com/en-us/102445)

![Peeklo gallery with folders, edited screenshots and a floating search field](docs/assets/gallery.png)

## Get started

1. **Capture** with **⌥⌘⇧4** or choose **Screenshot** in the toolbar. Drag to select an area.
2. **Find** a shot by typing in the gallery. Try `color:orange invoice` to combine a color with a word. Text recognition runs on-device.
3. **Edit** a thumbnail to crop, draw, redact or extract text. Save a layout preset to reuse your background and spacing.
4. **Share** with **Copy** or **Save**. The edited thumbnail appears in the gallery when you go back.

| Markup | Layout |
| --- | --- |
| ![An arrow points to Friday’s peak on a chart](docs/assets/markup.png) | ![Launch notes framed by the Apricot wallpaper](docs/assets/layout.png) |

**New in 0.12.1** — The icon, onboarding and controls share a warm palette. Gallery thumbnails have tighter spacing, softer shadows and a subtle edge. Choose **Apricot** in Background to use the same gradient in your exports.

## Install or update

Quit the previous build and move its app bundle out of Applications. Move `Peeklo.app` into Applications and open it from there. Use **Settings → Capture Setup** to check access after an update.

This build is ad-hoc signed and has not been notarized by Apple. If macOS blocks the first launch, click **Done**, open **System Settings → Privacy & Security**, and click **Open Anyway** next to Peeklo.

## Capture

On first launch, the two corners of the Peeklo app icon slide into place and its eyes blink before setup. Click or press Escape, Return or Space to skip the intro. Reduce Motion, VoiceOver and resumed setup go straight to the guide. The guide walks through screen access and the capture shortcut. The gallery opens after you complete or skip setup. Open **Settings → Capture Setup** to replay the intro and revisit the guide.

- Use **⌥⌘⇧4** or **Capture Region** in the menu bar. Peeklo freezes the visible screen before opening the selector so you can capture a tooltip or hover state. Drag a region, or press **Escape** to cancel.
- To use **⌘⇧4**, go to **System Settings → Keyboard → Keyboard Shortcuts → Screenshots** and turn off **Save picture of selected area as a file**. Then enable **Use ⌘⇧4 for region capture** in Peeklo Settings. Apple owns the binding as long as its shortcut is enabled. Peeklo uses its alternate chord when it detects this conflict.
- In **Capture permissions**, choose **Grant Access** for Screen Recording. Input Monitoring is optional and enables dismissing previews after paste. Peeklo checks again when you return from System Settings. If macOS requires it, quit and reopen the same installed copy. Both capture commands check access before starting and return to the checklist if it is missing. You can choose **Set Up Later** to work with imported images.
- Choose **Capture with macOS Selector** in the Peeklo menu to use the original capture path. You can also press Apple’s **⌃⌘⇧4** to copy a region, then choose **Paste Screenshot** from the Peeklo menu bar icon. That saves the clipboard image and offers the same floating thumbnail.
- **Copy** puts the PNG on the clipboard. **Move to Trash** asks for confirmation before moving screenshots and their metadata to the macOS Trash. **Escape** leaves editing or closes the screenshot.

Floating previews stack in the bottom right. Hover to edit, dismiss or move a capture to the Trash. Unless redaction review is enabled, the clipboard holds the captures whose previews are visible. Opening, dismissing or deleting a preview removes it from the batch. Enable dismissal after paste in the menu bar to clear the stack when you press **⌘V**.

## Gallery

Hover over a thumbnail to edit, copy or delete it. Use **←** and **→** to browse in the editor. Import existing images with the down-arrow button in the gallery.

- **⌘-click** toggles individual screenshots. **⇧-click** selects a range in the current order. Drag from between thumbnails to select a rectangle, or use **⌘A** to select all visible results. Press **Escape** to clear the selection.
- Use the selection controls to copy, move to a folder, or move to Trash. **⌘C** copies PNG items for apps that accept multiple clipboard images. **⌘⌫** moves the selection to Trash. The optional redaction setting requires saved redactions on every copied item.
- Scroll the **Folders** row horizontally. **Most Recent** runs below it and includes every screenshot, including those already filed. Click a folder to open its grid, click its title to rename it, and use Back to return to the library.
- Drag a screenshot or selection onto another screenshot to put them together in a new folder. Drop onto a folder tile to move the selection into that folder. You can also create one with **New Folder** in the library toolbar.
- Open **Sort and Filter → Tags** to find tagged screenshots. Start typing in the gallery, click the floating search field, or press **⌘F** to search the current folder or the whole library from the root. Press **Escape** to leave Search while keeping your query.

## Local storage and search

Peeklo stores screenshots, markup, layouts, metadata, and recognized text on your Mac. Search combines words across screenshot names, folders, tags, dates (including YYYY-MM-DD), capture details and text recognized by Apple Vision on this Mac. A **Text match** badge indicates that a result relied on recognized text. Peeklo indexes missing text in the background, including after a restore. Search covers the original image even after cropping or redacting it.

Use the palette in Search to filter by a prominent color in the original image. For example, **color:orange invoice** requires orange pixels and a match for invoice. Plain **orange** also matches the word in text and names. Peeklo samples thumbnails locally, including for older screenshots. The Details card shows up to five leading color families.

New captures record the method. When available, Peeklo also records the app active at capture start and the display used for a region capture. The active app can differ from the window in the selected region. Privacy Mode omits both names for new captures. These details are stored in the library and included in backups. Screenshot files and their metadata live in `~/Library/Application Support/Peeklo/Screenshots`.

### Back up or move to another Mac

Open **Peeklo → Settings → Data & Backup → Manage** to see storage usage or reveal your screenshots in Finder.

1. Choose **Export Library** and save the single `.peeklo` file in a private location. Backups are unencrypted and contain original images beneath redactions, recognized text and drafts.
2. Transfer the file to the new Mac. Open the same settings and choose **Import Library**. Only import backups you trust.
3. **Merge** adds missing screenshots and presets by ID, keeping local edits, folder labels and preferences. **Replace** restores the backup’s library, folder names, redaction preference, capture shortcut and paste dismissal preference. Peeklo checks the archive before switching libraries and moves the old library to Trash after replacement.

Layouts, custom backgrounds, editable markup and empty folders travel with the library. Reconnect Gmail and grant system permissions on the new Mac. Shortcut availability depends on macOS settings.

For daily backups, choose a private folder such as a folder in iCloud Drive. Peeklo starts a backup immediately and checks at launch and every 15 minutes while running. Once 24 hours have passed, it rotates through three files per installation. Use the modification date to identify the latest copy. Turning this off or changing folders leaves existing files in place. The destination stays local to this Mac. Changes between Macs require another export and import.

## Screenshot workflows

Jump to the Markup, Layout and Details cards with **⌘1**, **⌘2** and **⌘3**. Back stays beside the screenshot title.

The Markup card has **Undo** (⌘Z), **Redo** (⇧⌘Z) and **Reset**. They affect drawing and cropping only. Reset asks before clearing marks, including redactions, and the crop. Padding, corners and shadow start at zero. Layout Reset returns all three to zero. The Background reset restores the default color and removes the wallpaper. Layout and background changes stay out of the undo history.

Choose a swatch in **Background Color** or **Markup Color** to apply it immediately. For custom shades, adjust the spectrum or enter a six-digit hex value and click **Apply**. Opacity is available for backgrounds only.

- **Markup.** Choose a drawing tool in the sidebar and draw on the current image, including any background or extra space added in Layout. Use Pen for freehand strokes, Line and Arrow for pointers, Rectangle and Oval for outlines, and Text for labels. Use **Markup Color** to set the color for all new marks. Existing marks keep their colors. Highlight stays translucent and leaves the content readable. Marks, undo, redo and redactions save as you work. Marks beyond the edges extend the exported PNG with transparent space. Use **Redact** to draw an opaque mask. When redactions are required for export, **Review Original Redactions** lets you mark the source image so its masks stay with the tile as it moves.
- **Crop.** Choose **Crop** in Markup or press **C**. The ratio menu offers Freeform, Original, 1:1, 4:3, 3:2, 16:9, 4:5, 3:4, 2:3 and 9:16. Presets lock the shape while resizing. In Freeform, hold **Shift** while dragging to keep the starting ratio. Drag a corner or edge on the canvas to resize the crop, or drag inside it to move it. Apply with Return or cancel with Escape. Reopen Crop and use the reset arrow to restore the full image. Copy and Save use the crop. The original file, text recognition and search still include the full screenshot.
- **Layout.** Adjust padding, corners, shadow and background in the sidebar. Use **Presets → Save Current Layout…** to reuse these settings. Previously saved multi-image layouts still support moving, resizing and removing tiles. Changes save as you work. Copy or save the finished image from the main toolbar.
- **OCR.** Choose **Extract Text** in the sidebar. Recognition reads the original screenshot, including text beneath redactions. Select recognized lines on the image. Copy the text or review and edit a table or receipt CSV before copying or saving it. Recognition and extraction run on your Mac.
- **Redaction review.** In Settings, choose **Require redactions before copying or saving** to keep new captures off the clipboard and require manual masks on each source image before export.

Layouts, presets, and copies of custom backgrounds are stored locally in `~/Library/Application Support/Peeklo/Layouts`. The bundled abstract wallpapers are Apricot, Prism, Veil and Ember.

## Gmail

In a build configured for Gmail, manage your connection through **Settings → Manage Gmail**. The app stores the account’s refresh token in your Mac’s Keychain.

### Configure a release for Google sign-in

The app publisher supplies a Google OAuth client at build time. Create a Google Cloud project for Peeklo, [enable Gmail API](https://console.cloud.google.com/apis/library/gmail.googleapis.com), configure the consent screen, and register an OAuth client of type **Desktop app**. Add the intended test users while the app is in Testing. Public distribution with Gmail’s restricted compose scope requires [Google OAuth verification](https://developers.google.com/workspace/gmail/api/auth/scopes). A testing grant for an external app may expire after seven days.

Build with the downloaded desktop client configuration as a local file outside the source tree.

```sh
PEEKLO_GMAIL_OAUTH_CLIENT=/absolute/path/to/desktop-client.json ./build-app.sh
```

The file is packaged with the app. On fresh installs, Gmail appears when the app includes a configured client.

## Contributing

Feedback and pull requests are welcome.

- [Open an issue](https://github.com/mropohl/peeklo/issues/new) to share feedback, suggest a feature or report a bug. For bugs, include your macOS and Peeklo versions, what you tried and what happened. Remove private information from screenshots before posting.
- [Open a pull request](https://github.com/mropohl/peeklo/compare) from your fork to `main`. Describe the change and how you tested it. A screenshot or short recording helps reviewers understand visual changes.

## License

Peeklo is available under the [MIT License](LICENSE). You can use, copy, modify, distribute and sell the software. Include the copyright and permission notices in copies or substantial portions of the software.

## Build from source

Requires macOS 26 or newer and Xcode 26 or newer. No third-party packages are needed.

```sh
./build-app.sh
open dist/Peeklo.app
```

By default, the script produces an ad hoc signed app for local testing. Move it to Applications before granting permissions.

## Package a free public download

1. On a Mac with macOS 26 or newer and Xcode 26 or newer, install a **Developer ID Application** certificate and its private key from your Apple Developer Program team. Keep the same team and `app.peeklo.screenshots` bundle ID for updates.
2. Store your Apple notarization credentials in a Keychain profile on that Mac. Use an app-specific password or an App Store Connect API key when prompted by `notarytool`.

   ```sh
   xcrun notarytool store-credentials peeklo-notary
   ```

3. Build, sign, notarize, and package the release.

   ```sh
   PEEKLO_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" \
   PEEKLO_NOTARY_PROFILE=peeklo-notary ./build-app.sh
   ```

   The script prints the path to the notarized ZIP and its SHA-256 checksum. The free direct-download build works with the local library and editing tools on a fresh install. Leave `PEEKLO_GMAIL_OAUTH_CLIENT` unset for the initial release unless your Google OAuth client is approved for public use.

4. Download the ZIP onto a Mac with a fresh user account. Move Peeklo into Applications, open it through Finder, and try setup, capture, Markup, Layout, and PNG export. Test an update over the previous signed build with an existing library.
5. Host the verified ZIP on a public HTTPS download page or GitHub Release. Include the version, macOS 26 minimum, supported architecture, and a short privacy note that explains local storage and on-device text recognition.

[Apple Developer ID](https://developer.apple.com/developer-id/) · [Apple notarization guide](https://developer.apple.com/documentation/security/notarizing_macos_software_before_distribution)

### GitHub Releases and Pages

GitHub Pages serves the landing page from `main` → `/docs`. The download buttons link directly to the release ZIP.

On your Mac, clone the repo and check out the exact commit you intend to release. Run the notarized build above, check the ZIP on a clean Mac account, and publish that ZIP from the same commit. Use the version in `Info.plist` for the tag and include the SHA-256 checksum printed by the build script in the release notes.

After verifying the published asset, update both download links, the version number and the release notes link in `docs/index.html`. Push the page update to `main`.

Without a paid Apple Developer Program membership, leave both variables unset and package the ad-hoc signed app yourself with `ditto -c -k --sequesterRsrc --keepParent dist/Peeklo.app Peeklo-VERSION-macOS-Apple-silicon.zip`. Gatekeeper rejects that build, so include the **Open Anyway** steps from [Install or update](#install-or-update) in the release notes.
