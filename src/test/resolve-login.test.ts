import { describe, expect, it, vi } from 'vitest';
import { resolveLogin } from '@/lib/resolveLogin';

describe('login resolution', () => {
  it('keeps a 401 as a refused login without exposing the server response', async () => {
    const result = await resolveLogin('agent', 'wrong-password', async () => ({
      data: null, error: { context: new Response('{"error":"private diagnostic"}', { status: 401 }) },
    }));
    expect(result.email).toBeNull();
    expect(result.error?.code).toBe('invalid_credentials');
    expect(result.error?.message).not.toContain('private diagnostic');
  });

  it.each([503, 546])('does not label HTTP %s as an incorrect password', async (status) => {
    const result = await resolveLogin('agent', 'password', async () => ({
      data: null, error: { context: new Response(null, { status }) },
    }));
    expect(result.error?.code).toBe('unavailable');
    expect(result.email).toBeNull();
  });

  it('respects a rate-limit refusal', async () => {
    const result = await resolveLogin('agent', 'password', async () => ({
      data: null, error: { context: new Response(null, { status: 429 }) },
    }));
    expect(result.error?.code).toBe('rate_limited');
  });

  it('handles a network exception without throwing', async () => {
    const result = await resolveLogin('agent', 'password', async () => { throw new TypeError('Failed to fetch'); });
    expect(result.error?.code).toBe('unavailable');
  });

  it('rejects an empty success response', async () => {
    const result = await resolveLogin('agent', 'password', async () => ({ data: {}, error: null }));
    expect(result.email).toBeNull();
    expect(result.error?.code).toBe('unavailable');
  });

  it('unlocks a stalled resolution and aborts its request after 15 seconds', async () => {
    vi.useFakeTimers();
    try {
      let requestSignal: AbortSignal | undefined;
      const result = resolveLogin('agent', 'password', async (_, signal) => {
        requestSignal = signal;
        return new Promise(() => {});
      });
      await vi.advanceTimersByTimeAsync(15_000);
      expect((await result).error?.code).toBe('unavailable');
      expect(requestSignal?.aborted).toBe(true);
    } finally {
      vi.useRealTimers();
    }
  });

  it('only accepts an email from a successful resolution and preserves the password', async () => {
    const invoke = vi.fn(async () => ({ data: { email: ' AGENT@example.test ' }, error: null }));
    const result = await resolveLogin(' agent ', ' Password ', invoke);
    expect(result).toEqual({ email: 'agent@example.test', error: null });
    expect(invoke).toHaveBeenCalledWith({ username: 'agent', password: ' Password ', mode: 'login' }, expect.any(AbortSignal));
  });
});