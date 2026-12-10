#!/usr/bin/env python3
"""Replaces the "Docmost" name a person sees with another name.

Usage: ./rebrand.py /path/to/docmost "New name"
Run it after apply.sh, before docker build.

Changed: browser tab title, PWA manifest, header and sign-in logo text,
"Powered by" footers on public pages, email subjects/bodies/footer, the
default email sender name, and translation VALUES in every locale (keys stay,
so screens under ee/ that go through t() are renamed without editing them).

Left alone on purpose:
  - package names, identifiers, URLs, comments, LICENSE files
  - the JWT issuer in token.module.ts (changing it signs every session out)
  - User-Agent headers sent to other sites
  - every file under an ee/ directory (Docmost Enterprise License)

Safe to run more than once. Exits with an error when an expected string is
gone, so an upstream change can't silently leave the old name in place.
"""
import html
import json
import pathlib
import sys

OLD = "Docmost"

if len(sys.argv) != 3:
    sys.exit('usage: ./rebrand.py /path/to/docmost "New name"')
root = pathlib.Path(sys.argv[1])
N = sys.argv[2]
if not (root / "apps/server/src/app.module.ts").is_file():
    sys.exit(f"error: {root} does not look like a Docmost checkout")
if not N.strip() or OLD in N:
    sys.exit(f"error: the new name must be non-empty and must not contain {OLD!r}")


def dq(v):  # complete double-quoted JS string literal
    return json.dumps(v, ensure_ascii=False)


def sq_body(v):  # text inside a single-quoted JS string
    return v.replace("\\", "\\\\").replace("'", "\\'")


def tpl_body(v):  # text inside a JS template literal
    return v.replace("\\", "\\\\").replace("`", "\\`").replace("${", "\\${")


def jsx_text(v):  # JSX child text
    return "{" + dq(v) + "}" if any(c in v for c in "{}<>") else v


def jsx_attr(v):  # JSX attribute value, "=" included
    return "={" + dq(v) + "}"


EDITS = {
    "apps/client/index.html": [
        ("<title>Docmost</title>", f"<title>{html.escape(N, quote=False)}</title>"),
        ('<meta name="apple-mobile-web-app-title" content="Docmost" />',
         f'<meta name="apple-mobile-web-app-title" content="{html.escape(N)}" />'),
    ],
    "apps/client/public/manifest.json": [
        ('"name": "Docmost"', f'"name": {dq(N)}'),
        ('"short_name": "Docmost"', f'"short_name": {dq(N)}'),
    ],
    "apps/client/src/lib/config.ts": [
        ('return "Docmost";', f"return {dq(N)};"),
    ],
    "apps/client/src/components/layouts/global/app-header.tsx": [
        ('aria-label="Docmost"', "aria-label" + jsx_attr(N)),
        ('alt="Docmost"', "alt" + jsx_attr(N)),
        (">\n              Docmost\n            </Text>",
         f">\n              {jsx_text(N)}\n            </Text>"),
    ],
    "apps/client/src/features/auth/components/auth-layout.tsx": [
        ('alt="Docmost"', "alt" + jsx_attr(N)),
        (">\n          Docmost\n        </Text>", f">\n          {jsx_text(N)}\n        </Text>"),
    ],
    "apps/client/src/features/home/components/home-ai-prompt.tsx": [
        ('workspace?.name ?? "Docmost"', f"workspace?.name ?? {dq(N)}"),
    ],
    "apps/client/src/pages/public-space/public-space-directory-page.tsx": [
        (">\n                Docmost\n              </a>", f">\n                {jsx_text(N)}\n              </a>"),
    ],
    "apps/client/src/features/public-space/components/docs/docs-footer-branding.tsx": [
        ("Powered by Docmost", f"Powered by {jsx_text(N)}"),
    ],
    "apps/server/src/core/workspace/services/workspace-invitation.service.ts": [
        ("has accepted your Docmost invite`", f"has accepted your {tpl_body(N)} invite`"),
        ("invited you to Docmost`", f"invited you to {tpl_body(N)}`"),
    ],
    "apps/server/src/core/integration/oauth/oauth.service.ts": [
        ("linking your account from Docmost'", f"linking your account from {sq_body(N)}'"),
        ("connected to a different Docmost user.", f"connected to a different {sq_body(N)} user."),
    ],
    "apps/server/src/integrations/environment/environment.service.ts": [
        ("getConfigValue('MAIL_FROM_NAME', 'Docmost')",
         f"getConfigValue('MAIL_FROM_NAME', '{sq_body(N)}')"),
    ],
    "apps/server/src/integrations/transactional/emails/invitation-email.tsx": [
        ("You have been invited to Docmost.", f"You have been invited to {jsx_text(N)}."),
    ],
    "apps/server/src/integrations/transactional/emails/siem-destination-failing-email.tsx": [
        ("Docmost cannot deliver", f"{jsx_text(N)} cannot deliver"),
        ("Docmost keeps retrying", f"{jsx_text(N)} keeps retrying"),
    ],
    "apps/server/src/integrations/transactional/partials/partials.tsx": [
        ("{new Date().getFullYear()} Docmost, All Rights Reserved",
         "{new Date().getFullYear()} " + jsx_text(N) + ", All Rights Reserved"),
    ],
}

problems = []
for rel, pairs in EDITS.items():
    p = root / rel
    if not p.is_file():
        problems.append(f"{rel}: file is gone")
        continue
    s = p.read_text(encoding="utf-8")
    before = s
    for old, new in pairs:
        if old in s:
            s = s.replace(old, new)
        elif new not in s:
            problems.append(f"{rel}: expected text not found:\n    {old!r}")
    if s != before:
        p.write_text(s, encoding="utf-8")
        print(f"  renamed  {rel}")
    else:
        print(f"  ok       {rel}")


def rename_values(node):
    if isinstance(node, dict):
        return {k: rename_values(v) for k, v in node.items()}
    if isinstance(node, str):
        return node.replace(OLD, N)
    return node


locales = sorted((root / "apps/client/public/locales").glob("*/translation.json"))
if not locales:
    problems.append("apps/client/public/locales/*/translation.json: none found")
for f in locales:
    raw = f.read_text(encoding="utf-8")
    data = json.loads(raw)
    new = rename_values(data)
    rel = f.relative_to(root)
    if new == data:
        print(f"  ok       {rel}")
        continue
    nl = "\n" if raw.endswith("\n") else ""
    f.write_text(json.dumps(new, ensure_ascii=False, indent=2) + nl, encoding="utf-8")
    n = sum(1 for k in data if data[k] != new[k])
    print(f"  renamed  {rel} ({n} values)")

if problems:
    sys.exit("error: Docmost moved some text; update rebrand.py before building:\n  "
             + "\n  ".join(problems))
print(f"==> done: visible name is now {N!r}. Rebuild the image for it to take effect.")
