#!/bin/sh
# usage: stamp-metainfo.sh <app source dir> <metainfo.xml.in>
# Prints the file with @VERSION@ and @DATE@ (the newest <release>) filled from the release tag.
here=$(dirname "$0")
version=$(sh "$here/app-version.sh" "$1" version)
date=$(sh "$here/app-version.sh" "$1" date)
exec sed -e "s/@VERSION@/$version/g" -e "s/@DATE@/$date/g" "$2"
