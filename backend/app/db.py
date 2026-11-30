import os, secrets
from pathlib import Path
from datetime import datetime, timezone
from sqlalchemy import Column, String, Integer, Boolean, JSON, ForeignKey, UniqueConstraint, CheckConstraint, event
from sqlalchemy.ext.asyncio import create_async_engine, async_sessionmaker
from sqlalchemy.orm import DeclarativeBase

def now(): return datetime.now(timezone.utc).isoformat()
def uid(): return secrets.token_hex(12)
URL=os.getenv('DATABASE_URL','sqlite+aiosqlite:///./fixnora.db')
engine=create_async_engine(URL,connect_args={'timeout':30} if URL.startswith('sqlite') else {})
if URL.startswith('sqlite'):
 @event.listens_for(engine.sync_engine,'connect')
 def pragmas(c,_):
  cur=c.cursor();cur.execute('PRAGMA foreign_keys=ON');cur.execute('PRAGMA journal_mode=WAL');cur.close()
Session=async_sessionmaker(engine,expire_on_commit=False)
class Base(DeclarativeBase):pass
class Common:
 id=Column(String,primary_key=True,default=uid)
 created=Column(String,default=now,nullable=False)
 data=Column(JSON,default=dict,nullable=False)
class User(Common,Base):
 __tablename__='users'
 email=Column(String,unique=True,nullable=False,index=True)
 password=Column(String,nullable=False)
 role=Column(String,nullable=False,index=True)
 active=Column(Boolean,default=True,nullable=False)
 verified=Column(Boolean,default=False,nullable=False)
 __table_args__=(CheckConstraint("role in ('customer','technician','admin')"),)
class Category(Common,Base):
 __tablename__='categories'
 name=Column(String,unique=True,nullable=False)
 active=Column(Boolean,default=True,nullable=False)
class Service(Common,Base):
 __tablename__='services'
 category_id=Column(String,ForeignKey('categories.id'),nullable=False,index=True)
 name=Column(String,nullable=False)
 price=Column(Integer,nullable=False)
 active=Column(Boolean,default=True,nullable=False)
 __table_args__=(CheckConstraint('price >= 0'),)
class Address(Common,Base):
 __tablename__='addresses'
 owner=Column(String,ForeignKey('users.id'),nullable=False,index=True)
class Booking(Common,Base):
 __tablename__='bookings'
 customer=Column(String,ForeignKey('users.id'),nullable=False,index=True)
 technician=Column(String,ForeignKey('users.id'),index=True)
 service_id=Column(String,ForeignKey('services.id'),nullable=False)
 status=Column(String,nullable=False,index=True)
 reference=Column(String,unique=True,nullable=False)
 request_key=Column(String,unique=True,nullable=False)
 version=Column(Integer,nullable=False,default=1)
 __mapper_args__={'version_id_col':version}
class Token(Common,Base):
 __tablename__='sessions'
 owner=Column(String,ForeignKey('users.id'),nullable=False,index=True)
 expires=Column(Integer,nullable=False)
 revoked=Column(Boolean,default=False,nullable=False)
class Upload(Common,Base):
 __tablename__='uploads'
 owner=Column(String,ForeignKey('users.id'),nullable=False,index=True)
 booking_id=Column(String,ForeignKey('bookings.id'),index=True)
 purpose=Column(String,nullable=False)
class Estimate(Common,Base):
 __tablename__='estimates'
 booking_id=Column(String,ForeignKey('bookings.id'),nullable=False,index=True)
 total=Column(Integer,nullable=False)
 __table_args__=(CheckConstraint('total > 0'),)
class Payment(Common,Base):
 __tablename__='payments'
 booking_id=Column(String,ForeignKey('bookings.id'),nullable=False,index=True)
 request_key=Column(String,unique=True,nullable=False)
 success_key=Column(String,unique=True)
 amount=Column(Integer,nullable=False)
 state=Column(String,nullable=False,index=True)
 __table_args__=(CheckConstraint('amount > 0'),)
class Document(Common,Base):
 __tablename__='documents'
 booking_id=Column(String,ForeignKey('bookings.id'),nullable=False,index=True)
 kind=Column(String,nullable=False)
 __table_args__=(UniqueConstraint('booking_id','kind'),)
class Notification(Common,Base):
 __tablename__='notifications'
 owner=Column(String,ForeignKey('users.id'),nullable=False,index=True)
 booking_id=Column(String,ForeignKey('bookings.id'),index=True)
 read=Column(Boolean,default=False,nullable=False)
class Message(Common,Base):
 __tablename__='messages'
 booking_id=Column(String,ForeignKey('bookings.id'),nullable=False,index=True)
 owner=Column(String,ForeignKey('users.id'),nullable=False)
class Review(Common,Base):
 __tablename__='reviews'
 booking_id=Column(String,ForeignKey('bookings.id'),unique=True,nullable=False)
 owner=Column(String,ForeignKey('users.id'),nullable=False)
 rating=Column(Integer,nullable=False)
 visible=Column(Boolean,default=True,nullable=False)
 __table_args__=(CheckConstraint('rating >= 1 AND rating <= 5'),)
class Ticket(Common,Base):
 __tablename__='tickets'
 owner=Column(String,ForeignKey('users.id'),nullable=False,index=True)
 booking_id=Column(String,ForeignKey('bookings.id'))
 state=Column(String,default='OPEN',nullable=False)
class Audit(Common,Base):
 __tablename__='audits'
 owner=Column(String,ForeignKey('users.id'),nullable=False,index=True)
 booking_id=Column(String,ForeignKey('bookings.id'))
class Config(Common,Base):__tablename__='configuration'
