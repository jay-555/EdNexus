create table ednexus.sandbox_payment_orders (
    school_id uuid not null,
    id uuid not null default gen_random_uuid(),
    invoice_id uuid not null,
    request_id uuid not null,
    provider_order_id text unique check (length(trim(provider_order_id)) > 0),
    amount_paise bigint not null check (amount_paise > 0),
    currency text not null default 'INR' check (currency = 'INR'),
    created_at timestamptz not null default now(),
    primary key (school_id, id),
    unique (school_id, invoice_id, request_id),
    foreign key (school_id, invoice_id) references ednexus.fee_invoices (school_id, id)
);

create table ednexus.sandbox_payment_events (
    provider_event_id text primary key check (length(trim(provider_event_id)) > 0),
    provider_order_id text not null references ednexus.sandbox_payment_orders (provider_order_id),
    event_type text not null check (length(trim(event_type)) > 0),
    received_at timestamptz not null default now()
);

alter table ednexus.sandbox_payment_orders enable row level security;
alter table ednexus.sandbox_payment_events enable row level security;
revoke all on ednexus.sandbox_payment_orders, ednexus.sandbox_payment_events
    from public, anon, authenticated;
