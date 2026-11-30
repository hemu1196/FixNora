import asyncio,getpass,sys
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from app.db import Base,engine,Session,User
from app.security import ph
async def main():
 email=input('Admin email: ').strip().lower();password=getpass.getpass('Password (12+ characters): ')
 if len(password)<12:raise SystemExit('Password too short')
 async with engine.begin() as c:await c.run_sync(Base.metadata.create_all)
 async with Session() as s:
  s.add(User(email=email,password=ph.hash(password),role='admin',verified=True,data={'name':'Super Admin','mobile':'9876543210'}));await s.commit()
 print('Admin created')
asyncio.run(main())
