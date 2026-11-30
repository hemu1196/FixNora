begin;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values
 ('technician-verification','technician-verification',false,5242880,array['image/jpeg','image/png']),
 ('business-verification','business-verification',false,5242880,array['image/jpeg','image/png']),
 ('device-issues','device-issues',false,5242880,array['image/jpeg','image/png']),
 ('profile-photos','profile-photos',false,2097152,array['image/jpeg','image/png']);
-- Uploads go through the authenticated validate-upload Edge Function. No client
-- insert/update/delete policy: an extension or claimed MIME type alone is insufficient.
create policy fixnora_private_objects on storage.objects for select to authenticated using (
 bucket_id in ('technician-verification','business-verification','device-issues','profile-photos')
 and private.is_active() and ((storage.foldername(name))[1]=auth.uid()::text or private.is_admin())
);
create function public.record_verification(p_bucket text,p_path text,p_business uuid default null) returns void
language plpgsql security definer set search_path='' as $$
begin
 if not private.is_technician() then raise exception 'Technician required' using errcode='42501'; end if;
 if split_part(p_path,'/',1)<>auth.uid()::text or not exists(select 1 from storage.objects where bucket_id=p_bucket and name=p_path) then raise exception 'Own uploaded object required'; end if;
 if p_bucket='technician-verification' then
  insert into public.technician_documents(technician_id,object_path) values(auth.uid(),p_path);
 elsif p_bucket='business-verification' then
  if not exists(select 1 from public.businesses where id=p_business and submitted_by=auth.uid()) then raise exception 'Own business required'; end if;
  insert into public.business_documents(business_id,uploaded_by,object_path) values(p_business,auth.uid(),p_path);
 else raise exception 'Verification bucket required'; end if;
end $$;
revoke all on function public.record_verification(text,text,uuid) from public,anon;
grant execute on function public.record_verification(text,text,uuid) to authenticated;
do $$ declare t text; begin
 foreach t in array array['profiles','technician_profiles','businesses','business_memberships','bookings','notifications','messages'] loop
  if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename=t) then
   execute format('alter publication supabase_realtime add table public.%I',t);
  end if;
 end loop;
end $$;
-- GPS remains restricted even for administrators to a relevant active booking.
drop policy admin_read on public.technician_current_locations;
commit;
