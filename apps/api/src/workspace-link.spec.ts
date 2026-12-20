import { Role } from '@relayops/shared';

describe('workspace link', () => {
  it('resolves @relayops/shared from the API through the pnpm workspace', () => {
    expect(Role.ADMIN).toBe('ADMIN');
  });
});
