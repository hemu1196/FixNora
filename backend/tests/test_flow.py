import os,tempfile,io,secrets
from pathlib import Path
from datetime import datetime,timedelta
TEST=Path(tempfile.mkdtemp(prefix='fixnora-test-'))
os.environ['DATABASE_URL']='sqlite+aiosqlite:///'+str(TEST/'test.db')
os.environ['FIXNORA_KEY_FILE']=str(TEST/'secret')
os.environ['FIXNORA_UPLOAD_DIR']=str(TEST/'uploads')
from fastapi.testclient import TestClient
from PIL import Image
from pypdf import PdfReader
from app.main import app
import pytest
@pytest.fixture(scope='module')
def client():
 with TestClient(app) as c:yield c

def login(c,role,email=None,password='Demo@12345'):
 r=c.post('/auth/login',json={'email':email or role+'@fixnora.demo','password':password,'portal':role});assert r.status_code==200,r.text;return r.json()
def headers(j):return {'Authorization':'Bearer '+j['access_token']}
def upload(c,h,purpose,booking=None):
 out=io.BytesIO();Image.new('RGB',(32,32),'teal').save(out,format='PNG');data={'purpose':purpose}
 if booking:data['booking_id']=booking
 r=c.post('/uploads',headers=h,data=data,files={'file':('test.png',out.getvalue(),'image/png')});assert r.status_code==201,r.text;return r.json()['id']
def create(c,h):
 cat=c.get('/catalog').json()[0];sv=cat['services'][0]
 body={'service_id':sv['id'],'brand':'Demo Brand','model':'D1','issue':'Not cooling properly','description':'Stops after ten minutes','address':'12 Test Road','area':'Indiranagar','scheduled':(datetime.now()+timedelta(days=1)).isoformat(),'request_key':secrets.token_hex(8)}
 r=c.post('/bookings',headers=h,json=body);assert r.status_code==201,r.text
 assert c.post('/bookings',headers=h,json=body).json()['id']==r.json()['id']
 return r.json()
def act(c,h,b,a,expected=200,**fields):
 r=c.post('/bookings/'+b['id']+'/action',headers=h,json={'action':a,**fields});assert r.status_code==expected,r.text;return r.json()

def test_authentication_and_roles(client):
 c=client
 assert c.post('/auth/demo/admin').status_code==404
 assert c.get('/dashboard').status_code==401
 assert c.post('/auth/login',json={'email':'admin@fixnora.demo','password':'Demo@12345','portal':'customer'}).status_code==401
 assert c.post('/auth/login',json={'email':'customer@fixnora.demo','password':'wrong','portal':'customer'}).status_code==401
 payload={'name':'Test Customer','mobile':'9876543210','email':'customer-new@example.com','password':'SecurePass123','confirm_password':'SecurePass123'}
 assert c.post('/auth/register',json={**payload,'role':'admin'}).status_code==422
 assert c.post('/auth/register',json={**payload,'confirm_password':'mismatch'}).status_code==400
 assert c.post('/auth/register',json={**payload,'mobile':'123'}).status_code==422
 r=c.post('/auth/register',json=payload);assert r.status_code==201
 assert c.post('/auth/register',json=payload).status_code==409
 h=headers(r.json());assert c.get('/admin/catalog',headers=h).status_code==403
 assert c.get('/dashboard',headers=h).json()['notifications']
 token=r.json()['refresh_token'];new=c.post('/auth/refresh',json={'token':token});assert new.status_code==200
 assert c.post('/auth/refresh',json={'token':token}).status_code==401
 assert c.get('/dashboard',headers=h).status_code==401
 j=new.json();assert c.post('/auth/logout',headers=headers(j),json={'token':j['refresh_token']}).status_code==200
 assert c.get('/dashboard',headers=headers(j)).status_code==401

