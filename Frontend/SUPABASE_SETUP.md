# Supabase PostgreSQL Setup

## Configure the project

1. Create a Supabase project and open its SQL Editor.
2. Run `supabase/migrations/202611200001_initial_schema.sql`, then `supabase/migrations/202611200002_restrict_anon_table_access.sql` in the SQL Editor. The second script revokes table access from unauthenticated users and restores only the authenticated grants.
3. Copy `.env.example` to `.env.local` and fill in the project's URL and publishable/anon key as `VITE_SUPABASE_URL` and `VITE_SUPABASE_ANON_KEY`.
4. Restart the Vite dev server after changing environment variables.
5. In Supabase Authentication, enable email sign-up. New accounts are assigned the restricted `FinTech SecOps Analyst` role and the `fintech` tenant by the database trigger.

The frontend remains in local demo mode when either Supabase environment variable is missing. Never put a database password or service-role key in a `VITE_` variable or browser code.

## Promote a demo administrator

Register the account first, then run this in the SQL Editor using the account's exact email:

```sql
update public.profiles
set role = 'SYS_ROOT_01', tenant_id = null
where id = (
  select id from auth.users
  where email = lower('your-admin-email@example.com')
);
```

Role and tenant assignments are deliberately not editable from the frontend. New sign-ups receive the restricted `FinTech SecOps Analyst` role for the `fintech` tenant and cannot grant themselves administrator access.

## What persists

- Incidents: the initial demo incidents, generated simulation incidents, blocked status, and dismissed/archive status.
- SOC settings: saved per tenant, or globally when an administrator selects the global tenant view.
- Profile display name: stored in the signed-in user's profile.

Traffic pulses, notifications, syslogs, API keys, and other dashboard visuals remain local/demo data. API key controls are not real credential issuance. Incident data is sample/simulated data, not live security telemetry.