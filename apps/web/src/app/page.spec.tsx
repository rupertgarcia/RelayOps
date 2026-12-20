import { render, screen } from '@testing-library/react';
import { ROLES } from '@relayops/shared';
import Home from './page';

describe('Home page', () => {
  it('renders the product name and one entry per shared role', () => {
    render(<Home />);
    expect(screen.getByRole('heading', { name: 'RelayOps' })).toBeTruthy();
    expect(screen.getAllByRole('listitem')).toHaveLength(ROLES.length);
  });
});
