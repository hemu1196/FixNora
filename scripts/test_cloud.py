#!/usr/bin/env python3
"""Live security tests: use real user JWTs, never service-role credentials.
Creates only synthetic records and preserves them for persistence verification.
Requires client-safe SUPABASE_ANON_KEY and seeded demo-credentials.json.
"""
import base64,json,os,urllib.request,urllib.error,uuid
from pathlib import Path
from datetime import datetime,timedelta,timezone
from urllib.parse import urlencode
ROOT=Path(__file__).resolve().parents[1]
data=json.loads((ROOT/'demo-credentials.json').read_text())
URL=data['project_url'];KEY=os.environ['SUPABASE_ANON_KEY'];accounts=data['accounts']
passed=[]
def request(path,body=None,token=None,method='GET',raw=False,extra_headers=None):
    headers={'apikey':KEY,'Authorization':'Bearer '+(token or KEY),'Content-Type':'image/png' if raw else 'application/json','Prefer':'return=representation',**(extra_headers or {})}
    req=urllib.request.Request(URL+path,data=(body if raw else json.dumps(body).encode()) if body is not None else None,method=method,headers=headers)
    try:
        with urllib.request.urlopen(req,timeout=30) as r:
            content=r.read();return r.status,(json.loads(content) if content and not raw else content)
    except urllib.error.HTTPError as e:
        return e.code,None
def check(condition,name):
    if not condition:raise AssertionError(name)
    passed.append(name);print('PASS',name)
def login(label):
    a=accounts[label];status,result=request('/auth/v1/token?grant_type=password',{'email':a['email'],'password':a['password']},method='POST');check(status==200,f'{label} authenticates');return result
def rpc(name,params,token):return request('/rest/v1/rpc/'+name,params,token,'POST')
def denied(status):return status in (400,401,403,404)
sessions={label:login(label) for label in accounts}
tokens={label:s['access_token'] for label,s in sessions.items()}
cu=tokens['customer1'];other=tokens['customer2'];ad=tokens['admin'];pending=tokens['pending'];tech=tokens['technician1'];uid=accounts['customer1']['id']
status,duplicate=request('/auth/v1/signup',{'email':accounts['customer1']['email'],'password':'DuplicateAttempt!234','data':{'full_name':'Duplicate Test','mobile':'9000000099','role':'customer'}},method='POST')
check(status>=400 or (status==200 and not duplicate.get('identities')),'Duplicate registration did not create another identity')
check(request('/auth/v1/token?grant_type=password',{'email':accounts['customer1']['email'],'password':'Incorrect!123'},method='POST')[0] in (400,401),'Invalid login rejected')
status,renewed=request('/auth/v1/token?grant_type=refresh_token',{'refresh_token':sessions['customer2']['refresh_token']},method='POST');check(status==200,'Session refresh');other=renewed['access_token']
check(denied(request('/rest/v1/profiles?id=eq.'+uid,{'role':'admin'},cu,'PATCH')[0]),'Direct role escalation denied')
check(denied(request('/rest/v1/technician_profiles?technician_id=eq.'+accounts['pending']['id'],{'status':'approved'},pending,'PATCH')[0]),'Self approval denied')
status,foreign=request('/rest/v1/profiles?id=eq.'+uid,token=other);check(status==200 and not foreign,'Foreign profile hidden')
check(denied(rpc('set_account_suspension',{'p_id':uid,'p_suspended':True,'p_reason':'unauthorized test'},other)[0]),'Customer cannot suspend accounts')
status,businesses=request('/rest/v1/businesses',token=tokens['technician2']);check(status==200 and not businesses,'Independent technician cannot read business private records')
status,docs=request('/rest/v1/technician_documents',token=tech);check(status==200 and bool(docs),'Own verification metadata visible')
image=base64.b64decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+a0l8AAAAASUVORK5CYII=')
status,uploaded=request('/functions/v1/validate-upload',image,tech,'POST',True,{'x-bucket':'technician-verification','x-filename':'synthetic-test.png'})
check(status==201 and uploaded.get('bucket')=='technician-verification','Authenticated synthetic document upload')
status,docs=request('/rest/v1/technician_documents?technician_id=eq.'+accounts['technician1']['id'],token=tech);check(status==200 and any(d['object_path']==uploaded['path'] for d in docs),'Uploaded document metadata persisted')
path=uploaded['path']
check(denied(request('/storage/v1/object/authenticated/technician-verification/'+path,token=other,raw=True)[0]),'Foreign verification download denied')
check(request('/storage/v1/object/authenticated/technician-verification/'+path,token=tech,raw=True)[0]==200,'Own verification download allowed')
check(denied(request('/storage/v1/object/technician-verification/'+accounts['pending']['id']+'/bypass.png',b'fake',pending,'POST',True)[0]),'Direct upload bypass denied')
status,areas=request('/rest/v1/service_areas?limit=1');check(status==200 and bool(areas),'Public service areas available')
status,services=request('/rest/v1/services?limit=1');check(status==200 and bool(services),'Public services available')
status,address=rpc('add_address',{'p_label':'Cloud test','p_address':'123 Synthetic Test Road','p_area':areas[0]['id'],'p_pincode':'560038'},cu);check(status==200,'Address saved')
status,readback=request('/rest/v1/customer_addresses?id=eq.'+address,token=cu);check(status==200 and len(readback)==1,'Database persistence readback')
status,foreign=request('/rest/v1/customer_addresses?id=eq.'+address,token=other);check(status==200 and not foreign,'Address isolation')
params={'p_service':services[0]['id'],'p_address':address,'p_issue':'Synthetic cloud integration test','p_scheduled':(datetime.now(timezone.utc)+timedelta(days=1)).isoformat(),'p_key':str(uuid.uuid4())}
status,bid=rpc('create_booking',params,cu);check(status==200,'Booking persisted')
check(rpc('create_booking',params,cu)==(200,bid),'Booking retry is idempotent')
check(denied(rpc('assign_booking',{'p_booking':bid,'p_technician':accounts['pending']['id']},ad)[0]),'Pending technician cannot receive assignment')
check(denied(rpc('accept_assignment',{'p_booking':bid},pending)[0]),'Pending technician cannot accept assignment')
status,foreign=request('/rest/v1/bookings?id=eq.'+bid,token=other);check(status==200 and not foreign,'Booking isolation')
check(denied(request('/rest/v1/demo_payments',{'booking_id':bid,'amount_paise':100,'status':'success','idempotency_key':str(uuid.uuid4())},cu,'POST')[0]),'Client financial mutation denied')
# Verify suspension immediately affects an already-issued JWT, then restore.
try:
    check(rpc('set_account_suspension',{'p_id':uid,'p_suspended':True,'p_reason':'Synthetic suspension test'},ad)[0]==200,'Admin suspension')
    status,hidden=request('/rest/v1/customer_addresses',token=cu);check(status==200 and not hidden,'Existing suspended JWT loses private data access')
finally:
    check(rpc('set_account_suspension',{'p_id':uid,'p_suspended':False,'p_reason':'Restore synthetic test account'},ad)[0]==200,'Restore test account')
print(f'{len(passed)} live assertions passed. Email delivery and Android relaunch remain separate manual integration checks.')
