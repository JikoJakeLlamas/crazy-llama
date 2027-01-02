#!/bin/sh
# Builds the website and puts it on the branch "website" on GitHub, from where Render serves it.
# That branch holds only the newest build, without history, so that the repository does not grow with every update.
set -eu
cd "$(dirname "$0")"
GODOT="${GODOT:-./tools/godot/Godot.app/Contents/MacOS/Godot}" sh build-web.sh
# A commit made beside the working folder: neither the current branch nor its files are touched.
INDEX="$(mktemp -d)/index"
export GIT_INDEX_FILE="$INDEX"
git --work-tree=build/web add -f -A .
TREE="$(git write-tree)"
COMMIT="$(git commit-tree "$TREE" -m "Website built from $(git rev-parse --short HEAD)")"
git push --force origin "$COMMIT:refs/heads/website"
