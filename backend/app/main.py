import os,time,secrets,asyncio,logging,json,base64,io
from pathlib import Path
from datetime import datetime,timezone,timedelta
from contextlib import asynccontextmanager
from typing import Literal
from fastapi import FastAPI,Depends,Request,UploadFile,File,Form
from fastapi.responses import JSONResponse,Response,FileResponse
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel,Field,ConfigDict
from sqlalchemy import select,text,func
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm.exc import StaleDataError
from PIL import Image
from .db import *
from .security import *
from .documents import render_document
log=logging.getLogger('fixnora'); write_lock=asyncio.Lock()
FILES=Path(os.getenv('FIXNORA_UPLOAD_DIR','uploads'));FILES.mkdir(exist_ok=True)
CATEGORIES=['AC','Washing Machine','Refrigerator','Ceiling Fan','Water Purifier','Geyser','Microwave','Electricals','Mobile Phone','Laptop','Desktop','Television','Home Appliance','Other Electronics']
AREAS=['Indiranagar','Koramangala','Whitefield','HSR Layout','Marathahalli','Electronic City']
async def allrows(s,model):return list((await s.scalars(select(model).order_by(model.created))).all())
async def get(s,model,id):
 r=await s.get(model,id)
 if not r:fail('Record not found',404)
 return r

def obj(r):
 d={c.name:getattr(r,c.name) for c in r.__table__.columns if c.name not in ['data','password','request_key','success_key']};return {**d,**r.data}
async def notify(s,owner,message,booking=None):
 s.add(Notification(owner=owner,booking_id=booking,data={'message':message}))
async def audit(s,u,action,booking=None,details=''):
 s.add(Audit(owner=u.id,booking_id=booking,data={'actor':u.id,'action':action,'details':details,'time':now()}))
async def admins(s):return list((await s.scalars(select(User).where(User.role=='admin',User.active==True))).all())
async def announce(s,b,message):
 recipients={b.customer,b.technician,*[a.id for a in await admins(s)]}-{None}
 for id in recipients:await notify(s,id,message,b.id)
async def access(s,id,u):
 b=await get(s,Booking,id)
 if u.role!='admin' and (b.customer if u.role=='customer' else b.technician)!=u.id:fail('Access denied',403)
 return b
async def doc(s,b,kind):
 if not await s.scalar(select(Document).where(Document.booking_id==b.id,Document.kind==kind)):
  s.add(Document(booking_id=b.id,kind=kind,data={'number':f'FN-{kind[:3].upper()}-{uid()[:10].upper()}'}))
