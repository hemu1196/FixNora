begin;
create function public.update_my_profile(p_name text,p_mobile text) returns void
language plpgsql security definer set search_path='' as $$
begin
 if not private.is_active() then raise exception 'Active account required' using errcode='42501'; end if;
 update public.profiles set full_name=trim(p_name),mobile=p_mobile where id=auth.uid();
end $$;

create function public.submit_technician_details(p_experience integer,p_specialization text,p_categories uuid[],p_areas uuid[]) returns void
language plpgsql security definer set search_path='' as $$
begin
 if not private.is_technician() then raise exception 'Technician required' using errcode='42501'; end if;
 if coalesce(cardinality(p_categories),0)=0 or coalesce(cardinality(p_areas),0)=0 then raise exception 'Choose skills and service areas'; end if;
 if exists(select 1 from unnest(p_categories) v where not exists(select 1 from public.service_categories c where c.id=v and c.active and c.approved)) or
    exists(select 1 from unnest(p_areas) v where not exists(select 1 from public.service_areas a where a.id=v and a.active)) then raise exception 'Invalid service selection'; end if;
 -- Changed qualifications require re-review; suspended accounts cannot reset their status.
 update public.technician_profiles set experience_years=p_experience,specialization=p_specialization,
 status=case when status='suspended' then status else 'pending' end where technician_id=auth.uid();
 delete from public.technician_skills where technician_id=auth.uid();
 insert into public.technician_skills(technician_id,category_id) select auth.uid(),v from (select distinct unnest(p_categories) v) q;
 delete from public.technician_service_areas where technician_id=auth.uid();
 insert into public.technician_service_areas(technician_id,area_id) select auth.uid(),v from (select distinct unnest(p_areas) v) q;
end $$;

create function public.register_business(p_name text,p_contact text,p_email text,p_mobile text,p_address text,p_categories uuid[],p_areas uuid[]) returns uuid
language plpgsql security definer set search_path='' as $$
declare bid uuid;
begin
 if not private.is_technician() then raise exception 'Technician required' using errcode='42501'; end if;
 if length(trim(p_address))<5 or length(trim(p_contact))<2 or p_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or coalesce(cardinality(p_categories),0)=0 or coalesce(cardinality(p_areas),0)=0 then raise exception 'Complete business details, categories and areas'; end if;
 if exists(select 1 from unnest(p_categories) v where not exists(select 1 from public.service_categories c where c.id=v and c.active and c.approved)) or exists(select 1 from unnest(p_areas) v where not exists(select 1 from public.service_areas a where a.id=v and a.active)) then raise exception 'Invalid service selection'; end if;
 insert into public.businesses(submitted_by,name,contact_name,email,mobile,address) values(auth.uid(),trim(p_name),trim(p_contact),lower(trim(p_email)),p_mobile,p_address) returning id into bid;
 insert into public.business_memberships(business_id,technician_id) values(bid,auth.uid());
 insert into public.business_services(business_id,category_id) select bid,v from (select distinct unnest(p_categories) v) q;
 insert into public.business_service_areas(business_id,area_id) select bid,v from (select distinct unnest(p_areas) v) q;
 insert into public.audit_logs(actor_id,action,target_id) values(auth.uid(),'business_submitted',bid);
 return bid;
end $$;

-- Only approved business IDs and names are shared for association requests.
create function public.business_directory() returns table(id uuid,name text)
language plpgsql security definer set search_path='' as $$
begin
 if not private.is_technician() then raise exception 'Technician required' using errcode='42501'; end if;
 return query select b.id,b.name from public.businesses b where b.status='approved' order by b.name limit 500;
