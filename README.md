# Star-Finder 26.0.0

Not compiled. Open StarFinder.xcodeproj in Xcode 26, choose your team under
Signing & Capabilities, run Product > Clean Build Folder, then Run.

## GitHub Pages
The folder docs contains start, support and privacy pages. Replace [YOUR NAME],
[YOUR POSTAL ADDRESS] and [YOUR EMAIL], then in the GitHub repository set
Settings > Pages > Deploy from a branch > main, folder /docs.

## Changes in 26.0.0
- App icon (viewfinder with star).
- Move to Trash for the selection (Cmd-Delete, button, context menu), with confirmation.
  Blocked for DCIM folders on removable or external drives.
- App name shown as Star-Finder, bundle ID eu.hansolo.starfinder.

## Changes since 0.1.0 (RawImporter)
- New name StarFinder, bundle ID eu.hansolo.starfinder (folders must be chosen again).
- Two panes side by side, each with its own folder, back, forward and up.
- Sidebar with drives and allowed folders. macOS asks for access once per location.
- List view (name, stars, type, date, size) or grid view per pane.
- Star filter and "Subfolders" (flat view of everything below) per pane.
- Copy from the active pane (highlighted header) to the other: button, F5,
  drag and drop, or context menu in the list.
- New Folder per pane. Info panel is now off by default (Cmd-I).
- "Subfolders by date" and checksum verification work as before.

## Not included
Move, permanent delete, copying whole folders (only photos),
non-photo files, sorting by column, resizing thumbnails, import log.

## Please test
1. Allow the SD card once, quit, restart: does it open without asking?
2. Drag several selected photos to the other pane, in list and grid view.
3. F5 (on a laptop keyboard: fn + F5).
4. Pull the card while it is shown in a pane.
