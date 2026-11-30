begin;
insert into public.service_categories(name) values
 ('AC'),('Washing Machine'),('Refrigerator'),('Ceiling Fan'),
 ('Water Purifier'),('Geyser'),('Microwave'),('Electricals'),
 ('Mobile Phone'),('Laptop'),('Desktop'),('Television'),
 ('Home Appliance'),('Other Electronics')
on conflict(name) do update set fee_paise=19900,commission_percent=10,active=true,approved=true;

insert into public.services(category_id,name,description,price_paise,warranty_days)
select c.id,v.name,'Professional '||lower(c.name)||' '||lower(v.name)||'. Final repair cost requires your approval.',v.price,30 from public.service_categories c
cross join (values
 ('Inspection & repair',19900::bigint),
 ('Preventive maintenance',39900::bigint)
) as v(name,price)
where c.active and c.approved
on conflict(category_id,name) do update set price_paise=excluded.price_paise,warranty_days=30,active=true,approved=true;

insert into public.service_areas(name,city,state,pincode) values
 ('Indiranagar','Bengaluru','Karnataka','560038'),
 ('Koramangala','Bengaluru','Karnataka','560034'),
 ('Whitefield','Bengaluru','Karnataka','560066'),
 ('HSR Layout','Bengaluru','Karnataka','560102'),
 ('Marathahalli','Bengaluru','Karnataka','560037'),
 ('Electronic City','Bengaluru','Karnataka','560100')
on conflict(name,city,pincode) do update set active=true;
commit;
