#!/usr/bin/env python3
"""App Store images from raw captures (HTML -> headless Chrome): iPhone 1242x2688, iPad 2064x2752,
product page header 3840x1646 and search result 3840x2560. Usage: make_store_images.py [ko en]"""
import pathlib, shutil, subprocess, sys, tempfile
from PIL import Image
from concurrent.futures import ThreadPoolExecutor
ROOT = pathlib.Path(__file__).resolve().parent.parent
SHOTS = ROOT / "docs/screenshots"; RAW = SHOTS / "raw"
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
STORE = {"ko": "ko", "en": "en-US"}
# raw file, headline, sub. The headline only says what the capture shows.
SLIDES = {
 "ko": [("01-prescription", "약봉지 한 장이면<br>약 정리 끝", "얼마나, 언제까지 먹는지 한눈에"),
        ("02-today", "지금 먹는 약과<br>남은 날", "첫 화면에서 바로 확인해요"),
        ("03-episode", "열이 언제<br>내렸는지 보여요", "한 번 아픈 동안을 하나로 묶어요"),
        ("04-history", "우리 집에서<br>누가 먼저 아팠지?", "달력으로 돌아보는 가족의 아픈 날"),
        ("05-insights", "올해 얼마나<br>아팠는지", "아픈 날과 자주 겪은 증상까지")],
 "en": [("02-today", "Know what to take<br>and for how long", "Medicines and days left, up front"),
        ("03-episode", "See when<br>the fever broke", "One illness, one clear story"),
        ("04-history", "Who got<br>sick first?", "Your family's sick days on a calendar"),
        ("05-insights", "Your year<br>in sick days", "How often, how long, which symptoms")],
}
SEARCH = {"ko": ("약봉지 기록", "약봉지 한 장이면<br>약 정리 끝", "얼마나, 언제까지 먹는지 한눈에", "01-prescription"),
          "en": ("Family sick day diary", "Know what to take<br>and for how long", "Medicines and days left, up front", "02-today")}
HEADER = {"ko": ("가족 건강 일지", "온 가족의 아픈 날을<br>한곳에", "03-episode", "01-prescription"),
          "en": ("Family sick day diary", "Every sick day,<br>all in one place", "03-episode", "02-today")}
SPEC = {"header": (3840, 1646, (1097, 493, 2743, 1154)), "search": (3840, 2560, (836, 765, 3004, 1795))}
CSS = """*{margin:0;padding:0;box-sizing:border-box}html,body{width:%dpx;height:%dpx;overflow:hidden}
body{background:linear-gradient(180deg,#fff3ee,#ffd9d0);position:relative;font-family:-apple-system,"SF Pro Display","Apple SD Gothic Neo",sans-serif}
.h{font-weight:800;color:#2b1519;letter-spacing:-.03em;line-height:1.16}.s{font-weight:500;color:#85595c;letter-spacing:-.01em;line-height:1.35}
.e{font-weight:700;color:#d63a4a}:lang(ko){word-break:keep-all}
.p{position:absolute;background:#17171a;box-shadow:0 .05em 1.6em rgba(120,30,40,.28)}.p img{width:100%%;display:block}.t{position:absolute}"""
FIT = """<script>document.fonts.ready.then(()=>{const b=document.querySelector('.t'),h=document.querySelector('.h');
const L=()=>Math.round(h.getBoundingClientRect().height/parseFloat(getComputedStyle(h).lineHeight)),w=h.querySelectorAll('br').length+1;
let z=+h.dataset.max;const bad=()=>b.scrollHeight>b.clientHeight+1||b.scrollWidth>b.clientWidth+1||L()>w;h.style.fontSize=z+'px';
while(bad()&&z>h.dataset.min){z-=4;h.style.fontSize=z+'px'}document.body.dataset.fit=bad()?'overflow':'ok'})</script>"""
def device(img, x, y, w, rot=0, pad=.024, rad=.125):
    if not img.exists(): sys.exit(f"MISSING RAW CAPTURE {img}")
    p, r = w * pad, w * rad
    return (f'<div class="p" style="left:{x}px;top:{y}px;width:{w}px;padding:{p}px;border-radius:{r}px;font-size:60px;transform:rotate({rot}deg)">'
            f'<img src="{img.as_uri()}" style="border-radius:{r-p}px"></div>')
