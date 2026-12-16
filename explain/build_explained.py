"""Build D1-D2-explained.html (v2): DeskNest's D1 and D2 explained in plain Thai, for Leo and Fay before the defence.

Usage: python3 -I build_explained.py   (writes D1-D2-explained.html next to this script)

v4 (2026-12-16) brings it up to date before the talk with the lecturer: the five roles and row-level security
that now exist (D2-access.sql, 44 tests), the derivation of the 0.5 searches a second, what the schema still
cannot enforce (a 03:00 booking is accepted), D3's checks, and defence answers for what she asked other teams.
v3 (2026-12-14) applies the /devil review of v2 (logs/devil/2026-12-14-desknest-explainer/ in Gemmy).
v2 (2026-12-14) rewrote v1 for a reader who found it too dense. It follows the questions Leo actually
asked in class that day: what a twist is, what an amenity is, why both door and Wi-Fi events, how Q4's
time window works, what RLS is and which roles exist. It walks one story through every table before any
rule, defines each word before using it, and gives each idea one example and one check question.

Read on every build: the rule-test output, the 8-question output and the S11 re-attack output, from
../work/. D2_schema/D2-schema.png is inlined only when it changed after the DBML (by last commit, or mtime if uncommitted).
Not gated. Sources: the brief (slides/DAY10/FINAL_PROJECT_brief.pdf); runs on PostgreSQL 17.12 in Docker
(2026-12-14); the M06-Databases NotebookLM canon (three queries on 2026-12-14: exclusion constraints;
normal forms and denormalisation; row-level security); notes/DAY2, 3, 5, 6, 8, 10.md. Anything else is
marked as unchecked.
"""
import base64
import html
import pathlib

here = pathlib.Path(__file__).resolve().parent
proj = here.parent
rule_out = (proj / "work" / "d2-rule-tests.out.txt").read_text(encoding="utf-8")
q_out = (proj / "work" / "questions-check.out.txt").read_text(encoding="utf-8")
rls_out = (proj / "work" / "ai-pair-s11" / "4-reattack.out.txt").read_text(encoding="utf-8")
acc_out = (proj / "work" / "access-tests.out.txt").read_text(encoding="utf-8")
png, dbml = proj / "D2_schema" / "D2-schema.png", proj / "D2_schema" / "D2-schema.dbml"


def changed_at(path):
    """When a file last changed: its last commit if it is committed and unmodified, else its mtime.
    A clone gives every file the clone time as mtime, so mtime alone cannot tell an old picture from a new one."""
    import subprocess
    run = lambda *a: subprocess.run(["git", "-C", str(proj), *a], capture_output=True, text=True).stdout.strip()
    rel = str(path.relative_to(proj))   # the path git knows, not the bare name: the files live in D2_schema/ now
    if run("ls-files", "--", rel) and not run("status", "--porcelain", "--", rel):
        return int(run("log", "-1", "--format=%ct", "--", rel) or 0)
    return path.stat().st_mtime


png_fresh = png.exists() and changed_at(png) > changed_at(dbml)
esc = html.escape

CSS = """
  :root { --ink:#1f2328; --muted:#59636e; --line:#d1d9e0; --soft:#f6f8fa; }
  * { box-sizing: border-box; }
  body { font: 17px/1.75 -apple-system, BlinkMacSystemFont, "Segoe UI", Helvetica, Arial, sans-serif; color: var(--ink); max-width: 860px; margin: 0 auto; padding: 32px 20px 100px; }
  h1 { font-size: 27px; margin: 0 0 6px; line-height: 1.35; }
  h2 { font-size: 23px; margin: 64px 0 10px; padding-top: 14px; border-top: 3px solid var(--ink); }
  h3 { font-size: 19px; margin: 36px 0 8px; }
  p { margin: 8px 0 12px; }
  ul, ol { margin: 6px 0 14px; padding-left: 24px; }
  li { margin: 4px 0; }
  code { font: 15px/1.4 ui-monospace, SFMono-Regular, Menlo, monospace; background: var(--soft); padding: 1px 5px; border-radius: 4px; }
  pre { font: 14px/1.55 ui-monospace, SFMono-Regular, Menlo, monospace; background: var(--soft); border: 1px solid var(--line); border-radius: 6px; padding: 10px 12px; overflow-x: auto; }
  table { border-collapse: collapse; width: 100%; margin: 10px 0 18px; font-size: 16px; }
  th, td { border: 1px solid var(--line); padding: 7px 10px; text-align: left; vertical-align: top; }
  th { background: var(--soft); }
  .meta { color: var(--muted); }
  .one { font-size: 19px; background: #ddf4ff; border-left: 5px solid #0969da; border-radius: 6px; padding: 10px 16px; margin: 12px 0 18px; }
  .how { background:#fff8c5; border:1px solid #d4a72c; border-radius:6px; padding:12px 16px; margin:14px 0 20px; }
  .how p { margin: 5px 0; }
  .check { background:#f0fff4; border-left:4px solid #1a7f37; border-radius:6px; padding:8px 14px; margin:18px 0 22px; }
  .warn { background:#fff1e5; border-left:4px solid #bc4c00; border-radius:6px; padding:8px 14px; margin:14px 0 18px; }
  .story { border:1px solid var(--line); border-radius:10px; padding:4px 16px 10px; margin: 14px 0; background:#fff; }
  .story .step { display:flex; gap:12px; padding:10px 0; border-bottom:1px dashed var(--line); }
  .story .step:last-child { border-bottom:none; }
  .story .n { flex:0 0 30px; height:30px; border-radius:50%; background:#0969da; color:#fff; font-weight:700; text-align:center; line-height:30px; }
  .story .t { flex:1; }
  .chip { display:inline-block; font: 13px/1.6 ui-monospace, Menlo, monospace; background:#eef1f4; border:1px solid var(--line); border-radius:12px; padding:0 8px; margin:2px 2px 0 0; }
  .src { display:inline-block; font-size:12px; border-radius:10px; padding:0 7px; margin:0 2px; white-space:nowrap; vertical-align: 1px; }
  .s-brief { background:#ddf4ff; color:#0550ae; }
  .s-run { background:#dafbe1; color:#116329; }
  .s-canon { background:#e7f0ff; color:#1f4fbf; }
  .s-note { background:#fbefff; color:#6639ba; }
  .s-team { background:#fff1e5; color:#953800; }
  .s-mem { background:#ffebe9; color:#a40e26; }
  details { background:#f6f8fa; border:1px solid var(--line); border-radius:6px; padding:6px 12px; margin:8px 0 12px; }
  details summary { cursor:pointer; font-weight:600; color:#0969da; }
  details[open] summary { margin-bottom:6px; }
  .flow { display:flex; flex-wrap:wrap; align-items:stretch; gap:6px; margin:12px 0 18px; }
  .flow .box { flex:1 1 110px; border:1px solid var(--line); border-radius:8px; padding:8px 10px; background:#fff; font-size:15px; }
  .flow .box b { display:block; }
  .flow .arrow { align-self:center; color:var(--muted); font-size:20px; }
  .groups { display:grid; grid-template-columns: repeat(auto-fit, minmax(190px, 1fr)); gap:10px; margin:12px 0 18px; }
  .groups .g { border:1px solid var(--line); border-radius:8px; padding:8px 12px; background:#fff; font-size:15px; }
  .tl { position:relative; margin:16px 0 34px; border-bottom:1px solid var(--line); }
  .tl .bar { position:absolute; height:26px; border-radius:5px; color:#fff; font-size:14px; padding:2px 8px; white-space:nowrap; overflow:visible; }
  .tl .tick { position:absolute; bottom:-22px; font-size:13px; color:var(--muted); transform:translateX(-50%); }
  .tl .grid { position:absolute; top:0; bottom:0; border-left:1px dashed #e1e4e8; }
  .ok { color:#1a7f37; font-weight:700; } .bad { color:#cf222e; font-weight:700; }
  .toc a { text-decoration:none; }
  @media print { details { break-inside: avoid; } h2 { break-before: page; } }
"""

B = '<span class="src s-brief">brief</span>'
R = '<span class="src s-run">รันจริง</span>'
C = '<span class="src s-canon">canon</span>'
N = '<span class="src s-note">โน้ตคาบ</span>'
T = '<span class="src s-team">ทีมเลือกเอง</span>'
M = '<span class="src s-mem">ยังไม่เช็ก</span>'


def chip(*names):
    return " ".join(f'<span class="chip">{n}</span>' for n in names)


def check(question, answer):
    return (f'<div class="check"><b>✅ เช็กตัวเอง:</b> {question}'
            f'<details><summary>ดูเฉลย</summary>{answer}</details></div>')


def code(s):
    return "<pre>" + esc(s.strip("\n")) + "</pre>"


def timeline(bars, ticks, height):
    """bars: (left %, width %, top px, colour, label); ticks: (left %, label)."""
    t = "".join(f'<div class="grid" style="left:{x}%"></div><div class="tick" style="left:{x}%">{s}</div>' for x, s in ticks)
    b = "".join(f'<div class="bar" style="left:{l}%;width:{w}%;top:{top}px;background:{c}">{s}</div>' for l, w, top, c, s in bars)
    return f'<div class="tl" style="height:{height}px">{t}{b}</div>'


if png_fresh:
    picture = ("<figure><img style='max-width:100%;border:1px solid #d1d9e0;border-radius:6px' src='data:image/png;base64,"
               + base64.b64encode(png.read_bytes()).decode("ascii")
               + "' alt='DeskNest schema'><figcaption class='meta'>D2-schema.png จาก dbdiagram.io</figcaption></figure>")
else:
    picture = ("<div class='warn'><b>ภาพแผนผังยังไม่ได้อัปเดต</b> ภาพที่มีเป็นของร่างแรก จึงยังไม่ได้ใส่ไว้ตรงนี้ "
               "(วิธีอัปเดตอยู่ท้ายหน้า)</div>")
# the to-do item only while the picture is stale
png_todo = "" if png_fresh else '<li>export ภาพแผนผังใหม่: วาง <code>D2-schema.dbml</code> ลงใน dbdiagram.io แล้ว Export → PNG ทับ <code>D2-schema.png</code> จากนั้นรัน <code>python3 -I explain/build_explained.py</code> ภาพจะมาอยู่ในตอนที่ 2</li>'

# ============================================================ head
head = f"""<!DOCTYPE html>
<html lang="th">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>DeskNest อธิบายแบบเข้าใจง่าย: D1 และ D2</title>
<style>{CSS}</style>
</head>
<body>

<h1>DeskNest อธิบายแบบเข้าใจง่าย: D1 (ความต้องการ) และ D2 (โครงสร้างฐานข้อมูล)</h1>
<p class="meta">CS206 final project · Case 7 · ทีม Leo + Fay · ฉบับที่ 4 (พ. 16 ธ.ค. 2026 อัปเดตก่อนคุยกับอาจารย์) · หน้าอ่านทำความเข้าใจ ไม่ใช่ไฟล์ที่ส่งอาจารย์</p>

<div class="how">
  <p><b>ทำไมต้องอ่าน:</b> ตอน defence อาจารย์จะถามทีละคน 15 คะแนน และ brief เขียนว่า "A student who cannot explain their team's own work loses these points, whoever wrote it." {B}</p>
  <p><b>อ่านยังไง:</b> อ่านตามลำดับ ทุกตอนเริ่มด้วยกรอบสีฟ้าที่สรุปไว้หนึ่งประโยค และหลังเรื่องที่ยากจะมี ✅ คำถาม ให้ตอบในใจก่อนแล้วค่อยกดดูเฉลย กรอบสีฟ้าคือบทสรุป ไม่ใช่ทั้งหมด</p>
  <p><b>ขอบเขต:</b> หน้านี้อธิบาย D1 และ D2 กับเรื่องสิทธิ์ (role และ RLS) ส่วน D3, D4, D5 มีเอกสารของตัวเองแล้ว (<code>D3-performance.md</code>, <code>D4-critical-write.md</code>, <code>D5-adr.md</code>) และประโยคที่พูดได้ทันทีอยู่ใน <code>explain/lecturer-talk-2026-12-16.html</code></p>
  <p><b>ป้ายบอกที่มา (มีเฉพาะจุดสำคัญ):</b> {B} โจทย์ของอาจารย์ · {R} รันบน PostgreSQL 17.12 วันนี้ · {C} ตำราและคู่มือในคลังของวิชา (NotebookLM) · {N} โน้ตคาบของเรา · {T} ตัวเลขหรือการตัดสินใจที่ทีมเลือกเอง · {M} ความรู้ทั่วไป ยังไม่ได้เช็ก</p>
</div>

<p class="toc"><b>มี 8 ตอน:</b>
<a href="#words">1. คำที่ต้องรู้ก่อน</a> ·
<a href="#story">2. เรื่องเล่า: หนึ่งวันที่ DeskNest</a> ·
<a href="#d1">3. D1 ความต้องการ</a> ·
<a href="#d2">4. D2 กฎในฐานข้อมูล</a> ·
<a href="#nf">5. Normal form</a> ·
<a href="#proof">6. หลักฐาน</a> ·
<a href="#rls">7. สิทธิ์: role และ RLS</a> ·
<a href="#defence">8. ซ้อมตอบ defence</a></p>
"""

