create function public.get_teacher_attendance_register(target_school_id uuid, target_date date, target_slot integer)
returns table (
    academic_year_id uuid, section_id uuid, grade text, section_name text, attendance_mode text,
    enrollment_id uuid, display_name text, status text, revision integer
)
language plpgsql stable security definer set search_path = ''
as $$
begin
    if target_date is null or target_date > (now() at time zone 'Asia/Kolkata')::date
       or target_slot is null or target_slot not between 0 and 99 then
        raise invalid_parameter_value using message = 'Invalid attendance date or slot.';
    end if;

    return query
    select section.academic_year_id, section.id, section.grade, section.name, section.attendance_mode,
        enrollment.id, student.display_name, mark.status, coalesce(mark.revision, 0)
    from ednexus.teacher_section_assignments assignment
    join ednexus.school_memberships membership
      on membership.school_id = assignment.school_id and membership.user_id = assignment.teacher_user_id
      and membership.role = 'teacher'
    join ednexus.sections section
      on section.school_id = assignment.school_id and section.academic_year_id = assignment.academic_year_id
      and section.id = assignment.section_id
    join ednexus.academic_years year
      on year.school_id = section.school_id and year.id = section.academic_year_id
    join ednexus.enrollments enrollment
      on enrollment.school_id = section.school_id and enrollment.academic_year_id = section.academic_year_id
      and enrollment.section_id = section.id
    join ednexus.students student on student.school_id = enrollment.school_id and student.id = enrollment.student_id
    left join ednexus.attendance_records mark on mark.school_id = enrollment.school_id
      and mark.enrollment_id = enrollment.id and mark.attendance_date = target_date and mark.attendance_slot = target_slot
    where assignment.school_id = target_school_id and assignment.teacher_user_id = (select auth.uid())
      and target_date between year.starts_on and year.ends_on
      and target_date >= enrollment.starts_on and (enrollment.ends_on is null or target_date <= enrollment.ends_on)
      and ((section.attendance_mode = 'once_daily' and target_slot = 0)
        or (section.attendance_mode = 'twice_daily' and target_slot in (1, 2))
        or (section.attendance_mode = 'per_class' and target_slot between 1 and 99))
    order by section.grade, section.name, student.display_name, enrollment.id;
end;
$$;

revoke all on function public.get_teacher_attendance_register(uuid, date, integer) from public, anon, service_role;
grant execute on function public.get_teacher_attendance_register(uuid, date, integer) to authenticated;
