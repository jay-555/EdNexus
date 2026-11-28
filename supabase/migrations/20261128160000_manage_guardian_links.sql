create function public.manage_guardian_links(
    target_school_id uuid,
    target_student_id uuid,
    operation text,
    target_guardian_user_id uuid default null
)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
begin
    perform 1
    from ednexus.school_memberships
    where school_id = target_school_id and user_id = (select auth.uid()) and role = 'school_admin'
    for key share;

    if not found then
        raise insufficient_privilege using message = 'Guardian link management is denied.';
    end if;

    if operation is null or operation not in ('list', 'link', 'unlink')
        or (operation <> 'list' and target_guardian_user_id is null) then
        raise invalid_parameter_value using message = 'Invalid guardian link operation.';
    end if;

    if not exists (
        select 1 from ednexus.students
        where school_id = target_school_id and id = target_student_id
    ) then
        return jsonb_build_object('status', 'student_not_found');
    end if;

    if operation = 'link' then
        perform 1
        from ednexus.school_memberships
        where school_id = target_school_id and user_id = target_guardian_user_id and role = 'guardian'
        for key share;

        if not found then
            return jsonb_build_object('status', 'guardian_not_found');
        end if;

        insert into ednexus.guardian_student_links (school_id, student_id, guardian_user_id)
        values (target_school_id, target_student_id, target_guardian_user_id)
        on conflict (school_id, student_id, guardian_user_id) do nothing;
    elsif operation = 'unlink' then
        delete from ednexus.guardian_student_links
        where school_id = target_school_id and student_id = target_student_id
            and guardian_user_id = target_guardian_user_id;
    end if;

    return jsonb_build_object('status', 'ok', 'guardians', coalesce((
        select jsonb_agg(jsonb_build_object('userId', guardian_user_id, 'linkedAt', linked_at)
            order by linked_at, guardian_user_id)
        from ednexus.guardian_student_links
        where school_id = target_school_id and student_id = target_student_id
    ), '[]'::jsonb));
end;
$$;

revoke all on function public.manage_guardian_links(uuid, uuid, text, uuid) from public, anon, service_role;
grant execute on function public.manage_guardian_links(uuid, uuid, text, uuid) to authenticated;
