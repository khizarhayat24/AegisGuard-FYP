revoke all on table public.tenants, public.profiles, public.incidents, public.tenant_settings
  from anon, public, authenticated;

grant select on public.tenants to authenticated;
grant select on public.profiles to authenticated;
grant update (display_name) on public.profiles to authenticated;
grant select, insert, update on public.incidents to authenticated;
grant select, insert, update on public.tenant_settings to authenticated;