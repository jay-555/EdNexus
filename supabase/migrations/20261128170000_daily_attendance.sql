create table ednexus.teacher_section_assignments (
    school_id uuid not null,
    academic_year_id uuid not null,
    section_id uuid not null,
    teacher_user_id uuid not null,
    membership_role text generated always as ('teacher'::text) stored,
    primary key (school_id, academic_year_id, section_id, teacher_user_id),
    foreign key (school_id, academic_year_id, section_id)
        references ednexus.sections (school_id, academic_year_id, id),
    foreign key (school_id, teacher_user_id, membership_role)
        references ednexus.school_memberships (school_id, user_id, role) on delete cascade
);

create table ednexus.attendance_records (
    school_id uuid not null,
    enrollment_id uuid not null,
    attendance_date date not null,
    status text not null check (status in ('present', 'absent', 'late')),
    revision integer not null default 1 check (revision > 0),
    marked_by uuid not null,
    updated_at timestamptz not null default now(),
    primary key (school_id, enrollment_id, attendance_date),
    foreign key (school_id, enrollment_id) references ednexus.enrollments (school_id, id)
);

create table ednexus.attendance_corrections (
    school_id uuid not null,
    enrollment_id uuid not null,
    attendance_date date not null,
    revision integer not null,
    previous_status text not null,
    new_status text not null,
    reason text not null,
    changed_by uuid not null,
    changed_at timestamptz not null default now(),
    primary key (school_id, enrollment_id, attendance_date, revision),
    foreign key (school_id, enrollment_id, attendance_date)
        references ednexus.attendance_records (school_id, enrollment_id, attendance_date)
);

alter table ednexus.teacher_section_assignments enable row level security;
alter table ednexus.attendance_records enable row level security;
alter table ednexus.attendance_corrections enable row level security;

create function public.save_daily_attendance(
    target_school_id uuid, target_enrollment_id uuid, target_date date,
    new_status text, expected_revision integer, correction_reason text default null
)
returns integer
language plpgsql security definer set search_path = ''
as $$
declare
    actor uuid := auth.uid();
    enrollment ednexus.enrollments%rowtype;
    previous ednexus.attendance_records%rowtype;
    next_revision integer;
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
      and attendance_date = target_date;

    if coalesce(previous.revision, 0) <> expected_revision then
        raise sqlstate 'PT409' using message = 'Attendance changed. Reload the existing record.';
    end if;

    if previous.revision is null then
        insert into ednexus.attendance_records
            (school_id, enrollment_id, attendance_date, status, marked_by)
        values (target_school_id, target_enrollment_id, target_date, new_status, actor);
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
      and attendance_date = target_date;

    insert into ednexus.attendance_corrections
        (school_id, enrollment_id, attendance_date, revision, previous_status, new_status, reason, changed_by)
    values (target_school_id, target_enrollment_id, target_date, next_revision,
        previous.status, new_status, trim(correction_reason), actor);

    return next_revision;
end;
$$;

revoke all on function public.save_daily_attendance(uuid, uuid, date, text, integer, text)
    from public, anon, service_role;
grant execute on function public.save_daily_attendance(uuid, uuid, date, text, integer, text)
    to authenticated;
