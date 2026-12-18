-- Encyclopedia of Worlds: initial Supabase schema
-- Run this entire file once in the Supabase SQL Editor.
-- Public visitors can read published worlds/articles and submit suggestions.
-- Only user IDs explicitly listed in public.admin_users can manage content.

create table if not exists public.admin_users (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

create table if not exists public.worlds (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique check (char_length(slug) between 1 and 100),
  title jsonb not null default '{}'::jsonb,
  description jsonb not null default '{}'::jsonb,
  sort_order integer not null default 0,
  is_published boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint worlds_title_object check (jsonb_typeof(title) = 'object'),
  constraint worlds_description_object check (jsonb_typeof(description) = 'object')
);

create table if not exists public.entries (
  id uuid primary key default gen_random_uuid(),
  world_id uuid not null references public.worlds(id) on delete cascade,
  slug text not null check (char_length(slug) between 1 and 120),
  category text not null check (category in ('world','character','place','event','object','creature','term')),
  title jsonb not null default '{}'::jsonb,
  summary jsonb not null default '{}'::jsonb,
  content jsonb not null default '{}'::jsonb,
  sort_order integer not null default 0,
  is_published boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint entries_title_object check (jsonb_typeof(title) = 'object'),
  constraint entries_summary_object check (jsonb_typeof(summary) = 'object'),
  constraint entries_content_object check (jsonb_typeof(content) = 'object'),
  unique (world_id, slug)
);

create table if not exists public.suggestions (
  id uuid primary key default gen_random_uuid(),
  entry_id uuid references public.entries(id) on delete set null,
  world_id uuid references public.worlds(id) on delete set null,
  suggested_title text not null check (char_length(trim(suggested_title)) between 1 and 160),
  details text not null check (char_length(trim(details)) between 10 and 5000),
  contact_name text check (contact_name is null or char_length(contact_name) <= 80),
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  created_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references auth.users(id) on delete set null
);

create index if not exists entries_world_id_idx on public.entries(world_id);
create index if not exists entries_published_idx on public.entries(is_published);
create index if not exists suggestions_status_created_idx on public.suggestions(status, created_at desc);

create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.admin_users
    where user_id = (select auth.uid())
  );
$$;

alter table public.admin_users enable row level security;
alter table public.worlds enable row level security;
alter table public.entries enable row level security;
alter table public.suggestions enable row level security;

-- Do not expose the administrator allow-list to public clients.
revoke all on public.admin_users from anon, authenticated;
grant select on public.worlds, public.entries to anon, authenticated;
grant insert on public.suggestions to anon, authenticated;
grant select, insert, update, delete on public.worlds, public.entries, public.suggestions to authenticated;

drop policy if exists "Published worlds are readable" on public.worlds;
create policy "Published worlds are readable"
on public.worlds for select
to anon, authenticated
using (is_published = true or (select public.is_admin()));

drop policy if exists "Admins manage worlds" on public.worlds;
create policy "Admins manage worlds"
on public.worlds for all
to authenticated
using ((select public.is_admin()))
with check ((select public.is_admin()));

drop policy if exists "Published entries in published worlds are readable" on public.entries;
create policy "Published entries in published worlds are readable"
on public.entries for select
to anon, authenticated
using (
  (is_published = true and exists (
    select 1 from public.worlds w
    where w.id = entries.world_id and w.is_published = true
  ))
  or (select public.is_admin())
);

drop policy if exists "Admins manage entries" on public.entries;
create policy "Admins manage entries"
on public.entries for all
to authenticated
using ((select public.is_admin()))
with check ((select public.is_admin()));

drop policy if exists "Visitors can submit pending suggestions" on public.suggestions;
create policy "Visitors can submit pending suggestions"
on public.suggestions for insert
to anon, authenticated
with check (
  status = 'pending'
  and reviewed_at is null
  and reviewed_by is null
);

drop policy if exists "Admins read suggestions" on public.suggestions;
create policy "Admins read suggestions"
on public.suggestions for select
to authenticated
using ((select public.is_admin()));

drop policy if exists "Admins review suggestions" on public.suggestions;
create policy "Admins review suggestions"
on public.suggestions for update
to authenticated
using ((select public.is_admin()))
with check ((select public.is_admin()));

drop policy if exists "Admins delete suggestions" on public.suggestions;
create policy "Admins delete suggestions"
on public.suggestions for delete
to authenticated
using ((select public.is_admin()));

-- Keep updated_at current on edited records.
create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists worlds_set_updated_at on public.worlds;
create trigger worlds_set_updated_at
before update on public.worlds
for each row execute function public.set_updated_at();

drop trigger if exists entries_set_updated_at on public.entries;
create trigger entries_set_updated_at
before update on public.entries
for each row execute function public.set_updated_at();
