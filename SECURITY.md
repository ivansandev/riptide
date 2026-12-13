# Security

Riptide talks to a USB device and, with your permission, reshapes mouse events, so security
reports are taken seriously.

**Reporting.** Please use GitHub's private vulnerability reporting
(*Security › Report a vulnerability* on the repository) rather than a public issue.
You will get a reply within a week.

**What Riptide does and does not do**

- It opens only the receiver's vendor configuration collection. It never reads the mouse's
  keyboard or pointer interfaces, and it never records keystrokes.
- It refuses to send the reports that reboot the mouse into its firmware bootloader (`0x10`)
  or factory-reset it (`0x0C`), and it never updates mouse firmware.
- Accessibility access is used only to smooth scroll events and to recognise gestures on the
  button you choose.
- Updates are delivered with [Sparkle](https://sparkle-project.org). Every update is signed
  with an EdDSA key held by the maintainer and must also carry a valid Apple Developer ID
  signature, so a tampered download is rejected.
