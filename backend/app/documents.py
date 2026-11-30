from io import BytesIO
from xml.sax.saxutils import escape
from reportlab.platypus import SimpleDocTemplate,Paragraph,Spacer,Table,TableStyle
from reportlab.lib import colors
from reportlab.lib.styles import getSampleStyleSheet
from reportlab.lib.enums import TA_RIGHT
from reportlab.lib.pagesizes import A4

def render_document(kind,number,b,customer,technician):
 out=BytesIO();styles=getSampleStyleSheet();styles['Title'].textColor=colors.HexColor('#0F766E')
 def p(t,style='BodyText'):return Paragraph(escape(str(t)),styles[style])
 story=[p('FIXNORA','Title'),p('Expert care for the things you rely on.'),Spacer(1,18),p(kind.replace('_',' ').title(),'Heading1'),p('DEMONSTRATION DOCUMENT - No real money collected'),Spacer(1,14)]
 for a,v in [('Document',number),('Booking',b['reference']),('Issued',b.get('issued',b['created'])[:10]),('Customer',customer.data.get('name','')),('Email',customer.email),('Service address',b['address']),('Technician',technician.data.get('name','Unassigned') if technician else 'Unassigned'),('Service',b.get('service_name',b['appliance'])),('Device',f"{b.get('brand','')} {b.get('model','')}"),('Issue',b['issue']),('Scheduled',b['scheduled']),('Status',b['status'])]:story.append(p(f'{a}: {v}'));story.append(Spacer(1,6))
 q=b.get('quote')
 if q:
  rows=[[p('Description'),p('Amount (INR)')],[p('Labour'),p(f"{q['labour']/100:.2f}")]]
  rows += [[p(x['name']),p(f"{x['amount']/100:.2f}")] for x in q['parts']]
  rows.append([p('TOTAL'),p(f"{q['total']/100:.2f}")]);t=Table(rows,colWidths=[350,130],repeatRows=1)
  t.setStyle(TableStyle([('BACKGROUND',(0,0),(-1,0),colors.HexColor('#DFF2EC')),('GRID',(0,0),(-1,-1),.4,colors.HexColor('#CBD5E1')),('VALIGN',(0,0),(-1,-1),'TOP'),('TOPPADDING',(0,0),(-1,-1),9),('BOTTOMPADDING',(0,0),(-1,-1),9)]));story.extend([Spacer(1,15),t])
 else:story.append(p(f"Estimated inspection: INR {b.get('estimated',0)/100:.2f}. Final charges require approval."))
 if b.get('completion'):story.extend([Spacer(1,16),p('Completion notes','Heading2'),p(b['completion']['notes'])])
 story.extend([Spacer(1,18),p(f"Service warranty: {b.get('warranty_days',30)} days from completion; covers the same repaired fault. Accidental damage and unrelated faults excluded."),Spacer(1,12),p('Thank you for choosing FixNora. For assistance, open a support request in the app.')])
 def footer(c,doc):
  c.setFont('Helvetica',9);c.setFillColor(colors.HexColor('#64748B'));c.drawString(48,30,'FixNora | Safe demonstration environment');c.drawRightString(547,30,f'Page {doc.page}')
 SimpleDocTemplate(out,pagesize=A4,leftMargin=48,rightMargin=48,topMargin=40,bottomMargin=50).build(story,onFirstPage=footer,onLaterPages=footer)
 return out.getvalue()
