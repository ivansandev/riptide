# Releasing

Releases are built, signed and notarized on the maintainer's Mac, so no signing secrets
live in GitHub. CI only runs the tests and an unsigned build.

## One-time setup

1. **Developer ID Application** certificate in the login keychain
   (`security find-identity -v -p codesigning` lists it).
2. **Notarization credentials** stored under the profile name `riptide`:
   ```bash
   xcrun notarytool store-credentials riptide \
     --key ~/.appstoreconnect/private_keys/AuthKey_<KEY_ID>.p8 --key-id <KEY_ID> --issuer <ISSUER_ID>
   ```
3. **Sparkle signing key** at `~/.config/riptide/sparkle_ed25519.key` (also in the login
   keychain under the account `riptide`). Its public half is `SUPublicEDKey` in
   `Resources/Info.plist`. **Back it up somewhere safe.** If it is lost, installed copies can
   no longer verify updates and users must reinstall by hand.
4. `gh auth login` with access to `ivansandev/riptide` and `ivansandev/homebrew-tap`.

## Cutting a release

1. Add a `## x.y.z` section to `CHANGELOG.md` and commit it.
2. `Scripts/release.sh x.y.z` builds a universal app, notarizes the app and the DMG, verifies
   them with Gatekeeper, signs the update and writes `build/release/appcast.xml`.
3. `Scripts/release.sh x.y.z --publish` does the same, then tags `vx.y.z`, creates the GitHub
   release with the DMG and appcast, and bumps the Homebrew cask.

Installed copies read `https://github.com/ivansandev/riptide/releases/latest/download/appcast.xml`,
so publishing the release is what makes the update appear.
