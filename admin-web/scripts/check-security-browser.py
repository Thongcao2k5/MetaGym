import asyncio,json,threading,re
from pathlib import Path
from http.server import ThreadingHTTPServer,SimpleHTTPRequestHandler
from functools import partial
from playwright.async_api import async_playwright
root=Path(__file__).resolve().parents[1]/'dist'
headers={}
for line in (root/'_headers').read_text().splitlines():
 if line.startswith('  '):k,v=line.strip().split(':',1);headers[k]=v.strip()
class H(SimpleHTTPRequestHandler):
 def log_message(self,*a):pass
 def end_headers(self):
  for k,v in headers.items():self.send_header(k,v)
  super().end_headers()
async def main():
 h=ThreadingHTTPServer(('127.0.0.1',0),partial(H,directory=str(root)))
 threading.Thread(target=h.serve_forever,daemon=True).start()
 async with async_playwright() as pw:
  b=await pw.chromium.launch(channel='chrome',headless=True,args=['--use-fake-device-for-media-stream','--use-fake-ui-for-media-stream'])
  p=await b.new_page()
  errors=[]
  p.on('pageerror',lambda e:errors.append(str(e)[:200]))
  p.on('console',lambda m:errors.append(m.text[:230]) if m.type=='error' else None)
  await p.route('https://**/*',lambda r:r.abort())
  await p.goto(f'http://127.0.0.1:{h.server_port}/#/admin/login')
  await p.locator('#login').wait_for()
  assert await p.locator('#login-password').get_attribute('autocomplete')=='current-password'
  initial=[e for e in errors if 'Content Security Policy' in e]
  assert not initial,initial
  # The exact boot script loads, but untrusted inline scripts cannot execute.
  await p.evaluate("""()=>{let s=document.createElement('script');s.textContent='window.csvSecurityCanary=1';document.body.append(s)}""")
  assert await p.evaluate("window.csvSecurityCanary===undefined")
  print('LOGIN_WITH_CSP=PASS INLINE_INJECTION_BLOCKED=PASS',flush=True)
  errors.clear()
  face=next(root.glob('assets/face-presence-*.js')).name
  result=await p.evaluate("""async(name)=>{let m=await import('/assets/'+name);let c=document.createElement('canvas');c.width=320;c.height=240; c.getContext('2d').fillRect(0,0,320,240);return await Object.values(m)[0](c)}""",face)
  assert result==[],result
  assert not [e for e in errors if 'Content Security Policy' in e],errors
  print('FACE_MODEL_WITH_CSP=PASS',flush=True)
  await p.add_init_script("sessionStorage.setItem('metagym_admin_token','local-security-test')")
  async def api(r):
   url=r.request.url
   data={'data':[],'pagination':{'page':1,'pageSize':10,'totalItems':0,'totalPages':1}}
   if '/users/me' in url:data={'data':{'role':'ADMIN','fullName':'Local test'}}
   if '/gym-visits/admin/today' in url:data={'data':{'entryCount':0,'memberCount':0,'visits':[]}}
   await r.fulfill(status=200,content_type='application/json',body=json.dumps(data))
  await p.route('**/api/v1/**',api)
  await p.goto(f'http://127.0.0.1:{h.server_port}/#/admin/members')
  await p.reload()
  await p.get_by_role('link',name='Hội viên',exact=True).wait_for()
  for name,title in [('Thu tại quầy','Giao dịch tại quầy & Lịch sử'),('Điểm danh Face ID','Camera điểm danh trực tiếp'),('Hội viên','Quản lý Hội viên')]:
   await p.get_by_role('link',name=name,exact=True).click()
   await p.get_by_role('heading',name=title,exact=True).wait_for()
  assert not [e for e in errors if 'Content Security Policy' in e],errors
  print('THREE_PAGE_NAVIGATION_WITH_CSP=PASS',flush=True)
  await b.close()
 h.shutdown()
asyncio.run(main())