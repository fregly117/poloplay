# Nocturne — iOS Offline Music Player

A native SwiftUI music player starter for iPhone.

## Included
- Premium dark interface with Discover, Library and Offline tabs
- Import multiple audio files from the iOS Files picker
- Copy imported audio into the app's private Documents/OfflineMusic folder
- Local playback using AVFoundation
- Background audio session and lock-screen / headset remote controls
- Playback seek, previous/next, shuffle and repeat controls
- Quality preference UI (128/192/256/320 kbps) for a future authorized download provider

## Important source limitation
No YouTube stream ripping, DRM circumvention, or bypass of download restrictions is included. The app currently imports audio files the user owns or is authorized to download. Offline playback reads the local copy and does not use mobile data.

The quality selector is a preference UI only in this starter; it does not transcode an imported file or claim to change its bitrate.

## Build
Requires macOS, Xcode 15+, and XcodeGen.

```sh
cd MusicPlayer
xcodegen generate
xcodebuild -project Nocturne.xcodeproj -scheme Nocturne -sdk iphonesimulator -configuration Debug build
```