# ============================================================ 1. words
part1 = f"""
<h2 id="words">1. คำที่ต้องรู้ก่อน</h2>
<div class="one">ภาพใหญ่ก่อน: DeskNest ให้เช่าโต๊ะและห้องประชุมเป็นรายชั่วโมง บริษัทซื้อ credit ไว้ให้พนักงานใช้จอง และประตูกับ Wi-Fi บันทึกว่าใครเข้ามาเมื่อไร ฐานข้อมูลของเราต้องเก็บเรื่องพวกนี้ให้ถูก แม้จะมีหลายคนจองพร้อมกัน</div>
<p>คำในตารางนี้ใช้ซ้ำทั้งหน้า ไม่ต้องจำตอนนี้ ใช้เป็นที่เปิดดูเมื่อเจอคำที่ไม่รู้</p>
<table>
  <tr><th>คำ</th><th>ความหมาย</th><th>ตัวอย่างใน DeskNest</th></tr>
  <tr><td><b>เคส</b> (case)</td><td>ธุรกิจสมมติที่อาจารย์แจกให้แต่ละทีม</td><td>Case 7 DeskNest: co-working 3 สาขา Bangkok, Singapore, Barcelona</td></tr>
  <tr><td><b>twist</b></td><td>โจทย์พิเศษ 1 ข้อของแต่ละเคส ที่ตั้งใจให้ออกแบบตารางแบบง่ายๆ แล้วไม่พอ: "one requirement that pushes beyond plain tables" {B}</td><td>"each location offers different amenities and room equipment"</td></tr>
  <tr><td><b>amenity</b></td><td>สิ่งอำนวยความสะดวก (มีสองแบบ: ของทั้งสาขา กับของในห้อง)</td><td>ของทั้งสาขา: shower, café, lockers · ของในห้อง: projector, whiteboard</td></tr>
  <tr><td><b>credit</b></td><td>หน่วยที่บริษัทซื้อไว้ให้พนักงานใช้จองแทนเงิน</td><td>Room 6 ใช้ 12 credit ต่อชั่วโมง (ตัวเลขจากข้อมูลทดสอบ)</td></tr>
  <tr><td><b>critical write</b></td><td>การเขียนข้อมูลที่ห้ามพัง แม้หลายคนทำพร้อมกัน (งาน D4)</td><td>ห้องห้ามถูกจองซ้อน และ credit ของบริษัทห้ามติดลบ {B}</td></tr>
  <tr><td><b>event</b></td><td>สิ่งที่เกิดขึ้นหนึ่งครั้ง บันทึกเป็นหนึ่งแถว</td><td>จองหนึ่งครั้ง · แตะบัตรเข้าประตูหนึ่งครั้ง · มือถือต่อ Wi-Fi หนึ่งครั้ง</td></tr>
  <tr><td><b>constraint</b> (กฎ)</td><td>กฎที่ฐานข้อมูลบังคับเอง ข้อมูลที่ผิดกฎจะถูกปฏิเสธทันที</td><td>credit ต้อง ≥ 0 · เวลาจบต้องหลังเวลาเริ่ม</td></tr>
  <tr><td><b>ledger</b></td><td>สมุดบัญชี ทุกการเข้าออกของ credit คือหนึ่งบรรทัด เหมือน statement ธนาคาร</td><td>+1,000 (ซื้อ plan) · −12 (จองห้อง 1 ชม.) · +12 (ยกเลิกแล้วได้คืน)</td></tr>
</table>
{check("twist ของ DeskNest คืออะไร และทำไมเรียกว่า twist",
       "<p>แต่ละสาขามี amenity ไม่เหมือนกัน และแต่ละห้องมีอุปกรณ์ไม่เหมือนกัน เรียกว่า twist เพราะถ้าเก็บแบบง่าย (เช่นคอลัมน์ <code>has_shower</code> หรือเขียน <code>'shower, cafe'</code> ไว้ในช่องเดียว) จะลำบากทันทีที่มี amenity ใหม่ (ต้องแก้โครงตาราง) และตอนนับว่า amenity ไหนถูกใช้มากที่สุด (ต้องแยกข้อความก่อน) รายละเอียดอยู่ในตอนที่ 4</p>")}
"""

# ============================================================ 2. story
part2 = f"""
<h2 id="story">2. เรื่องเล่า: หนึ่งวันที่ DeskNest</h2>
<div class="one">ทุกการกระทำในธุรกิจจะ<b>อ่าน</b>แถวที่มีอยู่ หรือ<b>เขียน</b>แถวใหม่ (เพิ่มหรือแก้) ในตารางใดตารางหนึ่ง ถ้าตามเรื่องนี้ได้ ก็จะรู้ว่าตารางแต่ละตัวมีไว้ทำอะไร</div>
<p><b>แกนหลักมีแค่ 4 ตาราง</b> ที่เหลือแตกออกมาจากแกนนี้:</p>
<div class="flow">
  <div class="box"><b>location</b>สาขา</div><div class="arrow">→</div>
  <div class="box"><b>space</b>ห้องหรือโต๊ะ (อยู่ในสาขาไหน)</div><div class="arrow">→</div>
  <div class="box"><b>booking</b>การจองห้องนั้น ช่วงเวลาไหน</div><div class="arrow">←</div>
  <div class="box"><b>member</b>ใครเป็นคนจอง</div>
</div>
<p>ราคาและ credit ต่อชั่วโมงในเรื่องใช้ค่าเดียวกับข้อมูลทดสอบ (<code>work/questions-check.sql</code>: credit = 2 × จำนวนที่นั่ง, โต๊ะ 120 บาทต่อชั่วโมง) ชื่อคนแต่งขึ้น ชื่อตารางอยู่ในป้ายสีเทา</p>
<div class="story">
  <div class="step"><div class="n">1</div><div class="t"><b>บริษัท Acme ซื้อ team plan</b> ที่เคาน์เตอร์สาขา Bangkok ได้ 1,000 credit
    <br>→ <b>เพิ่ม</b> แถวการจ่ายเงิน และบรรทัด +1,000 ในสมุดบัญชี credit · <b>แก้</b> ยอดของ Acme เป็น 1,000
    <br>{chip("company", "team_plan", "payment", "credit_transaction")}</div></div>
  <div class="step"><div class="n">2</div><div class="t"><b>Ann พนักงานของ Acme ค้นหาห้องประชุมว่าง</b> ที่ Bangkok วันพรุ่งนี้ 10:00–11:00
    <br>→ <b>อ่านอย่างเดียว</b>: ระบบดูว่าห้องไหนยังไม่มี booking ทับช่วงนั้น (นี่คือคำถาม Q1)
    <br>{chip("member", "location", "space", "booking")}</div></div>
  <div class="step"><div class="n">3</div><div class="t"><b>Ann จอง Room 6</b> (นั่งได้ 6 คน ใช้ 12 credit ต่อชั่วโมง)
    <br>→ <b>อ่าน</b> ราคาของ Room 6 → <b>เพิ่ม</b> booking หนึ่งแถว และบรรทัด −12 ในสมุดบัญชี → <b>แก้</b> ยอดของ Acme เหลือ 988
    <br>{chip("booking", "credit_transaction", "company")}</div></div>
  <div class="step"><div class="n">4</div><div class="t"><b>Bob (Acme) พยายามจอง Room 6 เวลา 10:30–11:30</b>
    <br>→ <span class="bad">ถูกปฏิเสธ</span> เพราะทับกับของ Ann ครึ่งชั่วโมง (critical write ข้อที่ 1) · <b>ไม่มีแถวใหม่เกิดขึ้นเลย</b>
    <br>{chip("booking")}</div></div>
  <div class="step"><div class="n">5</div><div class="t"><b>วันรุ่งขึ้น Ann แตะบัตรเข้าตึก 09:52</b> และมือถือต่อ Wi-Fi 09:53
    <br>→ <b>เพิ่ม</b> event สองแถว ซึ่งเป็นหลักฐานว่า Ann มาที่สาขาตามเวลาที่จอง (ใช้ตอบ Q4)
    <br>{chip("access_event")}</div></div>
  <div class="step"><div class="n">6</div><div class="t"><b>ใน Room 6 มี projector และ whiteboard</b> ส่วนสาขา Bangkok มี shower และ café
    <br>→ ข้อมูลนี้<b>มีอยู่แล้ว</b>ตั้งแต่เปิดสาขา นี่คือ twist: อุปกรณ์ผูกกับห้อง ส่วน amenity ทั้งตึกผูกกับสาขา (ใช้ตอบ Q7)
    <br>{chip("amenity", "space_amenity", "location_amenity")}</div></div>
  <div class="step"><div class="n">7</div><div class="t"><b>Chai สมาชิกรายบุคคล (ไม่มีบริษัท)</b> จองโต๊ะ hot desk 2 ชั่วโมง จ่ายด้วยบัตร 240 บาท
    <br>→ <b>เพิ่ม</b> booking และการจ่ายเงินที่ผูกกับ booking นั้น ตอนทำรายงาน ฝ่ายการเงินแปลงเป็น USD ด้วยอัตราล่าสุดที่วันนั้นหรือก่อนวันนั้น (Q5)
    <br>{chip("booking", "payment", "exchange_rate", "currency")}</div></div>
  <div class="step"><div class="n">8</div><div class="t"><b>ตอนเย็น ผู้จัดการสาขาเปิดรายงาน</b>: ห้องไหนถูกใช้กี่เปอร์เซ็นต์ (Q3) ใครจองแล้วไม่มา (Q4) จองนานเฉลี่ยเท่าไรตามขนาดห้อง (Q8)
    <br>→ <b>อ่านอย่างเดียว</b> ไม่มีการเขียนข้อมูลใหม่
    <br>{chip("booking", "space", "access_event")}</div></div>
</div>

<h3>ทั้งหมด 14 ตาราง จัดเป็น 4 กลุ่ม</h3>
<div class="groups">
  <div class="g"><b>📍 สถานที่</b><br>{chip("currency", "location", "space")}<br>อะไรอยู่ที่ไหน ราคาเท่าไร เปิดกี่โมง</div>
  <div class="g"><b>🧩 twist</b><br>{chip("amenity", "location_amenity", "space_amenity")}<br>สาขาไหนมีอะไร ห้องไหนมีอุปกรณ์อะไร</div>
  <div class="g"><b>👥 ลูกค้าและ credit</b><br>{chip("company", "team_plan", "member", "credit_transaction")}<br>ใครเป็นใคร credit เข้าออกเท่าไร</div>
  <div class="g"><b>⚡ event และเงิน</b><br>{chip("booking", "access_event", "payment", "exchange_rate")}<br>สิ่งที่เกิดทุกวัน (ตารางที่โตเร็ว)</div>
</div>
{picture}
{check("Chai (สมาชิกรายบุคคล) จองโต๊ะแล้วจ่ายบัตร จะมีบรรทัดในสมุดบัญชี credit (<code>credit_transaction</code>) ไหม",
       "<p>ไม่มี credit เป็นของบริษัทเท่านั้น สมาชิกรายบุคคลจ่ายด้วยบัตร จึงไปอยู่ที่ <code>payment</code> แทน (สมมติฐานข้อ 2 ใน D1)</p>")}
"""

# ============================================================ 3. D1
tl_q4 = timeline(
    [(25, 50, 6, "#0969da", "booking 10:00–11:00"),
     (12.5, 62.5, 40, "#8c959f", "นับว่ามา ถ้ามี event ในช่วง 09:45–11:00")],
    [(0, "09:30"), (12.5, "09:45"), (25, "10:00"), (75, "11:00"), (100, "11:30")], 78)

