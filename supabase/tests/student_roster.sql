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

insert into ednexus.fee_invoices values
    ('00000000-0000-0000-0000-000000002001', '00000000-0000-0000-0000-000000009001',
     '00000000-0000-0000-0000-000000005001', 'Term fee', 10000, '2026-12-15');
insert into ednexus.fee_payments (school_id, invoice_id, request_id, amount_paise, method, recorded_by)
values ('00000000-0000-0000-0000-000000002001', '00000000-0000-0000-0000-000000009001',
     '00000000-0000-0000-0000-000000009002', 4000, 'upi', '00000000-0000-0000-0000-000000001001');
insert into ednexus.attendance_records (school_id, enrollment_id, attendance_date, status, marked_by)
select school_id, id, '2026-04-02', 'late', '00000000-0000-0000-0000-000000001001'
from ednexus.enrollments where student_id = '00000000-0000-0000-0000-000000005001';

set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000001001', true);

do $$
begin
    if (select count(*) from ednexus.students) <> 2
        or exists (select 1 from ednexus.students where display_name = 'Other school') then
        raise exception 'School admin visibility is incorrect';
    end if;

    if public.get_principal_dashboard('00000000-0000-0000-0000-000000002001', '2026-04-02')
       is distinct from '{"attendance":{"present":0,"absent":0,"late":1},
       "fees":{"invoiced_paise":"10000","collected_paise":"4000","outstanding_paise":"6000"}}'::jsonb then
        raise exception 'School dashboard did not match attendance or fee totals';
    end if;
    begin
        perform public.get_principal_dashboard('00000000-0000-0000-0000-000000002002', '2026-04-02');
        raise exception 'Cross-school dashboard was accessible';
    exception when insufficient_privilege then null;
    end;

    if jsonb_array_length(public.manage_guardian_links(
        '00000000-0000-0000-0000-000000002001', '00000000-0000-0000-0000-000000005001',
        'list')->'guardians') <> 1 then
        raise exception 'Expected one existing guardian link';
    end if;

    perform public.manage_guardian_links('00000000-0000-0000-0000-000000002001',
        '00000000-0000-0000-0000-000000005001', 'unlink', '00000000-0000-0000-0000-000000001002');

    if jsonb_array_length(public.manage_guardian_links(
        '00000000-0000-0000-0000-000000002001', '00000000-0000-0000-0000-000000005001',
        'list')->'guardians') <> 0 then
        raise exception 'Guardian link was not removed';
    end if;

    perform public.manage_guardian_links('00000000-0000-0000-0000-000000002001',
        '00000000-0000-0000-0000-000000005001', 'link', '00000000-0000-0000-0000-000000001002');

    if jsonb_array_length(public.manage_guardian_links(
        '00000000-0000-0000-0000-000000002001', '00000000-0000-0000-0000-000000005001',
        'link', '00000000-0000-0000-0000-000000001002')->'guardians') <> 1 then
        raise exception 'Guardian link retry was not idempotent';
    end if;

    begin
        perform public.manage_guardian_links('00000000-0000-0000-0000-000000002002',
            '00000000-0000-0000-0000-000000005003', 'list');
        raise exception 'Cross-school guardian management unexpectedly succeeded';
    exception when insufficient_privilege then null;
    end;

    if (select admission_number from public.list_roster_students(
            '00000000-0000-0000-0000-000000002001', null, 1)) is distinct from '1'
        or (select admission_number from public.list_roster_students(
            '00000000-0000-0000-0000-000000002001', '1', 1)) is distinct from '2' then
        raise exception 'Roster pagination is incorrect';
    end if;

    if public.import_school_roster('00000000-0000-0000-0000-000000002001',
        '[{"admission_number":"3","display_name":"New student","grade":"5","section":"A"}]', false)
        <> '{"applied":false,"issues":[]}'::jsonb
        or exists (select 1 from ednexus.students where admission_number = '3') then
        raise exception 'Preview unexpectedly changed the roster';
    end if;

    if not (public.import_school_roster('00000000-0000-0000-0000-000000002001',
        '[{"admission_number":"3","display_name":"New student","grade":"5","section":"A"}]', true)
        ->>'applied')::boolean then
        raise exception 'Valid import was not applied';
    end if;

    perform public.import_school_roster('00000000-0000-0000-0000-000000002001',
        '[{"admission_number":"3","display_name":"Updated name","grade":"5","section":"A"}]', true);

    if (select count(*) from ednexus.students where admission_number = '3' and display_name = 'Updated name') <> 1
        or (select count(*) from ednexus.enrollments) <> 2 then
        raise exception 'Reimport created duplicate records or missed the name update';
    end if;

    if jsonb_array_length(public.import_school_roster('00000000-0000-0000-0000-000000002001',
        '[{"admission_number":"4","display_name":"Valid student","grade":"5","section":"A"},
          {"admission_number":"5","display_name":"Invalid section","grade":"5","section":"Z"}]', true)->'issues') <> 1
        or exists (select 1 from ednexus.students where admission_number in ('4', '5')) then
        raise exception 'Invalid import was not atomic';
    end if;

    begin
        perform public.import_school_roster('00000000-0000-0000-0000-000000002002', '[]', false);
        raise exception 'Cross-school import unexpectedly succeeded';
    exception when insufficient_privilege then null;
    end;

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
        perform public.get_principal_dashboard('00000000-0000-0000-0000-000000002001', '2026-04-02');
        raise exception 'Guardian saw the principal dashboard';
    exception when insufficient_privilege then null;
    end;

    if (select count(*) from public.list_guardian_children('00000000-0000-0000-0000-000000002001')) <> 1 then
        raise exception 'Guardian child selector is incorrect';
    end if;

    if not (public.get_guardian_child_summary('00000000-0000-0000-0000-000000002001',
        '00000000-0000-0000-0000-000000005001') @> '{"attendance":[{"status":"late"}],
        "invoices":[{"outstanding_paise":"6000"}],"receipts":[{"amount_paise":"4000","reversed_at":null}]}'::jsonb) then
        raise exception 'Linked child summary did not match ledger and attendance';
    end if;

    begin
        perform public.get_guardian_child_summary('00000000-0000-0000-0000-000000002001',
            '00000000-0000-0000-0000-000000005002');
        raise exception 'Guardian saw an unlinked child summary';
    exception when insufficient_privilege then null;
    end;
    begin
        perform public.manage_guardian_links('00000000-0000-0000-0000-000000002001',
            '00000000-0000-0000-0000-000000005001', 'unlink', '00000000-0000-0000-0000-000000001002');
        raise exception 'Guardian managed their own link';
    exception when insufficient_privilege then null;
    end;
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
    begin
        perform public.get_guardian_child_summary('00000000-0000-0000-0000-000000002001',
            '00000000-0000-0000-0000-000000005001');
        raise exception 'Revoked guardian retained summary access';
    exception when insufficient_privilege then null;
    end;
end
$$;

rollback;
