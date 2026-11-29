"""Headless UI integration test using mocked school API only; never logs in to a school account."""
from pathlib import Path
import base64,json,re,sys
from playwright.sync_api import sync_playwright,expect
root=Path(__file__).resolve().parents[1]
url=sys.argv[1] if len(sys.argv)>1 else 'http://localhost:3105'
s=(root/'app/lib/courses.ts').read_text(encoding='utf-8-sig');a=s.index('[',s.index('=',s.index('export const courses:')))
catalog=json.loads(s[a:].strip().removesuffix(';'));known=next(c for c in catalog if c.get('code'))
diagnosis={'student':{'grade':3,'department':'컴퓨터학부 심화컴퓨팅전공','track':'advanced','admission_year':'2024','gpa':3.5,'name':'should-not-be-stored','stdno':'2024-should-not-be-stored'},'requirements':[{'name':'전공필수','group':'전공','required':24,'earned':12,'satisfied':False,'shortage':12}],'required_courses':[],'certifications':[],'ge_shortage':['인문']}
STORE="campus-finder-knu-documents-v2"
state={'available':True,'finished':False,'login_form':True,'starts':0,'stops':0,'logins':[],'frames':[]}
with sync_playwright() as p:
 try:browser=p.chromium.launch(channel='chrome',headless=True)
 except Exception:browser=p.chromium.launch(headless=True)
 context=browser.new_context(viewport={'width':1280,'height':900})
 headers={'Access-Control-Allow-Origin':'*','Access-Control-Allow-Methods':'GET, POST, OPTIONS','Access-Control-Allow-Headers':'Content-Type, X-Import-Session','Content-Type':'application/json'}
 def mock(route):
  request=route.request
  if request.method=='OPTIONS':route.fulfill(status=204,headers=headers);return
  action=request.url.rsplit('/',1)[-1]
  if action=='status':data={'enabled':True,'installed':True,'available':state['available'],'reason':None if state['available'] else '미사용 테스트 상태','idle_minutes':10}
  elif action=='start':state['starts']+=1;data={'session':'mock-private-session-not-for-storage'}
  elif action=='login':state['logins'].append(request.post_data_json);state['login_form']=False;data={'ok':True}
  elif action=='stop':state['stops']+=1;data={'ok':True,'closed':True}
  elif action=='navigate':data={'ok':True}
  elif action=='frame':state['frames'].append(request.post_data_json);data={'image':None,'frame_id':None,'status':'모의 진행 상태','finished':state['finished'],'login_form':state['login_form'] and not state['finished'],'courses':[{'code':known['code'],'name':known['name'],'credits':3,'category':'전공','grade':'A+','password':'should-not-be-stored'},{'code':'TEST9999','name':'모의 과거 과목','credits':2,'category':'교양'}] if state['finished'] else [],'duplicates':[],'expires_in':600,**(diagnosis if state['finished'] else {})}
  else:route.fulfill(status=404,headers=headers,body='{}');return
  route.fulfill(status=200,headers=headers,body=json.dumps(data))
 context.route('**/import/knu/*',mock)
 page=context.new_page();page.goto(url,wait_until='networkidle')
 page.get_by_text('수집 항목·이용 목적·보관 안내 보기',exact=True).click();expect(page.get_by_text('동의 거부',exact=True)).to_be_visible()
 privacy=page.locator('.school-privacy-details')
 for item in ('학년','소속·전공','평점평균','졸업자가진단','학번','실행 기록','OpenAI','이 탭에만'):expect(privacy).to_contain_text(item)
 page.get_by_text('수집 항목·이용 목적·보관 안내 보기',exact=True).click()
 school=page.get_by_role('button',name='학교 로그인으로 시작',exact=True)
 expect(school).to_be_disabled()
 collection=page.get_by_role('checkbox',name=re.compile('이수 과목, 학적 정보, 졸업자가진단 결과의 수집·이용'));connection=page.get_by_role('checkbox',name=re.compile('학교 화면과 입력 내용의 연결 서버 처리'))
 collection.check();expect(school).to_be_disabled();assert state['starts']==0
 connection.check();expect(school).to_be_enabled();collection.uncheck();expect(school).to_be_disabled();collection.check();school.click()
 expect(page.get_by_role('dialog',name='경북대학교 학교 로그인',exact=True)).to_be_visible()
 expect(page.get_by_role('button',name='학교 로그인 화면 열기',exact=True)).to_have_count(0)
 expect(page.get_by_label('통합정보시스템 아이디')).to_be_visible();assert state['starts']==1
 expect(page.locator('.knu-remote-screen')).to_have_count(0)  # 학교 화면은 보여 주지 않는다
 notice=page.get_by_role('dialog').locator('.school-import-notice');notice.locator('summary').click()
 for item in ('평점평균','졸업자격인정','실행 기록','학번은 졸업자가진단 조회에만'):expect(notice).to_contain_text(item)
 notice.locator('summary').click()
 submit=page.get_by_role('button',name='로그인하고 불러오기',exact=True);expect(submit).to_be_disabled()
 page.get_by_label('통합정보시스템 아이디').fill('dummy-id-test-only');page.get_by_label('비밀번호',exact=True).fill('dummy-pw-test-only')
 with page.expect_response('**/import/knu/login'):submit.click()
 assert state['logins']==[{'user_id':'dummy-id-test-only','password':'dummy-pw-test-only'}]
 expect(page.get_by_text('로그인 중…',exact=True)).to_be_visible()
 assert all(f and f.get('image') is False for f in state['frames'])  # 화면 캡처를 요청하지 않는다
 assert 'dummy-pw-test-only' not in page.evaluate('JSON.stringify(localStorage)+JSON.stringify(sessionStorage)')
 assert 'mock-private-session-not-for-storage' not in page.evaluate('JSON.stringify(localStorage)+JSON.stringify(sessionStorage)')
 (root/'tmp').mkdir(exist_ok=True);page.get_by_role('dialog').screenshot(path=str(root/'tmp/school-import-panel.png'))
 state['finished']=True
 expect(page.get_by_role('heading',name='읽어 온 이수 과목 2개',exact=True)).to_be_visible(timeout=10000)
 page.get_by_role('button',name='이수 과목과 학생 정보 반영',exact=True).click()
 page.wait_for_function("JSON.parse(sessionStorage.getItem('campus-finder-knu-documents-v2')).importedCourses.length === 2")
 stored=page.evaluate("JSON.parse(sessionStorage.getItem('campus-finder-knu-documents-v2'))")
 assert known['id'] in stored['selected'];assert len(stored['importedCourses'])==2
 assert page.evaluate('localStorage.length')==0  # 이 탭에만 저장한다
 assert stored['diagnosis']['student']['grade']==3 and stored['diagnosis']['student']['gpa']==3.5 and stored['student']['currentGrade']=='3'
 assert 'name' not in stored['diagnosis']['student'] and 'stdno' not in stored['diagnosis']['student']
 assert 'schoolConsent' not in stored
 assert 'should-not-be-stored' not in json.dumps(stored) and 'dummy-pw-test-only' not in json.dumps(stored) and 'mock-private-session-not-for-storage' not in json.dumps(stored)
 assert all(set(course)=={'code','name','credits','category'} for course in stored['importedCourses'])
 assert state['stops']>=1
 page.get_by_text('불러온 과목 확인·제외',exact=True).click()
 row=page.locator('.imported-history-summary .imported-courses-table>div').filter(has=page.get_by_text(known['code'],exact=True))
 row.get_by_role('button',name='이수 내역에서 제외',exact=True).click()
 page.wait_for_function("JSON.parse(sessionStorage.getItem('campus-finder-knu-documents-v2')).importedCourses.length === 1")
 stored=page.evaluate("JSON.parse(sessionStorage.getItem('campus-finder-knu-documents-v2'))");assert known['id'] not in stored['selected']
 state['finished']=False;state['login_form']=True;page.get_by_role('button',name='학교 로그인 창 다시 열기',exact=True).click();expect(page.get_by_label('통합정보시스템 아이디')).to_be_visible()
 with page.expect_response('**/import/knu/stop'):page.get_by_role('button',name='학교 로그인 창 닫기',exact=True).click()
 expect(page.get_by_role('dialog')).to_have_count(0);assert state['stops']>=2
 assert page.evaluate('document.body.style.overflow')!='hidden'
 state['available']=False;page.close();page=context.new_page();page.goto(url,wait_until='networkidle')
 assert page.evaluate('sessionStorage.getItem('+json.dumps(STORE)+')') is None or 'TEST9999' not in page.evaluate('sessionStorage.getItem('+json.dumps(STORE)+')')  # 탭을 닫으면 남지 않는다
 page.get_by_role('checkbox',name=re.compile('이수 과목, 학적 정보, 졸업자가진단 결과의 수집·이용')).check();page.get_by_role('checkbox',name=re.compile('학교 화면과 입력 내용의 연결 서버 처리')).check();page.get_by_role('button',name='학교 로그인으로 시작',exact=True).click()
 expect(page.get_by_text('미사용 테스트 상태',exact=True)).to_be_visible();expect(page.get_by_role('button',name='불러오기 시작',exact=True)).to_have_count(0)
 page.get_by_role('button',name='직접 체크로 진행',exact=True).click();expect(page.get_by_role('dialog')).to_have_count(0)
 expect(page.get_by_role('heading',name='나의 컴학 생활',exact=True)).to_be_visible()
 context.close();browser.close()
print('PASS: consent text matching collected items, both required privacy consents, first-screen automatic modal opening without a second click, ID/password login form without a remote screen, no screen capture requests, no token/credential/identity persistence, tab-only storage, exact-code application, historical course retention, removal sync, session cleanup on modal close and unavailable-service manual fallback. No real school account was used.')
