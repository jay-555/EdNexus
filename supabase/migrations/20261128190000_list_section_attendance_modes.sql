create function public.list_section_attendance_modes(target_school_id uuid)
returns table (section_id uuid, academic_year_id uuid, academic_year text, grade text,
    section_name text, attendance_mode text, has_attendance boolean)
language plpgsql stable security definer set search_path = ''
as $$
begin
    if not exists (
        select 1 from ednexus.school_memberships membership
        where membership.school_id = target_school_id
          and membership.user_id = (select auth.uid()) and membership.role = 'school_admin'
    ) then
        raise insufficient_privilege using message = 'Attendance configuration is denied.';
    end if;

    return query
        select section.id, year.id, year.name, section.grade, section.name, section.attendance_mode,
            exists (
                select 1 from ednexus.enrollments enrollment
                join ednexus.attendance_records record
                  on record.school_id = enrollment.school_id and record.enrollment_id = enrollment.id
                where enrollment.school_id = section.school_id
                  and enrollment.academic_year_id = section.academic_year_id
                  and enrollment.section_id = section.id
            )
        from ednexus.sections section
        join ednexus.academic_years year
          on year.school_id = section.school_id and year.id = section.academic_year_id
        where section.school_id = target_school_id
        order by year.starts_on desc, section.grade, section.name;
end;
$$;

revoke all on function public.list_section_attendance_modes(uuid) from public, anon, service_role;
grant execute on function public.list_section_attendance_modes(uuid) to authenticated;
