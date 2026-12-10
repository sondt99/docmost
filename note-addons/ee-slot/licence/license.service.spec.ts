import { LicenseService, SLOT_FEATURES } from './license.service';
import { LicenseCheckService } from '../../integrations/environment/license-check.service';

describe('slot LicenseService', () => {
  const licence = new LicenseService();

  it('grants only the slot features', () => {
    expect([...SLOT_FEATURES].sort()).toEqual(['export:docx', 'public-space:appearance']);
    expect(licence.hasFeature('', 'export:docx')).toBe(true);
    expect(licence.hasFeature('', 'public-space:appearance')).toBe(true);
    for (const feature of ['retention', 'templates', 'api:keys', 'mfa', 'ai', 'bases', 'sso:custom']) {
      expect(licence.hasFeature('', feature)).toBe(false);
    }
  });

  it('never claims a valid licence, tier or seat limit', () => {
    expect(licence.isValidEELicense('anything')).toBe(false);
    expect(licence.getLicenseType('anything')).toBeNull();
    expect(licence.getHardSeatLimit('anything')).toBeNull();
  });

  it('is what upstream LicenseCheckService reports when self-hosted', () => {
    const check = new LicenseCheckService(
      { get: () => licence } as any,
      { isCloud: () => false } as any,
    );
    expect(check.resolveTier('', 'free')).toBe('free');
    expect(check.resolveFeatures('', 'free').sort()).toEqual(['export:docx', 'public-space:appearance']);
    expect(check.hasFeature('', 'export:docx')).toBe(true);
    expect(check.hasFeature('', 'retention')).toBe(false);
    expect(check.isValidEELicense('')).toBe(false);
  });
});
