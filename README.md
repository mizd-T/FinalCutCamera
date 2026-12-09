# FinalCutCamera

An independent native iOS professional camera app built with SwiftUI and AVFoundation.

## Project goal

Build an original implementation of the major professional video-capture workflows found in Apple's Final Cut Camera. The project does not use Apple's private source code, private APIs, or proprietary assets.

## Current implementation

- Native SwiftUI camera screen and AVFoundation live preview.
- Camera and microphone permission handling.
- Rear/front wide-camera switching.
- Tap-to-focus and tap-to-meter using the preview layer's device-coordinate conversion.
- Pinch zoom and a zoom control.
- Device-reported capture-format choices, including resolution and HDR-capable format metadata; only formats supported by the active camera are offered.
- Frame-rate choices are refreshed after format changes and constrained to the selected format's supported ranges.
- Manual/automatic exposure selection with ISO and shutter-duration controls.
- Manual/automatic white balance with Kelvin adjustment.
- Manual/automatic focus with lens-position control.
- Video recording through AVCaptureMovieFileOutput, with microphone capture when permission is granted.
- Recorded videos are retained in the app's Documents/Recordings folder and are copied to Photos when add-only permission is granted.
- In-app media library with playback, sharing, and safe deletion of app-managed recordings.
- GitHub Actions packages an unsigned IPA artifact after a successful iOS build.

## Development order

1. Complete and validate the single-camera capture pipeline.
2. Add format selection (resolution, frame rate, codec, color space) using formats actually supported by the active device.
3. Add capture overlays and monitoring tools.
4. Add a complete media browser, playback, export, and backup workflow.
5. Investigate external recording and Live Multicam interoperability where supported.
6. Only after functional verification, begin the requested personal UI and feature changes.

## Build

The project is generated with XcodeGen. Open the generated `FinalCutCamera.xcodeproj` in Xcode, or use the repository's GitHub Actions workflow to build on a macOS runner.

## Device compatibility

Available camera controls and recording formats depend on the iPhone model, active camera, storage, and iOS version. The app must report unsupported modes honestly rather than presenting simulated controls as working features.

### Display compatibility

The app uses a generated iOS launch screen and an edge-to-edge camera preview. The interface relies on the active device's available screen bounds and safe-area insets rather than a fixed 3:4 layout.