end $$;
create function public.request_business_membership(p_business uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
 if not private.is_technician() then raise exception 'Technician required' using errcode='42501'; end if;
 if not exists(select 1 from public.businesses where id=p_business and status='approved') then raise exception 'Approved business required'; end if;
 insert into public.business_memberships(business_id,technician_id) values(p_business,auth.uid()) on conflict(business_id,technician_id) do nothing;
end $$;

create function public.review_application(p_kind text,p_id uuid,p_status text,p_note text) returns void
language plpgsql security definer set search_path='' as $$
declare subject uuid;
begin
 if not private.is_admin() then raise exception 'Admin required' using errcode='42501'; end if;
 if p_status not in ('approved','rejected','suspended') or length(trim(p_note))<3 then raise exception 'Status and review reason required'; end if;
 if p_kind='technician' then
  select technician_id into subject from public.technician_profiles where id=p_id for update;
  if subject is null then raise exception 'Application not found'; end if;
  if p_status='approved' and (not exists(select 1 from public.technician_documents where technician_id=subject) or not exists(select 1 from public.technician_skills where technician_id=subject) or not exists(select 1 from public.technician_service_areas where technician_id=subject)) then raise exception 'Document, skills and areas required before approval'; end if;
  update public.technician_profiles set status=p_status,review_note=p_note where id=p_id;
 elsif p_kind='business' then
  update public.businesses set status=p_status,review_note=p_note where id=p_id returning submitted_by into subject;
 elsif p_kind='membership' then
  if p_status='approved' and not exists(select 1 from public.business_memberships m join public.businesses b on b.id=m.business_id where m.id=p_id and b.status='approved' and private.is_approved_technician(m.technician_id)) then raise exception 'Business and technician must be approved'; end if;
  update public.business_memberships set status=p_status where id=p_id returning technician_id into subject;
 else raise exception 'Unsupported application type'; end if;
 if subject is null then raise exception 'Application not found'; end if;
 insert into public.audit_logs(actor_id,action,target_id,details) values(auth.uid(),'review_'||p_kind,p_id,jsonb_build_object('status',p_status,'reason',p_note));
 insert into public.notifications(recipient_id,message) values(subject,p_kind||' application: '||p_status||'. '||p_note);
end $$;
create function public.set_account_suspension(p_id uuid,p_suspended boolean,p_reason text) returns void
language plpgsql security definer set search_path='' as $$
begin
 if not private.is_admin() then raise exception 'Admin required' using errcode='42501'; end if;
 if length(trim(p_reason))<3 then raise exception 'Reason required'; end if;
 -- Admin lifecycle is restricted to backend tooling, preventing accidental lockout.
 update public.profiles set suspended=p_suspended where id=p_id and role<>'admin';
 if not found then raise exception 'Non-admin account not found'; end if;
 insert into public.audit_logs(actor_id,action,target_id,details) values(auth.uid(),'account_suspension',p_id,jsonb_build_object('suspended',p_suspended,'reason',p_reason));
end $$;

create function public.add_address(p_label text,p_address text,p_area uuid,p_pincode text) returns uuid
language plpgsql security definer set search_path='' as $$
declare result uuid;
begin
 if not private.is_active() or not exists(select 1 from public.profiles where id=auth.uid() and role='customer') then raise exception 'Customer required' using errcode='42501'; end if;
 if length(trim(p_address))<5 or length(trim(p_label))<2 then raise exception 'Complete address required'; end if;
 insert into public.customer_addresses(customer_id,label,address,area_id,pincode) values(auth.uid(),p_label,p_address,p_area,p_pincode) returning id into result;
 return result;
end $$;
create function public.create_booking(p_service uuid,p_address uuid,p_issue text,p_scheduled timestamptz,p_key uuid) returns uuid
language plpgsql security definer set search_path='' as $$
declare a public.customer_addresses; bid uuid;
begin
 if not private.is_active() or not exists(select 1 from public.profiles where id=auth.uid() and role='customer') then raise exception 'Customer required' using errcode='42501'; end if;
 select id into bid from public.bookings where request_key=p_key and customer_id=auth.uid(); if bid is not null then return bid; end if;
 select * into a from public.customer_addresses where id=p_address and customer_id=auth.uid();
 if a.id is null then raise exception 'Own address required'; end if;
 if p_scheduled<now() or p_scheduled>now()+interval '90 days' or length(trim(p_issue))<5 then raise exception 'Valid future schedule and issue required'; end if;
 if not exists(select 1 from public.services s join public.service_categories c on c.id=s.category_id where s.id=p_service and s.active and s.approved and c.active and c.approved) then raise exception 'Active approved service required'; end if;
 insert into public.bookings(customer_id,service_id,address_snapshot,issue,scheduled_at,request_key) values(auth.uid(),p_service,a.address||', '||a.pincode,p_issue,p_scheduled,p_key) returning id into bid;
 insert into public.booking_status_history(booking_id,actor_id,to_status) values(bid,auth.uid(),'requested');
 return bid;
end $$;
create function public.assign_booking(p_booking uuid,p_technician uuid,p_business uuid default null) returns void
language plpgsql security definer set search_path='' as $$
declare b public.bookings;
begin
 if not private.is_admin() then raise exception 'Admin required' using errcode='42501'; end if;
 select * into b from public.bookings where id=p_booking for update;
 if b.id is null or b.status not in ('requested','assigned') then raise exception 'Booking cannot be assigned'; end if;
 if not private.is_approved_technician(p_technician) then raise exception 'Approved active technician required'; end if;
 if not exists(select 1 from public.technician_skills t join public.services s on s.category_id=t.category_id where t.technician_id=p_technician and s.id=b.service_id) then raise exception 'Matching technician skill required'; end if;
 if p_business is not null and not exists(select 1 from public.business_memberships m join public.businesses x on x.id=m.business_id where m.business_id=p_business and m.technician_id=p_technician and m.status='approved' and x.status='approved') then raise exception 'Approved business membership required'; end if;
 update public.booking_assignments set ended_at=now() where booking_id=p_booking and ended_at is null;
 insert into public.booking_assignments(booking_id,technician_id,assigned_by) values(p_booking,p_technician,auth.uid());
 update public.bookings set technician_id=p_technician,business_id=p_business,status='assigned' where id=p_booking;
 insert into public.booking_status_history(booking_id,actor_id,from_status,to_status) values(p_booking,auth.uid(),b.status,'assigned');
 insert into public.audit_logs(actor_id,action,target_id,details) values(auth.uid(),'booking_assigned',p_booking,jsonb_build_object('technician_id',p_technician,'business_id',p_business));
end $$;
create function public.accept_assignment(p_booking uuid) returns void
language plpgsql security definer set search_path='' as $$
begin
 if not private.is_approved_technician(auth.uid()) then raise exception 'Approved active technician required' using errcode='42501'; end if;
 update public.bookings set status='accepted' where id=p_booking and technician_id=auth.uid() and status='assigned';
 if not found then raise exception 'Assigned booking required'; end if;
 insert into public.booking_status_history(booking_id,actor_id,from_status,to_status) values(p_booking,auth.uid(),'assigned','accepted');
end $$;
create function public.send_message(p_conversation uuid,p_body text) returns void
language plpgsql security definer set search_path='' as $$
begin
 if not private.in_conversation(p_conversation) then raise exception 'Conversation access denied' using errcode='42501'; end if;
 insert into public.messages(conversation_id,sender_id,body) values(p_conversation,auth.uid(),trim(p_body));
end $$;
create function public.mark_notifications_read() returns void
language plpgsql security definer set search_path='' as $$
begin
 if not private.is_active() then raise exception 'Active account required' using errcode='42501'; end if;
 update public.notifications set read_at=now() where recipient_id=auth.uid() and read_at is null;
end $$;

-- All public RPCs default to executable by PUBLIC in PostgreSQL; explicitly revoke.
do $$ declare r record; begin
 for r in select p.oid::regprocedure sig from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname in
 ('update_my_profile','submit_technician_details','register_business','business_directory','request_business_membership','review_application','set_account_suspension','add_address','create_booking','assign_booking','accept_assignment','send_message','mark_notifications_read') loop
 execute format('revoke all on function %s from public, anon',r.sig);
 execute format('grant execute on function %s to authenticated',r.sig);
 end loop;
end $$;
commit;
