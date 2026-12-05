-- Existing Supabase event-trigger helper must not be advertised as callable RPC.
-- This does not disable the DDL event trigger ensure_rls.
revoke execute on function public.rls_auto_enable() from public, anon, authenticated;
