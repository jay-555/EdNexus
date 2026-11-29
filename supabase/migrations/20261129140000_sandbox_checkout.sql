create function public.reserve_sandbox_checkout(
    actor_id uuid, school_id_arg uuid, invoice_id_arg uuid, request_id_arg uuid
)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
    invoice ednexus.fee_invoices%rowtype;
    checkout ednexus.sandbox_payment_orders%rowtype;
    outstanding bigint;
begin
    if actor_id is null or request_id_arg is null then
        return jsonb_build_object('status', 'invalid');
    end if;

    select * into invoice from ednexus.fee_invoices
    where school_id = school_id_arg and id = invoice_id_arg for update;

    if not found or not exists (
        select 1 from ednexus.school_memberships membership
        where membership.school_id = school_id_arg and membership.user_id = actor_id
          and (membership.role in ('school_admin', 'accountant')
            or (membership.role = 'guardian' and exists (
                select 1 from ednexus.guardian_student_links link
                where link.school_id = school_id_arg and link.student_id = invoice.student_id
                  and link.guardian_user_id = actor_id
            )))
    ) then
        return jsonb_build_object('status', 'denied');
    end if;

    select * into checkout from ednexus.sandbox_payment_orders
    where school_id = school_id_arg and invoice_id = invoice_id_arg and request_id = request_id_arg;

    if found then
        return jsonb_build_object('status', case when checkout.provider_order_id is null then 'pending' else 'existing' end,
            'id', checkout.id, 'amount', checkout.amount_paise, 'orderId', checkout.provider_order_id);
    end if;

    select invoice.amount_paise - coalesce(sum(payment.amount_paise), 0) into outstanding
    from ednexus.fee_payments payment
    left join ednexus.fee_payment_reversals reversal using (school_id, receipt_number)
    where payment.school_id = school_id_arg and payment.invoice_id = invoice_id_arg
      and reversal.receipt_number is null;

    if outstanding <= 0 then return jsonb_build_object('status', 'no_balance'); end if;

    insert into ednexus.sandbox_payment_orders (school_id, invoice_id, request_id, amount_paise)
    values (school_id_arg, invoice_id_arg, request_id_arg, outstanding)
    returning * into checkout;

    return jsonb_build_object('status', 'reserved', 'id', checkout.id, 'amount', checkout.amount_paise);
end;
$$;

create function public.attach_sandbox_provider_order(school_id_arg uuid, checkout_id uuid, provider_id text)
returns boolean
language plpgsql security definer set search_path = ''
as $$
begin
    if provider_id is null or length(trim(provider_id)) not between 1 and 200 then return false; end if;

    update ednexus.sandbox_payment_orders
    set provider_order_id = provider_id
    where school_id = school_id_arg and id = checkout_id
      and (provider_order_id is null or provider_order_id = provider_id);

    return found;
end;
$$;

revoke all on function public.reserve_sandbox_checkout(uuid, uuid, uuid, uuid) from public, anon, authenticated;
revoke all on function public.attach_sandbox_provider_order(uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.reserve_sandbox_checkout(uuid, uuid, uuid, uuid) to service_role;
grant execute on function public.attach_sandbox_provider_order(uuid, uuid, text) to service_role;
