begin;

insert into auth.users (id) values
    ('00000000-0000-0000-0000-000000000101'),
    ('00000000-0000-0000-0000-000000000102');

insert into ednexus.schools (id, name) values
    ('00000000-0000-0000-0000-000000000201', 'School A'),
    ('00000000-0000-0000-0000-000000000202', 'School B');

insert into ednexus.school_memberships values
    ('00000000-0000-0000-0000-000000000201', '00000000-0000-0000-0000-000000000101', 'teacher'),
    ('00000000-0000-0000-0000-000000000202', '00000000-0000-0000-0000-000000000102', 'school_admin');

set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000101', true);

do $$
begin
    if (select count(*) from public.get_my_school_memberships()) <> 1
        or not exists (select 1 from public.get_my_school_memberships() where school_name = 'School A' and role = 'teacher')
        or exists (select 1 from ednexus.schools where name = 'School B')
    then
        raise exception 'School A teacher visibility is incorrect';
    end if;

    begin
        update ednexus.school_memberships set role = 'school_admin';
        raise exception 'Membership modification unexpectedly succeeded';
    exception when insufficient_privilege then
        null;
    end;
end
$$;

reset role;
delete from ednexus.school_memberships where user_id = '00000000-0000-0000-0000-000000000101';
set local role authenticated;

do $$
begin
    if exists (select 1 from public.get_my_school_memberships()) then
        raise exception 'Revoked membership is still visible';
    end if;
end
$$;

rollback;
