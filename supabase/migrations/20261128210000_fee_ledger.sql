create table ednexus.fee_invoices (
    school_id uuid not null,
    id uuid not null default gen_random_uuid(),
    student_id uuid not null,
    description text not null check (length(trim(description)) between 1 and 200),
    amount_paise bigint not null check (amount_paise > 0),
    due_on date not null,
    primary key (school_id, id),
    foreign key (school_id, student_id) references ednexus.students (school_id, id)
);

create table ednexus.fee_payments (
    school_id uuid not null,
    receipt_number bigint generated always as identity,
    invoice_id uuid not null,
    request_id uuid not null,
    amount_paise bigint not null check (amount_paise > 0),
    method text not null check (method in ('cash', 'bank', 'upi')),
    recorded_by uuid not null,
    recorded_at timestamptz not null default now(),
    primary key (school_id, receipt_number),
    unique (school_id, invoice_id, request_id),
    foreign key (school_id, invoice_id) references ednexus.fee_invoices (school_id, id)
);

create table ednexus.fee_payment_reversals (
    school_id uuid not null,
    receipt_number bigint not null,
    reason text not null check (length(trim(reason)) between 1 and 500),
    reversed_by uuid not null,
    reversed_at timestamptz not null default now(),
    primary key (school_id, receipt_number),
    foreign key (school_id, receipt_number) references ednexus.fee_payments (school_id, receipt_number)
);

alter table ednexus.fee_invoices enable row level security;
alter table ednexus.fee_payments enable row level security;
alter table ednexus.fee_payment_reversals enable row level security;

create function ednexus.require_fee_operator(target_school_id uuid)
returns uuid
language plpgsql security invoker set search_path = ''
as $$
declare
    actor uuid := auth.uid();
begin
    perform 1 from ednexus.school_memberships
    where school_id = target_school_id and user_id = actor and role in ('school_admin', 'accountant')
    for key share;
    if not found then
        raise insufficient_privilege using message = 'Fee ledger access is denied.';
    end if;
    return actor;
end;
$$;
revoke all on function ednexus.require_fee_operator(uuid) from public, anon, authenticated, service_role;

create function public.record_offline_fee_payment(
    target_school_id uuid, target_invoice_id uuid, payment_request_id uuid,
    payment_amount_paise bigint, payment_method text
)
returns bigint
language plpgsql security definer set search_path = ''
as $$
declare
    actor uuid := ednexus.require_fee_operator(target_school_id);
    invoice_amount bigint;
    existing ednexus.fee_payments%rowtype;
    paid_amount numeric;
    receipt bigint;
begin
    if payment_request_id is null or payment_amount_paise is null or payment_amount_paise <= 0
        or payment_method is null or payment_method not in ('cash', 'bank', 'upi') then
        raise invalid_parameter_value using message = 'Invalid payment amount, method, or request ID.';
    end if;

    select amount_paise into invoice_amount from ednexus.fee_invoices
    where school_id = target_school_id and id = target_invoice_id for update;
    if not found then
        raise sqlstate 'PT404' using message = 'Invoice not found.';
    end if;

    select * into existing from ednexus.fee_payments
    where school_id = target_school_id and invoice_id = target_invoice_id and request_id = payment_request_id;
    if found then
        if existing.amount_paise <> payment_amount_paise or existing.method <> payment_method then
            raise sqlstate 'PT409' using message = 'The payment request ID already has different payment details.';
        end if;
        return existing.receipt_number;
    end if;

    select coalesce(sum(payment.amount_paise), 0) into paid_amount
    from ednexus.fee_payments payment
    left join ednexus.fee_payment_reversals reversal using (school_id, receipt_number)
    where payment.school_id = target_school_id and payment.invoice_id = target_invoice_id
      and reversal.receipt_number is null;

    if payment_amount_paise > invoice_amount - paid_amount then
        raise sqlstate 'PT409' using message = 'Payment exceeds the outstanding balance.';
    end if;

    insert into ednexus.fee_payments (school_id, invoice_id, request_id, amount_paise, method, recorded_by)
    values (target_school_id, target_invoice_id, payment_request_id, payment_amount_paise, payment_method, actor)
    returning receipt_number into receipt;
    return receipt;
end;
$$;

create function public.reverse_offline_fee_payment(
    target_school_id uuid, target_receipt_number bigint, reversal_reason text
)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
    actor uuid := ednexus.require_fee_operator(target_school_id);
begin
    if reversal_reason is null or length(trim(reversal_reason)) not between 1 and 500 then
        raise invalid_parameter_value using message = 'Enter a reversal reason of 1 to 500 characters.';
    end if;

    perform 1 from ednexus.fee_invoices invoice
    join ednexus.fee_payments payment
      on payment.school_id = invoice.school_id and payment.invoice_id = invoice.id
    where payment.school_id = target_school_id and payment.receipt_number = target_receipt_number
    for update of invoice;
    if not found then
        raise sqlstate 'PT404' using message = 'Receipt not found.';
    end if;

    insert into ednexus.fee_payment_reversals (school_id, receipt_number, reason, reversed_by)
    values (target_school_id, target_receipt_number, trim(reversal_reason), actor)
    on conflict (school_id, receipt_number) do nothing;
end;
$$;

revoke all on function public.record_offline_fee_payment(uuid, uuid, uuid, bigint, text) from public, anon, service_role;
revoke all on function public.reverse_offline_fee_payment(uuid, bigint, text) from public, anon, service_role;
grant execute on function public.record_offline_fee_payment(uuid, uuid, uuid, bigint, text) to authenticated;
grant execute on function public.reverse_offline_fee_payment(uuid, bigint, text) to authenticated;
