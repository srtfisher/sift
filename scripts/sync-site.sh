#!/bin/sh
# Copies the marketing pages into the web app, which serves them. Run it after changing site/.
set -eu
cd "$(dirname "$0")/.."
mkdir -p web/resources/site web/public/images web/public/fonts
cp site/index.html site/changelog.html site/404.html web/resources/site/
cp site/*.js site/style.css site/llms.txt site/robots.txt site/sitemap.xml web/public/
cp site/images/* web/public/images/
cp site/fonts/* web/public/fonts/
