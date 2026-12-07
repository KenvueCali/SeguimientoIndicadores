-- The timeout finalizer is called only from stop_estado (SECURITY DEFINER).
-- Do not expose this internal helper as a direct RPC endpoint.
REVOKE ALL ON FUNCTION public.stop_revision_timeout(text,text,uuid) FROM PUBLIC, anon, authenticated;
