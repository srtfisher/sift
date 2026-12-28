# Releasing Sift

1. Describe the new version at the top of [CHANGELOG.md](../CHANGELOG.md), run `scripts/build-changelog.mjs` to update the website's copy, and merge both.
2. Push a version tag from `main`:

   ```sh
   git switch main && git pull
   git tag v0.1.0
   git push origin v0.1.0
   ```

The [Release workflow](../.github/workflows/release.yml) builds Sift, sets the app's version from the tag, signs it in a separate job that runs none of its dependencies' code, and attaches `Sift.dmg` to a GitHub release. If the build is signed, it also updates the Homebrew cask and attaches `appcast.xml`, the file installed copies of Sift read to find the update. Merging to `main` also replaces the DMG in the **Latest from main** pre-release, unless only docs or the website changed. To get a build of another branch, run the workflow by hand from the Actions tab and download its artifact.

## Write the changelog

People read these notes in the update window, on the GitHub release and at [siftnotes.xyz/changelog](https://siftnotes.xyz/changelog), usually while deciding whether to update. The release stops if the version has no entry. CI stops if the website's copy is out of date.

- Say what someone can do now, or what stopped going wrong, in the words they see in the app. Leave out pull requests, file names and how it was built.
- Leave out changes nobody using Sift would notice. If that is all of them, say so in one plain sentence.
- Put the most important change first. With more than a few, open with a one-sentence summary and group them under **New**, **Better** and **Fixed**.
- If someone has to do something, or something works differently, say so.
- Keep each point to a sentence or two on one line. The update window shows headings, bold, links and flat lists.

"Notes arrive sooner. Sift looks up the calendar event while it transcribes the call, not afterward." is a good entry. "Parallelize calendar lookup (#36)" is not.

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

## Set up update signing, once

Sift only installs an update signed with the private half of `SUPublicEDKey` in `app/Resources/Info.plist`. Signed releases stop without it. The key was made on the maintainer's Mac and is in its login keychain as **Sift update signing key**.

1. Give it to the Release workflow:

   ```sh
   security find-generic-password -s "Sift update signing key" -w | gh secret set SPARKLE_PRIVATE_KEY -R srtfisher/sift
   ```

2. Save a copy in a password manager. GitHub never shows a secret again.

To replace a lost key, make a new one, and change the secret and `SUPublicEDKey` together:

```sh
openssl genpkey -algorithm ED25519 -outform DER | base64
```

Installed copies accept the new key as long as the DMG is signed with the same Developer ID certificate, so never replace both at once.

## Before the first release

1. Make this repository and [homebrew-sift](https://github.com/srtfisher/homebrew-sift) public. Until then, the download and Homebrew only work for people with access.
2. Push the tag, then download `Sift.dmg` from the release on a Mac that has never run Sift, and go through setup.
3. Run `brew install --cask srtfisher/sift/sift` to check the cask.
4. Merge the README and website changes that offer the download. The website deploys from `main`, and its download link skips pre-releases, so it only works once there is a signed release.

## Homebrew

The cask lives in [homebrew-sift](https://github.com/srtfisher/homebrew-sift). The Release workflow sets its version and checksum, and pushes with a deploy key stored in the `HOMEBREW_TAP_DEPLOY_KEY` secret.
