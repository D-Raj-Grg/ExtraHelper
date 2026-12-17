-- "You owe" and the supplier count summed supplier_balances(), which returns
-- every restaurant the caller may see. Someone with purchasing.view in two
-- restaurants saw both debts added together. Scope both to _tenant.
-- Same signature, so grants and installed clients are unaffected.

create or replace function public.purchasing_summary(_tenant uuid)
returns table (
  owed_cents        bigint,
  owed_suppliers    integer,
  open_pos          integer,
  awaiting_delivery integer,
  month_spend_cents bigint,
  month_start       timestamptz
)
language plpgsql stable security definer set search_path = 'public' as $$
declare _z text; _ms timestamptz;
begin
  if not public.has_permission(_tenant, 'purchasing.view') then
    raise exception 'permission denied' using errcode = '42501';
  end if;
  select coalesce(ts.timezone, 'UTC') into _z
  from public.tenant_settings ts where ts.tenant_id = _tenant;
  _z := coalesce(_z, 'UTC');
  _ms := (date_trunc('month', (now() at time zone _z)) at time zone _z);

  return query
  select
    coalesce((select sum(b.outstanding_cents) from public.supplier_balances() b
               join public.suppliers s on s.id = b.supplier_id and s.tenant_id = _tenant
               where b.outstanding_cents > 0), 0)::bigint,
    (select count(*) from public.supplier_balances() b
      join public.suppliers s on s.id = b.supplier_id and s.tenant_id = _tenant
      where b.outstanding_cents > 0)::integer,
    (select count(*) from public.purchase_orders
      where tenant_id = _tenant and status in ('draft','sent','partial'))::integer,
    (select count(*) from public.purchase_orders
      where tenant_id = _tenant and status in ('sent','partial'))::integer,
    (select coalesce(sum(amount_cents), 0) from public.supplier_payments
      where tenant_id = _tenant and paid_at >= _ms and voided_at is null)::bigint,
    _ms;
end $$;
