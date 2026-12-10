#!/usr/bin/env bash
# Installs the add-ons in ee-slot/ into a Docmost checkout, in the folder the
# private EE submodule would occupy (apps/server/src/ee). That folder is empty in
# a build from public source, and upstream already loads whatever it finds there,
# so no upstream file is edited. Safe to run more than once.
#
#   ./install-ee-slot.sh /path/to/docmost
#
# What it adds: Word (DOCX) export, the public-space appearance settings, and
# TRASH_RETENTION_DAYS. See README.md, "EE slot add-ons". build.sh runs this
# for you; run it by hand only to prepare a tree yourself.
set -euo pipefail

TREE="${1:-}"
if [[ -z "$TREE" ]]; then
  echo "usage: ./install-ee-slot.sh /path/to/docmost" >&2
  exit 1
fi

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$HERE/ee-slot"
SLOT="$TREE/apps/server/src/ee"
MARK=".ee-slot-addon"

die() {
  echo "error: $*" >&2
  exit 1
}

[[ -f "$TREE/apps/server/src/app.module.ts" ]] || die "$TREE does not look like a Docmost checkout"
[[ -d "$SRC" ]] || die "missing $SRC"
mkdir -p "$SLOT"

# Never write over the real EE code: only an empty slot, or one this script filled.
if [[ -n "$(ls -A "$SLOT")" && ! -f "$SLOT/$MARK" ]]; then
  die "$SLOT is not empty and was not filled by this script; refusing to touch it"
fi

# Upstream code the add-ons lean on. A miss means upstream moved something and
# the add-on needs a look before this build can be trusted.
anchor() {
  local file="$1" text="$2" why="$3"
  grep -qF -- "$text" "$TREE/$file" || die "upstream changed: $why
       expected to find: $text
       in: $file"
}

echo "==> checking upstream anchors"
anchor apps/server/src/app.module.ts "require('./ee/ee.module')" \
  "app.module no longer loads ee/ee.module"
anchor apps/server/src/app.module.ts "enterpriseModules.length > 0 ? [] : [NoopAuditModule]" \
  "app.module no longer swaps NoopAuditModule out when EE is present"
anchor apps/server/src/integrations/environment/license-check.service.ts \
  "require('../../ee/licence/license.service')" \
  "LicenseCheckService no longer loads ee/licence/license.service"
anchor apps/server/src/core/page/services/trash-cleanup.service.ts \
  "workspace.trashRetentionDays ?? DEFAULT_TRASH_RETENTION_DAYS" \
  "page trash cleanup no longer reads workspaces.trash_retention_days"
anchor apps/server/src/core/space/services/space-trash-cleanup.service.ts \
  "workspace.trashRetentionDays ?? DEFAULT_TRASH_RETENTION_DAYS" \
  "space trash cleanup no longer reads workspaces.trash_retention_days"
anchor apps/client/src/features/page/services/page-service.ts '"/docx-export"' \
  "the export modal no longer posts to /docx-export"
anchor apps/client/src/ee/features.ts "DOCX_EXPORT: 'export:docx'" \
  "the DOCX export feature key changed"
anchor apps/client/src/ee/features.ts "PUBLIC_SPACE_APPEARANCE: 'public-space:appearance'" \
  "the public-space appearance feature key changed"
anchor packages/editor-ext/src/index.ts "pageNodeToDocxBuffer" \
  "@docmost/editor-ext no longer exports pageNodeToDocxBuffer"

# Every method upstream calls on the licence service must exist in ours. A call
# to a missing one would throw inside upstream's try/catch and quietly read as
# "no licence", which is exactly the kind of silent break to catch here.
CHECK="$TREE/apps/server/src/integrations/environment/license-check.service.ts"
OURS="$SRC/licence/license.service.ts"
called="$(grep -oE 'licenseService\.[A-Za-z]+\(' "$CHECK" | sed -E 's/licenseService\.([A-Za-z]+)\(/\1/' | sort -u)"
[[ -n "$called" ]] || die "upstream changed: found no licenseService.<method>() calls in license-check.service.ts"
for method in $called; do
  grep -qE "^  (async )?$method\(" "$OURS" ||
    die "upstream changed: it now calls licenseService.$method(), which ee-slot/licence/license.service.ts does not have"
done

echo "==> installing into $SLOT"
if [[ -f "$SLOT/$MARK" ]]; then
  find "$SLOT" -mindepth 1 -delete
fi
cp -r "$SRC/." "$SLOT/"
{
  echo "Filled by install-ee-slot.sh from ${ADDONS_COMMIT:-$(git -C "$HERE" rev-parse --short HEAD 2>/dev/null || echo unknown)}"
  echo "Not Docmost EE code. Source: ee-slot/ in the add-on repository."
} >"$SLOT/$MARK"

find "$SLOT" -type f | sort | sed "s#^$TREE/#    #"
echo "done"
