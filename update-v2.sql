-- UPDATE v2. Run ONCE in Supabase: SQL Editor -> New query -> paste -> Run
-- (you already ran schema.sql before; do not run schema.sql again)

-- 1. Fees move to their own table that only the admin can read
create table public.child_fees (
  child_id uuid primary key references public.children(id) on delete cascade,
  kindergarten_id uuid not null references public.kindergartens(id) on delete cascade,
  fee numeric not null default 0 check (fee >= 0)
);
insert into public.child_fees (child_id, kindergarten_id, fee)
  select id, kindergarten_id, fee from public.children;
alter table public.children drop column fee;

-- 2. Several payments per child per month (partial payments)
do $$ declare c text; begin
  select conname into c from pg_constraint where conrelid = 'public.payments'::regclass and contype = 'u';
  if c is not null then execute format('alter table public.payments drop constraint %I', c); end if;
end $$;
delete from public.payments where amount <= 0;
alter table public.payments drop constraint if exists payments_amount_check;
alter table public.payments add constraint payments_amount_check check (amount > 0);

-- 3. Join code moves to a table that only the admin can read
create table public.kg_secrets (
  kindergarten_id uuid primary key references public.kindergartens(id) on delete cascade,
  join_code text not null unique
);
insert into public.kg_secrets (kindergarten_id, join_code) select id, join_code from public.kindergartens;
alter table public.kindergartens drop column join_code;

-- 4. Expenses (admin only)
create table public.expenses (
  id uuid primary key default gen_random_uuid(),
  kindergarten_id uuid not null references public.kindergartens(id) on delete cascade,
  spent_on date not null default current_date,
  category text not null,
  amount numeric not null check (amount > 0),
  note text,
  created_at timestamptz not null default now()
);
create index on public.expenses (kindergarten_id, spent_on);

-- 5. New rules
alter table public.child_fees enable row level security;
alter table public.kg_secrets enable row level security;
alter table public.expenses enable row level security;

drop policy children_insert on public.children;
drop policy children_update on public.children;
drop policy children_delete on public.children;
create policy children_insert on public.children for insert to authenticated with check (public.is_admin(kindergarten_id));
create policy children_update on public.children for update to authenticated
  using (public.is_admin(kindergarten_id)) with check (public.is_admin(kindergarten_id));
create policy children_delete on public.children for delete to authenticated using (public.is_admin(kindergarten_id));

create policy fees_all on public.child_fees for all to authenticated
  using (public.is_admin(kindergarten_id))
  with check (public.is_admin(kindergarten_id)
    and exists (select 1 from public.children c where c.id = child_fees.child_id and c.kindergarten_id = child_fees.kindergarten_id));

create policy secrets_select on public.kg_secrets for select to authenticated using (public.is_admin(kindergarten_id));
create policy expenses_all on public.expenses for all to authenticated
  using (public.is_admin(kindergarten_id)) with check (public.is_admin(kindergarten_id));

-- Staff can ADD payments but cannot read amounts or delete them
drop policy payments_select on public.payments;
drop policy payments_delete on public.payments;
create policy payments_select on public.payments for select to authenticated using (public.is_admin(kindergarten_id));
create policy payments_delete on public.payments for delete to authenticated using (public.is_admin(kindergarten_id));

-- 6. Functions
create or replace function public.create_kindergarten(kg_name text, my_name text) returns uuid
language plpgsql security definer set search_path = public as $$
declare new_id uuid;
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  if exists (select 1 from public.members where user_id = auth.uid()) then raise exception 'already_member'; end if;
  insert into public.kindergartens (name) values (trim(kg_name)) returning id into new_id;
  insert into public.kg_secrets (kindergarten_id, join_code)
    values (new_id, upper(substr(md5(random()::text || clock_timestamp()::text), 1, 8)));
  insert into public.members (kindergarten_id, user_id, role, full_name)
    values (new_id, auth.uid(), 'admin', trim(my_name));
  return new_id;
end $$;

create or replace function public.join_kindergarten(code text, my_name text) returns uuid
language plpgsql security definer set search_path = public as $$
declare kg uuid;
begin
  if auth.uid() is null then raise exception 'not_authenticated'; end if;
  if exists (select 1 from public.members where user_id = auth.uid()) then raise exception 'already_member'; end if;
  select kindergarten_id into kg from public.kg_secrets where join_code = upper(trim(code));
  if kg is null then raise exception 'bad_code'; end if;
  insert into public.members (kindergarten_id, user_id, role, full_name)
    values (kg, auth.uid(), 'staff', trim(my_name));
  return kg;
end $$;

-- Payment status per child WITHOUT showing any amounts (this is what staff see)
create function public.month_status(kg uuid, m date) returns table (child_id uuid, status text)
language sql security definer stable set search_path = public as $$
  select c.id,
    case when coalesce(p.total, 0) = 0 then 'unpaid'
         when p.total >= coalesce(f.fee, 0) then 'paid'
         else 'partial' end
  from public.children c
  left join public.child_fees f on f.child_id = c.id
  left join (select pp.child_id, sum(pp.amount) as total from public.payments pp
             where pp.kindergarten_id = kg and pp.month = m group by pp.child_id) p on p.child_id = c.id
  where c.kindergarten_id = kg and public.is_member(kg)
$$;

-- Yearly totals for the admin report
create function public.year_report(kg uuid, y int) returns table (kind text, key text, total numeric)
language sql security definer stable set search_path = public as $$
  select 'income', to_char(month, 'MM'), sum(amount) from public.payments
    where kindergarten_id = kg and extract(year from month) = y and public.is_admin(kg) group by 1, 2
  union all
  select 'spent', to_char(spent_on, 'MM'), sum(amount) from public.expenses
    where kindergarten_id = kg and extract(year from spent_on) = y and public.is_admin(kg) group by 1, 2
  union all
  select 'cat', category, sum(amount) from public.expenses
    where kindergarten_id = kg and extract(year from spent_on) = y and public.is_admin(kg) group by 1, 2
$$;

revoke execute on function public.month_status(uuid, date) from public, anon;
revoke execute on function public.year_report(uuid, int) from public, anon;
grant execute on function public.month_status(uuid, date) to authenticated;
grant execute on function public.year_report(uuid, int) to authenticated;
