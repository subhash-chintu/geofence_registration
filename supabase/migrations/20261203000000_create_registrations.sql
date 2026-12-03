create table if not exists public.geofence_registrations (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  name text not null check (char_length(trim(name)) between 1 and 120),
  phone text not null check (char_length(trim(phone)) between 10 and 24),
  email text not null check (char_length(trim(email)) between 3 and 254),
  latitude double precision not null check (latitude between -90 and 90),
  longitude double precision not null check (longitude between -180 and 180),
  created_at timestamptz not null default now()
);

create index if not exists geofence_registrations_user_created_at_idx
  on public.geofence_registrations (user_id, created_at desc);

alter table public.geofence_registrations enable row level security;

grant select, insert on public.geofence_registrations to authenticated;

create policy "Users can read their own geofence registrations"
  on public.geofence_registrations for select to authenticated
  using ((select auth.uid()) = user_id);

create policy "Users can insert their own geofence registrations"
  on public.geofence_registrations for insert to authenticated
  with check ((select auth.uid()) = user_id);
