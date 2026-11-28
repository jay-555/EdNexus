create function public.list_fee_receipts(target_school_id uuid, target_invoice_id uuid)
returns table (
    receipt_number text, amount_paise text, method text, recorded_at timestamptz,
    reversed_at timestamptz, reversal_reason text
)
language plpgsql security definer set search_path = ''
as $$
begin
    perform ednexus.require_fee_operator(target_school_id);

    if not exists (
        select 1 from ednexus.fee_invoices invoice
        where invoice.school_id = target_school_id and invoice.id = target_invoice_id
    ) then
        raise sqlstate 'PT404' using message = 'Invoice not found.';
    end if;

    return query
    select payment.receipt_number::text, payment.amount_paise::text, payment.method, payment.recorded_at,
        reversal.reversed_at, reversal.reason
    from ednexus.fee_payments payment
    left join ednexus.fee_payment_reversals reversal
      on reversal.school_id = payment.school_id and reversal.receipt_number = payment.receipt_number
    where payment.school_id = target_school_id and payment.invoice_id = target_invoice_id
    order by payment.receipt_number desc;
end;
$$;

revoke all on function public.list_fee_receipts(uuid, uuid) from public, anon, service_role;
grant execute on function public.list_fee_receipts(uuid, uuid) to authenticated;
