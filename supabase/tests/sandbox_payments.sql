begin;

insert into ednexus.schools (id, name)
values ('de090000-0000-4000-8000-000000000001','Sandbox order test'),
       ('de090000-0000-4000-8000-000000000002','Other sandbox school');
insert into ednexus.students (school_id,id,admission_number,display_name)
values ('de090000-0000-4000-8000-000000000001','de090000-0000-4000-8000-000000000011','TEST-PAY','Synthetic student');
insert into ednexus.fee_invoices (school_id,id,student_id,description,amount_paise,due_on)
values ('de090000-0000-4000-8000-000000000001','de090000-0000-4000-8000-000000000012','de090000-0000-4000-8000-000000000011','Synthetic fee',50000,current_date);
insert into auth.users (id) values ('de090000-0000-4000-8000-000000000020');
insert into ednexus.school_memberships (school_id,user_id,role)
values ('de090000-0000-4000-8000-000000000001','de090000-0000-4000-8000-000000000020','school_admin');
do $$
declare
    school_a uuid := 'de090000-0000-4000-8000-000000000001';
    school_b uuid := 'de090000-0000-4000-8000-000000000002';
    invoice uuid := 'de090000-0000-4000-8000-000000000012';
    request uuid := 'de090000-0000-4000-8000-000000000013';
begin
    insert into ednexus.sandbox_payment_orders (school_id,invoice_id,request_id,provider_order_id,amount_paise)
    values (school_a,invoice,request,'order_synthetic',20000);
    insert into ednexus.sandbox_payment_events (provider_event_id,provider_order_id,event_type)
    values ('evt_synthetic','order_synthetic','order.paid');

    begin
        insert into ednexus.sandbox_payment_orders (school_id,invoice_id,request_id,amount_paise)
        values (school_a,invoice,request,20000);
        raise exception 'Duplicate checkout request accepted';
    exception when unique_violation then null;
    end;
    begin
        insert into ednexus.sandbox_payment_events (provider_event_id,provider_order_id,event_type)
        values ('evt_synthetic','order_synthetic','order.paid');
        raise exception 'Duplicate provider event accepted';
    exception when unique_violation then null;
    end;
    begin
        insert into ednexus.sandbox_payment_orders (school_id,invoice_id,request_id,amount_paise)
        values (school_b,invoice,request,20000);
        raise exception 'Cross-school invoice accepted';
    exception when foreign_key_violation then null;
    end;

    if has_function_privilege('authenticated', 'public.record_sandbox_order_paid(text,text,bigint,text)', 'execute')
       or not has_function_privilege('service_role', 'public.record_sandbox_order_paid(text,text,bigint,text)', 'execute')
       or public.record_sandbox_order_paid('evt_new','order_synthetic',20001,'INR') <> 'invalid'
       or public.record_sandbox_order_paid('evt_new','order_missing',20000,'INR') <> 'unknown_order'
       or public.record_sandbox_order_paid('evt_new','order_synthetic',20000,'INR') <> 'recorded'
       or public.record_sandbox_order_paid('evt_new','order_synthetic',20000,'INR') <> 'duplicate' then
        raise exception 'Sandbox event intake checks failed';
    end if;

    declare
        actor uuid := 'de090000-0000-4000-8000-000000000020';
        fresh_request uuid := 'de090000-0000-4000-8000-000000000021';
        reservation jsonb;
    begin
        reservation := public.reserve_sandbox_checkout(actor, school_a, invoice, fresh_request);
        if reservation->>'status' is distinct from 'reserved' or reservation->>'amount' is distinct from '50000'
            or public.reserve_sandbox_checkout(actor, school_a, invoice, fresh_request)->>'status' is distinct from 'pending'
            or public.reserve_sandbox_checkout(actor, school_b, invoice, fresh_request)->>'status' is distinct from 'denied' then
            raise exception 'Reservation, replay, or school isolation failed';
        end if;
        if not public.attach_sandbox_provider_order(school_a, (reservation->>'id')::uuid, 'order_checkout')
            or public.reserve_sandbox_checkout(actor, school_a, invoice, fresh_request)->>'orderId' is distinct from 'order_checkout' then
            raise exception 'Provider order was not reused';
        end if;
    end;

    if has_table_privilege('authenticated','ednexus.sandbox_payment_events','INSERT')
       or has_table_privilege('authenticated','ednexus.sandbox_payment_orders','SELECT')
       or exists (select 1 from ednexus.fee_payments where school_id=school_a) then
        raise exception 'Sandbox grants or fee ledger were changed unexpectedly';
    end if;
end
$$;
rollback;
