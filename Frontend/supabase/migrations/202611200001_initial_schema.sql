create table if not exists public.tenants (
  id text primary key,
  name text not null,
  code text not null unique,
  short_name text not null,
  enclave_id text not null unique,
  sector text not null,
  compliance text not null
);

insert into public.tenants (id, name, code, short_name, enclave_id, sector, compliance)
values
  ('fintech', 'Client A: FinTech Corp', 'FINTECH-CORP', 'FinTech Corp', 'ENC-FIN-4091', 'Financial Technology & Payments', 'PCI-DSS v4.0 / SOC2'),
  ('healthcare', 'Client B: HealthCare Inc', 'HEALTHCARE-INC', 'HealthCare Inc', 'ENC-MED-7712', 'Clinical Telemetry & Health Records', 'HIPAA / HITECH Act'),
  ('defense', 'Client C: GovDefense Core', 'GOVDEF-CORE', 'GovDefense Core', 'ENC-DEF-9001', 'National Defense Infrastructure', 'FedRAMP High / ITAR')
on conflict (id) do nothing;

create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text not null,
  role text not null default 'Forensics Auditor',
  tenant_id text references public.tenants (id),
  created_at timestamptz not null default now()
);

create or replace function public.current_aegis_role()
returns text
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select role from public.profiles where id = (select auth.uid());
$$;

create or replace function public.current_aegis_tenant_id()
returns text
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select tenant_id from public.profiles where id = (select auth.uid());
$$;

create or replace function public.is_aegis_admin()
returns boolean
language sql
stable
security definer
set search_path = public, pg_temp
as $$
  select coalesce(
    upper(public.current_aegis_role()) in ('SYS_ROOT_01', 'ADMINISTRATOR', 'LEAD SECOPS ARCHITECT'),
    false
  );
$$;

revoke all on function public.current_aegis_role() from public;
revoke all on function public.current_aegis_tenant_id() from public;
revoke all on function public.is_aegis_admin() from public;
grant execute on function public.current_aegis_role() to authenticated;
grant execute on function public.current_aegis_tenant_id() to authenticated;
grant execute on function public.is_aegis_admin() to authenticated;

create or replace function public.handle_new_aegis_user()
returns trigger
language plpgsql
security definer
set search_path = public, pg_temp
as $$
begin
  insert into public.profiles (id, display_name, role, tenant_id)
  values (
    new.id,
    coalesce(nullif(trim(new.raw_user_meta_data ->> 'display_name'), ''), split_part(new.email, '@', 1)),
    'FinTech SecOps Analyst',
    'fintech'
  );
  return new;
end;
$$;

drop trigger if exists on_auth_user_created_aegis on auth.users;
create trigger on_auth_user_created_aegis
  after insert on auth.users
  for each row execute procedure public.handle_new_aegis_user();

create table if not exists public.incidents (
  id text primary key,
  tenant_id text not null references public.tenants (id),
  occurred_at timestamptz not null default now(),
  threat text not null,
  category text not null,
  severity text not null,
  source_ip inet,
  country text,
  target text,
  port text,
  protocol text,
  status text not null default 'Auto-Blocked',
  mitre_id text,
  confidence text,
  packet_payload jsonb not null default '{}'::jsonb,
  archived_at timestamptz,
  created_by uuid references auth.users (id),
  created_at timestamptz not null default now()
);

create index if not exists incidents_tenant_occurred_idx
  on public.incidents (tenant_id, occurred_at desc)
  where archived_at is null;

create table if not exists public.tenant_settings (
  scope_key text primary key,
  tenant_id text references public.tenants (id),
  settings jsonb not null default '{}'::jsonb,
  updated_by uuid references auth.users (id),
  updated_at timestamptz not null default now(),
  constraint tenant_settings_scope_matches check (
    (scope_key = 'global' and tenant_id is null)
    or (scope_key = tenant_id and tenant_id is not null)
  )
);

