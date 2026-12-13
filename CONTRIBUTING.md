# Contributing

Thanks for helping. Riptide is a small Swift package with no Xcode project.

```bash
swift test                    # unit tests, no hardware needed
Scripts/build-app.sh          # build/Riptide.app, signed with your development certificate if you have one
```

- Keep `SharkKit` free of UI code; protocol changes need a test built from a real hardware
  capture (see `Tests/SharkKitTests`).
- Anything that writes to the mouse must restore the user's settings when a test finishes.
  The hardware round-trip test runs only with `RIPTIDE_HARDWARE=1`.
- Never add code that sends report `0x10` (bootloader) or `0x0C` (factory reset).
- Other Attack Shark models are welcome. Please include the receiver's USB product ID and the
  reports you captured.

By contributing you agree that your contributions are licensed under the MIT License.