part3 = f"""
<h2 id="d1">3. D1: ความต้องการ (requirements)</h2>
<div class="one">D1 ตอบคำถาม 4 ข้อ: ใครใช้ระบบ · ต้องเก็บข้อมูลอะไร · ระบบต้องตอบคำถามอะไรได้ (8 ข้อ) · ระบบต้องรับงานหนักแค่ไหน และอะไรห้ามเกิด</div>
<p>นี่คือสิ่งที่ brief ขอไว้ {B}: "Users and what they do; the data you must store; the 8 questions your database must answer; non-functional needs with numbers (rows per day, reads per second, how fresh the data must be, what must never happen)" ได้ 10 คะแนน และเกณฑ์เต็มคือ "Concrete, with numbers; the 8 questions are clear; non-functional needs drive later decisions"</p>

<h3>3.1 ผู้ใช้ 5 กลุ่ม และคำถามที่เป็นของแต่ละกลุ่ม</h3>
<table>
  <tr><th>ผู้ใช้</th><th>ทำอะไร</th><th>คำถามของเขา</th></tr>
  <tr><td>สมาชิก (เช่น Ann, Chai)</td><td>หาที่ว่าง จอง ยกเลิก เข้าตึก</td><td>Q1</td></tr>
  <tr><td>admin ของบริษัท</td><td>ซื้อ plan เติม credit ดูยอด</td><td>Q2, Q6</td></tr>
  <tr><td>ผู้จัดการสาขา</td><td>ดูแลห้อง amenity อุปกรณ์</td><td>Q3, Q4, Q7, Q8</td></tr>
  <tr><td>ฝ่ายการเงิน</td><td>รายงานรายได้</td><td>Q5</td></tr>
  <tr><td>ระบบประตูและ Wi-Fi (เครื่อง)</td><td>เขียน event ทั้งวัน</td><td>ไม่ได้ถาม แต่เขียนข้อมูลมากที่สุด</td></tr>
</table>

<h3>3.2 คำถาม 8 ข้อ แบบภาษาคน</h3>
<p>คำถามมาจากเคส {B} ปัญหาคือแต่ละข้อสั้นจนตีความได้หลายแบบ ถ้าไม่เขียนให้ชัดว่า "นับยังไง" ตอนทำ D3 จะไม่มีอะไรใช้ตรวจว่าตอบถูกหรือเปล่า และ brief หักข้อละ 5 คะแนนถ้าผลผิดหรือไม่มีผล {B} ตารางนี้จึงมีคอลัมน์ "นับยังไง" ที่ทีมเลือกเอง {T}</p>
<table>
  <tr><th>#</th><th>คำถาม</th><th>นับยังไง (สั้นๆ)</th></tr>
  <tr><td>Q1</td><td>ห้องประชุมไหนว่าง ในสาขานี้ ช่วงเวลานี้</td><td>ไม่มี booking ที่ยังไม่ยกเลิก ทับช่วงนั้น</td></tr>
  <tr><td>Q2</td><td>แต่ละบริษัทเหลือ credit เท่าไร</td><td>ผลรวมทุกบรรทัดในสมุดบัญชีของบริษัทนั้น</td></tr>
  <tr><td>Q3</td><td>แต่ละห้องถูกใช้กี่เปอร์เซ็นต์ต่อสัปดาห์</td><td>ชั่วโมงที่ถูกจอง (เฉพาะที่ไม่ยกเลิก) ÷ ชั่วโมงที่สาขาเปิด ในสัปดาห์ จ.–อา. ตามเวลาท้องถิ่น</td></tr>
  <tr><td>Q4</td><td>ใครจองแล้วไม่มา</td><td>booking ที่ไม่ยกเลิกและจบไปแล้ว ซึ่งไม่มี event ประตูหรือ Wi-Fi ของคนนั้นที่สาขานั้นใกล้เวลาจอง (ดู 3.3)</td></tr>
  <tr><td>Q5</td><td>รายได้แต่ละสาขา เป็นเงินท้องถิ่นและ USD</td><td>เงินที่รับเข้ามาจริง × อัตราแลกเปลี่ยน</td></tr>
  <tr><td>Q6</td><td>บริษัทไหน credit ใกล้หมด</td><td>เหลือใช้ได้ไม่ถึง 7 วัน ถ้าใช้ในอัตราเฉลี่ยของ 30 วันที่ผ่านมา (สุทธิหลังหักเงินคืน)</td></tr>
  <tr><td>Q7</td><td>amenity ไหนถูกใช้มากที่สุด</td><td>ชั่วโมงที่ห้องที่มี amenity นั้นถูกจอง (เป็นตัวแทนการใช้ ไม่ได้วัดว่าเปิดเครื่องจริง)</td></tr>
  <tr><td>Q8</td><td>จองนานเฉลี่ยเท่าไร แยกตามขนาดห้อง</td><td>เฉลี่ยของ booking ห้องประชุมที่ไม่ยกเลิก จัดกลุ่มตามจำนวนที่นั่ง</td></tr>
</table>

<h3>3.3 ข้อที่เข้าใจยาก: Q4 "จองแล้วไม่มา"</h3>
<p><b>ปัญหา:</b> ระบบเราไม่มีปุ่ม check-in และไม่มีตาราง check-in มีแค่ log แบบนี้:</p>
{code('''member 1 แตะประตู   Bangkok   09:50
member 1 ต่อ Wi-Fi  Bangkok   10:05''')}
<p><b>ขั้นแรก เลือก booking ที่จะตรวจ:</b> เฉพาะที่ยังไม่ยกเลิก<b>และจบไปแล้ว</b> booking ของพรุ่งนี้ยังไม่ถูกนับ เพราะยังไม่ถึงเวลามา</p>
<p><b>ขั้นที่สอง กฎที่ทีมตั้งเอง {T}:</b> booking หนึ่งรายการนับว่า "มาแล้ว" ถ้าเจอ event ที่ผ่าน<b>ครบ 3 ข้อ</b></p>
<ol>
  <li>เป็นของ<b>คนเดียวกัน</b>กับที่จอง</li>
  <li>เกิดที่<b>สาขาเดียวกัน</b>กับห้องที่จอง</li>
  <li>เวลาอยู่ใน<b>ช่วงใกล้ๆ booking</b> คือตั้งแต่ 15 นาทีก่อนเริ่มจนถึงเวลาจบ (ช่วงนี้เรียกว่า "หน้าต่างเวลา")</li>
</ol>
{tl_q4}
<table>
  <tr><th><b>Ann</b> จองห้องที่ Bangkok 10:00–11:00 · event ที่เจอ</th><th>ผล</th><th>เพราะ</th></tr>
  <tr><td>บัตรของ <b>Ann</b> แตะประตู Bangkok 09:50</td><td class="ok">มา</td><td>ผ่านครบ 3 ข้อ</td></tr>
  <tr><td>บัตรของ <b>Bob</b> แตะประตู Bangkok 09:50</td><td class="bad">ไม่นับ</td><td>คนละคน (ข้อ 1)</td></tr>
  <tr><td>บัตรของ <b>Ann</b> แตะประตู Singapore 10:30</td><td class="bad">ไม่นับ</td><td>ผิดสาขา (ข้อ 2)</td></tr>
  <tr><td>บัตรของ <b>Ann</b> แตะประตู Bangkok 09:40</td><td class="bad">ไม่นับ</td><td>ก่อน 09:45 จึงอยู่นอกหน้าต่าง (ข้อ 3)</td></tr>
  <tr><td>มือถือของ <b>Ann</b> ต่อ Wi-Fi Bangkok 10:05 (ไม่ได้แตะประตู)</td><td class="ok">มา</td><td>Wi-Fi ก็นับ ขอแค่มีอย่างใดอย่างหนึ่ง</td></tr>
</table>
<p><b>สิ่งที่กฎนี้พิสูจน์ได้จริง:</b> event บอกว่า Ann <b>มาที่สาขา</b>ช่วงเวลานั้น ไม่ได้บอกว่าเข้าห้องที่จอง ผลของ Q4 จึงเป็นการอนุมาน ไม่ใช่หลักฐานเด็ดขาด</p>
<p><b>ทำไมต้องใช้ทั้งประตูและ Wi-Fi:</b> แหล่งเดียวมีจุดบอด คนที่เดินตามเพื่อนเข้ามาจะไม่ได้แตะบัตร คนที่ใช้เน็ตมือถือจะไม่ต่อ Wi-Fi ใช้สองแหล่งจึงช่วยปิดจุดบอดของกันและกัน ข้อนี้เป็นเหตุผลตอนออกแบบ ยังไม่มีข้อมูลจริงมายืนยัน {M}</p>
<div class="warn"><b>จุดอ่อนที่ยังรอทีมตัดสิน:</b> 15 นาทีเป็นตัวเลขที่ทีมเลือกเอง ถ้าคนหนึ่งมาถึง 09:40 แล้วนั่งรอในตึกโดยไม่แตะอะไรอีกเลย กฎนี้จะบอกว่าเขาไม่มา ซึ่งผิด (เรียกว่า false negative) ถ้าขยายเป็น 60 นาทีจะลดปัญหานี้ แต่ก็มีราคา: คนที่แวะมาตอนเช้าแล้วกลับไปก่อนถึงเวลาจอง จะถูกนับว่ามา (false positive) ถ้าเปลี่ยน ต้องแก้ทั้ง D1, query ของ Q4 และ test ไปพร้อมกัน หรือเก็บไว้ถามอาจารย์ก่อน</div>
{check("booking ของ Ann เป็นพรุ่งนี้ 10:00–11:00 วันนี้ยังไม่มี event ของ Ann เลย ถ้ารัน Q4 วันนี้ Ann จะติดรายชื่อ \"จองแล้วไม่มา\" ไหม",
       "<p>ไม่ติด เพราะ booking นั้นยังไม่จบ จึงไม่ผ่านขั้นแรก (เลือกเฉพาะ booking ที่จบไปแล้ว) ถ้าลืมขั้นนี้ ทุก booking ในอนาคตจะดูเหมือนคนไม่มา</p>")}

<h3>3.4 อีก 4 ข้อที่ต้องตกลงวิธีนับ</h3>
<p><b>Q3 ใช้ห้องกี่เปอร์เซ็นต์:</b> นับเฉพาะ booking ที่ไม่ยกเลิก และต้องมีตัวหาร คือชั่วโมงที่สาขาเปิด เราจึงเพิ่มเวลาเปิด-ปิดไว้ใน <code>location</code> ตัวอย่างจากข้อมูลทดสอบ {R}: Room 4 ที่ Barcelona สัปดาห์ 30 พ.ย. ถูกจอง 21 ชั่วโมง สาขาเปิด 12 ชั่วโมง × 7 วัน = 84 ชั่วโมง → 21 ÷ 84 = <b>25%</b> · และ "สัปดาห์" นับตามเวลาท้องถิ่นของสาขา ไม่ใช่เวลา UTC</p>
<p><b>Q5 รายได้:</b> นับเงินที่<b>รับเข้ามาจริง</b> {T} การจ่ายบัตรของ Chai นับให้สาขาของห้องที่จอง ส่วนการซื้อ plan ของ Acme นับให้สาขาที่ขาย (Bangkok) แม้ Acme จะไปใช้ credit ที่ Singapore ก็ตาม ข้อนี้ควรถามอาจารย์มากที่สุด · ตอนแปลงเป็น USD ใช้ "อัตราล่าสุดที่วันนั้นหรือก่อนวันนั้น" (ตามวันท้องถิ่นของสาขา) เพราะบางวัน เช่นเสาร์-อาทิตย์ อาจไม่มีอัตราประกาศ ในข้อมูลทดสอบ เงินที่จ่ายวันเสาร์จึงใช้อัตราของวันศุกร์ {R}</p>
<p><b>Q6 credit ใกล้หมด:</b> ถ้าตั้งเกณฑ์ตายตัว เช่น "เหลือไม่ถึง 50" จะไม่ยุติธรรม บริษัทเล็กที่ใช้วันละ 5 ยังอยู่ได้อีก 10 วัน แต่บริษัทใหญ่ที่ใช้วันละ 500 จะหมดก่อนเที่ยง เราจึงนับเป็น<b>จำนวนวันที่เหลือ</b> = ยอดคงเหลือ ÷ ใช้ต่อวัน (เฉลี่ย 30 วัน แบบสุทธิ คือหักเงินคืนจากการยกเลิกออกแล้ว) แล้วแจ้งเตือนเมื่อเหลือไม่ถึง 7 วัน {T} ตัวอย่าง {R}: Ember เหลือ 216 ใช้วันละ 37 → 216 ÷ 37 ≈ <b>5.8 วัน</b> จึงติดรายชื่อ</p>
<p><b>Q7 amenity:</b> นับจากชั่วโมงที่ห้องซึ่งมี amenity นั้นถูกจอง (booking ที่ไม่ยกเลิก) <b>ตัวอย่าง:</b> Room 6 มี projector และถูกจอง 2 ชั่วโมง → projector ได้ 2 ชั่วโมง · ถ้า Room 6 มี projector 2 ตัว (<code>quantity</code> = 2) ก็ยังได้ 2 ชั่วโมง ไม่ใช่ 4 เพราะนับชั่วโมงของห้อง ไม่ใช่ของเครื่อง · shower กับ café อยู่ระดับสาขา ในข้อมูลไม่มีอะไรบอกว่าใครใช้ จึงได้ 0 และไม่ติดอันดับ (สมมติฐานข้อ 5) ตัวเลขนี้จึงเป็น<b>ตัวแทน</b>ของการใช้ ไม่ใช่การวัดว่าเปิดเครื่องจริง</p>

<h3>3.5 ตัวเลข: ประมาณเอง แต่ต้องมีที่มา</h3>
<p>brief ไม่ได้ให้ตัวเลขมา ทีมจึงประมาณเอง {T} หลักการเดียวกับ Lab 10 คือ<b>จดวิธีคิดไว้ข้างตัวเลขทุกตัว</b> ให้คนอื่นเถียงที่วิธีคิดได้ {N}</p>
<table>
  <tr><th>ตัวเลข</th><th>คิดยังไง</th><th>ผล</th></tr>
  <tr><td>booking</td><td>ห้องประชุม 60 ห้อง × 5 ครั้ง + โต๊ะ 1,200 ครั้ง ต่อวัน</td><td>~1,500 ต่อวัน ≈ 550,000 ต่อปี</td></tr>
  <tr><td>event ประตูและ Wi-Fi</td><td>คนมา ~1,300 คนต่อวัน × ~9 event ต่อคน</td><td>~12,000 ต่อวัน ≈ 4.4 ล้านต่อปี <b>(ตารางใหญ่สุด)</b></td></tr>
  <tr><td>การค้นหาห้อง</td><td>~5 ครั้งต่อ booking = ~7,500 ต่อวัน · สมมติว่า 1/4 ของทั้งวันอยู่ในชั่วโมง 08:30–09:30: 1,875 ÷ 3,600 วินาที</td><td>~0.5 ครั้งต่อวินาที (ประมาณสูงไว้ เพราะนับเหมือน 3 สาขาพีคพร้อมกัน ทั้งที่เช้าของ Barcelona มาทีหลัง Bangkok หลายชั่วโมง) · ออกแบบเผื่อไว้ 10 = 20 เท่า ทีมเลือกเอง {T}</td></tr>
  <tr><td>การเขียน</td><td>booking ~1,500 + event ~12,000 = ~13,500 ต่อวัน · ถ้าเฉลี่ยใน 12 ชั่วโมงเปิด ≈ 0.3 ต่อวินาที</td><td>ช่วงพีคไม่ถึง 10 ต่อวินาที</td></tr>
  <tr><td>ขนาดข้อมูล</td><td>~5.5 ล้านแถวต่อปี (booking + event + บรรทัด credit + การจ่ายเงิน) × 100–200 byte</td><td>~0.6–1.1 GB ต่อปี · วัดจริงจากขนาดแถวใน seed ได้ 0.55 GB {R} (D5)</td></tr>
</table>
<p><b>เอาไปใช้ทำอะไร:</b> ใบแล็บ S10 บอกว่า Postgres เครื่องเดียวรับได้ "หลักพัน writes ต่อวินาที" และ "หลักร้อย GB" {N} เทียบทีละตัว: writes ของเราช่วงพีคไม่ถึง 10 ครั้งต่อวินาที (ต่ำกว่าหลักพันอย่างน้อยราว 100 เท่า) · ข้อมูลโตปีละราว 1 GB ถ้าเก็บ event 2 ปีและ booking 7 ปีตาม D1 รวมแล้วก็ยังแค่หลักไม่กี่ GB (ต่ำกว่าหลักร้อย GB อย่างน้อยราว 100 เท่า) ตัวเลขชุดนี้จะเป็นหลักฐานหลักของ <b>ADR</b> (Architecture Decision Record คือเอกสาร D5 ที่บันทึกการตัดสินใจเรื่องโครงสร้างระบบหนึ่งเรื่อง พร้อมทางเลือกและเหตุผล) ว่าทำไม "Postgres ตัวเดียวพอ" นี่คือความหมายของคำว่า "non-functional needs drive later decisions"</p>
<p><b>ความสดของข้อมูล</b> ก็ต้องเขียนไว้: ห้องว่างและยอด credit ต้อง<b>ถูกต้องตอนนี้</b> ส่วนรายงาน (Q3, Q5, Q7, Q8) ช้าได้ 24 ชั่วโมง</p>
{check("ถ้า DeskNest ขยายเป็น 30 สาขา (10 เท่า) event ประตู<b>และ</b> Wi-Fi รวมกันต่อปีจะเป็นเท่าไร และยังต่ำกว่ากฎของใบแล็บไหม",
       "<p>4.4 ล้าน × 10 = ประมาณ 44 ล้านแถวต่อปี × 100–200 byte ≈ 4.4–8.8 GB ต่อปี เก็บ 2 ปีก็ราว 9–18 GB ยังต่ำกว่า \"หลักร้อย GB\" ส่วน writes ช่วงพีคก็น่าจะเป็นหลักสิบต่อวินาที ยังต่ำกว่า \"หลักพัน\" ทั้งหมดนี้เป็นการประมาณ ไม่ได้วัดจริง ประโยคนี้เอาไปใส่ ADR ส่วน \"เมื่อไหร่ต้องกลับมาทบทวน\" ได้</p>")}

<h3>3.6 สมมติฐาน 5 ข้อ (เอาไปยืนยันกับอาจารย์)</h3>
<ol>
  <li>โต๊ะแต่ละตัวคือ space หนึ่งแถว จอง hot desk = ระบบเลือกโต๊ะว่างให้หนึ่งตัว</li>
  <li>พนักงานบริษัทจ่ายด้วย credit ของบริษัท สมาชิกรายบุคคลจ่ายบัตร</li>
  <li>รายได้นับที่ที่รับเงิน (บัตร → สาขาของห้อง · plan/เติม credit → สาขาที่ขาย) <b>ข้อนี้ถามอาจารย์ก่อน</b></li>
  <li>ทุกสาขาเปิดเวลาเดิมทุกวัน (เราใช้ 08:00–20:00)</li>
  <li>Q7 จัดอันดับเฉพาะอุปกรณ์ในห้อง amenity ระดับสาขาไม่มีข้อมูลการใช้</li>
</ol>
"""

