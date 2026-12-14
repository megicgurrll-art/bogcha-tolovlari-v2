-- Run this once in Supabase: SQL Editor -> New query -> paste -> Run

create table public.kindergartens (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  join_code text not null unique default upper(substr(md5(random()::text || clock_timestamp()::text), 1, 8)),
  created_at timestamptz not null default now()
);

create table public.members (
  kindergarten_id uuid not null references public.kindergartens(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('admin', 'staff')),
  full_name text not null,
  created_at timestamptz not null default now(),
  primary key (kindergarten_id, user_id),
  unique (user_id)
);

create table public.children (
  id uuid primary key default gen_random_uuid(),
  kindergarten_id uuid not null references public.kindergartens(id) on delete cascade,
  name text not null,
  parent_name text,
  phone text,
  fee numeric not null default 0 check (fee >= 0),
  created_at timestamptz not null default now()
);

create table public.payments (
  id uuid primary key default gen_random_uuid(),
  child_id uuid not null references public.children(id) on delete cascade,
  kindergarten_id uuid not null references public.kindergartens(id) on delete cascade,
  month date not null,
  amount numeric not null check (amount >= 0),
  paid_at timestamptz not null default now(),
  marked_by uuid default auth.uid(),
  unique (child_id, month)
);

create index on public.children (kindergarten_id);
create index on public.payments (kindergarten_id, month);

-- Helper checks (security definer so policies don't loop on themselves)
create function public.is_member(kg uuid) returns boolean
language sql security definer stable set search_path = public as $$
  select exists (select 1 from public.members where kindergarten_id = kg and user_id = auth.uid())
$$;

create function public.is_admin(kg uuid) returns boolean
language sql security definer stable set search_path = public as $$
  select exists (select 1 from public.members where kindergarten_id = kg and user_id = auth.uid() and role = 'admin')
$$;

-- Create a kindergarten (caller becomes admin)
create function public.create_kindergarten(kg_name text, my_name text) returns uuid
language plpgsql security definer set search_path = public as $$
declare new_id uuid;
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  if exists (select 1 from public.members where user_id = auth.uid()) then raise exception 'already_member'; end if;
  insert into public.kindergartens (name) values (trim(kg_name)) returning id into new_id;
  insert into public.members (kindergarten_id, user_id, role, full_name)
    values (new_id, auth.uid(), 'admin', trim(my_name));
  return new_id;
end $$;

-- Join an existing kindergarten with its code (caller becomes staff)
create function public.join_kindergarten(code text, my_name text) returns uuid
language plpgsql security definer set search_path = public as $$
declare kg uuid;
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  if exists (select 1 from public.members where user_id = auth.uid()) then raise exception 'already_member'; end if;
  select id into kg from public.kindergartens where join_code = upper(trim(code));
  if kg is null then raise exception 'bad_code'; end if;
  insert into public.members (kindergarten_id, user_id, role, full_name)
    values (kg, auth.uid(), 'staff', trim(my_name));
  return kg;
end $$;

revoke execute on function public.create_kindergarten(text, text) from public, anon;
revoke execute on function public.join_kindergarten(text, text) from public, anon;
grant execute on function public.create_kindergarten(text, text) to authenticated;
grant execute on function public.join_kindergarten(text, text) to authenticated;

-- Row-level security: every kindergarten only sees its own data
alter table public.kindergartens enable row level security;
alter table public.members enable row level security;
alter table public.children enable row level security;
alter table public.payments enable row level security;

create policy kg_select on public.kindergartens for select to authenticated using (public.is_member(id));
create policy kg_update on public.kindergartens for update to authenticated using (public.is_admin(id)) with check (public.is_admin(id));

create policy members_select on public.members for select to authenticated using (public.is_member(kindergarten_id));
create policy members_delete on public.members for delete to authenticated
  using (public.is_admin(kindergarten_id) and user_id <> auth.uid());

create policy children_select on public.children for select to authenticated using (public.is_member(kindergarten_id));
create policy children_insert on public.children for insert to authenticated with check (public.is_member(kindergarten_id));
create policy children_update on public.children for update to authenticated
  using (public.is_member(kindergarten_id)) with check (public.is_member(kindergarten_id));
create policy children_delete on public.children for delete to authenticated using (public.is_admin(kindergarten_id));

create policy payments_select on public.payments for select to authenticated using (public.is_member(kindergarten_id));
create policy payments_insert on public.payments for insert to authenticated
  with check (
    public.is_member(kindergarten_id)
    and exists (select 1 from public.children c where c.id = payments.child_id and c.kindergarten_id = payments.kindergarten_id)
  );
create policy payments_delete on public.payments for delete to authenticated using (public.is_member(kindergarten_id));

-- Live updates between devices
alter publication supabase_realtime add table public.children, public.payments, public.members;
