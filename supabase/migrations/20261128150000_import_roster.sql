create function public.import_school_roster(target_school_id uuid, rows jsonb, apply_changes boolean)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
    active_year ednexus.academic_years%rowtype;
    issue_list jsonb;
begin
    if not exists (
        select 1 from ednexus.school_memberships
        where school_id = target_school_id and user_id = auth.uid() and role = 'school_admin'
    ) then
        raise insufficient_privilege using message = 'School roster import is denied.';
    end if;

    if jsonb_typeof(rows) is distinct from 'array' or apply_changes is null then
        raise invalid_parameter_value using message = 'An array of roster rows is required.';
    end if;
    if jsonb_array_length(rows) not between 1 and 500 then
        raise invalid_parameter_value using message = 'Provide between 1 and 500 roster rows.';
    end if;

    if apply_changes then
        perform 1 from ednexus.schools where id = target_school_id for update;
    end if;

    select * into active_year from ednexus.academic_years
        where school_id = target_school_id and is_active;
    if not found then
        return jsonb_build_object('applied', false, 'issues',
            jsonb_build_array(jsonb_build_object('row', 1, 'message', 'Set an active academic year before importing.')));
    end if;

    with input as (
        select item.position + 1 as row_number,
            nullif(trim(item.data->>'admission_number'), '') as admission_number,
            nullif(trim(item.data->>'display_name'), '') as display_name,
            nullif(trim(item.data->>'grade'), '') as grade,
            nullif(trim(item.data->>'section'), '') as section
        from jsonb_array_elements(rows) with ordinality as item(data, position)
    ), checked as (
        select input.row_number, case
            when input.admission_number is null or length(input.admission_number) > 64 then 'Enter an admission number of at most 64 characters.'
            when input.display_name is null or length(input.display_name) > 200 then 'Enter a student name of at most 200 characters.'
            when count(*) over (partition by input.admission_number) > 1 then 'Duplicate admission number in this file.'
            when section.id is null then 'Grade and section must match the active academic year.'
            when enrollment.id is not null and enrollment.section_id <> section.id then 'Student already has a current enrollment in another section.'
        end as message
        from input
        left join ednexus.sections section on section.school_id = target_school_id
            and section.academic_year_id = active_year.id and section.grade = input.grade and section.name = input.section
        left join ednexus.students student on student.school_id = target_school_id and student.admission_number = input.admission_number
        left join ednexus.enrollments enrollment on enrollment.school_id = target_school_id and enrollment.student_id = student.id
            and enrollment.academic_year_id = active_year.id and enrollment.ends_on is null
    )
    select coalesce(jsonb_agg(jsonb_build_object('row', row_number, 'message', message) order by row_number), '[]'::jsonb)
        into issue_list from checked where message is not null;

    if not apply_changes or jsonb_array_length(issue_list) > 0 then
        return jsonb_build_object('applied', false, 'issues', issue_list);
    end if;

    with input as (
        select trim(item->>'admission_number') as admission_number, trim(item->>'display_name') as display_name,
            trim(item->>'grade') as grade, trim(item->>'section') as section
        from jsonb_array_elements(rows) as items(item)
    ), upserted as (
        insert into ednexus.students (school_id, admission_number, display_name)
        select target_school_id, admission_number, display_name from input
        on conflict (school_id, admission_number) do update set display_name = excluded.display_name
        returning id, admission_number
    )
    insert into ednexus.enrollments (school_id, student_id, academic_year_id, section_id, starts_on)
    select target_school_id, upserted.id, active_year.id, section.id, active_year.starts_on
    from upserted
    join input using (admission_number)
    join ednexus.sections section on section.school_id = target_school_id
        and section.academic_year_id = active_year.id and section.grade = input.grade and section.name = input.section
    on conflict (school_id, student_id, academic_year_id) where ends_on is null do nothing;

    return jsonb_build_object('applied', true, 'issues', issue_list);
end;
$$;
revoke all on function public.import_school_roster(uuid, jsonb, boolean) from public, anon, service_role;
grant execute on function public.import_school_roster(uuid, jsonb, boolean) to authenticated;
