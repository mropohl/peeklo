# Peeklo for Mac

Peeklo is always free to download and use. [Peeklo website](https://mropohl.github.io/peeklo/)

New captures are saved to the gallery and stack at the bottom right. The Peeklo avatar blinks once as each floating preview appears when Reduce Motion is off. Click a thumbnail to open the full view or click its × to dismiss it. Click its trash button to move the screenshot to the Mac’s Trash. Captures are placed on the clipboard as separate PNG images and files. The clipboard holds only the captures whose previews are still showing. Closing, opening or trashing a preview drops it from the batch. Pasting all images requires an app that accepts multiple clipboard items. To clear the previews for the current batch after pressing **⌘V**, choose **Dismiss Previews After ⌘V** from the Peeklo menu bar icon and allow Input Monitoring in macOS. The optional redaction setting keeps new captures off the clipboard until you explicitly copy a reviewed image.

In the full view, the image fits inside a padded dot-grid card at its original aspect ratio. The file information sits beside it in a matching inset card. Open Peeklo from the Dock or menu bar for a gallery of saved screenshots. Click any gallery thumbnail to zoom it into a large preview in the same window. Use **←** and **→** to browse screenshots in the order they appeared when you opened the detail view. The back arrow or Escape returns you to the gallery. The gallery and full view share a neutral background that adapts to the system appearance. Peeklo follows the system’s Reduce Motion setting.

## Install or update

Quit the previous build and move its app bundle out of Applications. Move `Peeklo.app` into Applications and open it from there. Grant Screen Recording access when macOS prompts you.

Releases that aren't notarized are blocked the first time you open them. Click **Done**, open **System Settings → Privacy & Security**, and click **Open Anyway** next to Peeklo.

## Capture

On first launch, Peeklo opens a dedicated setup window. The guide walks through screen access and the capture shortcut. The gallery opens after you complete or skip setup. Open **Settings → Capture Setup** to revisit the guide.

- Use **⌥⌘⇧4** or **Capture Region** in the menu bar. Peeklo freezes the visible screen before opening the selector so you can capture a tooltip or hover state. Drag a region, or press **Escape** to cancel.
- To use **⌘⇧4**, go to **System Settings → Keyboard → Keyboard Shortcuts → Screenshots** and turn off **Save picture of selected area as a file**. Then enable **Use ⌘⇧4 for region capture** in Peeklo Settings. Apple owns the binding as long as its shortcut is enabled. Peeklo uses its alternate chord when it detects this conflict.
- macOS can request Screen & System Audio Recording permission when you first try to capture. If permission is denied, Peeklo can open the relevant System Settings pane. Once macOS grants access to the installed copy, the Peeklo selector opens directly on capture.
- Choose **Capture with macOS Selector** in the Peeklo menu to use the original capture path. You can also press Apple’s **⌃⌘⇧4** to copy a region, then choose **Paste Screenshot** from the Peeklo menu bar icon. That saves the clipboard image and offers the same floating thumbnail.
- **Copy** puts the PNG on the clipboard. **Move to Trash** moves the screenshot and its metadata to Trash. **Escape** closes the detail view.

## Gallery

- **⌘-click** toggles individual screenshots. **⇧-click** selects a range in the current order. Drag from between thumbnails to select a rectangle, or use **⌘A** to select all visible results. Press **Escape** to clear the selection.
- Use the selection controls to copy, move to a folder, or move to Trash. **⌘C** copies PNG items for apps that accept multiple clipboard images. **⌘⌫** moves the selection to Trash. The optional redaction setting requires saved redactions on every copied item.
- Scroll the **Folders** row horizontally. **Most Recent** runs below it and includes every screenshot, including those already filed. Click a folder to open its grid, click its title to rename it, and use Back to return to the library.
- Drag a screenshot or selection onto another screenshot to put them together in a new folder. Drop onto a folder tile to move the selection into that folder. You can also create one with **New Folder** in the library toolbar.
- Open **Gallery Options → Tags** to find tagged screenshots. Click Search or press **⌘F** to search the current folder or the whole library from the root. Press **Escape** to leave Search while keeping your query.

## Local storage and search

Peeklo stores screenshots, markup, layouts, metadata, and recognized text on your Mac. Search matches filenames, folder names, existing tags, and text recognized on-device. Screenshot files and their metadata live in `~/Library/Application Support/Peeklo/Screenshots`.

## Screenshot workflows

- **Markup.** Open **Markup** in the right sidebar and draw on the current image, including any background or extra space added in Layout. Finished marks, undo, and applied redactions save as you work. Marks beyond the edges extend the exported PNG with transparent space. Use **Redact** to draw an opaque mask. When redactions are required for export, **Review Original Redactions** lets you mark the source image so its masks stay with the tile as it moves.
- **Layout.** Open **Layout**, or select screenshots in the gallery and choose **Create Layout…**. Add screenshots, then drag to reorder or select a tile to resize and remove it. Masonry keeps tiles aligned as they move. The layout saves as you work and remains visible in Details and Markup. Use **Presets → Save Current Layout…** to reuse the arrangement, tile sizes, padding, corner radius, shadow strength, and background. Copy or save the combined layout and markup from the main toolbar.
- **Text.** Select recognized lines on the image. Copy the text or review and edit a table or receipt CSV before copying or saving it. Recognition and extraction run on your Mac.
- **Draft Bug Report.** Choose **More → Draft Bug Report** to write a report. Edit the observed behavior, expected behavior, and reproduction steps. Copy the Markdown and annotated screenshot separately, or save the report as a Markdown file.
- **More → Remind Me.** Review a reminder and an optional time, then add it to your default Apple Reminders list. The reminder links back to the screenshot in Peeklo.
- **More → Add to Calendar.** Enter an event title, date, and time, then add it to Apple Calendar or open the event in Google Calendar.
- **Redaction review.** In Settings, choose **Require redactions before copying or saving** to keep new captures off the clipboard and require manual masks on each source image before export.

Layouts, presets, and copies of custom backgrounds are stored locally in `~/Library/Application Support/Peeklo/Layouts`. The bundled abstract wallpapers are Prism, Veil, and Ember.

## Gmail

In a build configured for Gmail, use **More → Draft in Gmail** to write an email. Connect your account from the draft or through **Settings → Manage Gmail**. Google opens in your browser. Once connected, review your email and select **Save to Gmail Drafts**. The app stores the account’s refresh token in your Mac’s Keychain.

### Configure a release for Google sign-in

The app publisher supplies a Google OAuth client at build time. Create a Google Cloud project for Peeklo, [enable Gmail API](https://console.cloud.google.com/apis/library/gmail.googleapis.com), configure the consent screen, and register an OAuth client of type **Desktop app**. Add the intended test users while the app is in Testing. Public distribution with Gmail’s restricted compose scope requires [Google OAuth verification](https://developers.google.com/workspace/gmail/api/auth/scopes). A testing grant for an external app may expire after seven days.

Build with the downloaded desktop client configuration as a local file outside the source tree.

```sh
PEEKLO_GMAIL_OAUTH_CLIENT=/absolute/path/to/desktop-client.json ./build-app.sh
```

The file is packaged with the app. On fresh installs, Gmail appears when the app includes a configured client.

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

GitHub Pages serves the landing page from `main` → `/docs`. The site's release button points to GitHub Releases until a verified download is ready.

On your Mac, clone the repo and check out the exact commit you intend to release. Run the notarized build above, check the ZIP on a clean Mac account, and publish that ZIP from the same commit. Use the version in `Info.plist` for the tag and include the SHA-256 checksum printed by the build script in the release notes.

Once the release is public, add `<meta name="peeklo-download" content="RELEASE_ASSET_URL">` in `docs/index.html`, using the direct GitHub release asset URL. Push the page update to `main` to switch the site button to the download.

Without a paid Apple Developer Program membership, leave both variables unset and package the ad-hoc signed app yourself with `ditto -c -k --sequesterRsrc --keepParent dist/Peeklo.app Peeklo-VERSION-macOS-Apple-silicon.zip`. Gatekeeper rejects that build, so include the **Open Anyway** steps from [Install or update](#install-or-update) in the release notes.