# ============================================================ 4. D2
tl_overlap = timeline(
    [(25, 25, 4, "#0969da", "Ann 10:00–11:00 (มีอยู่แล้ว)"),
     (37.5, 25, 38, "#cf222e", "Bob 10:30–11:30 ✗ ทับ"),
     (50, 25, 72, "#1a7f37", "Cee 11:00–12:00 ✓ ต่อกันพอดี"),
     (25, 25, 106, "#8c959f", "Dan 10:00–11:00 ยกเลิกแล้ว · ไม่นับ")],
    [(0, "09:00"), (25, "10:00"), (50, "11:00"), (75, "12:00"), (100, "13:00")], 140)

part4 = f"""
<h2 id="d2">4. D2: กฎในฐานข้อมูล</h2>
<div class="one">D2 คือตาราง 14 ตัว และกฎที่ทำให้ข้อมูลผิดๆ เข้าไปไม่ได้ ส่วนที่สำคัญที่สุดคือกฎของ critical write สองข้อ: ห้ามจองซ้อน และ credit ห้ามติดลบ</div>
<p>เกณฑ์ D2 (20 คะแนน) {B}: "Runs without errors; correct keys and relationships; constraints enforce the business rules; 3NF or a justified deviation" และถ้า <code>schema.sql</code> รันบนฐานข้อมูลเปล่าไม่ผ่าน หัก 10 คะแนน</p>

<h3>4.1 กฎ 5 ชนิดที่ brief ขอ</h3>
<table>
  <tr><th>ชนิด</th><th>กันอะไร</th><th>ตัวอย่าง</th></tr>
  <tr><td><code>PRIMARY KEY</code></td><td>ค่า key ซ้ำ (แต่ละแถวมีตัวระบุไม่ซ้ำกัน)</td><td><code>booking_id</code> ไม่มีทางซ้ำ</td></tr>
  <tr><td><code>FOREIGN KEY</code></td><td>อ้างถึงของที่ไม่มีอยู่จริง</td><td>จองห้องที่ไม่มีจริงไม่ได้</td></tr>
  <tr><td><code>NOT NULL</code></td><td>ข้อมูลที่ต้องมีแต่หายไป</td><td>booking ต้องมีเวลาเริ่ม · (<code>member.company_id</code> ตั้งใจให้ว่างได้ = สมาชิกรายบุคคล)</td></tr>
  <tr><td><code>UNIQUE</code></td><td>ค่าที่ห้ามซ้ำ</td><td>อีเมลซ้ำไม่ได้ · สาขาเดียวกันมีสองห้องชื่อเดียวกันไม่ได้</td></tr>
  <tr><td><code>CHECK</code></td><td>ค่าผิดกฎในแถวเดียว</td><td>credit ≥ 0 · เวลาจบหลังเวลาเริ่ม · โต๊ะต้องนั่งได้ 1 คน</td></tr>
</table>
<p>CHECK มองเห็น<b>ทีละแถว</b> จึงกันการจองซ้อนไม่ได้ เพราะการจองซ้อนต้องเทียบข้ามแถว ข้อนี้จึงต้องใช้กฎชนิดที่ 6 คือ <code>EXCLUDE</code> ในหัวข้อถัดไป</p>

<h3>4.2 critical write ข้อ 1: ห้ามจองซ้อน</h3>
<p><b>ทำไม UNIQUE ไม่พอ:</b> <code>UNIQUE (space_id, starts_at)</code> กันได้แค่สองแถวที่<b>เริ่มเวลาเดียวกันเป๊ะ</b> ของ Ann เริ่ม 10:00 ของ Bob เริ่ม 10:30 ซึ่งไม่เท่ากัน UNIQUE จึงปล่อยผ่าน ทั้งที่ทับกันอยู่ครึ่งชั่วโมง คู่มือ Postgres พูดไว้ตรงๆ ว่า UNIQUE "is usually unsuitable for range types. Instead, an exclusion constraint is often more appropriate" {C}</p>
<p><b>ไอเดีย:</b> มองแต่ละ booking เป็น<b>ก้อนเวลาหนึ่งก้อน</b> แล้วตั้งกฎว่า "ห้องเดียวกัน ก้อนเวลาห้ามทับกัน"</p>
{tl_overlap}
<p>บรรทัดที่ทำเรื่องนี้ใน schema คือ:</p>
{code('''CONSTRAINT booking_no_overlap EXCLUDE USING gist (
    space_id WITH =,
    tstzrange(starts_at, ends_at, '[)') WITH &&
) WHERE (status = 'confirmed')''')}
<table>
  <tr><th>ชิ้น</th><th>อ่านว่า</th></tr>
  <tr><td><code>tstzrange(starts_at, ends_at, '[)')</code></td><td>รวมเวลาเริ่มกับเวลาจบเป็นก้อนเวลาก้อนเดียว · <code>'[)'</code> = นับจุดเริ่ม แต่<b>ไม่นับจุดจบ</b> จึงจองต่อกันพอดีได้ (Cee เริ่ม 11:00 ตอนที่ Ann จบ 11:00)</td></tr>
  <tr><td><code>space_id WITH =</code></td><td>เงื่อนไขแรก: ห้องเดียวกัน</td></tr>
  <tr><td><code>… WITH &amp;&amp;</code></td><td>เงื่อนไขที่สอง: ก้อนเวลาทับกัน (<code>&amp;&amp;</code> = "overlap" {C})</td></tr>
  <tr><td><code>EXCLUDE</code></td><td>ห้ามมีสองแถวที่เงื่อนไข<b>ทั้งสองข้อเป็นจริงพร้อมกัน</b> ห้องต่างกันเวลาทับได้ แต่ห้องเดียวกันเวลาห้ามทับ</td></tr>
  <tr><td><code>WHERE (status = 'confirmed')</code></td><td>นับเฉพาะ booking ที่ยังไม่ยกเลิก (Dan ยกเลิกแล้ว จึงไม่บังช่วงนั้น)</td></tr>
  <tr><td><code>USING gist</code> + <code>btree_gist</code></td><td>EXCLUDE ทำงานผ่าน index ชนิด GiST ซึ่งรู้จัก <code>&amp;&amp;</code> แต่ไม่รู้จัก <code>=</code> ของตัวเลข extension <code>btree_gist</code> สอนเรื่อง <code>=</code> ให้ คู่มือมีตัวอย่างห้องประชุมแบบนี้เลย {C}</td></tr>
</table>
<p><b>ผลทดสอบ {R}:</b> จองทับ → ถูกปฏิเสธ · จองต่อกันพอดี → ผ่าน · จองทับ booking ที่ยกเลิกแล้ว → ผ่าน · เปลี่ยน booking ที่ยกเลิกแล้วกลับมาทับของใหม่ → ถูกปฏิเสธ</p>
<p><b>ทำไมดีกว่าเช็กในแอป:</b> ถ้าแอปต้องเช็กเองว่า "ว่างไหม แล้วค่อยจอง" ทุกส่วนของโค้ดที่เขียน booking ต้องจำทำให้ครบ ถ้ามีส่วนเดียวที่ลืม ก็จองซ้อนได้ แต่กฎในฐานข้อมูลใช้กับ<b>ทุกคน</b> ไม่ว่าจะเขียนผ่านแอป psql หรือ script สร้างข้อมูล · ส่วนกรณีที่สองคนกดจองพร้อมกันเป๊ะ คนที่สองต้องรอให้คนแรกจบก่อน ถ้าคนแรก commit คนที่สองจะได้ error ถ้าคนแรกยกเลิก (rollback) คนที่สองจะจองได้ {M} เรื่องนี้ D4 จะทดสอบจริงด้วยสอง session</p>
{check("Room 4 มี booking 14:00–16:00 อยู่แล้ว ถ้าจะจอง 13:00–14:00, 15:59–17:00 และ 16:00–16:30 อันไหนผ่าน",
       "<p>13:00–14:00 <span class='ok'>ผ่าน</span> (จบ 14:00 พอดี ซึ่งไม่นับ) · 15:59–17:00 <span class='bad'>ไม่ผ่าน</span> (ทับ 1 นาที) · 16:00–16:30 <span class='ok'>ผ่าน</span> (ต่อกันพอดี)</p>")}

<h3>4.3 critical write ข้อ 2: credit ห้ามติดลบ</h3>
<p><b>เริ่มจากที่เคยทำใน Lab 5:</b> ตาราง wallets มี <code>CHECK (balance &gt;= 0)</code> พอสั่ง <code>UPDATE wallets SET balance = balance - 120</code> แล้วเงินไม่พอ ฐานข้อมูลจะปฏิเสธ {N} ของเราคือ <code>company.credit_balance</code> ที่มี CHECK แบบเดียวกัน</p>
<p><b>ที่เพิ่มเข้ามาคือสมุดบัญชี (ledger):</b> ยอดคงเหลืออย่างเดียวไม่บอกว่ายอดมาจากไหน เราจึงเก็บทุกการเข้าออกเป็นบรรทัดใน <code>credit_transaction</code> เหมือน statement ธนาคาร ส่วนยอดใน <code>company</code> คือ "ผลรวมของทุกบรรทัด" ที่ฐานข้อมูลคำนวณให้เอง</p>
<p><b>ใครอัปเดตยอด:</b> <b>trigger</b> คือโค้ดที่ฐานข้อมูลรันเองทุกครั้งที่มีบรรทัดใหม่ สไลด์ S5 บอกว่ากฎที่ต้องดูสองตาราง ("Order total = sum of its lines") ต้องใช้ "a trigger or app code" {N} เราเลือก trigger</p>
<div class="flow">
  <div class="box"><b>1. เพิ่มบรรทัด</b>Acme จองห้อง: −20</div><div class="arrow">→</div>
  <div class="box"><b>2. trigger ทำงาน</b>ยอด = 15 + (−20)</div><div class="arrow">→</div>
  <div class="box"><b>3. CHECK</b>−5 ติดลบ ✗</div><div class="arrow">→</div>
  <div class="box"><b>4. ยกเลิกทั้งหมด</b>บรรทัดไม่ถูกบันทึก ยอดยังเป็น 15</div>
</div>
<p>ขั้นที่ 4 เกิดขึ้นได้เพราะ trigger ทำงาน<b>ใน transaction เดียวกัน</b>กับการเพิ่มบรรทัด ถ้าส่วนใดล้ม ทั้งหมดก็ล้มด้วย (atomicity จาก S5) {N} ทดสอบแล้วว่าไม่มีอะไรค้างครึ่งทาง {R}</p>
<p><b>ห้ามแก้หรือลบบรรทัดเก่า (append-only):</b> trigger อีกตัวปฏิเสธการแก้และการลบ {R} ถ้าบันทึกผิด ให้เพิ่มบรรทัด "adjustment" มาแก้ เหมือนธนาคารที่ไม่ลบรายการ แต่ลงรายการกลับ</p>
<p><b>ยอด = ผลรวมของสมุด จริงเมื่อไร (ต้องพูดให้แม่น):</b> จริง<b>ตราบใดที่ยอดเปลี่ยนผ่านการเพิ่มบรรทัดในสมุดเท่านั้น</b> schema ตอนนี้ยังไม่กันคนที่สั่ง <code>UPDATE company SET credit_balance = 500</code> ตรงๆ หรือสร้างบริษัทพร้อมยอดเริ่มต้นที่ไม่ใช่ 0 ทดสอบแล้วว่าทำได้จริง ยอดเป็น 500 แต่สมุดเป็น 0 {R} (ถึงอย่างนั้นยอดก็ยังติดลบไม่ได้ เพราะ CHECK ยังอยู่) ทีมตัดสินใจ (Leo, 14 ธ.ค.) <b>ไม่เพิ่ม trigger กันใน schema</b> แต่ให้กันด้วยสิทธิ์: role ของแอปต้องไม่มีสิทธิ์แก้คอลัมน์นี้ (ทำได้เมื่อมี role ดูตอนที่ 7) และมี query ตรวจยอดเทียบกับสมุดไว้ใช้ ถ้าโดนถามตอน defence ให้ตอบตามนี้ตรงๆ</p>
<p><b>ทำไมต้องมียอดเก็บไว้ ไม่คำนวณ SUM ทุกครั้ง (เป็นทางที่ทีมเลือก ไม่ใช่ทางเดียวที่มี):</b> (1) CHECK มองเห็นทีละแถว ในแบบของเราจึงต้องมียอดอยู่ในแถวเดียวถึงจะใส่ CHECK ได้ (2) ถ้า Ann กับ Bob จองพร้อมกัน ทั้งคู่ต้องแก้แถว Acme แถวเดียวกัน คนที่สองจึงต้องรอคนแรกเสร็จก่อน แล้วค่อยคำนวณจากยอดใหม่ {M} (D4 จะทดสอบจริง) <b>ถ้าไม่มีแถวกลางนี้:</b> เริ่มจากยอด 15 ทั้ง Ann และ Bob อ่านผลรวมได้ 15 พร้อมกัน ต่างคนต่างคิดว่าพอสำหรับ 12 แล้วต่างคนต่างเพิ่มบรรทัด −12 ของตัวเอง ผลรวมจะเป็น −9 ไม่มีบรรทัดไหนถูกเขียนทับ แต่ยอดติดลบ ปัญหาแบบนี้เป็นตระกูล "อ่านแล้วค่อยเขียน" เดียวกับ lost update ใน S5 {N} แต่ชื่อเฉพาะคือ write skew {M}</p>
{check("ทำไมไม่ใช้ <code>UPDATE company SET credit_balance = …</code> ตรงๆ ในแอป แล้วไม่ต้องมีสมุดบัญชี",
       "<p>ทำได้ และ CHECK ก็ยังกันติดลบได้ แต่จะไม่มีประวัติว่า credit หายไปไหน (ตอบคำถาม \"ทำไมยอดเหลือแค่นี้\" ไม่ได้) และ Q6 ต้องรู้ว่าใช้วันละเท่าไร ซึ่งต้องมาจากบรรทัดในสมุด</p>")}

<h3>4.4 twist ในตาราง: amenity</h3>
<p>สาขาหนึ่งมีหลาย amenity และ amenity หนึ่งก็อยู่ได้หลายสาขา ความสัมพันธ์แบบนี้เรียกว่า <b>many-to-many</b> ต้องมีตารางกลาง (link) คั่นไว้</p>
<table>
  <tr><th>แบบ</th><th>หน้าตา</th><th>ผล</th></tr>
  <tr><td class="bad">✗ คอลัมน์ต่อ amenity</td><td><code>has_shower</code>, <code>has_cafe</code>, …</td><td>มี amenity ใหม่ต้องแก้โครงตาราง (<code>ALTER TABLE</code>) · Q7 ต้องเขียนแยกทีละคอลัมน์</td></tr>
  <tr><td class="bad">✗ หลายค่าในช่องเดียว</td><td><code>'shower, cafe, lockers'</code></td><td>ผิด 1NF (ช่องละค่าเดียว ดูตอนที่ 5) · จะ <code>GROUP BY</code> ตาม amenity ต้องแยกข้อความออกก่อนทุกครั้ง · สะกดผิด (<code>'Cafe'</code> กับ <code>'cafe'</code>) ก็กันไม่ได้</td></tr>
  <tr><td class="bad">✗ jsonb</td><td><code>{{"shower": true}}</code></td><td>ทำได้ แต่กฎของ S8 บอกว่าถ้าใช้ใน <code>WHERE</code>/<code>JOIN</code>/<code>GROUP BY</code> หรือต้องการ FK ให้ทำเป็นคอลัมน์หรือตาราง {N} และชื่อ amenity ใน jsonb ชี้ไปหารายการกลางด้วย FK ไม่ได้</td></tr>
  <tr><td class="ok">✓ ตาราง link (ที่เลือก)</td><td><code>amenity</code> + <code>location_amenity</code> + <code>space_amenity</code></td><td>amenity ใหม่ = <code>INSERT</code> หนึ่งแถว · Q7 = <code>JOIN</code> + <code>GROUP BY</code></td></tr>
</table>
<p><code>space_amenity</code> มีคอลัมน์ <code>quantity</code> ด้วย เพราะห้องหนึ่งอาจมี projector สองตัว</p>
{check("Room 6 ที่ Bangkok ได้ projector เพิ่มเป็นตัวที่สอง ต้องแก้แถวไหน",
       "<p>แถวใน <code>space_amenity</code> ที่เป็นคู่ (Room 6 ของ Bangkok, projector) เปลี่ยน <code>quantity</code> จาก 1 เป็น 2 ไม่ต้องเพิ่มแถวใหม่ เพราะ PK <code>(space_id, amenity_id)</code> ห้ามมีคู่นี้ซ้ำ</p>")}

<h3>4.5 event ประตูและ Wi-Fi: ตารางเดียว</h3>
<p>ทั้งสองแบบมีข้อมูลหน้าตาเหมือนกัน (ใคร ที่ไหน เมื่อไร) จึงเก็บใน <code>access_event</code> ตารางเดียว แยกแหล่งด้วยคอลัมน์ <code>source</code> = <code>'door'</code> หรือ <code>'wifi'</code> Q4 จึงถามครั้งเดียวว่า "มี event อะไรก็ได้ไหม"</p>
<p><b>ประตูตึกกับ Wi-Fi ไม่ผูกกับห้อง:</b> <code>space_id</code> จึงว่างได้ (NULL) ส่วนประตูห้องประชุมใส่ <code>space_id</code> ของห้องนั้น</p>
<p><b>กันบันทึกผิดสาขา:</b> ถ้าระบุห้อง ห้องนั้นต้องอยู่สาขาเดียวกับ event ใช้ foreign key แบบสองคอลัมน์ <code>(space_id, location_id)</code> → ตาราง space ทดสอบแล้ว: "Room A ของ Bangkok ถูกเปิดที่ Singapore" ถูกปฏิเสธ ส่วน Wi-Fi ที่ไม่ระบุห้องผ่าน (FK ข้ามการตรวจเมื่อมีคอลัมน์หนึ่งเป็น NULL) {R}</p>

<h3>4.6 เงินและเวลา</h3>
<ul>
  <li><b>การจ่ายเงินมีสองแบบ:</b> จ่ายบัตรสำหรับ booking (ผูกกับ booking ไม่ต้องระบุสาขา เพราะรู้จากห้อง) หรือบริษัทซื้อ plan/เติม credit (ระบุบริษัทและสาขาที่ขาย) CHECK บังคับให้แต่ละแถวเป็นแบบใดแบบหนึ่งเท่านั้น {R}</li>
  <li><b>เงินเก็บเป็น <code>numeric</code> ไม่ใช่ <code>float</code>:</b> float เก็บเลขอย่าง 0.1 ได้ไม่ตรงเป๊ะ พอรวมกันมากๆ จะคลาด {M}</li>
  <li><b>เวลาเก็บเป็น <code>timestamptz</code>:</b> คือ "จุดเวลา" เดียวที่ทั้งโลกใช้ร่วมกัน ตอนรายงานค่อยแปลงเป็นเวลาท้องถิ่นของสาขา ใน S2 อาจารย์ยกตัวอย่างว่าออเดอร์วันอังคารที่ Bangkok กลายเป็นวันจันทร์ถ้าดูเป็นเวลา UTC {N}</li>
  <li><b>ยังไม่ใส่ index เพิ่มเพื่อความเร็ว:</b> D3 ต้องโชว์ <code>EXPLAIN ANALYZE</code> "ก่อนและหลัง" ใส่ index ของ 2 query ที่สำคัญที่สุด {B} ทีมจึงเก็บ index เพื่อความเร็วไว้ทำตอน D3 เพื่อให้วัดได้สะดวก (index ที่ key และกฎสร้างให้ เช่น PK, UNIQUE, EXCLUDE มีอยู่แล้ว)</li>
</ul>
"""

