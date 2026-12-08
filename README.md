# FinalCutCamera

An independent native iOS professional camera app, built with SwiftUI and AVFoundation.

## Project goal

Recreate the broad workflows and professional capture capabilities of Apple's Final Cut Camera as an independently implemented app. This project does not use Apple's private source code, private APIs, or proprietary assets.

## Development order

1. Establish a working native camera app and live viewfinder.
2. Implement capture controls and validate each control against real device capabilities.
3. Implement video recording, formats, audio monitoring, and media management.
4. Add professional monitoring tools and external-device / multicamera workflows where supported.
5. Run device testing and close functional gaps before any personal redesign or feature removal.

## Build

The project is generated with XcodeGen. Open the generated `FinalCutCamera.xcodeproj` in Xcode, or use the repository's GitHub Actions workflow to build on a macOS runner.

## Device compatibility

Capabilities such as ProRes, Apple Log, external recording, and particular frame rates depend on the iPhone model, camera, storage, and iOS version. The app must report unsupported modes honestly rather than presenting simulated controls as working features.
