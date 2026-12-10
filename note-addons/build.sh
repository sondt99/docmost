#!/usr/bin/env bash
# Builds the image for this branch: Docmost at the checked-out commit, plus the
# add-ons in this folder.
#
#   note-addons/build.sh [--name "My notes"] [--tag repo:tag] [--with-templates] [--keep]
#
#   --name            product name shown in the interface (rebrand.py). Without
#                     it the name stays "Docmost".
#   --tag             image tag. Default: docmost-local:<version>-note-addons
#   --with-templates  also install the templates API and the daily task pages.
#                     Without it, apply.sh installs only the editor fix that
#                     keeps numbered lists counting.
#   --keep            keep the prepared source tree and print where it is
#
# The checkout is not modified. The commit is exported to a temporary folder,
# the add-ons are applied there, and docker builds that folder with upstream's
# own Dockerfile. Only what is committed gets built.
#
# BUILD_NETWORK sets docker build's --network. The default is "host", which
# also works on a machine where container forwarding is switched off. Use
# BUILD_NETWORK=default for docker's usual build network.
set -euo pipefail

NAME=""
TAG=""
WITH_TEMPLATES=0
KEEP=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --name)
      NAME="${2:?--name needs a value}"
      shift 2
      ;;
    --tag)
      TAG="${2:?--tag needs a value}"
      shift 2
      ;;
    --with-templates)
      WITH_TEMPLATES=1
      shift
      ;;
    --keep)
      KEEP=1
      shift
      ;;
    -h | --help)
      sed -n '2,/^set -euo pipefail$/p' "${BASH_SOURCE[0]}" | sed '$d' | sed -E 's/^# ?//'
      exit 0
      ;;
    *)
      echo "unknown option: $1 (try --help)" >&2
      exit 1
      ;;
  esac
done

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(git -C "$HERE" rev-parse --show-toplevel)"
PREFIX="$(git -C "$HERE" rev-parse --show-prefix)"
PREFIX="${PREFIX%/}"
COMMIT="$(git -C "$ROOT" rev-parse --short HEAD)"

if [[ -n "$(git -C "$ROOT" status --porcelain)" ]]; then
  echo "note: there are uncommitted changes; they are NOT part of this build, which is of $COMMIT" >&2
fi

WORK="$(mktemp -d)"
cleanup() {
  if [[ "$KEEP" == 1 ]]; then
    echo "prepared tree kept at $WORK/docmost"
  else
    rm -rf "$WORK"
  fi
}
trap cleanup EXIT

echo "==> exporting $COMMIT"
TREE="$WORK/docmost"
ADDONS="$WORK/addons"
mkdir "$TREE"
git -C "$ROOT" archive HEAD | tar -x -C "$TREE"
# The add-ons are run from the exported commit as well, then moved out of the
# tree, so docker is handed upstream's layout and nothing besides.
mv "$TREE/$PREFIX" "$ADDONS"

VERSION="$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["version"])' "$TREE/package.json")"
TAG="${TAG:-docmost-local:$VERSION-note-addons}"

if [[ "$WITH_TEMPLATES" == 1 ]]; then
  "$ADDONS/apply.sh" "$TREE"
else
  "$ADDONS/apply.sh" --list-numbering-only "$TREE"
fi
if [[ -n "$NAME" ]]; then
  "$ADDONS/rebrand.py" "$TREE" "$NAME"
fi
ADDONS_COMMIT="$COMMIT" "$ADDONS/install-ee-slot.sh" "$TREE"

echo "==> docker build -> $TAG"
docker build --network="${BUILD_NETWORK:-host}" -t "$TAG" "$TREE"

echo
echo "built $TAG from $COMMIT (Docmost $VERSION)"
echo "check it: $PREFIX/ee-slot-e2e/run.sh $TAG"
