import { ROLES, Role, isRole } from './roles';

describe('roles', () => {
  it('defines exactly the four spec roles', () => {
    expect([...ROLES].sort()).toEqual(['ADMIN', 'CUSTOMER', 'MANAGER', 'TECHNICIAN']);
  });

  it('isRole accepts known roles and rejects everything else', () => {
    expect(isRole(Role.MANAGER)).toBe(true);
    expect(isRole('FRONT_DESK')).toBe(false);
    expect(isRole('manager')).toBe(false);
    expect(isRole(undefined)).toBe(false);
  });
});
