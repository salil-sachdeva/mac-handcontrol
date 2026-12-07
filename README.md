# HandNav

Control your macOS cursor, clicks, and vertical/horizontal scrolling using only your webcam and hand gestures—100% locally on-device.

## Features (v1)
- **Cursor Tracking**: Smooth index-tip (or palm) pointer control with configurable active zone, deadzone, and velocity-adaptive smoothing.
- **Pinch Click & Drag**: Scale-normalized thumb + index pinch with hysteresis, debouncing, pre-pinch drift freeze, and hold-to-drag.
- **Open-Palm Scroll**: Two-axis vertical and horizontal scrolling with strict cursor lockout and Natural/Standard direction toggle.
- **Safety & Pause Clutch**: Global `⌥⌘P` shortcut, optional closed-fist pause gesture, menu-bar controls, and a Preview & Calibration window with a 21-point skeleton overlay.

## Requirements
- macOS 14.0+ (Apple Silicon or Intel)
- **Camera** permission (frames are processed strictly in memory; nothing is recorded or transmitted)
- **Accessibility** permission (for `CGEvent` cursor, click, and scroll injection)

## Build & Run
```bash
# Run unit tests
swift test

# Build, sign, install to ~/Applications, and launch
./build.sh --install --open
```
