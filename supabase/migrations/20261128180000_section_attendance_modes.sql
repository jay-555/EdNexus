alter table ednexus.sections
    add column attendance_mode text not null default 'once_daily'
    check (attendance_mode in ('per_class', 'once_daily', 'twice_daily'));

alter table ednexus.attendance_corrections drop constraint attendance_corrections_school_id_enrollment_id_attendance__fkey;
alter table ednexus.attendance_records drop constraint attendance_records_pkey;
alter table ednexus.attendance_corrections drop constraint attendance_corrections_pkey;

alter table ednexus.attendance_records
    add column attendance_slot integer not null default 0 check (attendance_slot >= 0),
    add primary key (school_id, enrollment_id, attendance_date, attendance_slot);

alter table ednexus.attendance_corrections
    add column attendance_slot integer not null default 0,
    add primary key (school_id, enrollment_id, attendance_date, attendance_slot, revision),
    add foreign key (school_id, enrollment_id, attendance_date, attendance_slot)
        references ednexus.attendance_records (school_id, enrollment_id, attendance_date, attendance_slot);

create function public.set_section_attendance_mode(
    target_school_id uuid, target_year_id uuid, target_section_id uuid, new_mode text
)
returns text
language plpgsql security definer set search_path = ''
as $$
declare
    existing_mode text;
begin
    perform 1 from ednexus.school_memberships
    where school_id = target_school_id and user_id = (select auth.uid()) and role = 'school_admin'
    for key share;
    if not found then
        raise insufficient_privilege using message = 'Attendance configuration is denied.';
    end if;

    if new_mode is null or new_mode not in ('per_class', 'once_daily', 'twice_daily') then
        raise invalid_parameter_value using message = 'Invalid attendance mode.';
    end if;

    select attendance_mode into existing_mode from ednexus.sections
    where school_id = target_school_id and academic_year_id = target_year_id and id = target_section_id
    for update;
    if not found then
        raise sqlstate 'PT404' using message = 'Section not found.';
    end if;

    if existing_mode = new_mode then return new_mode; end if;

    if exists (
        select 1 from ednexus.enrollments enrollment
        join ednexus.attendance_records record
          on record.school_id = enrollment.school_id and record.enrollment_id = enrollment.id
        where enrollment.school_id = target_school_id
          and enrollment.academic_year_id = target_year_id and enrollment.section_id = target_section_id
    ) then
        raise sqlstate 'PT409' using message = 'Attendance mode cannot change after attendance is recorded.';
    end if;

    update ednexus.sections set attendance_mode = new_mode
    where school_id = target_school_id and academic_year_id = target_year_id and id = target_section_id;
    return new_mode;
end;
$$;

revoke all on function public.set_section_attendance_mode(uuid, uuid, uuid, text) from public, anon, service_role;
grant execute on function public.set_section_attendance_mode(uuid, uuid, uuid, text) to authenticated;

create function public.save_attendance_slot(
    target_school_id uuid, target_enrollment_id uuid, target_date date,
    new_status text, expected_revision integer, target_slot integer, correction_reason text default null
)
returns integer
language plpgsql security definer set search_path = ''
as $$
declare
    actor uuid := auth.uid();
    enrollment ednexus.enrollments%rowtype;
    previous ednexus.attendance_records%rowtype;
    next_revision integer;
    section_mode text;
begin
    if actor is null then
        raise insufficient_privilege using message = 'Sign in to mark attendance.';
    end if;

    select * into enrollment from ednexus.enrollments
    where school_id = target_school_id and id = target_enrollment_id
    for update;

    if not found then
        raise insufficient_privilege using message = 'Attendance access is denied.';
    end if;

    perform 1 from ednexus.teacher_section_assignments assignment
    join ednexus.school_memberships membership on membership.school_id = assignment.school_id
        and membership.user_id = assignment.teacher_user_id and membership.role = 'teacher'
    where assignment.school_id = target_school_id
      and assignment.academic_year_id = enrollment.academic_year_id
      and assignment.section_id = enrollment.section_id
      and assignment.teacher_user_id = actor
    for key share of assignment, membership;

    if not found then
        raise insufficient_privilege using message = 'Attendance access is denied.';
    end if;

    select attendance_mode into section_mode from ednexus.sections
    where school_id = target_school_id and academic_year_id = enrollment.academic_year_id
      and id = enrollment.section_id
    for share;

    if target_slot is null or not (
        (section_mode = 'once_daily' and target_slot = 0)
        or (section_mode = 'twice_daily' and target_slot in (1, 2))
        or (section_mode = 'per_class' and target_slot between 1 and 99)
    ) then
        raise invalid_parameter_value using message = 'Invalid attendance slot for this section.';
    end if;

    if new_status is null or new_status not in ('present', 'absent', 'late')
        or expected_revision is null or expected_revision < 0
        or target_date is null or target_date < enrollment.starts_on
        or (enrollment.ends_on is not null and target_date > enrollment.ends_on)
        or target_date > (now() at time zone 'Asia/Kolkata')::date
        or not exists (
            select 1 from ednexus.academic_years
            where school_id = target_school_id and id = enrollment.academic_year_id
              and target_date between starts_on and ends_on
        ) then
        raise invalid_parameter_value using message = 'Invalid attendance date, status, or revision.';
    end if;

    select * into previous from ednexus.attendance_records
    where school_id = target_school_id and enrollment_id = target_enrollment_id
      and attendance_date = target_date and attendance_slot = target_slot;

    if coalesce(previous.revision, 0) <> expected_revision then
        raise sqlstate 'PT409' using message = 'Attendance changed. Reload the existing record.';
    end if;

    if previous.revision is null then
        insert into ednexus.attendance_records
            (school_id, enrollment_id, attendance_date, attendance_slot, status, marked_by)
        values (target_school_id, target_enrollment_id, target_date, target_slot, new_status, actor);
        return 1;
    end if;

    if previous.status = new_status then
        return previous.revision;
    end if;

    if correction_reason is null or length(trim(correction_reason)) not between 1 and 500 then
        raise invalid_parameter_value using message = 'Enter a correction reason of 1 to 500 characters.';
    end if;

    next_revision := previous.revision + 1;
    update ednexus.attendance_records
    set status = new_status, revision = next_revision, marked_by = actor, updated_at = now()
    where school_id = target_school_id and enrollment_id = target_enrollment_id
      and attendance_date = target_date and attendance_slot = target_slot;

    insert into ednexus.attendance_corrections
        (school_id, enrollment_id, attendance_date, attendance_slot, revision, previous_status, new_status, reason, changed_by)
    values (target_school_id, target_enrollment_id, target_date, target_slot, next_revision,
        previous.status, new_status, trim(correction_reason), actor);

    return next_revision;
end;
$$;

revoke all on function public.save_attendance_slot(uuid, uuid, date, text, integer, integer, text)
    from public, anon, service_role;
grant execute on function public.save_attendance_slot(uuid, uuid, date, text, integer, integer, text)
    to authenticated;

create or replace function public.save_daily_attendance(
    target_school_id uuid, target_enrollment_id uuid, target_date date,
    new_status text, expected_revision integer, correction_reason text default null
)
returns integer
language sql security invoker set search_path = ''
as $$
    select public.save_attendance_slot(
        target_school_id, target_enrollment_id, target_date, new_status,
        expected_revision, 0, correction_reason
    );
$$;
