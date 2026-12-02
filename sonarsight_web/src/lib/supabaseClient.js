import { createClient } from '@supabase/supabase-js';

const supabaseUrl = import.meta.env.VITE_SUPABASE_URL;
const supabaseAnonKey = import.meta.env.VITE_SUPABASE_PUBLISHABLE_DEFAULT_KEY;

if (!supabaseUrl || !supabaseAnonKey) {
  throw new Error('Missing Supabase environment variables.');
}

/**
 * Admin sessions use sessionStorage (not localStorage) so:
 * - Closing the browser tab/window ends the client session
 * - Refreshing the same tab keeps the admin logged in
 * - A new tab starts unauthenticated
 */
const clearLegacyLocalAuth = () => {
  try {
    const keys = [];
    for (let i = 0; i < localStorage.length; i += 1) {
      const key = localStorage.key(i);
      if (key && key.startsWith('sb-') && key.includes('auth')) {
        keys.push(key);
      }
    }
    keys.forEach((key) => localStorage.removeItem(key));
  } catch {
    // Ignore storage access errors (private mode, etc.).
  }
};

clearLegacyLocalAuth();

/**
 * Snapshot of an auth email-link redirect (password recovery or link error).
 * Must be read before createClient: Supabase clears the token hash once it
 * stores the session, and the PASSWORD_RECOVERY event can fire before App
 * subscribes to auth changes.
 */
const readAuthRedirect = () => {
  if (typeof window === 'undefined') return { isRecovery: false, error: '' };
  const params = new URLSearchParams(window.location.search);
  new URLSearchParams(window.location.hash.replace(/^#\/?/, '')).forEach((value, key) => {
    params.set(key, value);
  });
  const error = params.get('error_description') || params.get('error') || '';
  if (error) {
    window.history.replaceState(window.history.state, '', window.location.pathname);
  }
  return {
    isRecovery: !error && params.get('type') === 'recovery' && params.has('access_token'),
    error,
  };
};

export const authRedirect = readAuthRedirect();

export const supabase = createClient(supabaseUrl, supabaseAnonKey, {
  auth: {
    persistSession: true,
    storage: typeof window !== 'undefined' ? window.sessionStorage : undefined,
    autoRefreshToken: true,
    detectSessionInUrl: true,
  },
});

/**
 * Checks an admin's current password without touching the signed-in session:
 * a throwaway in-memory client signs in, then revokes only its own session.
 */
export async function verifyCurrentPassword(email, password) {
  const verifier = createClient(supabaseUrl, supabaseAnonKey, {
    auth: {
      persistSession: false,
      autoRefreshToken: false,
      detectSessionInUrl: false,
      storageKey: 'sonarsight-password-check',
    },
  });
  const { error } = await verifier.auth.signInWithPassword({ email, password });
  if (!error) await verifier.auth.signOut({ scope: 'local' });
  return { error };
}
