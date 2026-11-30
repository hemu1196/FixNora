#!/usr/bin/env python3
"""Provision confirmed synthetic test users through authorized server-side Auth.

Requires SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY in the process environment.
Never passes a service-role key to Flutter. Never deletes existing users.
"""
import base64
import json
import os
from pathlib import Path
import secrets
import urllib.request
import urllib.error

ROOT=Path(__file__).resolve().parents[1]
PRIVATE=ROOT/'demo-credentials.json'
URL=os.environ['SUPABASE_URL'].rstrip('/')
KEY=os.environ['SUPABASE_SERVICE_ROLE_KEY']

def request(path,body=None,method='GET'):
    req=urllib.request.Request(URL+path,data=json.dumps(body).encode() if body is not None else None,method=method,headers={'apikey':KEY,'Authorization':'Bearer '+KEY,'Content-Type':'application/json','Prefer':'return=representation'})
    try:
        with urllib.request.urlopen(req,timeout=45) as r:
            data=r.read();return json.loads(data) if data else None
    except urllib.error.HTTPError as e:
        # Do not print a request object containing privileged credentials.
        raise RuntimeError(f'Cloud request failed ({e.code}) at {path.split("?")[0]}') from None

def save(data):
    fd=os.open(PRIVATE,os.O_WRONLY|os.O_CREAT|os.O_TRUNC,0o600)
    os.fchmod(fd,0o600)
    with os.fdopen(fd,'w') as f:json.dump(data,f,indent=2)

def main():
    data=json.loads(PRIVATE.read_text()) if PRIVATE.exists() else {'project_url':URL,'run':secrets.token_hex(5),'accounts':{}}
    if data['project_url']!=URL:raise RuntimeError('Credentials belong to another project')
    specs=[('customer1','customer','Demo Customer One'),('customer2','customer','Demo Customer Two'),('technician1','technician','Demo Technician One'),('technician2','technician','Demo Technician Two'),('pending','technician','Pending Technician'),('admin','admin','Demo Administrator')]
    # Recover a partially completed run by matching only this run's unique emails.
    remote={};page=1
    while True:
        users=request(f'/auth/v1/admin/users?page={page}&per_page=100')['users']
        remote.update({u['email']:u['id'] for u in users})
        if len(users)<100:break
        page+=1
    for index,(label,role,name) in enumerate(specs):
        account=data['accounts'].setdefault(label,{'email':f'fixnora-{data["run"]}-{label}@example.com','password':'Fn!'+secrets.token_urlsafe(24)+'9aA','role':role})
        save(data) # Persist password before account creation, for crash-safe reruns.
        uid=remote.get(account['email'])
        if not uid:
            result=request('/auth/v1/admin/users',{'email':account['email'],'password':account['password'],'email_confirm':True,'user_metadata':{'full_name':name,'mobile':f'900000000{index}','role':'customer' if role=='admin' else role}},'POST')
            uid=result['id']
        account['id']=uid;save(data)
        if role=='admin':
            request(f'/rest/v1/profiles?id=eq.{uid}',{'role':'admin'},'PATCH')
            request('/rest/v1/audit_logs',{'actor_id':uid,'action':'backend_demo_admin_provisioned','target_id':uid},'POST')
    cats=request('/rest/v1/service_categories?select=id&order=name');areas=request('/rest/v1/service_areas?select=id&order=name')
    if not cats or not areas:raise RuntimeError('Apply catalog seed migration first')
    for label in ['technician1','technician2','pending']:
        uid=data['accounts'][label]['id']
        for table,column,values in [('technician_skills','category_id',[c['id'] for c in cats]),('technician_service_areas','area_id',[a['id'] for a in areas])]:
            existing=request(f'/rest/v1/{table}?select={column}&technician_id=eq.{uid}')
            present={row[column] for row in existing}
            missing=[{ 'technician_id':uid,column:value } for value in values if value not in present]
            if missing:request('/rest/v1/'+table,missing,'POST')
        # A tiny generated PNG serves as a synthetic verification image.
        path=f'{uid}/synthetic-demo.png'
        if not request(f'/rest/v1/technician_documents?technician_id=eq.{uid}'):
            image=base64.b64decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a0l8AAAAASUVORK5CYII=')
            req=urllib.request.Request(URL+'/storage/v1/object/technician-verification/'+path,data=image,method='POST',headers={'apikey':KEY,'Authorization':'Bearer '+KEY,'Content-Type':'image/png','x-upsert':'true'})
            with urllib.request.urlopen(req,timeout=30) as r:r.read()
            request('/rest/v1/technician_documents',{'technician_id':uid,'object_path':path},'POST')
        if label!='pending':request(f'/rest/v1/technician_profiles?technician_id=eq.{uid}',{'status':'approved','experience_years':5},'PATCH')
    # One approved technician remains independent (no membership row).
    owner=data['accounts']['technician1']['id']
    for index in [1,2]:
        name=f'FixNora Synthetic Repairs {data["run"]} {index}'
        from urllib.parse import quote
        existing=request('/rest/v1/businesses?name=eq.'+quote(name))
        business=existing[0] if existing else request('/rest/v1/businesses',{'submitted_by':owner,'name':name,'contact_name':'Demo Business Contact','email':f'business{index}@example.com','mobile':'9000000000','address':f'{index} Synthetic Demo Road, Bengaluru','status':'approved'},'POST')[0]
        bid=business['id']
        for table,column,values in [('business_services','category_id',[c['id'] for c in cats]),('business_service_areas','area_id',[a['id'] for a in areas])]:
            existing=request(f'/rest/v1/{table}?select={column}&business_id=eq.{bid}')
            present={row[column] for row in existing}
            missing=[{ 'business_id':bid,column:value } for value in values if value not in present]
            if missing:request('/rest/v1/'+table,missing,'POST')
        # The first business has a technician member. The second remains an
        # independent business, and technician2 has no business association.
        if index==1 and not request(f'/rest/v1/business_memberships?business_id=eq.{bid}&technician_id=eq.{owner}'):
            request('/rest/v1/business_memberships',{'business_id':bid,'technician_id':owner,'status':'approved'},'POST')
    print('Demo provisioned. Credentials saved privately in demo-credentials.json (mode 0600).')

if __name__=='__main__':main()