def text(x, y, w, h, head, sub="", eyebrow="", big=130, small=60, align="center"):
    e = f'<div class="e" style="font-size:{small*1.05}px;margin-bottom:{small*.4}px">{eyebrow}</div>' if eyebrow else ""
    s = f'<div class="s" style="font-size:{small}px;margin-top:{small*.6}px">{sub}</div>' if sub else ""
    return (f'<div class="t" style="left:{x}px;top:{y}px;width:{w}px;height:{h}px;text-align:{align};display:flex;flex-direction:column;justify-content:center">'
            f'{e}<div class="h" data-max="{big}" data-min="{int(big*.55)}">{head}</div>{s}</div>')
def chrome(*a): return subprocess.run([CHROME, "--headless=new", "--disable-gpu", "--force-device-scale-factor=1", "--hide-scrollbars",
        "--allow-file-access-from-files", "--virtual-time-budget=3000", *a], capture_output=True, text=True, timeout=60)
def render(job):
    out, lang, W, H, body = job
    out.parent.mkdir(parents=True, exist_ok=True)
    tmp = pathlib.Path(tempfile.mkdtemp(prefix="mend-shot-")); page = tmp / "p.html"
    page.write_text(f'<!doctype html><html lang="{lang}"><head><meta charset="utf-8"><style>{CSS % (W, H)}</style></head><body>{body}{FIT}</body></html>', encoding="utf-8")
    try:
        size, prof = f"--window-size={W},{H}", f"--user-data-dir={tmp/'c'}"
        if 'data-fit="ok"' not in chrome(prof, size, "--dump-dom", page.as_uri()).stdout: return f"TEXT DOES NOT FIT {out}"
        out.unlink(missing_ok=True)
        for _ in range(3):
            chrome(prof, size, f"--screenshot={out}", page.as_uri())
            if out.exists(): return None
        return f"NOT DRAWN {out}"
    finally: shutil.rmtree(tmp, ignore_errors=True)
def jobs(lang):
    loc = STORE[lang]
    for i, (raw, head, sub) in enumerate(SLIDES[lang], 1):
        name = f"{i:02d}-{raw[3:]}.png"
        W, H = 1242, 2688; w = 1000 if i % 2 else 930
        yield SHOTS/"marketing"/loc/name, lang, W, H, text(70, 130, W-140, 560, head, sub, big=128, small=56) + device(RAW/"iphone"/lang/f"{raw}.png", (W-w)//2, 760, w)
        W, H, w = 2064, 2752, 1560
        yield SHOTS/"marketing"/loc/f"ipad-{name}", lang, W, H, text(100, 110, W-200, 480, head.replace("<br>", " "), sub, big=128, small=62) + device(RAW/"ipad"/lang/f"{raw}.png", (W-w)//2, 660, w, pad=.018, rad=.045)
    W, H, (l, t, r, b) = SPEC["search"]; e, head, sub, raw = SEARCH[lang]; col = int((r-l)*.58)
    yield SHOTS/"creative"/loc/"search.png", lang, W, H, device(RAW/"iphone"/lang/f"{raw}.png", l+col+60, t-360, 1000) + text(l, t, col, b-t, head, sub, e, big=230, small=84, align="left")
    W, H, (l, t, r, b) = SPEC["header"]; e, head, a, c = HEADER[lang]
    yield SHOTS/"creative"/loc/"header.png", lang, W, H, device(RAW/"iphone"/lang/f"{a}.png", 300, 330, 640, -8) + device(RAW/"iphone"/lang/f"{c}.png", 2900, 330, 640, 8) + text(l, t, r-l, b-t, head, "", e, big=200, small=76)
if __name__ == "__main__":
    for l in sys.argv[1:] or list(SLIDES):   # Watch captures go up as they are, without the alpha channel
        dst = SHOTS / "watch" / STORE[l]; dst.mkdir(parents=True, exist_ok=True)
        for f in sorted((RAW / "watch" / l).glob("*.png")): Image.open(f).convert("RGB").save(dst / f.name)
    todo = [j for l in (sys.argv[1:] or list(SLIDES)) for j in jobs(l)]
    with ThreadPoolExecutor(3) as ex: errors = [e for e in ex.map(render, todo) if e]   # 3 at a time: keep the Mac usable
    print(f"{len(todo)-len(errors)}/{len(todo)} rendered"); print("\n".join(errors)); sys.exit(bool(errors))
