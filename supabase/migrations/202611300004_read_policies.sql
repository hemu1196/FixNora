begin;
-- The first migration deliberately grants clients SELECT only. These policies
-- give each role access to the smallest useful set of records.

create policy profile_owner_read on public.profiles for select to authenticated
 using (id=auth.uid());
create policy business_visible_read on public.businesses for select to authenticated
 using (private.can_read_business(id));
create policy membership_visible_read on public.business_memberships for select to authenticated
 using (technician_id=auth.uid() or exists(select 1 from public.businesses b where b.id=business_id and b.submitted_by=auth.uid()) or private.is_admin());
create policy technician_profile_owner_read on public.technician_profiles for select to authenticated
 using (technician_id=auth.uid() and private.is_active());
create policy technician_document_owner_read on public.technician_documents for select to authenticated
 using ((technician_id=auth.uid() and private.is_active()) or private.is_admin());
create policy business_document_limited_read on public.business_documents for select to authenticated
 using (uploaded_by=auth.uid() or exists(select 1 from public.businesses b where b.id=business_id and b.submitted_by=auth.uid()) or private.is_admin());

grant select on public.service_categories,public.services,public.service_areas to anon;
create policy public_active_categories on public.service_categories for select to anon,authenticated using (active and approved);
create policy public_active_services on public.services for select to anon,authenticated using (active and approved and exists(select 1 from public.service_categories c where c.id=category_id and c.active and c.approved));
create policy public_active_areas on public.service_areas for select to anon,authenticated using (active);

create policy technician_skills_owner_read on public.technician_skills for select to authenticated
 using (technician_id=auth.uid() or private.is_admin());
create policy technician_areas_owner_read on public.technician_service_areas for select to authenticated
 using (technician_id=auth.uid() or private.is_admin());
create policy technician_availability_owner_read on public.technician_availability for select to authenticated
 using (technician_id=auth.uid() or private.is_admin());
create policy address_owner_read on public.customer_addresses for select to authenticated
 using (customer_id=auth.uid() and private.is_active());
create policy business_services_visible_read on public.business_services for select to authenticated
 using (private.can_read_business(business_id));
create policy business_areas_visible_read on public.business_service_areas for select to authenticated
 using (private.can_read_business(business_id));
create policy service_request_owner_read on public.service_requests for select to authenticated
 using ((customer_id=auth.uid() and private.is_active()) or private.is_admin());

create policy booking_participant_read on public.bookings for select to authenticated
 using (private.can_read_booking(id));
create policy assignment_participant_read on public.booking_assignments for select to authenticated
 using (private.can_read_booking(booking_id));
create policy booking_history_participant_read on public.booking_status_history for select to authenticated
 using (private.can_read_booking(booking_id));
create policy inspection_participant_read on public.inspections for select to authenticated
 using (private.can_read_booking(booking_id));
create policy estimate_participant_read on public.repair_estimates for select to authenticated
 using (private.can_read_booking(booking_id));
create policy estimate_item_participant_read on public.estimate_items for select to authenticated
 using (exists(select 1 from public.repair_estimates e where e.id=estimate_id and private.can_read_booking(e.booking_id)));
create policy estimate_approval_participant_read on public.estimate_approvals for select to authenticated
 using (private.can_read_booking((select booking_id from public.repair_estimates where id=estimate_id)));
create policy repair_record_participant_read on public.repair_records for select to authenticated
 using (private.can_read_booking(booking_id));
create policy payment_participant_read on public.demo_payments for select to authenticated
 using (private.can_read_booking(booking_id));
create policy refund_participant_read on public.demo_refunds for select to authenticated
 using (exists(select 1 from public.demo_payments p where p.id=payment_id and private.can_read_booking(p.booking_id)));
create policy invoice_participant_read on public.invoices for select to authenticated
 using (private.can_read_booking(booking_id));
create policy notification_owner_read on public.notifications for select to authenticated
 using (recipient_id=auth.uid() and private.is_active());
create policy conversation_participant_read on public.conversations for select to authenticated
 using (private.can_read_booking(booking_id) and exists(select 1 from public.conversation_participants p where p.conversation_id=conversations.id and p.profile_id=auth.uid()));
create policy conversation_membership_read on public.conversation_participants for select to authenticated
 using (profile_id=auth.uid() and private.can_read_booking((select booking_id from public.conversations where id=conversation_id)));
create policy message_participant_read on public.messages for select to authenticated
 using (private.in_conversation(conversation_id));
create policy push_token_owner_read on public.device_push_tokens for select to authenticated
 using (profile_id=auth.uid() and private.is_active());
create policy active_booking_location_read on public.technician_current_locations for select to authenticated
 using (exists(select 1 from public.bookings b where b.id=booking_id and b.status in ('accepted','in_transit','arrived') and (b.customer_id=auth.uid() or (b.technician_id=auth.uid() and private.is_approved_technician(auth.uid())))));

create policy device_owner_read on public.customer_devices for select to authenticated
 using (customer_id=auth.uid() and private.is_active());
create policy passport_owner_read on public.device_passports for select to authenticated
 using (private.owns_passport(id));
create policy device_history_owner_read on public.device_repair_history for select to authenticated
 using (private.owns_passport(passport_id) or private.can_read_booking(booking_id));
create policy replaced_component_participant_read on public.replaced_components for select to authenticated
 using (exists(select 1 from public.repair_records r where r.id=repair_record_id and private.can_read_booking(r.booking_id)));
create policy warranty_participant_read on public.warranties for select to authenticated
 using (private.can_read_booking(booking_id));
-- Access-token hashes are never exposed through the client API.
revoke select on public.passport_access_tokens from authenticated,anon;
create policy review_visibility_read on public.reviews for select to authenticated
 using ((visible and private.is_active()) or customer_id=auth.uid() or private.is_admin());
create policy support_owner_read on public.support_tickets for select to authenticated
 using ((profile_id=auth.uid() and private.is_active()) or private.is_admin());
create policy setting_read on public.application_settings for select to authenticated
 using (private.is_active());
create policy ai_usage_admin_read on public.ai_usage_tracking for select to authenticated
 using (private.is_admin());

commit;