alter table public.tenants enable row level security;
alter table public.profiles enable row level security;
alter table public.incidents enable row level security;
alter table public.tenant_settings enable row level security;

drop policy if exists tenants_read_authenticated on public.tenants;
create policy tenants_read_authenticated on public.tenants
  for select to authenticated using (true);

drop policy if exists profiles_read_self_or_admin on public.profiles;
create policy profiles_read_self_or_admin on public.profiles
  for select to authenticated
  using (id = (select auth.uid()) or public.is_aegis_admin());

drop policy if exists profiles_update_display_name on public.profiles;
create policy profiles_update_display_name on public.profiles
  for update to authenticated
  using (id = (select auth.uid()) or public.is_aegis_admin())
  with check (id = (select auth.uid()) or public.is_aegis_admin());

drop policy if exists incidents_tenant_access on public.incidents;
drop policy if exists incidents_read_tenant_access on public.incidents;
drop policy if exists incidents_insert_operator_access on public.incidents;
drop policy if exists incidents_update_operator_access on public.incidents;
create policy incidents_read_tenant_access on public.incidents
  for select to authenticated
  using (public.is_aegis_admin() or tenant_id = public.current_aegis_tenant_id());

create policy incidents_insert_operator_access on public.incidents
  for insert to authenticated
  with check (
    public.is_aegis_admin()
    or (
      tenant_id = public.current_aegis_tenant_id()
      and public.current_aegis_role() in ('FinTech SecOps Analyst', 'GovDefense Systems Operator')
    )
  );

create policy incidents_update_operator_access on public.incidents
  for update to authenticated
  using (
    public.is_aegis_admin()
    or (
      tenant_id = public.current_aegis_tenant_id()
      and public.current_aegis_role() in ('FinTech SecOps Analyst', 'GovDefense Systems Operator')
    )
  )
  with check (
    public.is_aegis_admin()
    or (
      tenant_id = public.current_aegis_tenant_id()
      and public.current_aegis_role() in ('FinTech SecOps Analyst', 'GovDefense Systems Operator')
    )
  );

drop policy if exists tenant_settings_scope_access on public.tenant_settings;
create policy tenant_settings_scope_access on public.tenant_settings
  for all to authenticated
  using (public.is_aegis_admin())
  with check (public.is_aegis_admin());

revoke all on table public.tenants, public.profiles, public.incidents, public.tenant_settings from anon, public, authenticated;
grant select on public.tenants to authenticated;
grant select on public.profiles to authenticated;
revoke update on public.profiles from authenticated;
grant update (display_name) on public.profiles to authenticated;
grant select, insert, update on public.incidents to authenticated;
grant select, insert, update on public.tenant_settings to authenticated;

insert into public.incidents (
  id, tenant_id, occurred_at, threat, category, severity, source_ip, country,
  target, port, protocol, status, mitre_id, confidence, packet_payload
)
values
  ('INC-8931', 'fintech', now() - interval '12 minutes', 'DDoS SYN Ingress Flood', 'DDoS', 'Critical', '185.15.22.109', 'US', 'Auth-Gateway-01', 'TCP/443', 'TCP', 'Auto-Blocked', 'T1498.001', '94.2%', '{"signatures":["AEGIS_HEURISTIC_MATCH","PORT_OVERLOAD"]}'),
  ('INC-8932', 'healthcare', now() - interval '9 minutes', 'SQL Injection Vector', 'Web Exploit', 'High', '45.33.19.2', 'US', 'Auth-Gateway-01', 'UDP/53', 'UDP', 'Auto-Blocked', 'T1190', '68.2%', '{"signatures":["AEGIS_HEURISTIC_MATCH"]}'),
  ('INC-8933', 'defense', now() - interval '4 minutes', 'Port Probe Scan', 'Recon', 'Medium', '192.168.1.105', 'US', 'Auth-Gateway-01', 'TCP/22', 'TCP', 'Auto-Blocked', 'T1190', '42.2%', '{"signatures":["PORT_OVERLOAD"]}')
on conflict (id) do nothing;