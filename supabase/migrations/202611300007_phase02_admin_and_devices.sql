begin;

create or replace function public.create_device(p_category uuid,p_brand text,p_model text,p_serial text)
returns uuid language plpgsql security definer set search_path='' as $$
declare did uuid; begin
  if not private.is_active() or not exists(select 1 from public.profiles where id=auth.uid() and role='customer') then raise exception 'Customer required' using errcode='42501'; end if;
  insert into public.customer_devices(customer_id,category_id,brand,model,serial_number) values(auth.uid(),p_category,trim(p_brand),nullif(trim(p_model),''),nullif(trim(p_serial),'')) returning id into did;
  insert into public.device_passports(device_id) values(did); return did;
end $$;

create or replace function public.cancel_booking(p_booking uuid,p_reason text)
returns void language plpgsql security definer set search_path='' as $$ begin perform public.transition_booking(p_booking,'cancelled',p_reason); end $$;

create or replace function public.admin_set_service_active(p_service uuid,p_active boolean)
returns void language plpgsql security definer set search_path='' as $$ begin
  if not private.is_admin() then raise exception 'Admin required' using errcode='42501'; end if;
  update public.services set active=p_active where id=p_service;
  insert into public.audit_logs(actor_id,action,target_id,details) values(auth.uid(),'service_active_changed',p_service,jsonb_build_object('active',p_active));
end $$;

create or replace function public.admin_refund_payment(p_payment uuid,p_amount bigint,p_reason text)
returns uuid language plpgsql security definer set search_path='' as $$
declare p public.demo_payments; rid uuid;
begin
  if not private.is_admin() then raise exception 'Admin required' using errcode='42501'; end if;
  select * into p from public.demo_payments where id=p_payment for update;
  if p.id is null or p.status<>'success' or p_amount<=0 or p_amount>p.amount_paise then raise exception 'Refund amount is not eligible'; end if;
  insert into public.demo_refunds(payment_id,amount_paise,reason) values(p.id,p_amount,trim(p_reason)) returning id into rid;
  update public.demo_payments set status='refunded' where id=p.id;
  update public.bookings set status='refunded' where id=p.booking_id;
  return rid;
end $$;

do $$ declare r record; begin
  for r in select p.oid::regprocedure sig from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname in ('create_device','cancel_booking','admin_set_service_active','admin_refund_payment') loop
    execute format('revoke all on function %s from public, anon',r.sig); execute format('grant execute on function %s to authenticated',r.sig);
  end loop;
end $$;
commit;
