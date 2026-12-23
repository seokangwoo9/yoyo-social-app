export type FeatureState = 'enabled' | 'disabled';

export type RestrictionEffect =
  'deny' | 'read_only' | 'suppress_discovery' | 'require_approval';

export interface FeatureDefinition {
  key: string;
  name: string;
  description: string;
  risk: 'low' | 'medium' | 'high';
  defaultState: FeatureState;
  state: FeatureState;
  updatedAt: string;
  updatedBy: string;
}

export interface UserRestriction {
  id: string;
  userId: string;
  featureKey: string;
  effect: RestrictionEffect;
  reason: string;
  createdAt: string;
  expiresAt: string | null;
}

export interface FeatureEvaluation {
  key: string;
  enabled: boolean;
  state: FeatureState;
  reason: 'default' | 'global_override' | 'user_restriction';
  restrictionId?: string;
}
