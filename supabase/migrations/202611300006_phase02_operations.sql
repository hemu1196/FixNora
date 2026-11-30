begin;

create or replace function public.transition_booking(p_booking uuid,p_to text,p_note text default null)
returns void language plpgsql security definer set search_path='' as $$
declare b public.bookings; allowed boolean := false;
begin
  if not private.is_active() then raise exception 'Active account required' using errcode='42501'; end if;
  select * into b from public.bookings where id=p_booking for update;
  if b.id is null then raise exception 'Booking not found'; end if;
  if p_to not in ('in_transit','arrived','diagnosing','work_in_progress','completed','closed','cancelled') then raise exception 'Unsupported transition'; end if;
  if b.customer_id=auth.uid() then allowed := p_to in ('cancelled','closed');
  elsif b.technician_id=auth.uid() and private.is_approved_technician(auth.uid()) then allowed := p_to in ('in_transit','arrived','diagnosing','work_in_progress','completed');
  elsif private.is_admin() then allowed := true; end if;
  if not allowed then raise exception 'Booking transition denied' using errcode='42501'; end if;
  if p_to='cancelled' and b.status in ('completed','paid','closed','cancelled') then raise exception 'Booking cannot be cancelled'; end if;
  update public.bookings set status=p_to where id=p_booking;
  insert into public.booking_status_history(booking_id,actor_id,from_status,to_status,note) values(p_booking,auth.uid(),b.status,p_to,p_note);
end $$;

create or replace function public.submit_estimate(p_booking uuid,p_items jsonb,p_notes text default '')
returns uuid language plpgsql security definer set search_path='' as $$
declare b public.bookings; eid uuid; next_version int; total bigint := 0; item jsonb;
begin
  select * into b from public.bookings where id=p_booking for update;
  if b.technician_id<>auth.uid() or not private.is_approved_technician(auth.uid()) or b.status not in ('diagnosing','quoted','quote_approved') then raise exception 'Active technician booking required' using errcode='42501'; end if;
  select coalesce(max(version),0)+1 into next_version from public.repair_estimates where booking_id=p_booking;
  for item in select * from jsonb_array_elements(p_items) loop total := total + ((item->>'quantity')::bigint * (item->>'unit_price_paise')::bigint); end loop;
  insert into public.repair_estimates(booking_id,total_paise,status,version) values(p_booking,total,'submitted',next_version) returning id into eid;
  for item in select * from jsonb_array_elements(p_items) loop
    insert into public.estimate_items(estimate_id,description,quantity,unit_price_paise) values(eid,item->>'description',(item->>'quantity')::int,(item->>'unit_price_paise')::bigint);
  end loop;
  update public.bookings set status='quoted' where id=p_booking;
  insert into public.booking_status_history(booking_id,actor_id,from_status,to_status,note) values(p_booking,auth.uid(),b.status,'quoted',p_notes);
  return eid;
end $$;

create or replace function public.review_estimate(p_estimate uuid,p_approved boolean,p_reason text default null)
returns void language plpgsql security definer set search_path='' as $$
declare e public.repair_estimates; b public.bookings; next_status text;
begin
  select * into e from public.repair_estimates where id=p_estimate;
  select * into b from public.bookings where id=e.booking_id for update;
  if b.customer_id<>auth.uid() or e.status<>'submitted' then raise exception 'Estimate review denied' using errcode='42501'; end if;
  insert into public.estimate_approvals(estimate_id,customer_id,approved) values(e.id,auth.uid(),p_approved);
  next_status := case when p_approved then 'quote_approved' else 'diagnosing' end;
  update public.repair_estimates set status=case when p_approved then 'approved' else 'rejected' end where id=e.id;
  update public.bookings set status=next_status where id=b.id;
  insert into public.booking_status_history(booking_id,actor_id,from_status,to_status,note) values(b.id,auth.uid(),b.status,next_status,p_reason);
end $$;

create or replace function public.simulate_payment(p_booking uuid,p_method text,p_outcome text,p_key uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare b public.bookings; eid uuid; amount bigint; pid uuid;
begin
  if p_method not in ('upi','card','cash') or p_outcome not in ('success','failure','cancelled') then raise exception 'Invalid demo payment'; end if;
  select * into b from public.bookings where id=p_booking;
  if b.customer_id<>auth.uid() or b.status not in ('quote_approved','completed','awaiting_payment','paid') then raise exception 'Payment not available'; end if;
  select id,total_paise into eid,amount from public.repair_estimates where booking_id=p_booking and status='approved' order by version desc limit 1;
  if amount is null then raise exception 'Approved estimate required'; end if;
  insert into public.demo_payments(booking_id,amount_paise,status,idempotency_key) values(p_booking,amount,p_outcome,p_key) on conflict(idempotency_key) do update set status=excluded.status returning id into pid;
  if p_outcome='success' then update public.bookings set status='paid' where id=p_booking; end if;
  return pid;
end $$;

create or replace function public.create_invoice(p_booking uuid)
returns uuid language plpgsql security definer set search_path='' as $$
declare b public.bookings; p public.demo_payments; e public.repair_estimates; iid uuid;
begin
  select * into b from public.bookings where id=p_booking;
  if b.customer_id<>auth.uid() and not private.is_admin() then raise exception 'Invoice access denied' using errcode='42501'; end if;
  select * into p from public.demo_payments where booking_id=p_booking and status='success' order by created_at desc limit 1;
  if p.id is null then raise exception 'Successful demo payment required'; end if;
  select * into e from public.repair_estimates where booking_id=p_booking and status='approved' order by version desc limit 1;
  insert into public.invoices(booking_id,invoice_number,total_paise,details) values(p_booking,'FN-'||to_char(now(),'YYYYMMDD')||'-'||substr(replace(p_booking::text,'-',''),1,8),p.amount_paise,jsonb_build_object('payment_id',p.id,'method','demo')) on conflict(booking_id) do update set total_paise=excluded.total_paise returning id into iid;
  return iid;
end $$;

create or replace function public.submit_review(p_booking uuid,p_rating int,p_body text)
returns uuid language plpgsql security definer set search_path='' as $$
declare rid uuid;
begin
  if not exists(select 1 from public.bookings where id=p_booking and customer_id=auth.uid() and status in ('paid','closed')) then raise exception 'Closed booking required'; end if;
  insert into public.reviews(booking_id,customer_id,rating,body) values(p_booking,auth.uid(),p_rating,trim(p_body)) returning id into rid;
  return rid;
end $$;

create or replace function public.create_support_ticket(p_subject text,p_body text,p_booking uuid default null)
returns uuid language plpgsql security definer set search_path='' as $$
declare tid uuid;
begin
  if length(trim(p_subject))<3 or length(trim(p_body))<5 then raise exception 'Complete support request required'; end if;
  insert into public.support_tickets(profile_id,booking_id,subject,body) values(auth.uid(),p_booking,trim(p_subject),trim(p_body)) returning id into tid; return tid;
end $$;

do $$ declare r record; begin
  for r in select p.oid::regprocedure sig from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname in ('transition_booking','submit_estimate','review_estimate','simulate_payment','create_invoice','submit_review','create_support_ticket') loop
    execute format('revoke all on function %s from public, anon',r.sig); execute format('grant execute on function %s to authenticated',r.sig);
  end loop;
end $$;
commit;
