import { attachmentIdFromSrc } from './attachment-id';

const ID = '019ab3c2-1f2e-7a3b-9c4d-5e6f7a8b9c0d';

describe('attachmentIdFromSrc', () => {
  it.each([
    [`/api/files/${ID}/screenshot.png`],
    [`/files/${ID}/screenshot.png`],
    [`files/${ID}/a%20b.png`],
    [`/api/files/${ID}/x.png?t=1`],
    [`http://docs.example.com:3000/api/files/${ID}/x.png`],
    [`/api/files/${ID}`],
    [ID],
    [ID.toUpperCase()],
  ])('finds the stored file id in %s', (src) => {
    expect(attachmentIdFromSrc(src)).toBe(ID);
  });

  it.each([
    ['https://example.com/cat.png'],
    ['https://example.com/files/not-a-uuid/cat.png'],
    [`https://example.com/notfiles/${ID}x/cat.png`],
    ['data:image/png;base64,AAAA'],
    [''],
    [undefined],
    [null],
    [42],
  ])('returns null for %p', (src) => {
    expect(attachmentIdFromSrc(src)).toBeNull();
  });
});
