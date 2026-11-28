begin;

insert into auth.users (id) values
    ('00000000-0000-0000-0000-000000001001'),
    ('00000000-0000-0000-0000-000000001002');
insert into ednexus.schools (id, name) values
    ('00000000-0000-0000-0000-000000002001', 'School A'),
    ('00000000-0000-0000-0000-000000002002', 'School B');
insert into ednexus.school_memberships values
    ('00000000-0000-0000-0000-000000002001', '00000000-0000-0000-0000-000000001001', 'school_admin'),
    ('00000000-0000-0000-0000-000000002001', '00000000-0000-0000-0000-000000001002', 'guardian');

insert into ednexus.academic_years (school_id, id, name, starts_on, ends_on, is_active)
values ('00000000-0000-0000-0000-000000002001', '00000000-0000-0000-0000-000000003001',
        '2026–27', '2026-04-01', '2027-03-31', true);
insert into ednexus.sections (school_id, academic_year_id, id, grade, name)
values ('00000000-0000-0000-0000-000000002001', '00000000-0000-0000-0000-000000003001',
        '00000000-0000-0000-0000-000000004001', '5', 'A');
insert into ednexus.students (school_id, id, admission_number, display_name) values
    ('00000000-0000-0000-0000-000000002001', '00000000-0000-0000-0000-000000005001', '1', 'Linked child'),
    ('00000000-0000-0000-0000-000000002001', '00000000-0000-0000-0000-000000005002', '2', 'Unlinked child'),
    ('00000000-0000-0000-0000-000000002002', '00000000-0000-0000-0000-000000005003', '1', 'Other school');
insert into ednexus.enrollments (school_id, student_id, academic_year_id, section_id, starts_on)
values ('00000000-0000-0000-0000-000000002001', '00000000-0000-0000-0000-000000005001',
        '00000000-0000-0000-0000-000000003001', '00000000-0000-0000-0000-000000004001', '2026-04-01');
insert into ednexus.guardian_student_links (school_id, student_id, guardian_user_id)
values ('00000000-0000-0000-0000-000000002001', '00000000-0000-0000-0000-000000005001',
        '00000000-0000-0000-0000-000000001002');

do $$
begin
    begin
        insert into ednexus.guardian_student_links (school_id, student_id, guardian_user_id)
        values ('00000000-0000-0000-0000-000000002001', '00000000-0000-0000-0000-000000005003',
                '00000000-0000-0000-0000-000000001002');
        raise exception 'Cross-school link unexpectedly succeeded';
    exception when foreign_key_violation then null;
    end;
end
$$;

set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000001001', true);

do $$
begin
    if (select count(*) from ednexus.students) <> 2
        or exists (select 1 from ednexus.students where display_name = 'Other school') then
        raise exception 'School admin visibility is incorrect';
    end if;

    if (select admission_number from public.list_roster_students(
            '00000000-0000-0000-0000-000000002001', null, 1)) is distinct from '1'
        or (select admission_number from public.list_roster_students(
            '00000000-0000-0000-0000-000000002001', '1', 1)) is distinct from '2' then
        raise exception 'Roster pagination is incorrect';
    end if;

    begin
        perform public.list_roster_students('00000000-0000-0000-0000-000000002002');
        raise exception 'Cross-school roster request unexpectedly succeeded';
    exception when insufficient_privilege then null;
    end;
end
$$;

select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000001002', true);
do $$
begin
    if (select array_agg(display_name) from ednexus.students) is distinct from array['Linked child']
        or (select count(*) from ednexus.enrollments) <> 1 then
        raise exception 'Guardian visibility is incorrect';
    end if;
    begin
        perform public.list_roster_students('00000000-0000-0000-0000-000000002001');
        raise exception 'Guardian staff roster request unexpectedly succeeded';
    exception when insufficient_privilege then null;
    end;
    begin
        update ednexus.students set display_name = 'Modified';
        raise exception 'Guardian write unexpectedly succeeded';
    exception when insufficient_privilege then null;
    end;
end
$$;

reset role;
delete from ednexus.school_memberships where user_id = '00000000-0000-0000-0000-000000001002';
set local role authenticated;
do $$
begin
    if exists (select 1 from ednexus.students) or exists (select 1 from ednexus.enrollments) then
        raise exception 'Revoked guardian retained access';
    end if;
end
$$;

rollback;
