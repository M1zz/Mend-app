#!/usr/bin/env python3
"""Writes the public pages (home, privacy, support) in Korean and English to docs/site/."""
import pathlib
OUT = pathlib.Path(__file__).resolve().parent.parent / "docs" / "site"
BASE = "https://m1zz.github.io/Mend"
MAIL = "https://github.com/M1zz/Mend/issues"
CSS = """body{font:17px/1.65 -apple-system,"Apple SD Gothic Neo",sans-serif;max-width:680px;margin:0 auto;padding:32px 20px;color:#1c1c1e;background:#fff;word-break:keep-all}
h1{font-size:32px;line-height:1.25}h2{font-size:21px;margin-top:32px}a{color:#c8323f}nav{display:flex;gap:18px;flex-wrap:wrap}
@media(prefers-color-scheme:dark){body{background:#151316;color:#f2f2f4}a{color:#ff8a78}}"""
P = {
 "ko": {"other": ("en", "English"), "nav": ("다나음", "개인정보 처리방침", "지원"),
  "index": ("다나음", """<p>약봉지를 한 장 찍으면 어떤 약을 얼마나, 언제부터 언제까지 먹는지 정리해 드려요. 온 가족의 아팠던 날도 한곳에 남습니다.</p>
<h2>할 수 있는 일</h2><ul><li>약봉지 사진에서 약 이름, 용량, 횟수, 일수 읽기</li><li>체온, 증상, 약, 메모를 한 번 아팠던 기간으로 묶어 보기</li><li>아이와 어른을 함께 기록하고 달력으로 돌아보기</li><li>애플워치와 위젯에서 기록하고 확인하기</li></ul>
<p>다나음은 기록을 위한 앱이며 의학적 조언을 하지 않습니다. 약의 용량을 계산하거나 제안하지 않습니다.</p>"""),
  "privacy": ("개인정보 처리방침", """<p>시행일: 2026년 12월 25일</p><p>다나음은 개인정보를 수집하지 않습니다. 계정이 없고, 개발자가 운영하는 서버도 없으며, 광고나 분석 도구를 쓰지 않습니다.</p>
<h2>기기에 저장되는 것</h2><p>가족의 이름과 이모지, 체온, 증상, 약, 메모, 처방 기록, 약봉지 사진은 사용자의 기기에만 저장됩니다. 개발자는 이 내용을 볼 수 없습니다.</p>
<h2>카메라와 사진</h2><p>약봉지를 찍거나 고를 때만 사용합니다. 글자는 기기 안에서 읽으며 사진을 외부로 보내지 않습니다.</p>
<h2>건강 앱</h2><p>사용자가 허용하면 안정 시 심박수와 심박 변이를 읽어 아프기 전의 변화를 보여 줍니다. 건강 앱에 쓰지 않으며, 이 데이터를 저장하거나 다른 곳에 전달하지 않습니다. 광고나 마케팅에도 쓰지 않습니다.</p>
<h2>백업과 내보내기</h2><p>자동 백업 파일은 기기의 파일 앱 안 다나음 폴더에 저장됩니다. 기기를 iCloud나 컴퓨터에 백업하면 그 백업에 함께 들어갈 수 있습니다. 내보낸 파일과 리포트는 사용자가 고른 곳으로만 전달됩니다.</p>
<h2>구매</h2><p>결제는 Apple이 처리합니다. 개발자는 결제 수단 정보를 받지 않습니다.</p>
<h2>삭제</h2><p>앱에서 기록을 지울 수 있고, 앱을 삭제하면 기기에 저장된 기록도 함께 지워집니다.</p>
<h2>문의</h2><p><a href="{m}">문의 남기기</a></p>"""),
  "support": ("지원", """<h2>약봉지를 잘 읽지 못해요</h2><p>밝은 곳에서 봉지를 펴고 약 이름이 적힌 표가 다 나오게 찍어 주세요. 읽지 못한 칸은 비워 두니 봉지를 보고 직접 적을 수 있습니다.</p>
<h2>다른 기기로 옮기고 싶어요</h2><p>설정에서 백업을 내보낸 뒤 새 기기의 설정에서 가져오세요. 이미 있는 기록은 지워지지 않습니다. 약봉지 사진은 백업 파일에 들어가지 않습니다.</p>
<h2>구매를 복원하고 싶어요</h2><p>Pro 화면에서 구매 복원을 눌러 주세요.</p>
<h2>구독을 해지하고 싶어요</h2><p>iPhone 설정에서 내 이름, 구독을 차례로 누르세요.</p>
<h2>문의</h2><p><a href="{m}">문의 남기기</a> 누구나 볼 수 있는 곳이니 건강 정보나 개인정보는 적지 말아 주세요.</p>""")},
 "en": {"other": ("ko", "한국어"), "nav": ("Mend", "Privacy Policy", "Support"),
  "index": ("Mend", """<p>Mend keeps your family's sick days in one place: who was sick, how high the fever got, and what they were taking.</p>
<h2>What it does</h2><ul><li>Shows current medicines and how many days are left</li><li>Reads Korean pharmacy bags from a photo</li><li>Groups temperatures, symptoms, medicines and notes into one illness</li><li>Keeps children and adults together, with a calendar to look back on</li><li>Works on Apple Watch and in widgets</li></ul>
<p>Mend is a diary, not medical advice. It never calculates or suggests doses.</p>"""),
  "privacy": ("Privacy Policy", """<p>Effective December 25, 2026</p><p>Mend does not collect personal data. There is no account, no server run by the developer, and no advertising or analytics.</p>
<h2>What is stored on your device</h2><p>Names and emoji of family members, temperatures, symptoms, medicines, notes, prescriptions and label photos are stored only on your device. The developer cannot see them.</p>
<h2>Camera and photos</h2><p>Used only when you take or choose a photo of a label. Text is read on the device and the photo is not sent anywhere.</p>
<h2>Apple Health</h2><p>With your permission, Mend reads resting heart rate and heart rate variability to show how they changed before you got sick. It does not write to Apple Health, does not store or share this data, and never uses it for advertising or marketing.</p>
<h2>Backups and exports</h2><p>Automatic backup files are saved in the Mend folder in the Files app on your device. If you back up your device to iCloud or a computer, they may be included in that backup. Exported files and reports go only where you choose to send them.</p>
<h2>Purchases</h2><p>Payments are handled by Apple. The developer never receives your payment details.</p>
<h2>Deleting your data</h2><p>You can delete records in the app. Deleting the app also deletes the records stored on the device.</p>
<h2>Contact</h2><p><a href="{m}">Send a question</a></p>"""),
  "support": ("Support", """<h2>The label was not read correctly</h2><p>Scanning is made for Korean pharmacy bags. Flatten the bag, use good light, and keep the whole medicine table in the photo. Anything Mend cannot read is left blank so you can type it in.</p>
<h2>Moving to a new device</h2><p>Export a backup in Settings, then import it in Settings on the new device. Existing records are never removed. Label photos are not part of the backup file.</p>
<h2>Restoring a purchase</h2><p>Tap Restore purchases on the Pro screen.</p>
<h2>Canceling a subscription</h2><p>In iPhone Settings, tap your name, then Subscriptions.</p>
<h2>Contact</h2><p><a href="{m}">Send a question</a>. This page is public, so please leave out health or personal details.</p>""")},
}
def page(lang, name, root=False):
    d = P[lang]; title, body = d[name]; o, oname = d["other"]
    pre = f"{lang}/" if root else ""; up = "" if root else "../"
    links = "".join(f'<a href="{pre}{f}.html">{t}</a>' for f, t in zip(("index", "privacy", "support"), d["nav"]))
    return f"""<!doctype html><html lang="{lang}"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>{title}</title><link rel="canonical" href="{BASE}/{lang}/{name}.html">
<link rel="alternate" hreflang="ko" href="{BASE}/ko/{name}.html"><link rel="alternate" hreflang="en" href="{BASE}/en/{name}.html">
<style>{CSS}</style></head><body><nav>{links}<a href="{up}{o}/{name}.html" lang="{o}">{oname}</a></nav><h1>{title}</h1>
{body.replace("{m}", MAIL)}</body></html>
"""
for lang in P:
    (OUT / lang).mkdir(parents=True, exist_ok=True)
    for name in ("index", "privacy", "support"):
        (OUT / lang / f"{name}.html").write_text(page(lang, name), encoding="utf-8")
(OUT / "index.html").write_text(page("en", "index", root=True), encoding="utf-8")
print("wrote", OUT)
