import { act } from 'react';
import { createRoot, type Root } from 'react-dom/client';
import { MemoryRouter } from 'react-router-dom';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';
import Login from '@/pages/Login';

const { signIn, getUser } = vi.hoisted(() => ({ signIn: vi.fn(), getUser: vi.fn() }));
vi.mock('@/hooks/useAuth', () => ({ useAuth: () => ({ signIn }) }));
vi.mock('@/integrations/supabase/client', () => ({ supabase: { auth: { getUser } } }));

describe('login rejection recovery', () => {
  let root: Root;
  let container: HTMLDivElement;
  beforeEach(() => {
    vi.clearAllMocks();
    globalThis.IS_REACT_ACT_ENVIRONMENT = true;
    container = document.createElement('div');
    document.body.append(container);
    root = createRoot(container);
  });
  afterEach(async () => { await act(async () => root.unmount()); container.remove(); });

  async function submit() {
    await act(async () => root.render(<MemoryRouter><Login /></MemoryRouter>));
    for (const [id, value] of [['username', 'agent'], ['password', 'wrong-password']]) {
      const input = container.querySelector(`#${id}`);
      if (!(input instanceof HTMLInputElement)) throw new Error('Login input missing');
      await act(async () => {
        Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')?.set?.call(input, value);
        input.dispatchEvent(new Event('input', { bubbles: true }));
      });
    }
    await resubmit();
  }

  async function resubmit() {
    const form = container.querySelector('form');
    if (!form) throw new Error('Login form missing');
    await act(async () => { form.dispatchEvent(new Event('submit', { bubbles: true, cancelable: true })); });
  }

  function isLocked() {
    const button = container.querySelector('button[type="submit"]');
    if (!(button instanceof HTMLButtonElement)) throw new Error('Submit action missing');
    return button.disabled;
  }

  it('does not read user data or navigate after rejected credentials and permits another attempt', async () => {
    signIn.mockResolvedValue({ error: { message: 'Identifiant ou mot de passe incorrect.' } });
    await submit();
    expect(isLocked()).toBe(false);
    expect(getUser).not.toHaveBeenCalled();
    await resubmit();
    expect(signIn).toHaveBeenCalledTimes(2);
  });

  it('releases the submission lock when sign-in unexpectedly throws', async () => {
    signIn.mockRejectedValue(new Error('network failure'));
    await submit();
    expect(signIn).toHaveBeenCalledTimes(1);
    expect(isLocked()).toBe(false);
    expect(getUser).not.toHaveBeenCalled();
  });
});