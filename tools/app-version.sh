#!/bin/sh
# usage: app-version.sh <app source dir> [version|date]
# The release an app is built from, read from git: the nearest 27.0-N tag (CI tags every release) and the date of the
# tagged commit. 27.0-0 where there is no tag or no repository.
root=$1
tag=
# The .git check keeps git from answering for a repository the source folder merely sits inside
if [ -e "$root/.git" ]; then
    tag=$(git -c safe.directory='*' -C "$root" describe --tags --abbrev=0 --match '[0-9]*.[0-9]*-[0-9]*' 2>/dev/null)
fi
case ${2:-version} in
    date)
        date=
        [ -n "$tag" ] && date=$(git -c safe.directory='*' -C "$root" log -1 --format=%cs "$tag" 2>/dev/null)
        echo "${date:-$(date -u +%F)}"
        ;;
    *)
        echo "${tag:-27.0-0}"
        ;;
esac
