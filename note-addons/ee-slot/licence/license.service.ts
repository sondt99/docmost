import { Injectable } from '@nestjs/common';

// Features whose whole implementation is open code: either upstream AGPL code
// that is only held back by a licence check, or code in this slot. Nothing here
// turns on a screen from Docmost's Enterprise-licensed client folder.
//   export:docx             -> ee/docx-export (this slot) + AGPL export modal
//   public-space:appearance -> AGPL public-space settings, server and renderer
export const SLOT_FEATURES: ReadonlySet<string> = new Set([
  'export:docx',
  'public-space:appearance',
]);

// Answers the calls LicenseCheckService makes into the EE licence module. It
// holds no key and checks none: it reports the fixed list above, and the tier
// stays "free".
@Injectable()
export class LicenseService {
  isValidEELicense(_licenseKey?: string): boolean {
    return false;
  }

  hasFeature(_licenseKey: string, feature: string): boolean {
    return SLOT_FEATURES.has(feature);
  }

  getFeatures(_licenseKey?: string): string[] {
    return [...SLOT_FEATURES];
  }

  getLicenseType(_licenseKey?: string): string | null {
    return null;
  }

  getHardSeatLimit(_licenseKey?: string): number | null {
    return null;
  }

  async refreshSeatUsage(_licenseKey?: string): Promise<void> {
    return;
  }
}
