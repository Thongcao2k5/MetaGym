import asyncio,json,threading
# Run after npm run build. Requires Python playwright with Chrome installed.
from pathlib import Path
from http.server import ThreadingHTTPServer,SimpleHTTPRequestHandler
from functools import partial
from urllib.parse import urlparse
from playwright.async_api import async_playwright
class Quiet(SimpleHTTPRequestHandler):
 def log_message(self,*a):pass
async def main():
 http=ThreadingHTTPServer(('127.0.0.1',0),partial(Quiet,directory=str(Path(__file__).resolve().parents[1]/'dist')))
 threading.Thread(target=http.serve_forever,daemon=True).start()
 blocked_external=[]
 async with async_playwright() as pw:
  b=await pw.chromium.launch(channel='chrome',headless=True)
  p=await b.new_page()
  await p.add_init_script("sessionStorage.setItem('metagym_admin_token','isolated-browser-test')")
  async def api(r):
   url=r.request.url
   if '/admin/payments?' in url:await asyncio.sleep(2)
   data={'data':[],'pagination':{'page':1,'pageSize':10,'totalItems':0,'totalPages':1}}
   if '/users/me' in url:data={'data':{'role':'ADMIN','fullName':'Browser test'}}
   if '/gym-visits/admin/today' in url:data={'data':{'entryCount':0,'memberCount':0,'visits':[]}}
   await r.fulfill(status=200,content_type='application/json',body=json.dumps(data))
  async def block_external(r):
   host=(urlparse(r.request.url).hostname or '').lower()
   if host not in ('127.0.0.1','localhost','::1',''):
    blocked_external.append(r.request.url)
    await r.abort()
    return
   await r.continue_()
  await p.route('**/*',block_external)
  await p.route('**/api/v1/**',api)
  await p.goto(f'http://127.0.0.1:{http.server_port}/#/admin/members')
  await p.get_by_role('heading',name='Quản lý Hội viên',exact=True).wait_for()
  results=[]
  for i in range(3):
   await p.get_by_role('link',name='Thu tại quầy',exact=True).click()
   await p.get_by_role('heading',name='Giao dịch tại quầy & Lịch sử',exact=True).wait_for()
   await p.get_by_role('link',name='Điểm danh Face ID',exact=True).click()
   await p.get_by_role('heading',name='Camera điểm danh trực tiếp',exact=True).wait_for()
   await p.get_by_role('link',name='Hội viên',exact=True).click()
   await p.wait_for_timeout(2400)
   head=await p.locator('h1').inner_text()
   results.append({'iteration':i,'heading':head,'hash':await p.evaluate('location.hash')})
   assert head=='Quản lý Hội viên',results
  await p.reload()
  await p.get_by_role('heading',name='Quản lý Hội viên',exact=True).wait_for()
  print(json.dumps({'results':results,'blockedExternalCount':len(blocked_external)},ensure_ascii=False),flush=True)
  await b.close()
 http.shutdown()
asyncio.run(main())