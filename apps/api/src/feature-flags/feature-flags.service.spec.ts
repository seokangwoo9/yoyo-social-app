import { FeatureFlagsService } from './feature-flags.service';

describe('FeatureFlagsService', () => {
  let service: FeatureFlagsService;

  beforeEach(() => {
    service = new FeatureFlagsService();
  });

  it('enables registered features by default', () => {
    expect(service.evaluate('social.dynamic.publish', 'user-1')).toMatchObject({
      enabled: true,
      reason: 'default',
    });
  });

  it('applies a global state change to all users', async () => {
    await service.setGlobalState(
      'social.dynamic.publish',
      'disabled',
      'tester',
    );

    expect(service.evaluate('social.dynamic.publish', 'user-1')).toMatchObject({
      enabled: false,
      reason: 'global_override',
    });
  });

  it('applies and removes a user level restriction', async () => {
    const restriction = await service.addUserRestriction({
      userId: 'user-1',
      featureKey: 'social.dynamic.publish',
      effect: 'deny',
      reason: 'test restriction',
    });

    expect(service.evaluate('social.dynamic.publish', 'user-1')).toMatchObject({
      enabled: false,
      reason: 'user_restriction',
      restrictionId: restriction.id,
    });
    expect(service.evaluate('social.dynamic.publish', 'user-2').enabled).toBe(
      true,
    );

    await service.removeUserRestriction(restriction.id);
    expect(service.evaluate('social.dynamic.publish', 'user-1').enabled).toBe(
      true,
    );
  });
});
