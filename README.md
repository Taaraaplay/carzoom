# CarZoom

Zoom/pan the app window shown on CarPlay (use together with CarBridge).

## Build (rootless, Dopamine/palera1n rootless)
Install Theos + iOS SDK on macOS/Linux, then:

    make package FINALPACKAGE=1

The .deb appears in `packages/`. Or push this folder to GitHub and use the included Actions workflow.

## Use
Open YouTube on CarPlay. Zoom range is 0.5x to 2.5x (change kMinZoom/kMaxZoom in Tweak.x). A small panel (− 1× +, arrows) appears at the bottom-right of the CarPlay screen.

## Tuning
- Target apps: edit `gTargets` in Tweak.x (default: com.google.ios.youtube).
- If nothing zooms: read logs for lines starting `[CarZoom] presentation view id =` (Console / `oslog`) and adjust `gTargets` or the key paths in `AppIdentifierFor`.
- Change `package id`/`Maintainer` in `control` before publishing.