# ============================================================ 5. normal form
part5 = f"""
<h2 id="nf">5. Normal form แบบภาษาคน</h2>
<div class="one">หลักเดียว: <b>ข้อเท็จจริงหนึ่งอย่าง เก็บไว้ที่เดียว</b> ถ้าเก็บสองที่ วันหนึ่งจะมีคนแก้แค่ที่เดียว แล้วข้อมูลก็ขัดกันเอง</div>
<p><b>ตัวอย่างจากร่างแรกของเราเอง:</b> ร่างแรกเก็บราคาที่ Ann จ่ายไว้ทั้งใน <code>booking</code> และในสมุดบัญชี credit ถ้าวันหนึ่งคืนเงินแล้วแก้แค่ที่เดียว สองที่ก็จะบอกตัวเลขไม่ตรงกัน ฉบับนี้จึงตัดราคาออกจาก booking ให้เหลือที่เดียว ปัญหาแบบนี้คือ update anomaly ที่เรียนใน S3 {N}</p>

<h3>5.1 สามระดับ (นิยามจากตำรา Watt &amp; Eng {C})</h3>
<table>
  <tr><th>ระดับ</th><th>ภาษาคน</th><th>ตัวอย่างใน DeskNest</th></tr>
  <tr><td>1NF</td><td>ช่องละค่าเดียว ("only single values … no repeating groups")</td><td>amenity ไม่ได้เขียนรวมไว้ในช่องเดียว แต่แยกเป็นแถวในตาราง link</td></tr>
  <tr><td>2NF</td><td>ถ้า key มีหลายคอลัมน์ คอลัมน์อื่นต้องขึ้นกับ key <b>ทั้งชุด</b> ไม่ใช่แค่ครึ่งเดียว</td><td><code>space_amenity</code>: <code>quantity</code> ขึ้นกับทั้ง "ห้องไหน" และ "อุปกรณ์อะไร"</td></tr>
  <tr><td>3NF</td><td>คอลัมน์ที่ไม่ใช่ key ห้ามขึ้นกับคอลัมน์อื่นที่ไม่ใช่ key ("a non-key attribute may not be functionally dependent on another non-key attribute")</td><td>booking ไม่เก็บ <code>location_id</code> เพราะสาขารู้ได้จากห้อง (booking → ห้อง → สาขา) ถ้าเก็บไว้ สาขาจะขึ้นกับ <code>space_id</code> ซึ่งไม่ใช่ key ของ booking</td></tr>
</table>
<p>ทางลัดจากตำรา Watt &amp; Eng: ตารางที่อยู่ใน 1NF และ primary key มีคอลัมน์เดียว ผ่าน 2NF อัตโนมัติ {C} (นิยามเต็มใน Elmasri ต้องดู candidate key ทุกตัว แต่ในตารางของเราไม่มี candidate key ไหนที่มีคอลัมน์ขึ้นกับแค่บางส่วน) ใน 14 ตารางของเรามีแค่ 3 ตัวที่ primary key เป็นหลายคอลัมน์: <code>location_amenity</code>, <code>space_amenity</code>, <code>exchange_rate</code></p>

<h3>5.2 ข้อยกเว้นที่ตั้งใจ: ยอด credit</h3>
<p><code>company.credit_balance</code> เป็นค่าที่คำนวณได้ (ผลรวมของสมุดบัญชี) แต่เราเก็บไว้ด้วยเหตุผลในหัวข้อ 4.3 ตำรายอมรับการทำแบบนี้ เรียกว่า "controlled redundancy … This is known as denormalization" {C} โดยมีเงื่อนไขว่าต้องมีวิธีรักษาให้ถูก ของเราคือ trigger ใน transaction เดียวกัน + ห้ามแก้หรือลบสมุด + query ตรวจยอด (ทดสอบแล้ว: ยอด = ผลรวมสมุด) {R} และต้องบอกช่องโหว่ที่ยังเหลือด้วย คือการแก้ยอดตรงๆ (หัวข้อ 4.3) ตำราก็มีตัวอย่างเดียวกัน คือยอดเงินเดือนรวม <code>Total_sal</code> ที่ใช้ trigger ดูแล (Elmasri &amp; Navathe §26.1.1) {C}</p>

<h3>5.3 ที่ยอมให้ซ้ำนิดหน่อย (พร้อมเหตุผล)</h3>
<ul>
  <li><code>access_event.location_id</code> ซ้ำกับสาขาของห้อง เมื่อมีการระบุห้อง แต่ event ประตูตึกกับ Wi-Fi ไม่มีห้อง จึงต้องมีคอลัมน์นี้อยู่แล้ว และ FK สองคอลัมน์ (4.5) ทำให้สองค่านี้ขัดกันไม่ได้</li>
  <li><code>location.currency_code</code> ขึ้นกับประเทศ (เป็นกฎที่ทีมสมมติสำหรับ 3 ประเทศนี้ ในโลกจริงไม่ได้เป็นแบบนี้ทุกประเทศ) ตามตำราถือเป็น transitive dependency แต่มีแค่ 3 สาขาที่ไม่เคยเปลี่ยน ถ้าแยกเป็นตารางประเทศ ก็แค่ทำให้ Q5 ต้อง join เพิ่มโดยไม่ได้ลดความเสี่ยงจริง</li>
</ul>

<h3>5.4 สิ่งที่ schema ยังบังคับไม่ได้ (ต้องพูดเองก่อนโดนถาม)</h3>
<ul>
  <li><b>booking ต้องอยู่ในเวลาเปิดของสาขา: ยังไม่มีอะไรบังคับ</b> กฎ "ไม่เกิน 12 ชั่วโมง" ไม่พอ: จอง 19:00–21:00 แค่ 2 ชั่วโมงผ่าน CHECK แต่เลยเวลาปิด 20:00 · ทีมลองแล้วว่า booking ตอนตี 3 ใส่ได้จริง (<code>defence-notes.md</code>) · <code>checks.sql</code> แค่พิสูจน์ว่าข้อมูลของเราไม่ผิดกฎ ไม่ได้แปลว่าฐานข้อมูลกันไว้ · ต้นแบบ trigger ที่บังคับได้อยู่ใน <code>work/ai-pair-s12/3-fixed-migration.sql</code> แต่ยังไม่ได้ใส่ใน D2</li>
  <li>บริษัทที่จ่ายต้องเป็นบริษัทของคนที่จอง · สมาชิกรายบุคคลจ่ายด้วย credit ไม่ได้: ถ้าจองผ่าน D4 หรือ <code>book_space()</code> จะถูกเสมอ เพราะดึงบริษัทจาก <code>member</code> เอง แต่ owner ที่ INSERT ตรงยังใส่ผิดได้</li>
  <li>booking หนึ่งจ่ายได้ครั้งเดียว ด้วยวิธีเดียว: partial UNIQUE กันการหัก credit ซ้ำและจ่ายบัตรซ้ำได้ แต่ถ้า booking เดียวมีทั้งบรรทัดหัก credit <b>และ</b>การจ่ายบัตร D2 ยังยอมให้ผ่าน</li>
</ul>
<p>ทั้งสามข้อต้องเทียบข้ามตาราง CHECK มองได้แค่แถวเดียวจึงทำไม่ได้ ต้องใช้ trigger หรือให้ทุกการเขียนผ่านฟังก์ชัน การบอกตรงๆ ว่า schema กันอะไรไม่ได้ ดีกว่าทำเป็นว่ากันได้ทุกอย่าง</p>
{check("ทำไม <code>booking.company_id</code> (บริษัทที่จ่าย) ถึงถูกตัดออกจากร่างแรก",
       "<p>เพราะข้อเท็จจริง \"บริษัทไหนจ่าย booking นี้\" มีอยู่แล้วในสมุดบัญชี (บรรทัดหักเงินของ booking นั้นมี company_id) ถ้าเก็บสองที่ วันหนึ่งอาจไม่ตรงกัน ถ้าต้องใช้ก็ join เอา</p>")}
"""

