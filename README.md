# VLC Permanents Bookmarks Plus

This VLC extension allows you to save permanent bookmarks for your media files as **portable sidecar files** stored right alongside each video.

> This project is a fork of [JacopoBucchioni/vlc-permanents-bookmarks](https://github.com/JacopoBucchioni/vlc-permanents-bookmarks) with enhancements for cross-PC, cross-OS, and external-drive portability.

## Overview
VLC's default `Custom Bookmarks` cannot be stored permanently without saving a playlist file. Once you close the media file, those bookmarks disappear.

While the original `vlc-permanents-bookmarks` extension solved persistence by storing hash-named bookmark files inside VLC's local user data folder on a single machine, **VLC Permanents Bookmarks Plus** stores one bookmark file per video in the **same directory as the video itself**, resolved dynamically relative to the video's current path.

## Improvements Over the Original Plugin

- **Per-video sidecar bookmark files (`<video>.<ext>.bookmarksplus`)**:
  - For a video such as `Lesson 01.mp4`, bookmarks are saved next to it as `Lesson 01.mp4.bookmarksplus`.
  - A bookmark file is only created when bookmarks are actually added for that video, and is automatically removed if you delete all bookmarks for that video.
- **Relative, cross-OS & external drive portability**:
  - No absolute paths or drive letters are stored anywhere. The sidecar path is resolved dynamically from the video's current location.
  - Move your videos (along with their `.bookmarksplus` files) across folders, external SSDs/HDDs, Windows, Linux, or macOS — as long as this plugin is installed in VLC, your bookmarks work automatically.
- **Automatic legacy migration**:
  - If a local `.bookmarksplus` file does not exist yet for a video, the plugin checks the original global VLC bookmarks folder by media hash, loads any existing legacy bookmarks, and migrates them to the video's `.bookmarksplus` sidecar file automatically.
- **Graceful fallback for network streams & read-only media**:
  - Network streams (HTTP/HTTPS/RTSP, etc.) and videos stored in read-only directories (such as DVDs or read-only mounts) automatically fall back to VLC's global bookmarks folder.
- **Cross-platform UTF-8 & safety fixes**:
  - Uses `vlc.io` for full UTF-8 filename support on Windows, Linux, and macOS (accents, non-Latin alphabets, spaces, special characters).
  - Loads bookmark files in a sandboxed environment (compatible with Lua 5.1 and 5.2+) and guards against edge cases such as small files (< 64 KB) or unseekable streams.

## Installation
Create the `extensions` directory at the appropriate location if it doesn't exist, then download `vlc_permanents_bookmarks.lua` and place it in:

- **Windows (all users):** `<program_files>\VideoLAN\VLC\lua\extensions\`
- **Windows (current user):** `%APPDATA%\vlc\lua\extensions\`
- **Linux (all users):** `/usr/lib/vlc/lua/extensions/`
- **Linux (current user):** `~/.local/share/vlc/lua/extensions/`
- **Linux (Flatpak, current user):** `~/.local/share/flatpak/app/org.videolan.VLC/x86_64/stable/active/files/lib/vlc/lua/extensions/`
- **macOS (all users):** `/Applications/VLC.app/Contents/MacOS/share/lua/extensions/`
- **macOS (current user):** `/Users/<username>/Library/Application Support/org.videolan.vlc/lua/extensions/`

Restart VLC after installing the file.

## Usage
1. Start VLC and open a media file (local video/audio or network stream).
2. Open the extension from the menu:
   - Windows / Linux: `View > Bookmarks Plus`
   - macOS: `VLC > Extensions > Bookmarks Plus`
3. Add, jump to (`Go`), rename, or remove bookmarks. For local files, a `<video>.<ext>.bookmarksplus` file will be created automatically in the same folder as the video.

## Credits
Originally created by [Jacopo Bucchioni (Bucchio)](https://github.com/JacopoBucchioni/vlc-permanents-bookmarks).