async def migrate_and_seed(s):
 # Preserve legacy records in place and import once into constrained relational tables.
 marker=await s.get(Config,'schema-v2')
 exists=await s.scalar(text("SELECT count(*) FROM sqlite_master WHERE type='table' AND name='records'")) if URL.startswith('sqlite') else 0
 if not marker and exists:
  legacy=(await s.execute(text('SELECT id,kind,data FROM records'))).all(); users=[(i,json.loads(d) if isinstance(d,str) else d) for i,k,d in legacy if k=='user']
  for i,d in users:
   if not await s.get(User,i):s.add(User(id=i,email=d['email'].lower(),password=d['password'],role=d['role'],active=d.get('active',True),verified=d.get('verified',False),data={k:v for k,v in d.items() if k not in ['password','role','active','verified','email']}))
  await s.flush()
 for name in CATEGORIES:
  cat=await s.scalar(select(Category).where(Category.name==name))
  if not cat:
   cat=Category(name=name,data={'fee':19900,'commission':10});s.add(cat);await s.flush()
  if not await s.scalar(select(Service).where(Service.category_id==cat.id)):
   for label,price in [('Inspection & repair',19900),('Preventive maintenance',39900)]:s.add(Service(category_id=cat.id,name=f'{name} {label}',price=price,data={'description':f'Professional {name.lower()} {label.lower()}. Final repair cost requires your approval.','warranty_days':30,'image':None}))
 await s.flush()
 if not marker and exists:
  for i,k,raw in legacy:
   d=json.loads(raw) if isinstance(raw,str) else raw
   if k=='booking' and not await s.get(Booking,i):
    cat=await s.scalar(select(Category).where(Category.name==d['appliance']));sv=await s.scalar(select(Service).where(Service.category_id==cat.id)); b=Booking(id=i,customer=d['customer'],technician=d.get('technician'),service_id=sv.id,status=d['status'],reference='FN-'+i[:10].upper(),request_key='legacy-'+i,data={k:v for k,v in d.items() if k not in ['customer','technician','status']});s.add(b);await s.flush();await doc(s,b,'booking_confirmation')
    if d['status']=='PAID':
     total=d['quote']['total'];fee=d.get('commission',total//10)
     s.add(Payment(booking_id=i,amount=total,state='SUCCESS',success_key=i,request_key='legacy-'+i,data={'method':d.get('payment_method','UPI'),'platform_credit':fee,'technician_credit':total-fee,'demo':True}));await doc(s,b,'final_invoice')
 if not marker:s.add(Config(id='schema-v2',data={'version':2}))
 if DEMO:
  for r,name in [('customer','Navadeep'),('technician','Arjun Kumar'),('admin','Operations')]:
   u=await s.get(User,'demo-'+r)
   if not u:
    s.add(User(id='demo-'+r,email=r+'@fixnora.demo',password=ph.hash('Demo@12345'),role=r,verified=True,data={'name':name,'mobile':'9876543210','online':True,'skills':CATEGORIES,'areas':AREAS,'working_hours':'09:00 - 18:00','experience':5}));await s.flush()
   elif r=='technician':u.data={**u.data,'skills':CATEGORIES,'areas':AREAS}
 if not await s.get(Config,'app'):s.add(Config(id='app',data={'support_hours':'09:00 - 18:00','warranty_days':30,'booking_notice':'Final repair charges require approval.'}))
 await s.commit()
@asynccontextmanager
async def lifespan(app):
 async with engine.begin() as c:await c.run_sync(Base.metadata.create_all)
 async with Session() as s:await migrate_and_seed(s)
 yield
app=FastAPI(title='FixNora Complete Demo API',version='2.0.0',lifespan=lifespan)
app.add_middleware(CORSMiddleware,allow_origin_regex=r'https?://(localhost|127\.0\.0\.1|10\.\d+\.\d+\.\d+|192\.168\.\d+\.\d+|172\.(1[6-9]|2\d|3[01])\.\d+\.\d+)(:\d+)?',allow_methods=['*'],allow_headers=['*'])
@app.exception_handler(IntegrityError)
async def conflict(req,e):return JSONResponse(status_code=409,content={'detail':'A matching record already exists or is still referenced.'})
@app.exception_handler(StaleDataError)
async def stale(req,e):return JSONResponse(status_code=409,content={'detail':'Record changed. Refresh and try again.'})
@app.middleware('http')
async def track(req:Request,call_next):
 start=time.monotonic()
 if int(req.headers.get('content-length','0'))>12_000_000:return JSONResponse(status_code=413,content={'detail':'Request too large'})
 # Serial writes protect SQLite state transitions and idempotency in this single-process demo.
 if req.method in ['POST','PATCH','PUT','DELETE']:
  async with write_lock:res=await call_next(req)
 else:res=await call_next(req)
 log.info('%s %s %s %.3fs',req.method,req.url.path,res.status_code,time.monotonic()-start)
 return res
class Strict(BaseModel):model_config=ConfigDict(extra='forbid')
class Registration(Strict):
 name:str=Field(min_length=2,max_length=100)
 email:str=Field(pattern=r'^[^@\s]+@[^@\s]+\.[^@\s]+$',max_length=200)
 mobile:str=Field(pattern=r'^[6-9]\d{9}$')
 password:str=Field(min_length=10,max_length=128)
 confirm_password:str
 address:str=''
 experience:int=Field(default=0,ge=0,le=60)
 skills:list[str]=[]
 areas:list[str]=[]
 specialization:str=''
 profile_photo:str|None=None
 verification_files:list[str]=[]
async def register_as(b,kind):
 if b.password!=b.confirm_password:fail('Passwords do not match')
 if kind=='technician' and (not b.skills or not b.areas or len(b.address)<5):fail('Technician address, skills and service areas are required')
 async with Session() as s:
  if await s.scalar(select(User).where(User.email==b.email.strip().lower())):fail('Email already registered',409)
  u=User(email=b.email.strip().lower(),password=ph.hash(b.password),role=kind,data={**b.model_dump(exclude={'password','confirm_password','email','verification_files','profile_photo'}),'online':False,'approval':'PENDING' if kind=='technician' else 'NOT_REQUIRED'});s.add(u);await s.flush();await notify(s,u.id,'Welcome to FixNora. Complete your profile and explore your portal.')
  if kind=='technician':
   for a in await admins(s):await notify(s,a.id,f'Technician approval requested: {b.name}')
  result=await issue(s,u);await s.commit();return result
@app.post('/auth/register',status_code=201)
async def register(b:Registration):return await register_as(b,'customer')
@app.post('/auth/register-technician',status_code=201)
async def register_tech(b:Registration):return await register_as(b,'technician')
class Login(Strict):
 email:str
 password:str
 portal:Literal['customer','technician','admin']
rate={}
@app.post('/auth/login')
async def login(b:Login,req:Request):
 key=(req.client.host,b.email.lower());recent=[t for t in rate.get(key,[]) if t>time.time()-60]
 if len(recent)>=15:fail('Too many attempts. Wait one minute.',429)
 rate[key]=recent+[time.time()]
 async with Session() as s:
  u=await s.scalar(select(User).where(User.email==b.email.lower().strip()))
  try:
   if not u or not u.active or u.role!=b.portal:raise ValueError()
   ph.verify(u.password,b.password)
  except Exception:fail('Invalid credentials, portal, or inactive account',401)
  result=await issue(s,u);await audit(s,u,'login');await s.commit();rate.pop(key,None);return result
class Refresh(Strict):token:str
@app.post('/auth/refresh')
async def refresh(b:Refresh):
 async with Session() as s:
  t=await s.get(Token,digest(b.token))
  if not t or t.revoked or t.expires<time.time():fail('Session expired',401)
  u=await get(s,User,t.owner)
  if not u.active:fail('Account inactive',403)
  t.revoked=True;result=await issue(s,u);await s.commit();return result
@app.post('/auth/logout')
async def logout(b:Refresh,u=Depends(current)):
 async with Session() as s:
  t=await s.get(Token,digest(b.token))
  if t and t.owner==u.id:t.revoked=True
  await s.commit();return {'ok':True}
class Forgot(Strict):email:str
@app.post('/auth/forgot')
async def forgot(b:Forgot):
 async with Session() as s:
  u=await s.scalar(select(User).where(User.email==b.email.lower()))
  result={'message':'If the account exists, a demo reset request has been recorded. Ask the demo administrator for the code.'}
  if u and u.role!='admin':
   code=secrets.token_urlsafe(24);s.add(Config(id='reset-'+digest(code),data={'owner':u.id,'expires':time.time()+900}))
   # Code only visible to an authenticated admin, never returned to anonymous callers.
   for a in await admins(s):await notify(s,a.id,f'Demo password reset for {u.email}. Code (15 minutes): {code}')
   await s.commit()
  return result
class Reset(Strict):
 token:str
 password:str=Field(min_length=10,max_length=128)
 confirm_password:str
@app.post('/auth/reset')
async def reset(b:Reset):
 if b.password!=b.confirm_password:fail('Passwords do not match')
 async with Session() as s:
  r=await s.get(Config,'reset-'+digest(b.token))
  if not r or r.data['expires']<time.time():fail('Invalid or expired reset code')
  u=await get(s,User,r.data['owner']);u.password=ph.hash(b.password)
  for t in (await s.scalars(select(Token).where(Token.owner==u.id))).all():t.revoked=True
  await s.delete(r);await notify(s,u.id,'Your password was reset.');await audit(s,u,'password_reset');await s.commit();return {'ok':True}
@app.get('/health')
async def health():
 async with Session() as s:await s.execute(text('SELECT 1'))
 return {'status':'ok','demo':DEMO,'version':'2.0.0'}
@app.get('/catalog')
async def catalog():
 async with Session() as s:return [{**obj(c),'services':[obj(v) for v in await allrows(s,Service) if v.category_id==c.id and v.active]} for c in await allrows(s,Category) if c.active]
@app.get('/dashboard')
async def dashboard(u=Depends(current)):
 async with Session() as s:
  bs=await allrows(s,Booking);bs=[b for b in bs if u.role=='admin' or (b.customer if u.role=='customer' else b.technician)==u.id]
  ns=list((await s.scalars(select(Notification).where(Notification.owner==u.id).order_by(Notification.created.desc()).limit(100))).all())
  reviews=await allrows(s,Review);visible=[r for r in reviews if r.visible or u.role=='admin']
  payments=[p for p in await allrows(s,Payment) if p.booking_id in {b.id for b in bs}]
  users=await allrows(s,User) if u.role=='admin' else []
  tickets=[t for t in await allrows(s,Ticket) if u.role=='admin' or t.owner==u.id]
  result={'user':profile(u),'bookings':[obj(b) for b in bs],'notifications':[obj(n) for n in ns],'unread':await s.scalar(select(func.count()).select_from(Notification).where(Notification.owner==u.id,Notification.read==False)),'addresses':[obj(a) for a in (await s.scalars(select(Address).where(Address.owner==u.id))).all()],'reviews':[obj(r) for r in visible if u.role=='admin' or r.booking_id in {b.id for b in bs}],'tickets':[obj(t) for t in tickets],'payments':[obj(p) for p in payments],'documents':[obj(d) for d in await allrows(s,Document) if d.booking_id in {b.id for b in bs}],'technicians':[profile(x) for x in users if x.role=='technician'],'users':[profile(x) for x in users],'ledger':[{'booking':p.booking_id,'debit':p.amount,**p.data,'state':p.state,'id':p.id} for p in payments if p.state in ['SUCCESS','REFUNDED']],'audit':[obj(a) for a in (await s.scalars(select(Audit).order_by(Audit.created.desc()).limit(100))).all()] if u.role=='admin' else [],'config':(await s.get(Config,'app')).data,'areas':AREAS}
  result['metrics']={'customers':sum(x.role=='customer' for x in users),'technicians':sum(x.role=='technician' for x in users),'pending_approvals':sum(x.role=='technician' and not x.verified and x.data.get('approval')!='REJECTED' for x in users),'bookings':len(bs),'active':sum(b.status not in ['CLOSED','PAID','CANCELLED','REFUNDED'] for b in bs),'completed':sum(b.status in ['COMPLETED','PAID','CLOSED'] for b in bs),'cancelled':sum(b.status=='CANCELLED' for b in bs),'revenue':sum(p.amount for p in payments if p.state=='SUCCESS'),'support':sum(t.state!='RESOLVED' for t in tickets)}
  return result
class Profile(Strict):
 name:str=Field(min_length=2,max_length=100)
 mobile:str=Field(pattern=r'^[6-9]\d{9}$')
 address:str=''
 experience:int=Field(default=0,ge=0,le=60)
 skills:list[str]=[]
 areas:list[str]=[]
 specialization:str=''
 working_hours:str='09:00 - 18:00'
@app.patch('/profile')
async def profile_update(b:Profile,u=Depends(current)):
 async with Session() as s:
  r=await get(s,User,u.id);r.data={**r.data,**b.model_dump()};await audit(s,u,'profile_update');await s.commit();return profile(r)
class AddressBody(Strict):
 label:str=Field(min_length=2,max_length=50)
 address:str=Field(min_length=5,max_length=500)
 area:str=Field(min_length=2,max_length=100)
 pincode:str=Field(pattern=r'^\d{6}$')
@app.post('/addresses',status_code=201)
async def add_address(b:AddressBody,u=Depends(current)):
 role(u,'customer')
 async with Session() as s:
  r=Address(owner=u.id,data=b.model_dump());s.add(r);await s.commit();return obj(r)
@app.patch('/addresses/{id}')
async def edit_address(id:str,b:AddressBody,u=Depends(current)):
 async with Session() as s:
  r=await get(s,Address,id)
  if r.owner!=u.id:fail('Access denied',403)
  r.data=b.model_dump();await s.commit();return obj(r)
@app.delete('/addresses/{id}')
async def delete_address(id:str,u=Depends(current)):
 async with Session() as s:
  r=await get(s,Address,id)
  if r.owner!=u.id:fail('Access denied',403)
  await s.delete(r);await s.commit();return {'ok':True}
def valid_date(value):
 try:d=datetime.fromisoformat(value)
 except ValueError:fail('Invalid schedule')
 if d.date()<datetime.now().date():fail('Choose today or a future date')
 if d.date()>datetime.now().date()+timedelta(days=90):fail('Choose a date within 90 days')
class BookingBody(Strict):
 service_id:str
 issue:str=Field(min_length=5,max_length=1000)
 description:str=Field(default='',max_length=3000)
 brand:str=Field(min_length=1,max_length=100)
 model:str=Field(default='',max_length=100)
 service_type:Literal['Home visit','Pickup & return','Workshop']='Home visit'
 address:str=Field(min_length=5,max_length=500)
 area:str
 scheduled:str
 photos:list[str]=[]
 request_key:str=Field(min_length=8,max_length=100)
async def check_files(s,ids,u,purpose=None):
 if len(ids)>6:fail('Maximum six files')
 for id in ids:
  f=await get(s,Upload,id)
  if f.owner!=u.id or (purpose and f.purpose!=purpose):fail('File access denied',403)
@app.post('/bookings',status_code=201)
async def booking_create(b:BookingBody,u=Depends(current)):
 role(u,'customer');valid_date(b.scheduled)
 async with Session() as s:
  existing=await s.scalar(select(Booking).where(Booking.request_key==u.id+':'+b.request_key))
  if existing:return obj(existing)
  sv=await get(s,Service,b.service_id);cat=await get(s,Category,sv.category_id)
  if not sv.active or not cat.active:fail('Service unavailable')
  await check_files(s,b.photos,u,'device')
  r=Booking(customer=u.id,service_id=sv.id,status='REQUESTED',reference='FN-'+uid()[:10].upper(),request_key=u.id+':'+b.request_key,data={**b.model_dump(exclude={'request_key','service_id'}),'appliance':cat.name,'service_name':sv.name,'customer_name':u.data['name'],'estimated':sv.price,'warranty_days':sv.data.get('warranty_days',30),'quote':None,'history':['REQUESTED','CONFIRMED'],'timeline':[{'status':'REQUESTED','time':now()},{'status':'CONFIRMED','time':now()}]});s.add(r);await s.flush()
  for id in b.photos:(await get(s,Upload,id)).booking_id=r.id
  await doc(s,r,'booking_confirmation');await announce(s,r,f'Booking {r.reference} confirmed');await audit(s,u,'booking_created',r.id);await s.commit();return obj(r)
class Part(Strict):
 name:str=Field(min_length=1,max_length=200)
 amount:int=Field(ge=0,le=10000000,strict=True)
class Action(Strict):
 action:str
 technician:str|None=None
 labour:int=Field(default=0,ge=0,le=10000000,strict=True)
 parts:list[Part]=Field(default=[],max_length=30)
 notes:str=Field(default='',max_length=3000)
 photos:list[str]=[]
 scheduled:str|None=None
 method:Literal['UPI','NetBanking','Card','Cash']='UPI'
 outcome:Literal['success','failure','cancel']='success'
 request_key:str=Field(default_factory=uid,max_length=100)
@app.post('/bookings/{id}/action')
async def booking_action(id:str,b:Action,u=Depends(current)):
 async with Session() as s:
  r=await access(s,id,u);d=dict(r.data);status=r.status;a=b.action
  if u.role=='technician' and not u.verified:fail('Admin approval required',403)
  if a in ['assign','reassign']:
   role(u,'admin')
   if status not in ['REQUESTED','ASSIGNED','ACCEPTED']:fail('Cannot assign after travel begins')
   t=await get(s,User,b.technician)
   if t.role!='technician' or not t.active or not t.verified or not t.data.get('online') or d['appliance'] not in t.data.get('skills',[]) or d['area'] not in t.data.get('areas',[]):fail('Choose an approved, available technician with matching skill and area')
   if r.technician and r.technician!=t.id:await notify(s,r.technician,f'{r.reference} has been reassigned',r.id)
   r.technician=t.id;d['technician_name']=t.data['name'];status='ASSIGNED'
  elif a=='decline':
   role(u,'technician')
   if status!='ASSIGNED':fail('Cannot decline at this stage')
   r.technician=None;d.pop('technician_name',None);status='REQUESTED'
  elif a in ['accept','trip','arrive','diagnose','start','complete']:
   role(u,'technician')
   expected,target={'accept':('ASSIGNED','ACCEPTED'),'trip':('ACCEPTED','IN_TRANSIT'),'arrive':('IN_TRANSIT','ARRIVED'),'diagnose':('ARRIVED','DIAGNOSING'),'start':('QUOTE_APPROVED','WORK_IN_PROGRESS'),'complete':('WORK_IN_PROGRESS','COMPLETED')}[a]
   if status!=expected:fail('Invalid workflow transition')
   if a=='complete':
    if len(b.notes)<5 or len(b.photos)<2:fail('Completion notes and two photos required')
    await check_files(s,b.photos,u,'completion');d['completion']={'notes':b.notes,'photos':b.photos,'time':now()};await doc(s,r,'completion_report');await doc(s,r,'warranty')
   status=target
  elif a=='inspection':
   role(u,'technician')
   if status not in ['DIAGNOSING','QUOTE_REJECTED']:fail('Inspection not available now')
   if len(b.notes)<5 or not b.photos:fail('Inspection findings and at least one photo required')
   await check_files(s,b.photos,u,'inspection');d['inspection']={'notes':b.notes,'photos':b.photos}
  elif a=='quote':
   role(u,'technician')
   if status not in ['DIAGNOSING','QUOTE_REJECTED'] or not d.get('inspection'):fail('Save inspection findings before quoting')
   total=b.labour+sum(p.amount for p in b.parts)
   if total<=0:fail('Quote must be greater than zero')
   d['quote']={'labour':b.labour,'parts':[p.model_dump() for p in b.parts],'total':total};s.add(Estimate(booking_id=id,total=total,data=d['quote']));status='QUOTED';await doc(s,r,'repair_estimate')
  elif a in ['approve','reject']:
   role(u,'customer')
   if status!='QUOTED':fail('No pending estimate')
   status='QUOTE_APPROVED' if a=='approve' else 'QUOTE_REJECTED'
  elif a=='cancel':
   role(u,'customer','admin')
   if status not in ['REQUESTED','ASSIGNED','ACCEPTED','QUOTE_REJECTED']:fail('Cancellation unavailable after travel or repair begins; open a support request')
   status='CANCELLED';d['cancellation_reason']=b.notes
  elif a=='reschedule':
   role(u,'customer','admin')
   if status not in ['REQUESTED','ASSIGNED','ACCEPTED']:fail('Cannot reschedule after travel begins')
   if not b.scheduled:fail('New schedule required')
   valid_date(b.scheduled);d['scheduled']=b.scheduled
  elif a=='pay':
   role(u,'customer')
   existing=await s.scalar(select(Payment).where(Payment.request_key==u.id+':'+b.request_key))
   if existing:
    if existing.booking_id!=id:fail('Payment reference belongs to another booking',409)
    return obj(r)
   if status!='COMPLETED':fail('Only completed unpaid repairs can be paid')
   total=d['quote']['total'];sv=await get(s,Service,r.service_id);cat=await get(s,Category,sv.category_id);fee=total*cat.data.get('commission',10)//100
   state={'success':'SUCCESS','failure':'FAILED','cancel':'CANCELLED'}[b.outcome]
   p=Payment(booking_id=id,amount=total,state=state,success_key=id if state=='SUCCESS' else None,request_key=u.id+':'+b.request_key,data={'method':b.method,'demo':True,'platform_credit':fee,'technician_credit':total-fee});s.add(p);await s.flush()
   if state=='SUCCESS':status='PAID';d['commission']=fee;d['payment_method']=b.method;d['transaction']=p.id;await doc(s,r,'payment_receipt');await doc(s,r,'final_invoice')
   else:d['last_payment']=state
  elif a=='close':
   role(u,'customer','admin')
   if status!='PAID':fail('Payment required before closing')
   status='CLOSED'
  elif a=='refund':
   role(u,'admin')
   if status not in ['PAID','CLOSED']:fail('Only paid bookings can be refunded')
   p=await s.scalar(select(Payment).where(Payment.booking_id==id,Payment.state=='SUCCESS'))
   if not p:fail('No successful payment to refund')
   p.state='REFUNDED';p.data={**p.data,'refund_reference':'REF-'+uid(),'refund_reason':b.notes,'refunded_at':now()};status='REFUNDED'
  else:fail('Unknown action')
  for f in b.photos:
   upload=await get(s,Upload,f)
   if upload.owner!=u.id:fail('Access denied',403)
   upload.booking_id=id
  d['history']=[*d.get('history',[]),status];d['timeline']=[*d.get('timeline',[]),{'status':status,'action':a,'time':now()}];r.status=status;r.data=d
  await announce(s,r,f'{r.reference}: {a.replace("_"," ")} - {status.replace("_"," ")}');await audit(s,u,a,id,status);await s.commit();return obj(r)
@app.get('/bookings')
async def list_bookings(q:str='',status:str='',page:int=1,limit:int=20,u=Depends(current)):
 if page<1 or not 1<=limit<=100:fail('Invalid page size')
 async with Session() as s:
  query=select(Booking)
  if u.role!='admin':query=query.where((Booking.customer if u.role=='customer' else Booking.technician)==u.id)
  if status:query=query.where(Booking.status==status)
  records=[obj(b) for b in (await s.scalars(query.order_by(Booking.created.desc()))).all()];records=[b for b in records if q.lower() in json.dumps(b).lower()]
  return {'items':records[(page-1)*limit:page*limit],'total':len(records),'page':page}
@app.get('/bookings/{id}')
async def details(id:str,u=Depends(current)):
 async with Session() as s:
  b=await access(s,id,u);return {**obj(b),'messages':[obj(m) for m in (await s.scalars(select(Message).where(Message.booking_id==id).order_by(Message.created))).all()]}
class TextBody(Strict):text:str=Field(min_length=1,max_length=2000)
@app.post('/bookings/{id}/messages',status_code=201)
async def message(id:str,b:TextBody,u=Depends(current)):
 async with Session() as s:
  bk=await access(s,id,u)
  if not bk.technician:fail('Messaging opens after assignment')
  r=Message(booking_id=id,owner=u.id,data={'text':b.text,'name':u.data['name'],'role':u.role});s.add(r)
  for recipient in {bk.customer,bk.technician}-{u.id,None}:await notify(s,recipient,f'New message on {bk.reference}',id)
  await s.commit();return obj(r)
@app.patch('/notifications/{id}')
async def read_notification(id:str,u=Depends(current)):
 async with Session() as s:
  if id=='all':ns=(await s.scalars(select(Notification).where(Notification.owner==u.id))).all()
  else:
   n=await get(s,Notification,id)
   if n.owner!=u.id:fail('Access denied',403)
   ns=[n]
  for n in ns:n.read=True
  await s.commit();return {'ok':True}
class ReviewBody(Strict):
 rating:int=Field(ge=1,le=5)
 text:str=Field(min_length=3,max_length=2000)
@app.post('/bookings/{id}/review',status_code=201)
async def review(id:str,b:ReviewBody,u=Depends(current)):
 role(u,'customer')
 async with Session() as s:
  bk=await access(s,id,u)
  if bk.status not in ['PAID','CLOSED']:fail('Pay before reviewing')
  r=Review(owner=u.id,booking_id=id,rating=b.rating,data={'text':b.text,'customer_name':u.data['name'],'technician':bk.technician});s.add(r);await notify(s,bk.technician,f'New {b.rating}-star review on {bk.reference}',id);await s.commit();return obj(r)
class TicketBody(Strict):
 subject:str=Field(min_length=3,max_length=150)
 text:str=Field(min_length=5,max_length=3000)
 booking_id:str|None=None
@app.post('/tickets',status_code=201)
async def ticket(b:TicketBody,u=Depends(current)):
 async with Session() as s:
  if b.booking_id:await access(s,b.booking_id,u)
  r=Ticket(owner=u.id,booking_id=b.booking_id,data={'subject':b.subject,'text':b.text,'name':u.data['name'],'replies':[]});s.add(r)
  for a in await admins(s):await notify(s,a.id,f'New support request: {b.subject}',b.booking_id)
  await s.commit();return obj(r)
class TicketReply(Strict):
 text:str=Field(min_length=2,max_length=3000)
 state:Literal['OPEN','IN_PROGRESS','RESOLVED']='IN_PROGRESS'
@app.patch('/tickets/{id}')
async def ticket_reply(id:str,b:TicketReply,u=Depends(current)):
 role(u,'admin')
 async with Session() as s:
  t=await get(s,Ticket,id);t.state=b.state;t.data={**t.data,'replies':[*t.data['replies'],{'text':b.text,'time':now()}]};await notify(s,t.owner,f'Support update: {t.data["subject"]}',t.booking_id);await audit(s,u,'support_reply',t.booking_id);await s.commit();return obj(t)
@app.post('/uploads',status_code=201)
async def upload(file:UploadFile=File(...),purpose:str=Form(...),booking_id:str|None=Form(None),u=Depends(current)):
 if purpose not in ['device','inspection','completion','verification','profile','service']:fail('Invalid upload purpose')
 if purpose in ['inspection','completion','verification'] and u.role!='technician':fail('Technician only',403)
 if purpose=='service':role(u,'admin')
 raw=await file.read(5_000_001)
 if len(raw)>5_000_000:fail('Maximum file size is 5 MB',413)
 mime=file.content_type
 if mime in ['image/png','image/jpeg','image/webp']:
  try:
   with Image.open(io.BytesIO(raw)) as im:
    if im.width*im.height>20_000_000:fail('Image dimensions too large')
    im.verify()
  except Exception:fail('Invalid image')
 elif mime=='application/pdf' and purpose=='verification':
  try:
   from pypdf import PdfReader
   if not PdfReader(io.BytesIO(raw)).pages:fail('Empty PDF')
  except Exception:fail('Invalid PDF')
 else:fail('Use PNG, JPEG or WebP; verification also allows PDF')
 async with Session() as s:
  if booking_id:await access(s,booking_id,u)
  r=Upload(owner=u.id,booking_id=booking_id,purpose=purpose,data={'name':Path(file.filename or 'upload').name[:150],'mime':mime,'size':len(raw)});s.add(r);await s.flush();(FILES/r.id).write_bytes(raw)
  if purpose in ['profile','verification']:
   owner=await get(s,User,u.id)
   owner.data={**owner.data,**({'profile_photo':r.id} if purpose=='profile' else {'verification_files':[*owner.data.get('verification_files',[]),r.id]})}
  await audit(s,u,'upload_'+purpose,booking_id);await s.commit();return obj(r)
@app.get('/uploads/{id}')
async def download_upload(id:str,u=Depends(current)):
 async with Session() as s:
  f=await get(s,Upload,id)
  if u.role!='admin' and f.owner!=u.id:
   if f.purpose not in ['device','inspection','completion'] or not f.booking_id:fail('Access denied',403)
   await access(s,f.booking_id,u)
  path=FILES/f.id
  if not path.exists():fail('File missing',404)
  return FileResponse(path,media_type=f.data['mime'],filename=f.data['name'])
@app.get('/bookings/{id}/documents/{kind}')
async def pdf(id:str,kind:str,u=Depends(current)):
 async with Session() as s:
  b=await access(s,id,u);d=await s.scalar(select(Document).where(Document.booking_id==id,Document.kind==kind))
  if not d:fail('Document unavailable at this stage',404)
  raw=render_document(kind,d.data['number'],{**obj(b),'issued':d.created},await get(s,User,b.customer),await s.get(User,b.technician) if b.technician else None)
  return Response(raw,media_type='application/pdf',headers={'Content-Disposition':f'attachment; filename="{d.data["number"]}.pdf"'})
class AccountUpdate(Strict):
 active:bool|None=None
 verified:bool|None=None
 online:bool|None=None
 approval:Literal['APPROVED','REJECTED','PENDING']|None=None
 reason:str=''
@app.patch('/technicians/{id}')
@app.patch('/users/{id}')
async def update_user(id:str,b:AccountUpdate,u=Depends(current)):
 async with Session() as s:
  target=await get(s,User,id)
  if u.role!='admin':
   if u.role!='technician' or id!=u.id or any(x is not None for x in [b.active,b.verified,b.approval]):fail('Access denied',403)
   if b.online and not u.verified:fail('Approval required before going online',403)
  if target.role=='admin':fail('Admin accounts cannot be changed here',403)
  if b.active is not None:target.active=b.active
  if b.verified is not None:target.verified=b.verified
  if b.approval:
   if target.role!='technician':fail('Not a technician')
   if b.approval=='APPROVED' and not target.data.get('verification_files') and not target.id.startswith('demo-'):fail('Review an uploaded verification document before approval')
   target.verified=b.approval=='APPROVED'
  target.data={**target.data,**({'online':b.online} if b.online is not None else {}),**({'approval':b.approval,'approval_reason':b.reason} if b.approval else {})}
  if not target.active or (target.role=='technician' and not target.verified):target.data={**target.data,'online':False}
  await notify(s,id,f'Account updated. Approval: {target.data.get("approval","unchanged")}. {b.reason}');await audit(s,u,'account_update',details=id);await s.commit();return profile(target)
@app.get('/users/{id}')
async def user_detail(id:str,u=Depends(current)):
 role(u,'admin')
 async with Session() as s:
  r=await get(s,User,id);return {**profile(r),'verification_files':[obj(f) for f in (await s.scalars(select(Upload).where(Upload.owner==id,Upload.purpose=='verification'))).all()]}
class CategoryBody(Strict):
 name:str=Field(min_length=2,max_length=100)
 fee:int=Field(ge=0,le=10000000)
 commission:int=Field(ge=0,le=100)
 active:bool=True
@app.get('/admin/catalog')
async def admin_catalog(u=Depends(current)):
 role(u,'admin')
 async with Session() as s:return {'categories':[obj(c) for c in await allrows(s,Category)],'services':[obj(v) for v in await allrows(s,Service)]}
@app.post('/catalog',status_code=201)
async def create_category(b:CategoryBody,u=Depends(current)):
 role(u,'admin')
 async with Session() as s:
  r=Category(name=b.name,active=b.active,data={'fee':b.fee,'commission':b.commission});s.add(r);await audit(s,u,'category_create');await s.commit();return obj(r)
@app.patch('/catalog/{id}')
async def edit_category(id:str,b:CategoryBody,u=Depends(current)):
 role(u,'admin')
 async with Session() as s:
  r=await get(s,Category,id);r.name=b.name;r.active=b.active;r.data={'fee':b.fee,'commission':b.commission};await audit(s,u,'category_edit',details=id);await s.commit();return obj(r)
@app.delete('/catalog/{id}')
async def delete_category(id:str,u=Depends(current)):
 role(u,'admin')
 async with Session() as s:
  r=await get(s,Category,id);r.active=False
  for v in (await s.scalars(select(Service).where(Service.category_id==id))).all():v.active=False
  await audit(s,u,'category_archive',details=id);await s.commit();return {'ok':True}
class ServiceBody(Strict):
 category_id:str
 name:str=Field(min_length=2,max_length=150)
 description:str=Field(min_length=5,max_length=1000)
 price:int=Field(ge=0,le=10000000)
 warranty_days:int=Field(ge=0,le=365)
 active:bool=True
 image:str|None=None
async def service_save(s,r,b,u):
 await get(s,Category,b.category_id)
 if b.image:await check_files(s,[b.image],u,'service')
 r.category_id=b.category_id;r.name=b.name;r.price=b.price;r.active=b.active;r.data={'description':b.description,'warranty_days':b.warranty_days,'image':b.image};s.add(r);await audit(s,u,'service_save');await s.commit();return obj(r)
@app.post('/services',status_code=201)
async def create_service(b:ServiceBody,u=Depends(current)):
 role(u,'admin')
 async with Session() as s:return await service_save(s,Service(),b,u)
@app.patch('/services/{id}')
async def edit_service(id:str,b:ServiceBody,u=Depends(current)):
 role(u,'admin')
 async with Session() as s:return await service_save(s,await get(s,Service,id),b,u)
@app.delete('/services/{id}')
async def delete_service(id:str,u=Depends(current)):
 role(u,'admin')
 async with Session() as s:
  r=await get(s,Service,id);r.active=False;await audit(s,u,'service_archive',details=id);await s.commit();return {'ok':True}
class Moderate(Strict):visible:bool
@app.patch('/reviews/{id}')
async def moderate(id:str,b:Moderate,u=Depends(current)):
 role(u,'admin')
 async with Session() as s:
  r=await get(s,Review,id);r.visible=b.visible;await audit(s,u,'review_moderation',r.booking_id);await s.commit();return obj(r)
class Broadcast(Strict):
 text:str=Field(min_length=3,max_length=1000)
 role:Literal['all','customer','technician']='all'
@app.post('/notifications/broadcast')
async def broadcast(b:Broadcast,u=Depends(current)):
 role(u,'admin')
 async with Session() as s:
  users=[x for x in await allrows(s,User) if x.active and (b.role=='all' or x.role==b.role)]
  for x in users:await notify(s,x.id,b.text)
  await audit(s,u,'notification_broadcast');await s.commit();return {'recipients':len(users)}
class Settings(Strict):
 support_hours:str=Field(min_length=3,max_length=100)
 warranty_days:int=Field(ge=0,le=365)
 booking_notice:str=Field(min_length=5,max_length=500)
@app.patch('/config')
async def config(b:Settings,u=Depends(current)):
 role(u,'admin')
 async with Session() as s:
  r=await get(s,Config,'app');r.data=b.model_dump();await audit(s,u,'configuration_update');await s.commit();return r.data
# Invitation-only activation retained alongside the new approval-based public technician registration.
class Invite(Strict):
 name:str
 email:str
 skills:list[str]
 areas:list[str]
@app.post('/technicians/invite')
async def invite(b:Invite,u=Depends(current)):
 role(u,'admin');raw=secrets.token_urlsafe(32)
 async with Session() as s:
  s.add(Config(id='invite-'+digest(raw),data={**b.model_dump(),'expires':time.time()+72*3600}));await audit(s,u,'technician_invite');await s.commit();return {'token':raw,'expires_hours':72}
class Activation(Strict):
 token:str
 password:str=Field(min_length=10,max_length=128)
 payout:str=Field(min_length=3,max_length=100)
@app.post('/auth/activate')
async def activate(b:Activation):
 async with Session() as s:
  inv=await s.get(Config,'invite-'+digest(b.token))
  if not inv or inv.data['expires']<time.time():fail('Invitation invalid or expired')
  u=User(email=inv.data['email'].lower(),password=ph.hash(b.password),role='technician',data={**inv.data,'payout':b.payout,'mobile':'','online':False,'approval':'PENDING'});s.add(u);await s.flush();await s.delete(inv);result=await issue(s,u);await s.commit();return result