# ============================================================ 6. proof
part6 = f"""
<h2 id="proof">6. หลักฐานว่าใช้ได้จริง</h2>
<div class="one">schema รันผ่านบนฐานข้อมูลเปล่า การทดสอบ 24 รายการผ่านหมด แผนผัง DBML ตรงกับ schema ทั้ง 8 คำถามมี query ที่สองตรวจคำตอบใน D3 และการทดสอบสิทธิ์ 44 รายการผ่านหมด</div>
<p>ทั้งหมดนี้รันบน PostgreSQL 17.12 ใน Docker วันนี้ {R} ซึ่งเป็นเวอร์ชันเดียวกับ Supabase ของ Leo (บันทึกไว้ใน <code>CLAUDE.md</code> ของ workspace CS206)</p>
<table>
  <tr><th>ตรวจอะไร</th><th>ผล</th></tr>
  <tr><td>schema + การทดสอบ 24 รายการ (ข้อ 1–23 และ 5b ใน <code>work/d2-rule-tests.sql</code>)</td><td class="ok">PASS ทั้ง 24 · test ที่คาดว่าจะถูกปฏิเสธจะดักเฉพาะ error ชนิดนั้น ถ้าได้ชนิดอื่น การรันจะหยุดทันที</td></tr>
  <tr><td>DBML กับ schema (<code>work/dbml-vs-schema.py</code>, ผลใน <code>.out.txt</code>)</td><td class="ok">14 ตาราง, 69 คอลัมน์ (พร้อมชนิดข้อมูล), 20 คอลัมน์ FK ไม่ซ้ำกัน ตรงกันหมด</td></tr>
  <tr><td>8 คำถามบนข้อมูลทดสอบ 1,008 booking (<code>work/questions-check.sql</code>)</td><td>รันได้และมีผลทุกข้อ (ข้อมูลชุดเล็กตอนทำ D2)</td></tr>
  <tr><td>D3: ข้อมูล 46,553 booking ใน 91 วัน (<code>D3_data_queries/</code>)</td><td class="ok">invariant 7 ข้อได้ 0 ทุกข้อ · ทั้ง 8 คำถามมี query ที่สองที่ได้ตัวเลขเดียวกันด้วยวิธีอื่น · ตัวตรวจจับคำตอบผิดของเราเองได้ 2 ข้อ (Q6 และ Q3)</td></tr>
  <tr><td>สิทธิ์ (<code>work/access-tests.sql</code>)</td><td class="ok">PASS ทั้ง 44 · ทุก test ทำใน transaction แล้ว rollback · error ที่คาดว่าจะเจอถูกตรวจชนิดด้วย · หลังใส่สิทธิ์ ผลของ D3 ยังเหมือนเดิมทุกตัวอักษร</td></tr>
</table>
<p><b>ข้อมูลทดสอบไม่ใช่ D3:</b> ใช้แค่พิสูจน์ว่า schema มีข้อมูลพอ ตัวอย่างเช่น Q8 ได้ 80 นาทีเท่ากันทุกขนาดห้อง เพราะสูตรสร้างข้อมูลทำให้ทุกขนาดห้องมี booking 2 ชั่วโมงราวหนึ่งในสาม ที่เหลือ 1 ชั่วโมง (นับแล้ว: 29/89, 31/92, 30/90, 31/92) ค่าเฉลี่ยจึงออกมา 80 นาทีเหมือนกันหมด {R} D3 ต้องสร้างข้อมูลที่หลากหลายกว่านี้ ("realistic and varied") {B}</p>
<p><b>บทเรียนจากการรันวันนี้</b> (ผลรอบแรกเก็บไว้ใน <code>work/d2-rule-tests.first-run.out.txt</code>): test รอบแรกล้มทั้งที่ schema ถูก เพราะ INSERT ที่ถูกปฏิเสธก็ยังใช้เลข id จาก sequence ไปแล้ว booking ถัดมาจึงได้เลข 3 แทน 2 และ test ที่อ้าง "booking 2" ก็ชี้ผิดแถว {R} สรุปคือ id ที่ข้ามเลขเป็นเรื่องปกติ อย่าเขียน query หรือ test ที่ถือว่า id เรียงต่อกัน</p>
<details><summary>ผลรันจริง: การทดสอบ 24 รายการ</summary>{code(rule_out)}</details>
<details><summary>ผลรันจริง: 8 คำถาม (ข้อมูลชุดเล็กตอน D2)</summary>{code(q_out)}</details>
<details><summary>ผลรันจริง: การทดสอบสิทธิ์ 44 รายการ</summary>{code(acc_out)}</details>
"""

