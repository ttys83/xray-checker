#!/bin/sh
set -eu
umask 077

repo=ttys83/xray-checker
if [ "${1:-}" = --tag ]; then
    if [ "$#" -lt 2 ] || [ -z "$2" ]; then
        echo 'Expected a release tag after --tag.' >&2
        exit 2
    fi
    tag=$2
    shift 2
else
    tag=
fi

work_dir=$(mktemp -d "${TMPDIR:-/tmp}/xray-checker-install.XXXXXX")
trap 'rm -rf "$work_dir"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
cd "$work_dir"

if [ -z "$tag" ]; then
    wget -O release.json "https://api.github.com/repos/$repo/releases/latest"
    if command -v jsonfilter >/dev/null 2>&1; then
        tag=$(jsonfilter -i release.json -e '@.tag_name')
    elif command -v jq >/dev/null 2>&1; then
        tag=$(jq -er '.tag_name' release.json)
    else
        echo 'Install jsonfilter or jq to read the GitHub release metadata.' >&2
        exit 1
    fi
fi

if ! printf '%s\n' "$tag" | grep -Eq '^v[0-9]+\.[0-9]+\.[0-9]+$'; then
    echo 'GitHub did not return a release tag in vMAJOR.MINOR.PATCH format.' >&2
    exit 1
fi

version=${tag#v}
directory=xray-checker-$version
archive=$directory.tar.gz
download_url=https://github.com/$repo/releases/download/$tag

wget -O "$archive" "$download_url/$archive"
wget -O "$archive.sha256" "$download_url/$archive.sha256"
expected=$(awk -v name="$archive" 'NF == 2 && $2 == name { print $1 }' "$archive.sha256")
actual=$(sha256sum "$archive")
if [ "${actual%% *}" != "$expected" ]; then
    echo "SHA-256 mismatch for $archive. Installation stopped." >&2
    exit 1
fi

tar -xzf "$archive"
if [ "$(cat "$directory/bin/VERSION")" != "$version" ]; then
    echo "The archive version does not match $tag. Installation stopped." >&2
    exit 1
fi
sh "$directory/install.sh" "$@"
