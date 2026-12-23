# Releasing Sift

Push a version tag from `main`:

```sh
git tag v0.1.0
git push origin v0.1.0
```

The [Release workflow](../.github/workflows/release.yml) builds Sift, sets the app's version from the tag, and attaches `Sift.dmg` to a GitHub release. To get a build without a release, run the workflow by hand from the Actions tab and download its artifact.

## Signing

macOS only opens a downloaded app without a warning if it is signed with a Developer ID certificate and notarized by Apple. Both need a paid [Apple Developer Program](https://developer.apple.com/programs/) membership. An Apple Development certificate, the kind Xcode makes for a free account, is not enough.

Until the secrets below exist, releases are marked as pre-releases. People have to allow them in System Settings → Privacy & Security, and macOS asks for the microphone and call audio permissions again after every update.

| Repository secret | What it is |
| --- | --- |
| `DEVELOPER_ID_CERTIFICATE` | A Developer ID Application certificate with its private key, exported from Keychain Access as a `.p12` file and base64-encoded: `base64 -i certificate.p12` |
| `DEVELOPER_ID_CERTIFICATE_PASSWORD` | The password chosen when exporting it |
| `NOTARY_API_KEY` | The contents of an App Store Connect team API key (`.p8`) with the Developer role |
| `NOTARY_KEY_ID` | That key's ID |
| `NOTARY_ISSUER_ID` | The issuer ID shown above the list of keys |

## Homebrew

A cask can point at `https://github.com/srtfisher/sift/releases/download/v#{version}/Sift.dmg` once the repository is public and the releases are notarized. Release files in a private repository can only be downloaded by people with access to it.
