# Releasing Sift

Push a version tag from `main`:

```sh
git switch main && git pull
git tag v0.1.0
git push origin v0.1.0
```

The [Release workflow](../.github/workflows/release.yml) builds Sift, sets the app's version from the tag, and attaches `Sift.dmg` to a GitHub release. If the build is signed, it also updates the Homebrew cask. Merging to `main` also replaces the DMG in the **Latest from main** pre-release, unless only docs or the website changed. To get a build of another branch, run the workflow by hand from the Actions tab and download its artifact.

## Set up signing, once

macOS only opens a downloaded app without blocking it if it is signed with a Developer ID certificate and notarized by Apple. Until this is set up, releases are marked as pre-releases, people have to allow them in System Settings → Privacy & Security, and macOS asks for Sift's permissions again after every update.

1. Join the [Apple Developer Program](https://developer.apple.com/programs/) ($99 a year). The Apple Development certificate that comes with a free account is not enough.
2. In Xcode, open Settings → Accounts, select the team, and choose Manage Certificates → + → **Developer ID Application**. Only the account holder can create one.
3. In Keychain Access, under My Certificates, right-click that certificate and export it as `certificate.p12` with a password.
4. In [App Store Connect](https://appstoreconnect.apple.com/access/integrations/api), under Users and Access → Integrations, create a **team** API key with the Developer role. Note its key ID and the issuer ID above the list, and download the `.p8` file. Apple only offers the download once.
5. Add the secrets. The commands without a file ask for the value:

   ```sh
   base64 -i certificate.p12 | gh secret set DEVELOPER_ID_CERTIFICATE -R srtfisher/sift
   gh secret set DEVELOPER_ID_CERTIFICATE_PASSWORD -R srtfisher/sift
   gh secret set NOTARY_API_KEY -R srtfisher/sift < AuthKey_XXXX.p8
   gh secret set NOTARY_KEY_ID -R srtfisher/sift
   gh secret set NOTARY_ISSUER_ID -R srtfisher/sift
   ```

6. Move the `.p12` and `.p8` files to a password manager and delete the copies on disk.
7. Test it without releasing anything: `gh workflow run release.yml -R srtfisher/sift`. The Notarize step should run and pass.

## Before the first release

1. Add a license. Without one, nobody else has permission to use or change the code.
2. Make this repository and [homebrew-sift](https://github.com/srtfisher/homebrew-sift) public. Until then, the download and Homebrew only work for people with access.
3. Push the tag, then download `Sift.dmg` from the release on a Mac that has never run Sift, and go through setup.
4. Run `brew install --cask srtfisher/sift/sift` to check the cask.
5. Merge the README and website changes that offer the download. The website deploys from `main`, and its download link skips pre-releases, so it only works once there is a signed release.

## Homebrew

The cask lives in [homebrew-sift](https://github.com/srtfisher/homebrew-sift). The Release workflow sets its version and checksum, and pushes with a deploy key stored in the `HOMEBREW_TAP_DEPLOY_KEY` secret.
