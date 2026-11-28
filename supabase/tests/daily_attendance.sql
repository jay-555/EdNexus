begin;
insert into auth.users (id) values
    ('00000000-0000-0000-0000-000000000011'),
    ('00000000-0000-0000-0000-000000000012');
insert into ednexus.schools values ('00000000-0000-0000-0000-000000000021', 'Attendance school');
insert into ednexus.school_memberships values
    ('00000000-0000-0000-0000-000000000021', '00000000-0000-0000-0000-000000000011', 'teacher'),
    ('00000000-0000-0000-0000-000000000021', '00000000-0000-0000-0000-000000000012', 'teacher');
insert into ednexus.academic_years values
    ('00000000-0000-0000-0000-000000000021', '00000000-0000-0000-0000-000000000031', '2026', '2026-01-01', '2026-12-31', true);
insert into ednexus.sections values
    ('00000000-0000-0000-0000-000000000021', '00000000-0000-0000-0000-000000000031',
        '00000000-0000-0000-0000-000000000041', '5', 'A');
insert into ednexus.students values
    ('00000000-0000-0000-0000-000000000021', '00000000-0000-0000-0000-000000000051', '1', 'Sample Student');
insert into ednexus.enrollments values
    ('00000000-0000-0000-0000-000000000021', '00000000-0000-0000-0000-000000000061',
        '00000000-0000-0000-0000-000000000051', '00000000-0000-0000-0000-000000000031',
        '00000000-0000-0000-0000-000000000041', '2026-01-01', null);
insert into ednexus.teacher_section_assignments (school_id, academic_year_id, section_id, teacher_user_id) values
    ('00000000-0000-0000-0000-000000000021', '00000000-0000-0000-0000-000000000031',
        '00000000-0000-0000-0000-000000000041', '00000000-0000-0000-0000-000000000011');

set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000011', true);
do $$
declare
    school uuid := '00000000-0000-0000-0000-000000000021';
    enrollment uuid := '00000000-0000-0000-0000-000000000061';
    day date := '2026-01-05';
begin
    if not exists (select 1 from public.get_teacher_attendance_register(school, day, 0)
        where enrollment_id = enrollment and status is null and revision = 0)
        or exists (select 1 from public.get_teacher_attendance_register(school, day, 1)) then
        raise exception 'Register did not respect once-daily slots';
    end if;
    if public.save_daily_attendance(school, enrollment, day, 'present', 0) <> 1 then
        raise exception 'Initial mark failed';
    end if;
    begin
        perform public.save_daily_attendance(school, enrollment, day, 'absent', 0, 'Incorrect status');
        raise exception 'Stale revision was accepted';
    exception when sqlstate 'PT409' then null;
    end;
    begin
        perform public.save_daily_attendance(school, enrollment, day, 'absent', 1);
        raise exception 'Correction without a reason was accepted';
    exception when invalid_parameter_value then null;
    end;
    if public.save_daily_attendance(school, enrollment, day, 'absent', 1, 'Incorrect status') <> 2 then
        raise exception 'Correction failed';
    end if;
    if not exists (select 1 from public.get_teacher_attendance_register(school, day, 0)
        where enrollment_id = enrollment and status = 'absent' and revision = 2) then
        raise exception 'Register did not return the corrected status';
    end if;
    begin
        perform public.save_daily_attendance('00000000-0000-0000-0000-000000000022', enrollment, day, 'present', 0);
        raise exception 'Cross-school request was accepted';
    exception when insufficient_privilege then null;
    end;
    perform set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000012', true);
    if exists (select 1 from public.get_teacher_attendance_register(school, day, 0)) then
        raise exception 'Unassigned teacher saw the register';
    end if;
    begin
        perform public.save_daily_attendance(school, enrollment, day, 'late', 2, 'Unassigned teacher');
        raise exception 'Unassigned teacher was allowed to correct attendance';
    exception when insufficient_privilege then null;
    end;
end
$$;

reset role;
do $$
begin
    if (select count(*) from ednexus.attendance_corrections
        where previous_status = 'present' and new_status = 'absent' and revision = 2
          and reason = 'Incorrect status'
          and changed_by = '00000000-0000-0000-0000-000000000011') <> 1 then
        raise exception 'Correction audit record is missing';
    end if;
end
$$;

insert into ednexus.school_memberships values
    ('00000000-0000-0000-0000-000000000021', '00000000-0000-0000-0000-000000000012', 'school_admin');

set local role authenticated;
do $$
declare
    school uuid := '00000000-0000-0000-0000-000000000021';
    year uuid := '00000000-0000-0000-0000-000000000031';
    section uuid := '00000000-0000-0000-0000-000000000041';
begin
    perform set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000011', true);
    begin
        perform public.list_section_attendance_modes(school);
        raise exception 'Teacher listed attendance settings';
    exception when insufficient_privilege then null;
    end;
    begin
        perform public.set_section_attendance_mode(school, year, section, 'twice_daily');
        raise exception 'Teacher changed attendance mode';
    exception when insufficient_privilege then null;
    end;
    perform set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000012', true);
    if not exists (
        select 1 from public.list_section_attendance_modes(school) settings
        where settings.section_id = section and settings.attendance_mode = 'once_daily' and settings.has_attendance
    ) then
        raise exception 'Admin could not see the locked attendance mode';
    end if;
    begin
        perform public.list_section_attendance_modes('00000000-0000-0000-0000-000000000022');
        raise exception 'Admin listed cross-school attendance settings';
    exception when insufficient_privilege then null;
    end;
    begin
        perform public.set_section_attendance_mode(school, year, section, 'twice_daily');
        raise exception 'Mode change would reinterpret existing marks';
    exception when sqlstate 'PT409' then null;
    end;
end
$$;

reset role;
delete from ednexus.attendance_corrections;
delete from ednexus.attendance_records;
set local role authenticated;
do $$
declare
    school uuid := '00000000-0000-0000-0000-000000000021';
    year uuid := '00000000-0000-0000-0000-000000000031';
    section uuid := '00000000-0000-0000-0000-000000000041';
    enrollment uuid := '00000000-0000-0000-0000-000000000061';
    day date := '2026-01-05';
begin
    if public.set_section_attendance_mode(school, year, section, 'per_class') <> 'per_class'
        or public.set_section_attendance_mode(school, year, section, 'twice_daily') <> 'twice_daily' then
        raise exception 'Admin could not configure attendance modes';
    end if;

    perform set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000000011', true);
    begin
        perform public.save_daily_attendance(school, enrollment, day, 'present', 0);
        raise exception 'Once-daily write was accepted for a twice-daily section';
    exception when invalid_parameter_value then null;
    end;
    if public.save_attendance_slot(school, enrollment, day, 'present', 0, 1) <> 1
        or public.save_attendance_slot(school, enrollment, day, 'absent', 0, 2) <> 1
        or public.save_attendance_slot(school, enrollment, day, 'late', 1, 2, 'Arrived late') <> 2 then
        raise exception 'Twice-daily slots did not have independent revisions';
    end if;
end
$$;

reset role;
do $$
begin
    if (select count(*) from ednexus.attendance_records
        where (attendance_slot = 1 and status = 'present' and revision = 1)
           or (attendance_slot = 2 and status = 'late' and revision = 2)) <> 2
        or (select count(*) from ednexus.attendance_corrections where attendance_slot = 2) <> 1 then
        raise exception 'Second-slot correction changed the wrong record';
    end if;
end
$$;
rollback;
