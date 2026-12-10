import { Module } from '@nestjs/common';
import { NoopAuditModule } from '../integrations/audit/audit.module';
import { LicenseService } from './licence/license.service';
import { DocxExportController } from './docx-export/docx-export.controller';
import { TrashRetentionService } from './trash-retention/trash-retention.service';

// Everything under ee/ in this build is our own code, installed by
// install-ee-slot.sh into the folder the private Docmost EE submodule would
// occupy. No Docmost EE code is present.
@Module({
  // app.module drops NoopAuditModule as soon as an EeModule exists, because the
  // real EE brings its own audit service. We have none, so bring the no-op back.
  imports: [NoopAuditModule],
  providers: [LicenseService, TrashRetentionService],
  controllers: [DocxExportController],
})
export class EeModule {}