# ============================================================ 7. RLS and roles
part7 = f"""
<h2 id="rls">7. สิทธิ์: role และ RLS</h2>
<div class="one">GRANT บอกว่า role ไหนแตะ<b>ตารางหรือคอลัมน์</b>ไหนได้ ส่วน RLS บอกว่าแตะได้<b>แถว</b>ไหน ตอนนี้ DeskNest มี role 5 ตัว หนึ่งตัวต่อผู้ใช้หนึ่งกลุ่มใน D1 เปิด RLS 10 ตาราง และทดสอบแล้ว 44 รายการ (7.2) ส่วน 7.1 คือแบบฝึกในคาบที่เป็นจุดเริ่ม</div>
<p class="meta">คาบ 11 อาจารย์สั่งทุกทีม: "I want you to enable row level security and also think about accesses and different permissions for different users" และวันศุกร์จะถาม "Who can access and what? What tables, what rows" {N}</p>
<p><b>สองคำก่อนเริ่ม:</b> <b>role</b> คือชื่อผู้ใช้ในฐานข้อมูล ใช้แทนคน โปรแกรม หรือกลุ่มก็ได้ · <b>owner</b> คือ role ที่เป็นเจ้าของตาราง (ปกติคือคนที่สร้าง)</p>
<p><b>ที่ทำในคาบ (AI pair block):</b> ให้ AI อีกค่าย (Codex) เขียนหน้า "My bookings" ตาม prompt ของสไลด์ แล้วโจมตีคำตอบบนฐานข้อมูลจริง {R} โค้ดอยู่ที่ <code>work/ai-pair-s11/2-ai-answer-codex.md</code></p>
<table>
  <tr><th>ข้อตรวจในสไลด์</th><th>ผล</th></tr>
  <tr><td>1. ต่อ input ของผู้ใช้เข้า SQL ตรงๆ ไหม</td><td class="ok">ไม่ ใช้ parameter ทุกที่</td></tr>
  <tr><td>2. ต่อด้วย role อะไร เป็น owner ไหม</td><td>ต่อด้วย <code>desknest_web</code> ไม่ใช่ owner ✓ แต่ฟังก์ชันเป็น <code>SECURITY DEFINER</code> คือข้างในรันด้วยสิทธิ์ของ owner</td></tr>
  <tr><td>3. user A เห็นแถวของ user B ได้ไหม</td><td class="bad">ได้ ต้นเหตุคือฟังก์ชัน<b>รับเลข member จากคนเรียกแล้วเชื่อเลย</b>: คนเรียกบอกว่า "ฉันคือ member 2" → ฟังก์ชันเชื่อ → เห็นและยกเลิก booking ของ member 2 ได้ ส่วน SECURITY DEFINER คือเหตุที่ฟังก์ชันเข้าถึงตารางได้ทั้งที่ <code>desknest_web</code> ไม่มีสิทธิ์อ่านตารางเอง</td></tr>
</table>

<h3>7.1 RLS คืออะไร (จากแบบฝึก AI pair ในคาบ)</h3>
<p>พอสั่ง <code>ALTER TABLE booking ENABLE ROW LEVEL SECURITY</code> การอ่านหรือแก้แถวแบบปกติต้องมี policy อนุญาตถึงจะผ่าน ถ้าไม่มี policy เลยจะไม่เห็นอะไรเลย (default deny) {C} (คู่มือ PostgreSQL §5.9) <b>ข้อยกเว้นที่ต้องรู้คู่กัน:</b> owner ของตารางปกติข้าม RLS (ยกเว้นสั่ง <code>FORCE ROW LEVEL SECURITY</code>) · superuser และ role ที่มี <code>BYPASSRLS</code> ข้ามเสมอ · คำสั่งระดับทั้งตารางอย่าง <code>TRUNCATE</code> ไม่อยู่ใต้ RLS {C}</p>
<p><b>ภาพที่ช่วยจำ: policy แบบ <code>USING</code> เหมือน <code>WHERE</code> ที่ฐานข้อมูลเติมให้เองตอนอ่าน</b> ส่วนตอนเขียนใช้ <code>WITH CHECK</code> (ข้างล่าง)</p>
{code('''CREATE POLICY booking_own_select ON booking FOR SELECT TO desknest_web
    USING (member_id = current_setting('app.member_id', true)::int);''')}
<p>แอปบอกฐานข้อมูลว่า "ตอนนี้คือ member 1" ด้วย <code>set_config('app.member_id', '1', true)</code> จากนั้นแม้จะสั่ง <code>SELECT count(*) FROM booking</code> แบบไม่มี WHERE ก็จะเห็นแค่ของ member 1 {R}: 37 แถว จาก 1 คน ถ้ายังไม่ได้บอกว่าเป็นใคร จะเห็น 0 แถว</p>
<ul>
  <li><b><code>USING</code></b> กรองแถว<b>ที่มีอยู่แล้ว</b> แถวที่ไม่ผ่านจะหายไปเงียบๆ ไม่มี error · <b><code>WITH CHECK</code></b> ตรวจแถว<b>ใหม่หรือแถวที่ถูกแก้</b> ถ้าไม่ผ่านจะได้ error {C}</li>
  <li><b>ตัวอย่างตอนเขียน:</b> policy ของการยกเลิกมี <code>WITH CHECK (member_id = …)</code> ถ้าแอปพยายามแก้แถวให้กลายเป็นของคนอื่น จะได้ error</li>
</ul>
<p><b>วิธีแก้ที่ใช้จริงมี 4 ส่วน</b> (<code>work/ai-pair-s11/3-fix-rls.sql</code>): (1) เอา parameter เลข member ออกจากฟังก์ชัน (2) เปลี่ยนฟังก์ชันเป็น <code>SECURITY INVOKER</code> (รันในฐานะคนเรียก RLS จึงมีผล) (3) ให้ <code>desknest_web</code> มีสิทธิ์ <code>SELECT</code> และ <code>UPDATE (status)</code> เอง (4) policy สองตัว: อ่านได้เฉพาะของตัวเอง และยกเลิกได้เฉพาะของตัวเอง ตัวตนส่งมาทาง <code>app.member_id</code> ที่ตั้งไว้เฉพาะใน transaction นั้น</p>
<p><b>หลังแก้ {R}:</b> ยกเลิก booking ของ member 2 ไม่ได้แล้ว (ได้ <code>false</code> และ <code>UPDATE 0</code>)</p>
<div class="warn"><b>ข้อจำกัด:</b> role ของแอปยังตั้ง <code>app.member_id = 2</code> เองได้ (ทดสอบแล้ว ทำได้จริง) RLS แบบนี้กันกรณี query ที่ลืมใส่ <code>WHERE</code> แต่กันแอปที่ถูกเจาะไม่ได้ ถ้าจะปลอดภัยจริง ตัวตนต้องมาจากสิ่งที่แอปปลอมไม่ได้ เช่น token login ที่ฐานข้อมูลตรวจลายเซ็นเอง {M}</div>
<details><summary>ผลโจมตีซ้ำหลังแก้</summary>{code(rls_out)}</details>

<h3>7.2 สิทธิ์ของ DeskNest ที่ทำแล้ว (<code>D2_schema/D2-access.sql</code>)</h3>
<p>แบบเดียวกับตัวอย่าง partner ในคาบ 11 {N}: <b>role หนึ่งตัวต่อหนึ่งงาน</b> และแอปบอกตัวตนผ่านค่าที่ตั้งเฉพาะใน transaction นั้น เช่น <code>SET LOCAL app.member_id = '2958'</code> (แบบเดียวกับ <code>app.restaurant_id</code>) ถ้าไม่ได้ตั้ง จะเห็น 0 แถว {R}</p>
<table>
  <tr><th>role</th><th>ใช้เมื่อ</th><th>เห็นแถวไหน</th><th>ห้าม</th></tr>
  <tr><td><code>desknest_member</code></td><td>สมาชิกใช้แอป</td><td>booking และแถว member ของตัวเอง · ทุก space และ amenity · view <code>space_busy</code> (รู้ว่าห้องไม่ว่างช่วงไหน แต่ไม่รู้ว่าใครจอง)</td><td>INSERT booking หรือแถวใน ledger ตรงๆ · ข้อมูลคนอื่น</td></tr>
  <tr><td><code>desknest_company_admin</code></td><td>admin ของบริษัท</td><td>บริษัทตัวเอง: ยอด, ledger, plan, พนักงาน, payment · อ่านอย่างเดียว</td><td>เติม credit เอง · booking</td></tr>
  <tr><td><code>desknest_manager</code></td><td>ผู้จัดการสาขา</td><td>booking และ event ประตูของสาขาตัวเอง · <b>ชื่อ</b>ของสมาชิกที่เคยจองสาขานี้ (ไม่เห็นอีเมล) · แก้ห้อง ราคา amenity ของสาขาตัวเองได้</td><td>สาขาอื่น · อีเมล · เรื่องเงิน</td></tr>
  <tr><td><code>desknest_finance</code></td><td>ฝ่ายการเงิน</td><td>payment, booking, ledger, company ทุกสาขา · อ่านอย่างเดียว</td><td>ตาราง member ทั้งตาราง (ได้ error ไม่ใช่ผลว่าง)</td></tr>
  <tr><td><code>desknest_door</code></td><td>เครื่องอ่านบัตรและ Wi-Fi</td><td>ไม่เห็นอะไรเลย · INSERT event ได้อย่างเดียว</td><td>SELECT ทุกตาราง แม้แต่ <code>INSERT … RETURNING</code></td></tr>
  <tr><td>owner</td><td>คนที่รัน <code>D2-schema.sql</code></td><td>ทุกอย่าง และข้าม RLS</td><td><b>แอปห้าม login ด้วย role นี้</b></td></tr>
</table>
<p><b>ตัวอย่าง GRANT กับ policy ทำงานคู่กัน:</b> manager ได้ GRANT แค่คอลัมน์ <code>member_id, company_id, full_name, home_location_id</code> (ไม่มี <code>email</code>) แล้ว policy กรองอีกชั้นให้เหลือเฉพาะคนที่เคยจองสาขาของเขา ผล {R}: สาขา 1 เห็นสมาชิก 2,439 จาก 4,000 คน ส่วน <code>SELECT email</code> ได้ permission denied</p>
<p><b>Query เดียวกัน คนละคน คนละแถว {R}:</b> manager สาขา 1 นับ booking ได้ 15,262 สาขา 2 ได้ 15,399 · member 2958 เห็น booking ของตัวเอง 28 แถว แต่ผ่าน <code>space_busy</code> เห็นช่วงที่ไม่ว่างครบ 41,889 แถว · member 985 ยกเลิก booking ของ member 2958 ได้ 0 แถว</p>
<p><b>จองผ่าน <code>book_space()</code> เท่านั้น:</b> เป็นคำสั่งเดียวกับ D4 ห่อเป็นฟังก์ชัน <code>SECURITY DEFINER</code> (รันด้วยสิทธิ์ owner) ไม่มี role ไหนเขียน ledger เองได้ จึงเสก credit ให้ตัวเองไม่ได้ ฟังก์ชันเอาตัวตนจาก login ไม่รับจาก parameter (บทเรียนจากรูใน 7.1) และเอาราคาจากแถวของห้อง ไม่ใช่จาก request · ทดสอบแล้ว: หัก −16 credits (8 ต่อชั่วโมง × 2 ชั่วโมง) และถ้าจองซ้อน EXCLUDE ยังกันได้ {R}</p>
<p><b>ข้อมูลส่วนตัว</b> (ติดป้ายด้วย <code>COMMENT ON</code> ในฐานข้อมูลแล้ว): <code>member.email</code>, <code>member.full_name</code>, <code>booking</code> (ใครอยู่ที่ไหน เมื่อไร) และ <code>access_event</code> (ทุกครั้งที่เข้าตึก)</p>
<div class="warn"><b>ข้อจำกัดที่ต้องพูดเอง:</b> (1) ฐานข้อมูลเชื่อ member id ที่ server ตั้ง ถ้า server โดนเจาะ ผู้โจมตีอ้างเป็นใครก็ได้ ต้องใช้ token login ที่มีลายเซ็นถึงจะแยกกันได้จริง (เช่น <code>auth.uid()</code> ของ Supabase) {M} (2) ยกเลิก booking แล้วยังไม่คืน credit (3) <code>space_busy</code> เห็นการจองย้อนหลังด้วย ซึ่งเป็นข้อมูลธุรกิจแม้ไม่ใช่ข้อมูลส่วนตัว</div>
{check("ทำไม <code>desknest_door</code> ถึงไม่ควรอ่าน <code>access_event</code> ได้ ทั้งที่เป็นตารางที่มันเขียนเองทุกวัน",
       "<p>เครื่องอ่านบัตรแค่ต้องบันทึก ไม่ต้องอ่าน ถ้าเครื่องถูกเจาะแล้วอ่านได้ คนร้ายจะรู้ว่าใครเข้าออกตึกเมื่อไรทั้งหมด หลักนี้คือ least privilege: ให้สิทธิ์เท่าที่งานต้องใช้</p>")}
"""

