import { Injectable, Logger, OnApplicationBootstrap } from '@nestjs/common';
import { InjectKysely } from 'nestjs-kysely';
import { sql } from 'kysely';
import { KyselyDB } from '@docmost/db/types/kysely.types';

// Returns the number of days, or null when the value is unset or unusable.
export function parseRetentionDays(raw: string | undefined): number | null {
  const value = raw?.trim();
  if (!value || !/^\d+$/.test(value)) return null;
  const days = Number(value);
  return Number.isSafeInteger(days) && days >= 1 ? days : null;
}

// Upstream's daily trash cleanup already deletes pages and spaces that have sat
// in the trash longer than workspaces.trash_retention_days (30 when unset). The
// only way upstream offers to change that number is a licensed settings screen,
// so this writes it from TRASH_RETENTION_DAYS when the app starts. Leaving the
// variable out keeps whatever is stored.
@Injectable()
export class TrashRetentionService implements OnApplicationBootstrap {
  private readonly logger = new Logger(TrashRetentionService.name);

  constructor(@InjectKysely() private readonly db: KyselyDB) {}

  async onApplicationBootstrap(): Promise<void> {
    const raw = process.env.TRASH_RETENTION_DAYS;
    if (raw === undefined || raw.trim() === '') {
      return;
    }

    const days = parseRetentionDays(raw);
    if (days === null) {
      this.logger.warn(
        `Ignoring TRASH_RETENTION_DAYS="${raw}": expected a whole number of days, 1 or more`,
      );
      return;
    }

    try {
      const result = await this.db
        .updateTable('workspaces')
        .set({ trashRetentionDays: days })
        .where('deletedAt', 'is', null)
        .where(sql<boolean>`trash_retention_days is distinct from ${days}`)
        .executeTakeFirst();

      this.logger.log(
        `Trash is kept for ${days} days (${Number(result.numUpdatedRows)} workspace(s) changed)`,
      );
    } catch (error) {
      // Never keep the app from starting over a housekeeping setting.
      this.logger.error(
        'Could not apply TRASH_RETENTION_DAYS',
        error instanceof Error ? error.stack : undefined,
      );
    }
  }
}
