create schema ednexus;
revoke all on schema ednexus from public;
grant usage on schema ednexus to authenticated;

create table ednexus.schools (
    id uuid primary key default gen_random_uuid(),
    name text not null check (length(trim(name)) > 0)
);

create table ednexus.school_memberships (
    school_id uuid not null references ednexus.schools(id) on delete cascade,
    user_id uuid not null references auth.users(id) on delete cascade,
    role text not null check (role in ('school_admin', 'teacher', 'accountant', 'principal', 'guardian')),
    primary key (school_id, user_id, role)
);

create index school_memberships_user_school_idx
    on ednexus.school_memberships (user_id, school_id);

alter table ednexus.schools enable row level security;
alter table ednexus.school_memberships enable row level security;
grant select on ednexus.schools, ednexus.school_memberships to authenticated;

create policy read_own_memberships on ednexus.school_memberships
    for select to authenticated using (user_id = (select auth.uid()));

create policy read_member_schools on ednexus.schools
    for select to authenticated using (
        exists (
            select 1 from ednexus.school_memberships membership
            where membership.school_id = schools.id
              and membership.user_id = (select auth.uid())
        )
    );

create function public.get_my_school_memberships()
returns table (school_id uuid, school_name text, role text)
language sql stable security invoker set search_path = ''
as $$
    select school.id, school.name, membership.role
    from ednexus.school_memberships membership
    join ednexus.schools school on school.id = membership.school_id
    where membership.user_id = (select auth.uid())
    order by school.name, school.id, membership.role;
$$;

revoke all on function public.get_my_school_memberships() from public, anon, service_role;
grant execute on function public.get_my_school_memberships() to authenticated;
