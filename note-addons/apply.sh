#!/usr/bin/env bash
# Copies this add-on into a Docmost checkout and wires it in.
# Safe to run more than once: nothing is duplicated on a second run.
#
#   --list-numbering-only   install only the editor fix that keeps numbered
#                           lists counting; no templates, no daily task pages
set -euo pipefail

LIST_ONLY=0
if [[ "${1:-}" == "--list-numbering-only" ]]; then
  LIST_ONLY=1
  shift
fi

DOCMOST_DIR="${1:-}"
if [[ -z "$DOCMOST_DIR" ]]; then
  echo "usage: ./apply.sh [--list-numbering-only] /path/to/docmost" >&2
  exit 1
fi
if [[ ! -f "$DOCMOST_DIR/apps/server/src/app.module.ts" ]]; then
  echo "error: $DOCMOST_DIR does not look like a Docmost checkout" >&2
  exit 1
fi

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVER="$DOCMOST_DIR/apps/server/src"
CLIENT="$DOCMOST_DIR/apps/client/src"

if [[ "$LIST_ONLY" == 0 ]]; then
  echo "==> copying server source"
  # Whole directories, not a hand-written list: a file added here must never be
  # silently left out of the build.
  mkdir -p "$SERVER/core/template/dto" "$SERVER/integrations/daily-task"
  cp -v "$HERE/src/core/template/"*.ts "$SERVER/core/template/"
  cp -v "$HERE/src/core/template/dto/"*.ts "$SERVER/core/template/dto/"
  cp -v "$HERE/src/integrations/daily-task/"*.ts "$SERVER/integrations/daily-task/"

  echo "==> copying client source"
  mkdir -p "$CLIENT/features/page-template/components"
  cp -v "$HERE/client/src/features/page-template/"*.ts "$CLIENT/features/page-template/"
  cp -v "$HERE/client/src/features/page-template/components/"*.tsx \
        "$CLIENT/features/page-template/components/"

fi

echo "==> copying editor extension"
mkdir -p "$CLIENT/features/editor/extensions"
cp -v "$HERE/client/src/features/editor/extensions/"*.ts \
      "$CLIENT/features/editor/extensions/"

echo "==> wiring it in"
python3 - "$DOCMOST_DIR" "$LIST_ONLY" <<'PY'
import sys, re, pathlib

root = pathlib.Path(sys.argv[1])
list_only = sys.argv[2] == "1"


def register_module(path, import_line, module_name, anchor):
    """Adds a Nest module to another module's imports: [...] array."""
    p = root / path
    s = p.read_text()
    changed = False

    if import_line not in s:
        imports = list(re.finditer(r"^import .*?;$", s, re.M))
        end = imports[-1].end()
        s = s[:end] + "\n" + import_line + s[end:]
        changed = True

    if not re.search(rf"^\s*{module_name},\s*$", s, re.M):
        idx = s.index(anchor)
        line_start = s.rindex("\n", 0, idx) + 1
        indent = re.match(r"\s*", s[line_start:idx]).group(0)
        s = s[:line_start] + f"{indent}{module_name},\n" + s[line_start:]
        changed = True

    if changed:
        p.write_text(s)
        print(f"  patched {path}: {module_name}")
    else:
        print(f"  {path}: {module_name} already registered")


def insert_before(path, anchor, block, marker):
    """Inserts `block` immediately before `anchor`, once.

    `anchor` may be a tuple of alternatives, newest Docmost layout first, so
    the same apply.sh keeps working on older checkouts too.
    """
    p = root / path
    s = p.read_text()

    if marker in s:
        print(f"  {path}: {marker} already present")
        return

    anchors = (anchor,) if isinstance(anchor, str) else tuple(anchor)
    found = next((a for a in anchors if a in s), None)
    if found is None:
        raise SystemExit(
            f"error: could not find the anchor in {path}.\n"
            f"Docmost has moved it; update apply.sh before building.\n"
            f"anchors tried:\n" + "\n---\n".join(anchors)
        )

    s = s.replace(found, block + found, 1)
    p.write_text(s)
    print(f"  patched {path}: {marker}")


def add_import(path, import_line):
    p = root / path
    s = p.read_text()
    if import_line in s:
        return
    imports = list(re.finditer(r"^import .*?;$", s, re.M))
    end = imports[-1].end()
    s = s[:end] + "\n" + import_line + s[end:]
    p.write_text(s)
    print(f"  patched {path}: import")


HEADER_MENU = "apps/client/src/features/page/components/header/page-header-menu.tsx"
EXTENSIONS = "apps/client/src/features/editor/extensions/extensions.ts"


def wire_list_numbering():
    add_import(
        EXTENSIONS,
        'import { ContinuedOrderedList } from '
        '"@/features/editor/extensions/continued-ordered-list";',
    )
    insert_before(
        EXTENSIONS,
        anchor="  TaskList,\n",
        block="  ContinuedOrderedList,\n",
        marker="ContinuedOrderedList,",
    )


def wire_templates_and_daily_tasks():
    # server
    register_module(
        "apps/server/src/core/core.module.ts",
        "import { TemplateModule } from './template/template.module';",
        "TemplateModule",
        "SessionModule,",
    )
    register_module(
        "apps/server/src/app.module.ts",
        "import { DailyTaskModule } from './integrations/daily-task/daily-task.module';",
        "DailyTaskModule",
        "CoreModule,",
    )
    # client: page menu entries + their modals
    add_import(
        HEADER_MENU,
        'import {\n'
        '  PageTemplateMenuItems,\n'
        '  PageTemplateModals,\n'
        '} from "@/features/page-template";',
    )
    insert_before(
        HEADER_MENU,
        anchor=(
            # v0.98+: Export is wrapped in a Tooltip that explains disabled exports
            "          <Tooltip\n"
            "            label={exportDisabledLabel}\n"
            "            disabled={!exportDisabled}\n"
            '            position="left"\n'
            "            withArrow\n"
            "          >\n"
            "            <Menu.Item\n"
            "              leftSection={<IconFileExport size={16} />}\n",
            # v0.97
            "          <Menu.Item\n"
            "            leftSection={<IconFileExport size={16} />}\n"
            "            onClick={openExportModal}\n"
            "          >",
        ),
        block="          <PageTemplateMenuItems readOnly={readOnly} />\n\n",
        marker="<PageTemplateMenuItems",
    )
    insert_before(
        HEADER_MENU,
        anchor=(
            "      <ExportModal\n"
            '        type="page"\n'
            "        id={page.id}"
        ),
        block=(
            "      <PageTemplateModals\n"
            "        pageId={page.id}\n"
            "        spaceId={page.spaceId}\n"
            "        pageTitle={page.title}\n"
            "      />\n\n"
        ),
        marker="<PageTemplateModals",
    )


wire_list_numbering()
if not list_only:
    wire_templates_and_daily_tasks()
PY

echo "==> done. Rebuild the image for the change to take effect."