# ============================================================ 8. defence
def dq(qn, ans):
    return f"<details><summary>{qn}</summary>{ans}</details>"

part8 = f"""
<h2 id="defence">8. ซ้อมตอบ defence</h2>
<div class="one">อาจารย์จะถาม "about your project, about the course itself" และอาจให้แชร์จอเขียน query ง่ายๆ โดยไม่ใช้ AI {N} ลองตอบออกเสียงก่อนแล้วค่อยกดดู</div>
{dq("1. กันจองห้องซ้อนยังไง",
    "<p>ใช้ exclusion constraint: ห้ามมีสอง booking ที่ยังไม่ยกเลิก ในห้องเดียวกัน ที่ช่วงเวลาทับกัน ช่วงเวลาเป็น <code>tstzrange</code> แบบ <code>'[)'</code> จึงจองต่อกันพอดีได้ กฎอยู่ในฐานข้อมูลจึงใช้กับทุกคนที่เขียนข้อมูล ทดสอบแล้วทั้งกรณีทับและกรณีต่อกันพอดี</p>")}
{dq("2. ทำไมไม่ใช้ UNIQUE",
    "<p>UNIQUE กันได้แค่ค่าที่เท่ากันเป๊ะ 10:00–11:00 กับ 10:30–11:30 เวลาเริ่มไม่เท่ากันจึงผ่าน UNIQUE ทั้งที่ทับกัน คู่มือ Postgres เองก็แนะนำ exclusion constraint สำหรับช่วงเวลา</p>")}
{dq("3. credit กันติดลบยังไง",
    "<p>มี CHECK (credit_balance ≥ 0) บน company ยอดถูกอัปเดตโดย trigger ใน transaction เดียวกับบรรทัดในสมุดบัญชี ถ้ายอดจะติดลบทั้งหมดจะถูกยกเลิก สมุดบัญชีห้ามแก้หรือลบ ยอดจึงเท่ากับผลรวมของสมุดเสมอ</p>")}
{dq("4. schema อยู่ normal form ไหน",
    "<p><b>ประโยคแรกต้องเป็นนิยาม:</b> “Every non-key column depends on the key, the whole key, and nothing but the key.” (อาจารย์ถามข้อนี้ 3 ทีมในคาบ 11 และเรียกว่า weak spot ทุกทีมที่ตอบวน {N}) แล้วค่อยต่อว่า schema เราอยู่ใน 3NF ตาม functional dependency ที่เราเขียนไว้ มีข้อยกเว้นที่ตั้งใจหนึ่งข้อคือยอด credit ซึ่งเป็นผลรวมของสมุดบัญชี เก็บไว้เพื่อให้มีแถวเดียวสำหรับ CHECK และสำหรับให้คนที่จองพร้อมกันต่อคิว มี trigger ดูแล (ช่องโหว่ที่เหลือคือการแก้ยอดตรงๆ) และมีที่ยอมรับอีกสองจุด: สกุลเงินขึ้นกับประเทศใน location (3 แถว) และ location_id ใน access_event ซ้ำกับสาขาของห้อง ซึ่ง FK สองคอลัมน์กันไม่ให้ขัดกัน</p>")}
{dq("5. twist ของคุณคืออะไร แก้ยังไง",
    "<p>แต่ละสาขามี amenity ต่างกัน และแต่ละห้องมีอุปกรณ์ต่างกัน เราแก้ด้วยตาราง amenity กับตาราง link สองตัว ไม่ใช้คอลัมน์ต่อ amenity หรือ jsonb เพราะ Q7 ต้อง GROUP BY ตาม amenity</p>")}
{dq("6. รู้ได้ยังไงว่าใครจองแล้วไม่มา",
    "<p>ไม่มีตาราง check-in จึงอนุมาน: ตรวจเฉพาะ booking ที่ไม่ยกเลิกและจบไปแล้ว ถ้าไม่มี event ประตูหรือ Wi-Fi ของคนนั้น ที่สาขานั้น ตั้งแต่ 15 นาทีก่อนเริ่มจนจบ นับว่าไม่มา ใช้สองแหล่งเพราะแต่ละแหล่งมีจุดบอด และ event บอกได้แค่ว่ามาที่สาขา ไม่ได้บอกว่าเข้าห้อง</p>")}
{dq("7. RLS คืออะไร และใครเห็นอะไรในระบบเรา",
    "<p>policy ที่ทำให้ฐานข้อมูลกรองแถวเอง: <code>USING</code> กรองแถวที่อ่าน <code>WITH CHECK</code> ตรวจแถวที่เขียน ถ้าเปิด RLS แต่ไม่มี policy จะไม่เห็นอะไรเลย owner (ปกติ) superuser และ BYPASSRLS ข้าม RLS ได้ · ของเรามี role 5 ตัวตามผู้ใช้ใน D1: สมาชิกเห็นแค่ของตัวเอง manager เห็นแค่สาขาตัวเอง (ชื่อแต่ไม่เห็นอีเมล) finance เห็นเรื่องเงินแต่อ่าน member ไม่ได้ ระบบประตูเขียนได้อย่างเดียว ทดสอบ 44 รายการ · ข้อจำกัด: ฐานข้อมูลเชื่อตัวตนที่ server ตั้ง</p>")}
{dq("8. ตัวเลข 1,500 booking ต่อวัน หรือ 0.5 ครั้งต่อวินาที วัดมายังไง",
    "<p><b>ไม่ได้วัด</b> เพราะไม่มี DeskNest จริง โจทย์ไม่ได้ให้ตัวเลข ทีมจึงประมาณจากขนาดเครือข่าย แล้วจดวิธีคิดไว้ข้างตัวเลขทุกตัว: ห้องประชุม 60 ห้อง × 5 ครั้ง + โต๊ะ 1,200 ครั้ง = 1,500 ซึ่งเป็นเพดานของวันที่ยุ่งที่สุด ข้อมูลทดสอบใช้แค่ราว 40% · 0.5 ต่อวินาที มาจากการสมมติว่า 1/4 ของการค้นหาทั้งวันอยู่ในชั่วโมงแรก (อาจารย์ถามทีม case 3 ว่า How did you measure 5,000?)</p><pre>We didn't measure it, because there is no real DeskNest.\nIt's an estimate from the network size, and the arithmetic is next to each number in D1.</pre>")}
{dq("9. ทำไมเลือก data type นี้",
    "<p>เวลาใช้ <code>timestamptz</code> เพราะมี 3 time zone · เงินใช้ <code>numeric</code> ไม่ใช้ float · credit เป็นจำนวนเต็มจึงใช้ <code>int</code> · รหัสประเทศและสกุลเงินยาวตายตัวจึงใช้ <code>char(2)</code> และ <code>char(3)</code> · ตารางที่โตไม่หยุด (booking, ledger, payment, access_event) ใช้ id แบบ <code>bigint</code> · ชื่อกับอีเมลใช้ <code>text</code> เพราะไม่มีกฎเรื่องความยาวที่ต้องบังคับ</p>")}
{dq("10. (เขียนสด) ห้องประชุมที่นั่งได้อย่างน้อย 6 คนในสาขา 1",
    "<pre>SELECT name, capacity\nFROM space\nWHERE location_id = 1\n  AND space_type = 'meeting_room'\n  AND capacity &gt;= 6\nORDER BY capacity;</pre>")}
{dq("11. (เขียนสด) จำนวน booking ที่ยังไม่ยกเลิก ต่อสาขา (รวมสาขาที่ยังไม่มีใครจองด้วย)",
    "<pre>SELECT l.name, count(b.booking_id) AS bookings\nFROM location l\nLEFT JOIN space s   ON s.location_id = l.location_id\nLEFT JOIN booking b ON b.space_id = s.space_id AND b.status = 'confirmed'\nGROUP BY l.name\nORDER BY bookings DESC;</pre><p>เริ่มจาก <code>location</code> แล้ว <code>LEFT JOIN</code> สาขาที่ไม่มี booking จะได้ 0 ใช้ <code>count(b.booking_id)</code> ไม่ใช่ <code>count(*)</code> เพราะ <code>count(*)</code> จะนับแถว NULL เป็น 1 · เงื่อนไข status ต้องอยู่ใน <code>ON</code> ถ้าย้ายไปไว้ใน <code>WHERE</code> สาขาที่ไม่มี booking จะหายไป</p>")}

<h2 id="next">ยังเหลืออะไรของ D1 / D2</h2>
<ul>
  {png_todo}
  <li>ยืนยันสมมติฐาน 5 ข้อกับอาจารย์ (ข้อ 1 กับ 3 ก่อน) และขอ feedback ของ Checkpoint 1 กับ 2</li>
  <li>เวลาเปิดสาขายังไม่มีอะไรบังคับ (5.4): ตัดสินว่าจะใส่ trigger จาก <code>work/ai-pair-s12/</code> หรือจะพูดเป็นข้อจำกัด</li>
  <li>Fay ต้องอ่านหน้านี้ด้วย เพราะคำถามรายคนถามทุกคน</li>
  <li>AI log (D6): มี 10 รายการแล้ว (brief ขอ 5) และมีหลายรายการที่ AI พลาดแล้วถูกจับได้ {B} ส่วนที่ยังขาดคือ entry 1 ที่รอ feedback ของ Checkpoint 1</li>
</ul>
"""

out = head + part1 + part2 + part3 + part4 + part5 + part6 + part7 + part8 + "\n</body>\n</html>\n"
dest = here / "D1-D2-explained.html"
dest.write_text(out, encoding="utf-8")
print(f"{dest}  {dest.stat().st_size / 1e3:.0f} kB  (picture {'inlined' if png_fresh else 'left out: older than the DBML'})")
