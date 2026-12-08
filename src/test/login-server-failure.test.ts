import { describe, expect, it } from 'vitest';
import { authFailure } from '../../supabase/functions/resolve-username/loginFailure';

describe('login server failure classification', () => {
  it.each([undefined, 0, 500, 503, 546])('reports unavailable resources (%s) without blaming credentials', (status) => {
    expect(authFailure(status).status).toBe(503);
  });
  it('preserves the refusal for invalid credentials', () => {
    expect(authFailure(400).status).toBe(401);
  });
  it('preserves rate limiting', () => {
    expect(authFailure(429).status).toBe(429);
  });
});