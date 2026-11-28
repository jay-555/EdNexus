create function public.list_roster_students(
    target_school_id uuid,
    after_admission_number text default null,
    page_size integer default 50
)
returns table (id uuid, admission_number text, display_name text)
language plpgsql stable security invoker set search_path = ''
as $$
begin
    if target_school_id is null or not ednexus.can_read_school_roster(target_school_id) then
        raise insufficient_privilege using message = 'School roster access is denied.';
    end if;

    if page_size is null or page_size < 1 or page_size > 100 then
        raise invalid_parameter_value using message = 'Page size must be between 1 and 100.';
    end if;

    return query
        select student.id, student.admission_number, student.display_name
        from ednexus.students student
        where student.school_id = target_school_id
          and (after_admission_number is null or student.admission_number > after_admission_number)
        order by student.admission_number
        limit page_size;
end;
$$;

revoke all on function public.list_roster_students(uuid, text, integer) from public, anon, service_role;
grant execute on function public.list_roster_students(uuid, text, integer) to authenticated;
