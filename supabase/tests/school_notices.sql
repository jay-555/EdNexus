begin;
insert into auth.users (id) values
    ('00000000-0000-0000-0000-000000007001'),
    ('00000000-0000-0000-0000-000000007002');
insert into ednexus.schools values
    ('00000000-0000-0000-0000-000000007011', 'Notice school'),
    ('00000000-0000-0000-0000-000000007012', 'Other school');
insert into ednexus.school_memberships values
    ('00000000-0000-0000-0000-000000007011', '00000000-0000-0000-0000-000000007001', 'school_admin'),
    ('00000000-0000-0000-0000-000000007011', '00000000-0000-0000-0000-000000007002', 'guardian');
insert into ednexus.school_notices (school_id, id, title, body, published_by)
values ('00000000-0000-0000-0000-000000007012', '00000000-0000-0000-0000-000000007033',
    'Other notice', 'Other school only', '00000000-0000-0000-0000-000000007001');

set local role authenticated;
do $$
declare
    school uuid := '00000000-0000-0000-0000-000000007011';
    other_school uuid := '00000000-0000-0000-0000-000000007012';
    notice uuid := '00000000-0000-0000-0000-000000007031';
    latest uuid := '00000000-0000-0000-0000-000000007032';
    latest_time timestamptz;
begin
    perform set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000007001', true);
    perform public.publish_school_notice(school, notice, 'Assembly', 'Meet at 9.');
    perform public.publish_school_notice(school, notice, 'Assembly', 'Meet at 9.');
    perform public.publish_school_notice(school, latest, 'Schedule', 'See the calendar.');
    begin
        perform public.publish_school_notice(school, notice, 'Different title', 'Meet at 9.');
        raise exception 'Changed retry was accepted';
    exception when sqlstate 'PT409' then null;
    end;

    perform set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000007002', true);
    if (select count(*) from public.list_school_notices(school)) <> 2
        or exists (select 1 from public.list_school_notices(other_school)) then
        raise exception 'Guardian feed visibility is incorrect';
    end if;

    select published_at into latest_time from public.list_school_notices(school) where id = latest;
    if (select array_agg(id) from public.list_school_notices(school, latest_time, latest))
        is distinct from array[notice] then
        raise exception 'Notice pagination is incorrect';
    end if;

    begin
        perform public.publish_school_notice(school, notice, 'Assembly', 'Meet at 9.');
        raise exception 'Guardian could publish a notice';
    exception when insufficient_privilege then null;
    end;
end
$$;

reset role;
delete from ednexus.school_memberships where user_id = '00000000-0000-0000-0000-000000007002';
set local role authenticated;
do $$
begin
    if exists (select 1 from public.list_school_notices('00000000-0000-0000-0000-000000007011')) then
        raise exception 'Revoked guardian retained notice access';
    end if;
end
$$;
rollback;
