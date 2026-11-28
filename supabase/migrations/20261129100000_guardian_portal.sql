create function public.list_guardian_children(target_school_id uuid)
returns table (id uuid, display_name text, admission_number text)
language sql stable security invoker set search_path = ''
as $$
    select student.id, student.display_name, student.admission_number
    from ednexus.guardian_student_links link
    join ednexus.students student on student.school_id = link.school_id and student.id = link.student_id
    where link.school_id = target_school_id and link.guardian_user_id = (select auth.uid())
    order by student.display_name, student.id;
$$;

create function public.get_guardian_child_summary(target_school_id uuid, target_student_id uuid)
returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
    if not exists (
        select 1 from ednexus.guardian_student_links link
        join ednexus.school_memberships membership on membership.school_id = link.school_id
          and membership.user_id = link.guardian_user_id and membership.role = 'guardian'
        where link.school_id = target_school_id and link.student_id = target_student_id
          and link.guardian_user_id = (select auth.uid())
    ) then
        raise insufficient_privilege using message = 'Access to this student is denied.';
    end if;

    return jsonb_build_object(
        'attendance', coalesce((
            select jsonb_agg(to_jsonb(mark) order by mark.attendance_date desc,
                mark.attendance_slot, mark.enrollment_id)
            from (
                select record.attendance_date, record.attendance_slot, record.status,
                    section.attendance_mode, enrollment.id as enrollment_id
                from ednexus.attendance_records record
                join ednexus.enrollments enrollment on enrollment.school_id = record.school_id
                  and enrollment.id = record.enrollment_id
                join ednexus.sections section on section.school_id = enrollment.school_id
                  and section.academic_year_id = enrollment.academic_year_id and section.id = enrollment.section_id
                where enrollment.school_id = target_school_id and enrollment.student_id = target_student_id
                order by record.attendance_date desc, record.attendance_slot, enrollment.id
                limit 30
            ) mark
        ), '[]'::jsonb),
        'invoices', coalesce((
            select jsonb_agg(to_jsonb(fee) order by fee.due_on desc, fee.id)
            from (
                select invoice.id, invoice.description, invoice.due_on, invoice.amount_paise::text,
                    (invoice.amount_paise - coalesce((
                        select sum(payment.amount_paise)
                        from ednexus.fee_payments payment
                        left join ednexus.fee_payment_reversals reversal using (school_id, receipt_number)
                        where payment.school_id = invoice.school_id and payment.invoice_id = invoice.id
                          and reversal.receipt_number is null
                    ), 0))::text as outstanding_paise
                from ednexus.fee_invoices invoice
                where invoice.school_id = target_school_id and invoice.student_id = target_student_id
                order by invoice.due_on desc, invoice.id
                limit 20
            ) fee
        ), '[]'::jsonb),
        'receipts', coalesce((
            select jsonb_agg(to_jsonb(receipt) order by receipt.recorded_at desc, receipt.receipt_number::bigint desc)
            from (
                select payment.receipt_number::text, payment.amount_paise::text, payment.method,
                    payment.recorded_at, reversal.reversed_at, invoice.description
                from ednexus.fee_payments payment
                join ednexus.fee_invoices invoice on invoice.school_id = payment.school_id and invoice.id = payment.invoice_id
                left join ednexus.fee_payment_reversals reversal on reversal.school_id = payment.school_id
                  and reversal.receipt_number = payment.receipt_number
                where invoice.school_id = target_school_id and invoice.student_id = target_student_id
                order by payment.recorded_at desc, payment.receipt_number desc
                limit 30
            ) receipt
        ), '[]'::jsonb)
    );
end;
$$;

revoke all on function public.list_guardian_children(uuid) from public, anon, service_role;
revoke all on function public.get_guardian_child_summary(uuid, uuid) from public, anon, service_role;
grant execute on function public.list_guardian_children(uuid) to authenticated;
grant execute on function public.get_guardian_child_summary(uuid, uuid) to authenticated;
