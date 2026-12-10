const UUID = '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}';
const BARE_ID = new RegExp(`^${UUID}$`, 'i');
const FILES_URL = new RegExp(`(?:^|/)files/(${UUID})(?:[/?#]|$)`, 'i');

// Image and diagram nodes point at stored files as /api/files/<id>/<name>
// (sometimes /files/... or a full URL), and diagrams may carry the bare id.
// Anything else, such as an image hot-linked from another site, gives null.
export function attachmentIdFromSrc(src: unknown): string | null {
  if (typeof src !== 'string') return null;
  const value = src.trim();
  if (BARE_ID.test(value)) return value.toLowerCase();
  const match = FILES_URL.exec(value);
  return match ? match[1].toLowerCase() : null;
}
