begin;
insert into auth.users (id) values
    ('00000000-0000-0000-0000-000000006001'),
    ('00000000-0000-0000-0000-000000006002');
insert into ednexus.schools values
    ('00000000-0000-0000-0000-000000006011', 'Fee school'),
    ('00000000-0000-0000-0000-000000006012', 'Other school');
insert into ednexus.school_memberships values
    ('00000000-0000-0000-0000-000000006011', '00000000-0000-0000-0000-000000006001', 'accountant'),
    ('00000000-0000-0000-0000-000000006011', '00000000-0000-0000-0000-000000006002', 'teacher');
insert into ednexus.students values
    ('00000000-0000-0000-0000-000000006011', '00000000-0000-0000-0000-000000006021', '1', 'Sample Student');
set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000006001', true);
do $$
declare
    school uuid := '00000000-0000-0000-0000-000000006011';
    invoice uuid := '00000000-0000-0000-0000-000000006031';
    first_request uuid := '00000000-0000-0000-0000-000000006041';
    second_request uuid := '00000000-0000-0000-0000-000000006042';
    receipt bigint;
begin
    if public.create_fee_invoice(school, invoice, '1', 'Term fee', 10000, '2026-12-15') <> invoice
        or public.create_fee_invoice(school, invoice, '1', 'Term fee', 10000, '2026-12-15') <> invoice
        or (select count(*) from public.list_fee_invoices(school)) <> 1 then
        raise exception 'Invoice creation or retry failed';
    end if;
    begin
        perform public.create_fee_invoice(school, invoice, '1', 'Term fee', 10001, '2026-12-15');
        raise exception 'Conflicting invoice retry succeeded';
    exception when sqlstate 'PT409' then null;
    end;
    begin
        perform public.list_fee_invoices('00000000-0000-0000-0000-000000006012');
        raise exception 'Cross-school invoice listing succeeded';
    exception when insufficient_privilege then null;
    end;
    receipt := public.record_offline_fee_payment(school, invoice, first_request, 4000, 'cash');
    if not exists (select 1 from public.list_fee_receipts(school, invoice) entry
        where entry.receipt_number = receipt::text and entry.amount_paise = '4000' and entry.reversed_at is null) then
        raise exception 'Active receipt missing from invoice history';
    end if;
    if (select outstanding_paise from public.list_fee_invoices(school)) is distinct from '6000' then
        raise exception 'Partial payment did not reduce the balance';
    end if;
    if public.record_offline_fee_payment(school, invoice, first_request, 4000, 'cash') <> receipt then
        raise exception 'Payment retry did not return the original receipt';
    end if;
    begin
        perform public.record_offline_fee_payment(school, invoice, first_request, 4001, 'cash');
        raise exception 'Conflicting payment retry was accepted';
    exception when sqlstate 'PT409' then null;
    end;
    begin
        perform public.record_offline_fee_payment(school, invoice, second_request, 6001, 'upi');
        raise exception 'Overpayment was accepted';
    exception when sqlstate 'PT409' then null;
    end;
    begin
        perform public.reverse_offline_fee_payment('00000000-0000-0000-0000-000000006012', receipt, 'Wrong school');
        raise exception 'Cross-school reversal was accepted';
    exception when insufficient_privilege then null;
    end;
    perform public.reverse_offline_fee_payment(school, receipt, 'Duplicate entry');
    perform public.reverse_offline_fee_payment(school, receipt, 'Duplicate entry');
    if not exists (select 1 from public.list_fee_receipts(school, invoice) entry
        where entry.receipt_number = receipt::text and entry.reversed_at is not null
          and entry.reversal_reason = 'Duplicate entry') then
        raise exception 'Reversed receipt missing from invoice history';
    end if;
    if (select outstanding_paise from public.list_fee_invoices(school)) is distinct from '10000' then
        raise exception 'Reversal did not restore the balance';
    end if;
    if public.record_offline_fee_payment(school, invoice, second_request, 10000, 'upi') = receipt then
        raise exception 'Replacement payment reused the original receipt';
    end if;
    perform set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-000000006002', true);
    begin
        perform public.list_fee_receipts(school, invoice);
        raise exception 'Teacher saw receipt history';
    exception when insufficient_privilege then null;
    end;
    begin
        perform public.record_offline_fee_payment(school, invoice, first_request, 4000, 'cash');
        raise exception 'Teacher received fee ledger access';
    exception when insufficient_privilege then null;
    end;
end
$$;

reset role;
do $$
begin
    if (select count(*) from ednexus.fee_payments) <> 2
        or (select count(*) from ednexus.fee_payment_reversals) <> 1 then
        raise exception 'Receipt or reversal history is incorrect';
    end if;
end
$$;
rollback;
