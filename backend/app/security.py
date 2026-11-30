import os,secrets,hashlib,time
from pathlib import Path
from argon2 import PasswordHasher
import jwt
from fastapi import HTTPException,Depends
from fastapi.security import HTTPBearer
from .db import Session,User,Token,uid
DEMO=os.getenv('FIXNORA_DEMO','true').lower()=='true'
keypath=Path(os.getenv('FIXNORA_KEY_FILE','.demo-secret'))
SECRET=os.getenv('JWT_SECRET')
if not SECRET:
 if not DEMO:raise RuntimeError('JWT_SECRET required')
 if not keypath.exists():
  fd=os.open(str(keypath),os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o600)
  with os.fdopen(fd,'w') as f:f.write(secrets.token_hex(48))
 SECRET=keypath.read_text().strip()
ph=PasswordHasher(); bearer=HTTPBearer(auto_error=False)
def fail(msg,code=400):raise HTTPException(code,msg)
def digest(s):return hashlib.sha256(s.encode()).hexdigest()
def role(u,*roles):
 if u.role not in roles:fail('Not permitted for this role',403)
def profile(u):return {'id':u.id,'email':u.email,'role':u.role,'active':u.active,'verified':u.verified,'created':u.created,**{k:v for k,v in u.data.items() if k not in ['verification_files']}}
async def current(cred=Depends(bearer)):
 if not cred:fail('Sign in required',401)
 try:p=jwt.decode(cred.credentials,SECRET,algorithms=['HS256'])
 except Exception:fail('Session expired. Please sign in.',401)
 if p.get('type')!='access':fail('Invalid token',401)
 async with Session() as s:
  t=await s.get(Token,p.get('sid',''));u=await s.get(User,p.get('sub',''))
  if not t or t.revoked or t.expires<time.time() or not u:fail('Session expired',401)
  if not u.active:fail('Your account is inactive',403)
  return u
async def issue(s,u):
 raw=secrets.token_urlsafe(48);t=Token(id=digest(raw),owner=u.id,expires=int(time.time()+7*86400));s.add(t);await s.flush()
 return {'access_token':jwt.encode({'sub':u.id,'sid':t.id,'role':u.role,'type':'access','exp':int(time.time()+3600)},SECRET,algorithm='HS256'),'refresh_token':raw,'user':profile(u)}
