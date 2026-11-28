create table ednexus.school_notices (
    school_id uuid not null references ednexus.schools(id),
    id uuid not null,
    title text not null check (length(trim(title)) between 1 and 120),
    body text not null check (length(trim(body)) between 1 and 3000),
    published_by uuid not null,
    published_at timestamptz not null default now(),
    primary key (school_id, id)
);

create index school_notices_feed
    on ednexus.school_notices (school_id, published_at desc, id desc);

alter table ednexus.school_notices enable row level security;
grant select on ednexus.school_notices to authenticated;

create policy read_member_notices on ednexus.school_notices for select to authenticated
    using (exists (
        select 1 from ednexus.school_memberships membership
        where membership.school_id = school_notices.school_id
          and membership.user_id = (select auth.uid())
    ));

create function public.list_school_notices(
    target_school_id uuid, before_published_at timestamptz default null, before_notice_id uuid default null
)
returns table (id uuid, title text, body text, published_at timestamptz)
language sql stable security invoker set search_path = ''
as $$
    select notice.id, notice.title, notice.body, notice.published_at
    from ednexus.school_notices notice
    where notice.school_id = target_school_id
      and ((before_published_at is null and before_notice_id is null)
        or (notice.published_at, notice.id) < (before_published_at, before_notice_id))
    order by notice.published_at desc, notice.id desc
    limit 21;
$$;

create function public.publish_school_notice(
    target_school_id uuid, notice_id uuid, notice_title text, notice_body text
)
returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
    actor uuid := auth.uid();
    existing ednexus.school_notices%rowtype;
begin
    perform 1 from ednexus.school_memberships
    where school_id = target_school_id and user_id = actor and role = 'school_admin'
    for key share;

    if not found then
        raise insufficient_privilege using message = 'Notice publishing is denied.';
    end if;

    if notice_id is null or notice_title is null or length(trim(notice_title)) not between 1 and 120
       or notice_body is null or length(trim(notice_body)) not between 1 and 3000 then
        raise invalid_parameter_value using message = 'Enter a title and notice body within the length limits.';
    end if;

    insert into ednexus.school_notices (school_id, id, title, body, published_by)
    values (target_school_id, notice_id, trim(notice_title), trim(notice_body), actor)
    on conflict (school_id, id) do nothing;

    select * into existing from ednexus.school_notices
    where school_id = target_school_id and id = notice_id;

    if (existing.title, existing.body, existing.published_by)
        is distinct from (trim(notice_title), trim(notice_body), actor) then
        raise sqlstate 'PT409' using message = 'This notice ID already has different details.';
    end if;

    return notice_id;
end;
$$;

revoke all on function public.list_school_notices(uuid, timestamptz, uuid) from public, anon, service_role;
revoke all on function public.publish_school_notice(uuid, uuid, text, text) from public, anon, service_role;
grant execute on function public.list_school_notices(uuid, timestamptz, uuid) to authenticated;
grant execute on function public.publish_school_notice(uuid, uuid, text, text) to authenticated;
