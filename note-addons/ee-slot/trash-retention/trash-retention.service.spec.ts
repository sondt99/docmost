import {
  parseRetentionDays,
  TrashRetentionService,
} from './trash-retention.service';

describe('parseRetentionDays', () => {
  it.each([
    ['1', 1],
    ['7', 7],
    [' 14 ', 14],
    ['365', 365],
  ])('reads %p as %p days', (raw, days) => {
    expect(parseRetentionDays(raw)).toBe(days);
  });

  it.each([[undefined], [''], ['  '], ['0'], ['-3'], ['1.5'], ['7d'], ['abc'], ['1e3']])(
    'rejects %p',
    (raw) => {
      expect(parseRetentionDays(raw)).toBeNull();
    },
  );
});

describe('TrashRetentionService', () => {
  const original = process.env.TRASH_RETENTION_DAYS;
  afterEach(() => {
    if (original === undefined) delete process.env.TRASH_RETENTION_DAYS;
    else process.env.TRASH_RETENTION_DAYS = original;
  });

  // A stand-in for the Kysely chain that records what would be written.
  function fakeDb() {
    const calls: { set?: any } = {};
    const chain: any = {
      updateTable: jest.fn(() => chain),
      set: jest.fn((value) => {
        calls.set = value;
        return chain;
      }),
      where: jest.fn(() => chain),
      executeTakeFirst: jest.fn(async () => ({ numUpdatedRows: BigInt(1) })),
    };
    return { chain, calls };
  }

  it('leaves the stored value alone when the variable is unset', async () => {
    delete process.env.TRASH_RETENTION_DAYS;
    const { chain } = fakeDb();
    await new TrashRetentionService(chain).onApplicationBootstrap();
    expect(chain.updateTable).not.toHaveBeenCalled();
  });

  it('leaves the stored value alone when the variable is not a day count', async () => {
    process.env.TRASH_RETENTION_DAYS = 'soon';
    const { chain } = fakeDb();
    await new TrashRetentionService(chain).onApplicationBootstrap();
    expect(chain.updateTable).not.toHaveBeenCalled();
  });

  it('writes the day count to the workspaces table', async () => {
    process.env.TRASH_RETENTION_DAYS = '14';
    const { chain, calls } = fakeDb();
    await new TrashRetentionService(chain).onApplicationBootstrap();
    expect(chain.updateTable).toHaveBeenCalledWith('workspaces');
    expect(calls.set).toEqual({ trashRetentionDays: 14 });
  });

  it('does not stop the app when the write fails', async () => {
    process.env.TRASH_RETENTION_DAYS = '14';
    const { chain } = fakeDb();
    chain.executeTakeFirst.mockRejectedValue(new Error('db down'));
    await expect(
      new TrashRetentionService(chain).onApplicationBootstrap(),
    ).resolves.toBeUndefined();
  });
});
