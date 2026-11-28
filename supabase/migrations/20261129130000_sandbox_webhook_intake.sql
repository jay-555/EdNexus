create function public.record_sandbox_order_paid(
    event_id text, order_id text, paid_amount_paise bigint, paid_currency text
)
returns text
language plpgsql security definer set search_path = ''
as $$
declare
    matching_order ednexus.sandbox_payment_orders%rowtype;
begin
    if event_id is null or length(trim(event_id)) not between 1 and 200
       or order_id is null or length(trim(order_id)) not between 1 and 200
       or paid_amount_paise is null or paid_amount_paise <= 0
       or paid_currency is distinct from 'INR' then
        return 'invalid';
    end if;

    select * into matching_order from ednexus.sandbox_payment_orders
    where provider_order_id = order_id;
    if not found then return 'unknown_order'; end if;
    if matching_order.amount_paise <> paid_amount_paise or matching_order.currency <> paid_currency then
        return 'invalid';
    end if;

    insert into ednexus.sandbox_payment_events (provider_event_id, provider_order_id, event_type)
    values (event_id, order_id, 'order.paid')
    on conflict (provider_event_id) do nothing;
    if found then return 'recorded'; end if;

    if exists (select 1 from ednexus.sandbox_payment_events
               where provider_event_id = event_id and provider_order_id = order_id and event_type = 'order.paid') then
        return 'duplicate';
    end if;
    return 'invalid';
end;
$$;

revoke all on function public.record_sandbox_order_paid(text, text, bigint, text)
    from public, anon, authenticated, service_role;
grant execute on function public.record_sandbox_order_paid(text, text, bigint, text) to service_role;
