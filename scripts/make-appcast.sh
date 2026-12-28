#!/bin/sh
# Prints the feed that tells installed copies of Sift about a new version.
# Needs the update signing key in SPARKLE_PRIVATE_KEY.
# Usage: make-appcast.sh VERSION BUILD DMG
set -eu
version=$1 build=$2
dmg=$(cd "$(dirname "$3")" && pwd)/$(basename "$3")
cd "$(dirname "$0")/.."
if [ -z "${SPARKLE_PRIVATE_KEY:-}" ]; then
    echo "SPARKLE_PRIVATE_KEY is missing, so installed copies of Sift could not update. See docs/releasing.md." >&2
    exit 1
fi
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
(umask 077; printf %s "$SPARKLE_PRIVATE_KEY" | base64 -d > "$work/key")

# The last 32 bytes of an Ed25519 public key in DER form are the key itself.
public=$(openssl pkey -inform DER -in "$work/key" -pubout -outform DER | tail -c 32 | base64)
if ! grep -qF "<key>SUPublicEDKey</key><string>$public</string>" app/Resources/Info.plist; then
    echo "SPARKLE_PRIVATE_KEY does not match SUPublicEDKey in Info.plist, so Sift would refuse this update." >&2
    exit 1
fi
openssl pkeyutl -sign -rawin -keyform DER -inkey "$work/key" -in "$dmg" -out "$work/signature"
signature=$(base64 < "$work/signature" | tr -d '\n')
notes=$(scripts/release-notes.sh "$version" 5)
minimum=$(sed -n 's/.*<key>LSMinimumSystemVersion<\/key><string>\(.*\)<\/string>.*/\1/p' app/Resources/Info.plist)
repository=https://github.com/srtfisher/sift

cat <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Sift</title>
    <item>
      <title>Sift $version</title>
      <pubDate>$(LC_ALL=C date -u '+%a, %d %b %Y %H:%M:%S +0000')</pubDate>
      <sparkle:version>$build</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>$minimum</sparkle:minimumSystemVersion>
      <sparkle:hardwareRequirements>arm64</sparkle:hardwareRequirements>
      <sparkle:fullReleaseNotesLink>$repository/blob/main/CHANGELOG.md</sparkle:fullReleaseNotesLink>
      <description sparkle:format="markdown"><![CDATA[$notes]]></description>
      <enclosure url="$repository/releases/download/v$version/Sift.dmg" length="$(($(wc -c < "$dmg")))" type="application/octet-stream" sparkle:edSignature="$signature"/>
    </item>
  </channel>
</rss>
XML
