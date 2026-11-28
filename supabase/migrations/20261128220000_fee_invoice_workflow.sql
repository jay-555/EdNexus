create function public.create_fee_invoice(
    target_school_id uuid, invoice_id uuid, student_admission_number text,
    invoice_description text, invoice_amount_paise bigint, invoice_due_on date
)
returns uuid
language plpgsql security definer set search_path = ''
as $$
declare
    target_student_id uuid;
    existing ednexus.fee_invoices%rowtype;
begin
    perform ednexus.require_fee_operator(target_school_id);

    if invoice_id is null or invoice_description is null
        or length(trim(invoice_description)) not between 1 and 200
        or invoice_amount_paise is null or invoice_amount_paise <= 0
        or invoice_due_on is null then
        raise invalid_parameter_value using message = 'Invalid invoice details.';
    end if;

    select student.id into target_student_id
    from ednexus.students student
    where student.school_id = target_school_id
      and student.admission_number = trim(student_admission_number);
    if not found then
        raise sqlstate 'PT404' using message = 'No student with that admission number in this school.';
    end if;

    insert into ednexus.fee_invoices (school_id, id, student_id, description, amount_paise, due_on)
    values (target_school_id, invoice_id, target_student_id, trim(invoice_description),
        invoice_amount_paise, invoice_due_on)
    on conflict (school_id, id) do nothing;

    select invoice.* into existing from ednexus.fee_invoices invoice
    where invoice.school_id = target_school_id and invoice.id = invoice_id;

    if (existing.student_id, existing.description, existing.amount_paise, existing.due_on)
       is distinct from (target_student_id, trim(invoice_description), invoice_amount_paise, invoice_due_on) then
        raise sqlstate 'PT409' using message = 'This invoice ID already has different details.';
    end if;

    return invoice_id;
end;
$$;

create function public.list_fee_invoices(target_school_id uuid, page_offset integer default 0)
returns table (
    id uuid, admission_number text, student_name text, description text, due_on date,
    amount_paise text, outstanding_paise text
)
language plpgsql security definer set search_path = ''
as $$
begin
    perform ednexus.require_fee_operator(target_school_id);
    if page_offset is null or page_offset < 0 then
        raise invalid_parameter_value using message = 'Invalid invoice offset.';
    end if;

    return query
    select invoice.id, student.admission_number, student.display_name, invoice.description,
        invoice.due_on, invoice.amount_paise::text,
        (invoice.amount_paise - coalesce((
            select sum(payment.amount_paise) from ednexus.fee_payments payment
            left join ednexus.fee_payment_reversals reversal using (school_id, receipt_number)
            where payment.school_id = invoice.school_id and payment.invoice_id = invoice.id
              and reversal.receipt_number is null
        ), 0))::text
    from ednexus.fee_invoices invoice
    join ednexus.students student on student.school_id = invoice.school_id and student.id = invoice.student_id
    where invoice.school_id = target_school_id
    order by invoice.due_on desc, invoice.id
    offset page_offset limit 51;
end;
$$;

revoke all on function public.create_fee_invoice(uuid, uuid, text, text, bigint, date) from public, anon, service_role;
revoke all on function public.list_fee_invoices(uuid, integer) from public, anon, service_role;
grant execute on function public.create_fee_invoice(uuid, uuid, text, text, bigint, date) to authenticated;
grant execute on function public.list_fee_invoices(uuid, integer) to authenticated;