def test_technician_approval_upload_privacy(client):
 c=client;a=headers(login(c,'admin'));customer=headers(login(c,'customer'))
 payload={'name':'New Technician','mobile':'9876543211','email':'tech-new@example.com','password':'SecurePass123','confirm_password':'SecurePass123','address':'34 Test Road','skills':['AC'],'areas':['Indiranagar'],'experience':3}
 j=c.post('/auth/register-technician',json=payload).json();h=headers(j);id=j['user']['id']
 assert c.patch('/technicians/'+id,headers=h,json={'online':True}).status_code==403
 assert c.patch('/users/'+id,headers=a,json={'approval':'APPROVED'}).status_code==400
 f=upload(c,h,'verification')
 assert c.get('/uploads/'+f,headers=customer).status_code==403
 assert c.get('/uploads/'+f,headers=a).status_code==200
 assert c.post('/uploads',headers=h,data={'purpose':'verification'},files={'file':('fake.png',b'not image','image/png')}).status_code==400
 assert c.patch('/users/'+id,headers=a,json={'approval':'REJECTED','reason':'Replace document'}).status_code==200
 assert c.patch('/users/'+id,headers=a,json={'approval':'APPROVED'}).status_code==200
 assert c.patch('/technicians/'+id,headers=h,json={'online':True}).status_code==200
 assert c.patch('/users/'+id,headers=customer,json={'active':False}).status_code==403
 assert c.patch('/users/'+id,headers=a,json={'active':False}).status_code==200
 assert c.get('/dashboard',headers=h).status_code==403
 assert c.patch('/users/'+id,headers=a,json={'active':True}).status_code==200

def test_complete_workflow_documents_payments(client):
 c=client;customer=headers(login(c,'customer'));tech=headers(login(c,'technician'));admin=headers(login(c,'admin'));outsider=headers(login(c,'customer','customer-new@example.com','SecurePass123'))
 b=create(c,customer)
 assert c.get('/bookings/'+b['id'],headers=outsider).status_code==403
 act(c,customer,b,'assign',403,technician='demo-technician');act(c,admin,b,'assign',technician='demo-technician')
 act(c,tech,b,'complete',400)
 for a in ['accept','trip','arrive','diagnose']:act(c,tech,b,a)
 act(c,tech,b,'quote',400,labour=49900)
 photos=[upload(c,tech,'inspection',b['id'])];act(c,tech,b,'inspection',notes='Faulty capacitor found',photos=photos)
 act(c,tech,b,'quote',labour=49900,parts=[{'name':'Capacitor','amount':25000}]);act(c,customer,b,'pay',400)
 act(c,customer,b,'reject');act(c,tech,b,'quote',labour=49900,parts=[{'name':'Capacitor','amount':25000}]);act(c,customer,b,'approve');act(c,tech,b,'complete',400);act(c,tech,b,'start')
 photos=[upload(c,tech,'completion',b['id']),upload(c,tech,'completion',b['id'])];act(c,tech,b,'complete',notes='Replaced capacitor and tested cooling',photos=photos)
 for outcome in ['failure','cancel']:act(c,customer,b,'pay',outcome=outcome,request_key=secrets.token_hex(8))
 key=secrets.token_hex(8);paid=act(c,customer,b,'pay',method='UPI',request_key=key);assert paid['quote']['total']==74900
 assert act(c,customer,b,'pay',request_key=key)['status']=='PAID'
 act(c,customer,b,'pay',400,request_key=secrets.token_hex(8))
 for kind in ['booking_confirmation','repair_estimate','completion_report','payment_receipt','final_invoice','warranty']:
  r=c.get(f'/bookings/{b["id"]}/documents/{kind}',headers=customer);assert r.status_code==200,r.text
  pdf=PdfReader(io.BytesIO(r.content));assert len(pdf.pages)>=1;assert 'FIXNORA' in pdf.pages[0].extract_text();(TEST/(kind+'.pdf')).write_bytes(r.content)
  assert c.get(f'/bookings/{b["id"]}/documents/{kind}',headers=outsider).status_code==403
 assert c.post('/bookings/'+b['id']+'/review',headers=customer,json={'rating':5,'text':'Excellent service'}).status_code==201
 assert c.post('/bookings/'+b['id']+'/review',headers=customer,json={'rating':5,'text':'Duplicate review'}).status_code==409
 act(c,customer,b,'close');dash=c.get('/dashboard',headers=admin).json();payment=next(p for p in dash['payments'] if p['booking_id']==b['id'] and p['state']=='SUCCESS');assert payment['platform_credit']+payment['technician_credit']==payment['amount']==74900
 act(c,admin,b,'refund',notes='Demo refund test');act(c,admin,b,'refund',400)

