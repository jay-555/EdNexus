create function public.get_principal_dashboard(target_school_id uuid, target_date date)
returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
    if not exists (
        select 1 from ednexus.school_memberships membership
        where membership.school_id = target_school_id
          and membership.user_id = (select auth.uid())
          and membership.role in ('principal', 'school_admin')
    ) then
        raise insufficient_privilege using message = 'School summary access is denied.';
    end if;

    if target_date is null or target_date > (now() at time zone 'Asia/Kolkata')::date then
        raise invalid_parameter_value using message = 'Enter an attendance date no later than today.';
    end if;

    return (
        with attendance as (
            select count(*) filter (where status = 'present') as present,
                count(*) filter (where status = 'absent') as absent,
                count(*) filter (where status = 'late') as late
            from ednexus.attendance_records
            where school_id = target_school_id and attendance_date = target_date
        ), fees as (
            select coalesce(sum(amount_paise), 0) as invoiced
            from ednexus.fee_invoices where school_id = target_school_id
        ), collections as (
            select coalesce(sum(payment.amount_paise), 0) as collected
            from ednexus.fee_payments payment
            left join ednexus.fee_payment_reversals reversal using (school_id, receipt_number)
            where payment.school_id = target_school_id and reversal.receipt_number is null
        )
        select jsonb_build_object(
            'attendance', to_jsonb(attendance),
            'fees', jsonb_build_object('invoiced_paise', fees.invoiced::text,
                'collected_paise', collections.collected::text,
                'outstanding_paise', (fees.invoiced - collections.collected)::text)
        )
        from attendance cross join fees cross join collections
    );
end;
$$;

revoke all on function public.get_principal_dashboard(uuid, date) from public, anon, service_role;
grant execute on function public.get_principal_dashboard(uuid, date) to authenticated;
