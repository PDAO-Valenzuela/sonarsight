import { supabase } from './supabaseClient';

/**
 * Equivalent of `SELECT 1 FROM public.admin_users WHERE user_id = auth.uid()`.
 * RLS on admin_users only exposes the caller's own row, so a non-admin gets
 * zero rows rather than an error.
 */
export async function checkAdminMembership(userId) {
  if (!userId) return { isAdmin: false, error: null };
  const { data, error } = await supabase
    .from('admin_users')
    .select('user_id')
    .eq('user_id', userId)
    .maybeSingle();
  if (error) return { isAdmin: false, error };
  return { isAdmin: Boolean(data), error: null };
}