def test_addresses_messages_notifications_support(client):
 c=client;cu=headers(login(c,'customer'));ad=headers(login(c,'admin'));te=headers(login(c,'technician'));other=headers(login(c,'customer','customer-new@example.com','SecurePass123'))
 a=c.post('/addresses',headers=cu,json={'label':'Home','address':'12 Main Road','area':'Indiranagar','pincode':'560038'}).json()
 assert c.patch('/addresses/'+a['id'],headers=other,json={'label':'Other','address':'12 Main Road','area':'Indiranagar','pincode':'560038'}).status_code==403
 assert c.patch('/addresses/'+a['id'],headers=cu,json={'label':'Office','address':'24 Main Road','area':'Indiranagar','pincode':'560038'}).status_code==200
 assert c.delete('/addresses/'+a['id'],headers=cu).status_code==200
 b=create(c,cu);act(c,ad,b,'assign',technician='demo-technician')
 assert c.post('/bookings/'+b['id']+'/messages',headers=cu,json={'text':'Please call when you arrive'}).status_code==201
 assert c.get('/bookings/'+b['id'],headers=te).json()['messages'][0]['text']=='Please call when you arrive'
 assert c.post('/bookings/'+b['id']+'/messages',headers=other,json={'text':'Unauthorised'}).status_code==403
 n=c.get('/dashboard',headers=te).json()['notifications'][0];assert c.patch('/notifications/'+n['id'],headers=other).status_code==403
 assert c.patch('/notifications/all',headers=te).status_code==200
 t=c.post('/tickets',headers=cu,json={'subject':'Need help','text':'Please clarify warranty','booking_id':b['id']}).json()
 assert c.patch('/tickets/'+t['id'],headers=cu,json={'text':'Resolve myself','state':'RESOLVED'}).status_code==403
 assert c.patch('/tickets/'+t['id'],headers=ad,json={'text':'Warranty is 30 days','state':'RESOLVED'}).status_code==200
 act(c,cu,b,'reschedule',scheduled=(datetime.now()+timedelta(days=2)).isoformat());act(c,cu,b,'cancel');act(c,te,b,'accept',400)

def test_catalog_configuration_and_reset(client):
 c=client;ad=headers(login(c,'admin'));cu=headers(login(c,'customer'))
 cat=c.post('/catalog',headers=ad,json={'name':'Test Devices','fee':10000,'commission':12}).json()
 sv=c.post('/services',headers=ad,json={'category_id':cat['id'],'name':'Test device repair','description':'An actual demo service','price':10000,'warranty_days':45}).json()
 assert any(x['id']==cat['id'] for x in c.get('/catalog').json())
 assert c.patch('/services/'+sv['id'],headers=ad,json={'category_id':cat['id'],'name':'Updated repair','description':'Updated service description','price':12000,'warranty_days':60}).status_code==200
 assert c.delete('/services/'+sv['id'],headers=ad).status_code==200
 assert c.delete('/catalog/'+cat['id'],headers=ad).status_code==200
 assert not any(x['id']==cat['id'] for x in c.get('/catalog').json())
 assert c.patch('/config',headers=ad,json={'support_hours':'09:00 - 19:00','warranty_days':45,'booking_notice':'Approve before repair'}).status_code==200
 assert c.post('/notifications/broadcast',headers=ad,json={'text':'Demo announcement','role':'customer'}).status_code==200
 result=c.post('/auth/forgot',json={'email':'customer-new@example.com'}).json();assert 'token' not in result
 ns=c.get('/dashboard',headers=ad).json()['notifications'];code=next(n['message'].split(': ')[-1] for n in ns if 'Demo password reset' in n['message'])
 assert c.post('/auth/reset',json={'token':code,'password':'ChangedPass123','confirm_password':'ChangedPass123'}).status_code==200
 assert c.post('/auth/reset',json={'token':code,'password':'ChangedPass123','confirm_password':'ChangedPass123'}).status_code==400
 login(c,'customer','customer-new@example.com','ChangedPass123')

def test_restart_persistence():
 with TestClient(app) as c:
  j=login(c,'admin');before=len(c.get('/dashboard',headers=headers(j)).json()['bookings'])
 with TestClient(app) as c:
  assert len(c.get('/dashboard',headers=headers(j)).json()['bookings'])==before
 print('PDF artifacts:',TEST)
