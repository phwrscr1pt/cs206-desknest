// DeskNest — builds D7-slides.pptx from this script. The words on each slide are short on purpose;
// the full spoken text of every slide is D7-slides.md, and it becomes the slide's speaker notes.
// Every figure here comes from the file named in the slide's source line.
//
// Run from the repository root (needs Node and the pptxgenjs package, e.g. `npm install pptxgenjs`
// in any folder, then point NODE_PATH at its node_modules):
//   NODE_PATH=/path/to/node_modules node D7_slides/build-deck.js
// Optional second step, the theme colours (from the pptx skill's apply_theme.js), is applied when
// APPLY_THEME points at that file; without it PowerPoint shows its stock palette.
"use strict";
const path = require("path");
const fs = require("fs");
const pptxgen = require("pptxgenjs");

const ROOT = path.resolve(__dirname, "..");
const OUT = process.argv[2] || path.join(__dirname, "D7-slides.pptx");

const THEME = {
  name: "DeskNest",
  headFontFace: "Cambria",
  bodyFontFace: "Calibri",
  colors: {
    dk1: "1B2A2F", lt1: "FFFFFF", dk2: "1F4E4A", lt2: "EEF3F1",
    accent1: "2F7F79", accent2: "E39B32", accent3: "C8553D", accent4: "8AA6A3",
    accent5: "5B6C70", accent6: "D9E4E1", hlink: "2F7F79", folHlink: "5B6C70",
  },
};
const HEX = THEME.colors;          // for the options that take hex only (charts, grid lines)
const MONO = "Courier New";

// ---------------------------------------------------------------- speaker notes from D7-slides.md
const md = fs.readFileSync(path.join(__dirname, "D7-slides.md"), "utf8");
const notes = {};
for (const part of md.split(/\n## /).slice(1)) {
  const m = part.match(/^(\d+)\.\s/);
  if (!m) continue;
  const body = part.split("\n").slice(1).join("\n")
    .replace(/\n---\s*$/s, "").replace(/\*Source:[^\n]*\*/g, "")
    .replace(/\*\*/g, "").replace(/`/g, "").replace(/\n{3,}/g, "\n\n").trim();
  notes[Number(m[1])] = body;
}

// ---------------------------------------------------------------- deck, theme, layouts
const pres = new pptxgen();
pres.layout = "LAYOUT_WIDE";                       // 13.333 x 7.5 in
pres.theme = { headFontFace: THEME.headFontFace, bodyFontFace: THEME.bodyFontFace };
pres.title = "DeskNest — CS206 final project, Case 7";
pres.author = "Leo, Fay";
const C = pres.SchemeColor;
const S = pres.shapes;
const W = 13.333;

pres.defineSlideMaster({
  title: "CONTENT",
  background: { color: C.background1 },
  objects: [
    { placeholder: { options: { name: "title", type: "title", x: 0.6, y: 0.35, w: 12.1, h: 0.85,
        fontSize: 34, bold: true, color: C.text2, valign: "middle", margin: 0 }, text: "" } },
    { text: { text: "DeskNest · CS206 · Case 7", options: { x: 9.0, y: 6.95, w: 3.2, h: 0.3, fontSize: 10,
        color: C.accent5, align: "right", margin: 0 } } },
  ],
  slideNumber: { x: 12.3, y: 6.95, w: 0.45, h: 0.3, fontSize: 10, color: C.accent5, align: "right" },
});
pres.defineSlideMaster({
  title: "DARK",
  background: { color: C.text2 },
  objects: [
    { placeholder: { options: { name: "title", type: "title", x: 0.6, y: 0.35, w: 12.1, h: 0.85,
        fontSize: 34, bold: true, color: C.background1, valign: "middle", margin: 0 }, text: "" } },
  ],
  slideNumber: { x: 12.3, y: 6.95, w: 0.45, h: 0.3, fontSize: 10, color: C.accent6, align: "right" },
});

// ---------------------------------------------------------------- helpers
const T = (slide, text, opts) => slide.addText(text, { isTextBox: true, margin: 0, fontSize: 16, color: C.text1, ...opts });
const card = (slide, x, y, w, h, name, fill = C.background2) =>
  slide.addShape(S.ROUNDED_RECTANGLE, { x, y, w, h, rectRadius: 0.12, fill: { color: fill }, line: { color: fill }, objectName: name });
const dot = (slide, n, x, y, name, fill = C.accent2) => {
  slide.addShape(S.OVAL, { x, y, w: 0.42, h: 0.42, fill: { color: fill }, line: { color: fill }, objectName: name });
  T(slide, String(n), { x, y, w: 0.42, h: 0.42, fontSize: 15, bold: true, color: C.background1, align: "center", valign: "middle" });
};
const stat = (slide, x, y, w, value, label, name, valueColor = C.accent2, labelColor = C.accent5) => {
  T(slide, value, { x, y, w, h: 0.75, fontSize: 40, bold: true, color: valueColor, objectName: name + " value" });
  T(slide, label, { x, y: y + 0.78, w, h: 0.6, fontSize: 14, color: labelColor, valign: "top", objectName: name + " label" });
};
const source = (slide, text, dark = false) =>
  T(slide, "Source: " + text, { x: 0.6, y: 6.95, w: 8.2, h: 0.3, fontSize: 10, color: dark ? C.accent6 : C.accent5, objectName: "source" });
const slideFor = (n, master, section) => {
  const s = pres.addSlide({ masterName: master, sectionTitle: section });
  if (notes[n]) s.addNotes(notes[n]);
  return s;
};
const barChart = (slide, x, y, w, h, labels, values, title, unit, name) => {
  slide.addChart(pres.charts.BAR, [{ name: title, labels, values }], {
    x, y, w, h, barDir: "col", objectName: name,
    showTitle: true, title, titleFontSize: 14, titleColor: HEX.dk2, titleFontFace: "+mn-lt",
    showValue: true, dataLabelPosition: "outEnd", dataLabelFontSize: 13, dataLabelColor: HEX.dk1,
    dataLabelFontFace: "+mn-lt", dataLabelFormatCode: unit,
    chartColors: [HEX.accent1], showLegend: false,
    catAxisLabelColor: HEX.accent5, catAxisLabelFontSize: 13, catAxisLabelFontFace: "+mn-lt",
    valAxisHidden: true, valGridLine: { style: "none" }, catGridLine: { style: "none" },
    catAxisLineShow: true, barGapWidthPct: 60,
  });
};

// ================================================================ 1. title
pres.addSection({ title: "Case and requirements" });
{
  const s = slideFor(1, "DARK", "Case and requirements");
  s.addText("DeskNest", { placeholder: "title" });
  T(s, "Co-working in Bangkok, Singapore and Barcelona · CS206 final project, Case 7", { x: 0.6, y: 1.25, w: 12, h: 0.5, fontSize: 20, color: C.accent6 });
  T(s, "Members book desks and meeting rooms by the hour. Companies buy credits and their staff spend them. Doors and Wi-Fi log every entry.",
    { x: 0.6, y: 2.0, w: 8.4, h: 1.0, fontSize: 18, color: C.background1 });
  const items = [["510", "spaces"], ["4,000", "members"], ["~300", "companies"], ["3 · 4", "time zones · currencies"]];
  items.forEach(([v, l], i) => stat(s, 0.6 + i * 3.1, 3.45, 2.8, v, l, "stat " + l, C.accent2, C.accent6));
  s.addShape(S.ROUNDED_RECTANGLE, { x: 0.6, y: 5.2, w: 12.1, h: 0.85, rectRadius: 0.12, fill: { color: C.text1 }, line: { color: C.text1 }, objectName: "twist" });
  T(s, [{ text: "The twist  ", options: { bold: true, color: C.accent2 } },
        { text: "every location offers different amenities, and every room different equipment", options: { color: C.background1 } }],
    { x: 0.9, y: 5.2, w: 11.6, h: 0.85, fontSize: 17, valign: "middle" });
  T(s, "Leo · Fay  ·  Defence, Friday 18 December 2026", { x: 0.6, y: 6.5, w: 8, h: 0.4, fontSize: 14, color: C.accent6 });
}

// ================================================================ 2. eight questions
{
  const s = slideFor(2, "CONTENT", "Case and requirements");
  s.addText("Eight questions, five users", { placeholder: "title" });
  const hdr = { bold: true, color: C.background1, fill: { color: C.text2 } };
  const qs = [
    ["Q1", "Free meeting rooms in a location for a time range", "member"],
    ["Q2", "Credit balance per company", "company admin"],
    ["Q3", "Utilisation of each room per week", "location manager"],
    ["Q4", "Members who booked but never checked in", "location manager"],
    ["Q5", "Revenue per location, local currency and USD", "finance"],
    ["Q6", "Companies close to running out of credits", "finance"],
    ["Q7", "Most used amenities", "location manager"],
    ["Q8", "Average booking length by room size", "location manager"],
  ];
  const rows = [[{ text: "", options: hdr }, { text: "Question", options: hdr }, { text: "Who asks", options: hdr }],
    ...qs.map(([q, t, w], i) => [{ text: q, options: { bold: true, color: C.accent1 } }, { text: t }, { text: w, options: { color: C.accent5 } }])];
  s.addTable(rows, { x: 0.6, y: 1.45, w: 8.3, colW: [0.6, 5.6, 2.1], rowH: 0.46, fontSize: 15, color: C.text1,
    border: { type: "solid", pt: 0.75, color: C.accent6 }, valign: "middle", margin: [0, 0.08, 0, 0.08], objectName: "questions" });
  card(s, 9.3, 1.45, 3.4, 2.25, "roles card");
  T(s, "Every “who” is a database role", { x: 9.5, y: 1.6, w: 3.0, h: 0.4, fontSize: 16, bold: true, color: C.text2 });
  T(s, "Row-level security shows each one only its own rows: a manager one location, a member their own bookings. 45 tests.",
    { x: 9.5, y: 2.05, w: 3.0, h: 1.55, fontSize: 14, valign: "top" });
  card(s, 9.3, 3.9, 3.4, 2.7, "definition card");
  T(s, "Every question has a written definition", { x: 9.5, y: 4.05, w: 3.0, h: 0.6, fontSize: 16, bold: true, color: C.text2 });
  T(s, "“Never checked in”: a confirmed, finished booking with no door or Wi-Fi event by that member at that location from 15 minutes before the start to the end.",
    { x: 9.5, y: 4.7, w: 3.0, h: 1.8, fontSize: 14, valign: "top" });
  source(s, "D1_requirements/D1-requirements.md §2, §4 · D2_schema/D2-access.md");
}

// ================================================================ 3. sized for
{
  const s = slideFor(3, "CONTENT", "Case and requirements");
  s.addText("Sized for a busy day", { placeholder: "title" });
  const g = [
    ["1,500", "bookings a day · 550,000 a year"],
    ["12,000", "door and Wi-Fi events a day · 4.4 M a year, the largest table"],
    ["10 / s", "searches designed for · peak 0.5 / s, 7,500 a day"],
    ["< 10 / s", "writes at the peak"],
    ["0.6–1.1 GB", "a year, with indexes · the number that decides the ADR"],
    ["24 h", "how old reports may be · free rooms and balances exact"],
  ];
  g.forEach(([v, l], i) => {
    const x = 0.6 + (i % 3) * 4.1, y = 1.5 + Math.floor(i / 3) * 2.2;
    card(s, x, y, 3.8, 1.95, "sizing card " + (i + 1));
    stat(s, x + 0.25, y + 0.2, 3.3, v, l, "sizing " + (i + 1), i === 4 ? C.accent3 : C.accent1);
  });
  T(s, "Ceilings, not typical days. The seed runs at about 40% of the booking ceiling: 46,553 bookings over 91 days. Retention: money 7 years, events 2 years.",
    { x: 0.6, y: 6.05, w: 12.1, h: 0.6, fontSize: 15, color: C.accent5 });
  source(s, "D1_requirements/D1-requirements.md §5");
}

// ================================================================ 4. schema
pres.addSection({ title: "Schema" });
{
  const s = slideFor(4, "CONTENT", "Schema");
  s.addText("14 tables, four things that cannot happen", { placeholder: "title" });
  s.addImage({ path: path.join(ROOT, "D2_schema/D2-schema.png"), x: 0.6, y: 1.55, w: 6.9, h: 6.9 * 1494 / 3318,
    altText: "DeskNest schema: 14 tables, from dbdiagram.io", objectName: "ERD" });
  T(s, "D2-schema.sql runs on an empty database. The constraints are the design, not decoration.",
    { x: 0.6, y: 4.85, w: 6.9, h: 0.7, fontSize: 15, color: C.accent5 });
  T(s, "The range is [) half open: 10:00–11:00 and 11:00–12:00 do not collide. We tested that boundary.",
    { x: 0.6, y: 5.6, w: 6.9, h: 0.7, fontSize: 15, color: C.accent5 });
  const rules = [
    ["Two bookings never overlap in one space", "EXCLUDE USING gist (space_id WITH =,\n  tstzrange(...) WITH &&)"],
    ["Credits never go below zero", "CHECK (credit_balance >= 0)"],
    ["A booking ends after it starts, within 12 h", "CHECK (ends_at > starts_at)"],
    ["An event's space belongs to its location", "FOREIGN KEY (space_id, location_id)"],
  ];
  rules.forEach(([t, code], i) => {
    const y = 1.5 + i * 1.3;
    card(s, 7.85, y, 4.85, 1.15, "rule card " + (i + 1));
    dot(s, i + 1, 8.0, y + 0.15, "rule dot " + (i + 1));
    T(s, t, { x: 8.55, y: y + 0.12, w: 4.0, h: 0.45, fontSize: 15, bold: true, color: C.text2 });
    T(s, code, { x: 8.55, y: y + 0.55, w: 4.05, h: 0.55, fontSize: 11, fontFace: MONO, color: C.text1, valign: "top" });
  });
  source(s, "D2_schema/D2-schema.sql, D2-schema.png, work/d2-rule-tests.sql");
}

// ================================================================ 5. normal form
{
  const s = slideFor(5, "CONTENT", "Schema");
  s.addText("3NF, and one derived value kept on purpose", { placeholder: "title" });
  card(s, 0.6, 1.5, 5.2, 2.3, "3NF card", C.text2);
  T(s, "“Every non-key column depends on the key, the whole key, and nothing but the key.”",
    { x: 0.9, y: 1.7, w: 4.6, h: 1.9, fontSize: 20, italic: true, color: C.background1, fontFace: THEME.headFontFace, valign: "middle" });
  T(s, "Why keep a derived balance", { x: 0.6, y: 4.1, w: 5.2, h: 0.4, fontSize: 18, bold: true, color: C.text2 });
  s.addText([
    { text: "Q2 must be exact and real time", options: { bullet: true, breakLine: true } },
    { text: "The overdraft rule needs one row to CHECK and to lock", options: { bullet: true, breakLine: true } },
    { text: "The ledger is append only; the balance is the cache", options: { bullet: true } },
  ], { x: 0.6, y: 4.55, w: 5.2, h: 1.6, fontSize: 16, color: C.text1, paraSpaceAfter: 6, isTextBox: true, margin: 0 });
  // flow: ledger -> trigger -> balance
  const box = (x, label, sub, name) => {
    card(s, x, 1.9, 2.1, 1.7, name);
    T(s, label, { x: x + 0.15, y: 2.0, w: 1.8, h: 0.75, fontSize: 15, bold: true, color: C.text2, fontFace: MONO, align: "center", valign: "middle" });
    T(s, sub, { x: x + 0.15, y: 2.8, w: 1.8, h: 0.7, fontSize: 13, color: C.accent5, align: "center", valign: "top" });
  };
  box(6.3, "credit_\ntransaction", "append only", "ledger box");
  box(8.55, "credit_tx_\napply", "trigger, same transaction", "trigger box");
  box(10.8, "company.\ncredit_balance", "CHECK (>= 0)", "balance box");
  [8.42, 10.67].forEach((x, i) => s.addShape(S.RIGHT_ARROW, { x: x - 0.1, y: 2.6, w: 0.32, h: 0.3, fill: { color: C.accent2 }, line: { color: C.accent2 }, objectName: "arrow " + i }));
  card(s, 6.3, 4.1, 6.6, 2.05, "drift card", C.background2);
  T(s, "How drift is caught", { x: 6.55, y: 4.25, w: 6.1, h: 0.4, fontSize: 17, bold: true, color: C.text2 });
  T(s, "Both writes are in one transaction, and checks.sql reconciles the balance against the ledger for all 300 companies: 0 rows differ.",
    { x: 6.55, y: 4.7, w: 6.1, h: 1.3, fontSize: 15, valign: "top" });
  source(s, "D2_schema/D2-normal-form.md, D3_data_queries/checks.sql");
}

// ================================================================ 6. critical write
pres.addSection({ title: "Critical write" });
{
  const s = slideFor(6, "CONTENT", "Critical write");
  s.addText("The critical write is one statement", { placeholder: "title" });
  T(s, "Two members ask for one room at the same moment: exactly one succeeds, and the credits move with it or not at all.",
    { x: 0.6, y: 1.35, w: 12.1, h: 0.65, fontSize: 16, color: C.accent5 });
  card(s, 0.6, 2.15, 7.6, 4.5, "code card", C.text1);
  const code = [
    "WITH new_booking AS (",
    "  INSERT INTO booking (space_id, member_id,",
    "                       starts_at, ends_at)",
    "  VALUES (...)",
    "  RETURNING booking_id, space_id, member_id, ...",
    ")",
    "INSERT INTO credit_transaction",
    "       (company_id, booking_id, kind, delta)",
    "SELECT m.company_id, nb.booking_id,",
    "       'booking', -(credits for the hours)",
    "FROM new_booking nb",
    "JOIN member m USING (member_id)",
    "JOIN space sp USING (space_id)",
    "WHERE m.company_id IS NOT NULL;",
  ].join("\n");
  T(s, code, { x: 0.85, y: 2.3, w: 7.2, h: 4.2, fontSize: 13, fontFace: MONO, color: C.background1, valign: "top" });
  const pts = [
    ["One statement", "The debit cannot exist without its booking: the second INSERT reads the first one's id."],
    ["No lock by hand", "EXCLUDE refuses the overlap and CHECK refuses the overdraft, whether or not the app remembers to lock."],
    ["The WHERE", "An individual member pays by card, so no credits move."],
  ];
  pts.forEach(([h, t], i) => {
    const y = 2.15 + i * 1.53;
    card(s, 8.5, y, 4.2, 1.38, "point " + (i + 1));
    dot(s, i + 1, 8.65, y + 0.15, "point dot " + (i + 1), C.accent1);
    T(s, h, { x: 9.2, y: y + 0.15, w: 3.35, h: 0.4, fontSize: 16, bold: true, color: C.text2 });
    T(s, t, { x: 9.2, y: y + 0.55, w: 3.35, h: 0.8, fontSize: 14, valign: "top" });
  });
  source(s, "D4_critical_write/critical-write.sql, D4-critical-write.md");
}

// ================================================================ 7. two sessions
{
  const s = slideFor(7, "CONTENT", "Critical write");
  s.addText("Two sessions at the same moment", { placeholder: "title" });
  const hdr = { bold: true, color: C.background1, fill: { color: C.text2 } };
  const rows = [[{ text: "Test", options: hdr }, { text: "Result", options: hdr }],
    [{ text: "0  an individual member" }, { text: "1 booking, 0 debits, balance untouched" }],
    [{ text: "1  same room, overlapping times" }, { text: "B waited, then the exclusion constraint refused it · 1 booking, 1 debit" }],
    [{ text: "2  20 credits, two one-hour bookings" }, { text: "B waited on the company row, then the balance check refused −20 · 1 booking" }],
    [{ text: "3  one booking of 30 credits against 20" }, { text: "rolled back · 0 bookings, balance still 20" }],
  ];
  s.addTable(rows, { x: 0.6, y: 1.45, w: 12.1, colW: [4.3, 7.8], rowH: 0.55, fontSize: 15, color: C.text1,
    border: { type: "solid", pt: 0.75, color: C.accent6 }, valign: "middle", margin: [0, 0.1, 0, 0.1], objectName: "tests" });
  T(s, "Test 1, second by second", { x: 0.6, y: 4.6, w: 6, h: 0.4, fontSize: 18, bold: true, color: C.text2 });
  s.addShape(S.LINE, { x: 1.0, y: 5.6, w: 11.3, h: 0, line: { color: C.accent4, width: 2 }, objectName: "timeline" });
  const ev = [
    [1.0, "11:20:07.694", "B asks for the room"],
    [5.2, "≈ 2 s", "B waits while A holds its transaction"],
    [9.0, "A commits", "the room is A's"],
    [12.3, "11:20:09.697", "B refused, 1 ms later"],
  ];
  ev.forEach(([x, t, l], i) => {
    s.addShape(S.OVAL, { x: x - 0.13, y: 5.47, w: 0.26, h: 0.26, fill: { color: i === 3 ? C.accent3 : C.accent1 }, line: { color: C.background1 }, objectName: "event " + i });
    const bx = Math.min(Math.max(x - 1.3, 0.6), 12.73 - 2.6);
    T(s, t, { x: bx, y: 5.05, w: 2.6, h: 0.35, fontSize: 15, bold: true, color: C.text2, align: i === 0 ? "left" : i === 3 ? "right" : "center" });
    T(s, l, { x: bx, y: 5.85, w: 2.6, h: 0.65, fontSize: 13, color: C.accent5, align: i === 0 ? "left" : i === 3 ? "right" : "center", valign: "top" });
  });
  source(s, "D4_critical_write/two-session-test.out.txt");
}

// ================================================================ 8. deadlock
{
  const s = slideFor(8, "CONTENT", "Critical write");
  s.addText("The deadlock we found by measuring", { placeholder: "title" });
  T(s, "We had written that one booking per transaction could not deadlock. The measurement said otherwise.",
    { x: 0.6, y: 1.35, w: 12.1, h: 0.5, fontSize: 16, color: C.accent5 });
  const st = [["5,311", "transactions, 12 clients at once", C.accent1], ["29", "deadlocks", C.accent3], ["≈ 1 in 200", "and not a fixed number", C.accent2]];
  st.forEach(([v, l, c], i) => { card(s, 0.6 + i * 4.1, 2.1, 3.8, 1.9, "deadlock stat " + i); stat(s, 0.85 + i * 4.1, 2.3, 3.3, v, l, "deadlock " + i, c); });
  card(s, 0.6, 4.3, 5.9, 2.35, "why card");
  T(s, "Why", { x: 0.85, y: 4.45, w: 5.4, h: 0.4, fontSize: 18, bold: true, color: C.text2 });
  T(s, "Postgres writes a booking's index entry before it runs the exclusion check, so two sessions can each write theirs, then each wait for the other inside that window.",
    { x: 0.85, y: 4.9, w: 5.4, h: 1.65, fontSize: 15, valign: "top" });
  card(s, 6.8, 4.3, 5.9, 2.35, "consequence card");
  T(s, "What it means", { x: 7.05, y: 4.45, w: 5.4, h: 0.4, fontSize: 18, bold: true, color: C.text2 });
  T(s, "Correctness holds: Postgres cancels one side and the room ends with one booking. The app must retry on SQLSTATE 40P01, not only on the overlap error.",
    { x: 7.05, y: 4.9, w: 5.4, h: 1.65, fontSize: 15, valign: "top" });
  source(s, "D4_critical_write/test5-deadlock-race.sql, two-session-test.out.txt");
}

// ================================================================ 9. indexes
pres.addSection({ title: "Performance" });
{
  const s = slideFor(9, "CONTENT", "Performance");
  s.addText("Two indexes, before and after", { placeholder: "title" });
  barChart(s, 0.6, 1.4, 5.9, 3.4, ["before", "after"], [2929, 108], "Q3 utilisation: pages touched", "#,##0", "Q3 chart");
  barChart(s, 6.8, 1.4, 5.9, 3.4, ["before", "after"], [5.366, 1.593], "Q6 low credits: milliseconds", "0.000", "Q6 chart");
  T(s, "booking (space_id, starts_at) INCLUDE (ends_at)\nWHERE status = 'confirmed'", { x: 0.6, y: 4.9, w: 5.9, h: 0.55, fontSize: 11, fontFace: MONO, color: C.accent5 });
  T(s, "credit_transaction (created_at)\nWHERE kind IN ('booking', 'refund')", { x: 6.8, y: 4.9, w: 5.9, h: 0.55, fontSize: 11, fontFace: MONO, color: C.accent5 });
  T(s, "Stops opening the table (Heap Fetches: 0). The clock barely moves, 3.801 → 3.309 ms, because the 10 MB table already sits in a 128 MB cache.",
    { x: 0.6, y: 5.55, w: 5.9, h: 1.1, fontSize: 14, valign: "top" });
  T(s, "Opposite shape: pages stay, but 27,574 of 39,201 rows are no longer looked at only to be thrown away, so the time falls to a third.",
    { x: 6.8, y: 5.55, w: 5.9, h: 1.1, fontSize: 14, valign: "top" });
  source(s, "D3_data_queries/D3-performance.md, explain.out.txt");
}

// ================================================================ 10. refused + surprise
{
  const s = slideFor(10, "CONTENT", "Performance");
  s.addText("One index refused, one surprise", { placeholder: "title" });
  card(s, 0.6, 1.45, 5.6, 5.2, "Q4 card");
  T(s, "Q4: measured, not kept", { x: 0.85, y: 1.6, w: 5.1, h: 0.45, fontSize: 18, bold: true, color: C.text2 });
  stat(s, 0.85, 2.15, 5.1, "5,392 kB", "index on a 10 MB table of 174,150 events", "Q4 size", C.accent3);
  s.addText([
    { text: "Whole period: the planner ignores it and scans anyway", options: { bullet: true, breakLine: true } },
    { text: "One week: 11.4 → 4.0 ms, but an earlier run came out the other way round", options: { bullet: true, breakLine: true } },
    { text: "Revisit when access_event passes 100 MB", options: { bullet: true } },
  ], { x: 0.85, y: 3.75, w: 5.1, h: 2.7, fontSize: 15, color: C.text1, paraSpaceAfter: 8, valign: "top", isTextBox: true, margin: 0 });
  barChart(s, 6.5, 1.4, 6.2, 3.3, ["GiST of EXCLUDE", "with Q3's index present"], [0.158, 1.473], "Q1 free rooms: milliseconds", "0.000", "Q1 chart");
  T(s, "Q1 needs no index, but Q3's covering index makes it about eight times slower: its plan filters the time range after the index, reading all 225 confirmed bookings of a space where the GiST returns the one that collides.",
    { x: 6.5, y: 4.8, w: 6.2, h: 1.1, fontSize: 14, valign: "top" });
  T(s, "The planner estimates 84 rows (really 225) against 1, and takes the wrong one. We keep Q3's index and say the trade out loud.",
    { x: 6.5, y: 5.95, w: 6.2, h: 0.75, fontSize: 14, bold: true, color: C.text2, valign: "top" });
  source(s, "D3_data_queries/D3-performance.md");
}

// ================================================================ 11. decision
pres.addSection({ title: "Architecture" });
{
  const s = slideFor(11, "CONTENT", "Architecture");
  s.addText("Postgres alone, on the numbers", { placeholder: "title" });
  const opts = [
    ["Postgres alone", "Chosen", "Under 10 writes a second against “thousands”; 0.6–1.1 GB a year against “hundreds of GB”. One transaction, one backup.", C.accent1],
    ["+ Redis for free rooms", "Not chosen", "Q1 and Q2 must be exact, and a cache of free rooms is a cache of the thing that must never be stale.", C.accent4],
    ["+ DuckDB for reports", "Not chosen", "Not freshness: reports may be 24 h old. It needs a copy of booking, the table the critical write depends on.", C.accent4],
  ];
  opts.forEach(([h, tag, t, c], i) => {
    const x = 0.6 + i * 4.1;
    card(s, x, 1.45, 3.8, 3.05, "option " + (i + 1));
    s.addShape(S.ROUNDED_RECTANGLE, { x: x + 0.25, y: 1.65, w: 1.45, h: 0.38, rectRadius: 0.08, fill: { color: c }, line: { color: c }, objectName: "tag " + (i + 1) });
    T(s, tag, { x: x + 0.25, y: 1.65, w: 1.45, h: 0.38, fontSize: 13, bold: true, color: C.background1, align: "center", valign: "middle" });
    T(s, h, { x: x + 0.25, y: 2.15, w: 3.3, h: 0.45, fontSize: 18, bold: true, color: C.text2 });
    T(s, t, { x: x + 0.25, y: 2.65, w: 3.3, h: 1.75, fontSize: 16, valign: "top" });
  });
  card(s, 0.6, 4.75, 5.9, 1.9, "recovery card", C.text2);
  T(s, "RPO 1 minute · RTO 4 hours", { x: 0.85, y: 4.9, w: 5.4, h: 0.45, fontSize: 18, bold: true, color: C.accent2 });
  T(s, "Point-in-time recovery: the balance must match its ledger, so every table comes back to the same instant.",
    { x: 0.85, y: 5.4, w: 5.4, h: 1.15, fontSize: 15, color: C.background1, valign: "top" });
  card(s, 6.8, 4.75, 5.9, 1.9, "revisit card");
  T(s, "The twist, and when to revisit", { x: 7.05, y: 4.9, w: 5.4, h: 0.45, fontSize: 18, bold: true, color: C.text2 });
  T(s, "Amenities in link tables, not JSONB: a foreign key keeps names from drifting. Revisit at access_event > 100 MB, writes > 1,000/s, a report > 10 s.",
    { x: 7.05, y: 5.4, w: 5.4, h: 1.15, fontSize: 15, valign: "top" });
  source(s, "D5_adr/D5-adr.md, D5_adr/table-sizes.out.txt");
}

// ================================================================ 12. what we got wrong
{
  const s = slideFor(12, "DARK", "Architecture");
  s.addText("What we got wrong, and how we found it", { placeholder: "title" });
  T(s, "Nothing here is right because it ran. Every answer has a second query that reaches it another way, and seven invariants must all read zero.",
    { x: 0.6, y: 1.35, w: 12.1, h: 0.65, fontSize: 17, color: C.accent6 });
  const wrong = [
    ["Two of the eight answers", "Q6 divided a balance by a spend rate measured to a different date. Q3 started FROM booking and hid 26 of 780 room-weeks with no bookings."],
    ["The deadlock claim", "“One booking per transaction cannot deadlock.” Slide 8 measured 29."],
    ["An invented requirement", "An ADR argument rested on a front desk asking who is in the building. It is in none of our documents, so it came out."],
    ["An arithmetic slip", "128 MB of cache is 134,217,728 bytes, not 128,000,000."],
  ];
  wrong.forEach(([h, t], i) => {
    const x = 0.6 + (i % 2) * 6.2, y = 2.25 + Math.floor(i / 2) * 2.05;
    s.addShape(S.ROUNDED_RECTANGLE, { x, y, w: 5.9, h: 1.85, rectRadius: 0.12, fill: { color: C.text1 }, line: { color: C.text1 }, objectName: "wrong " + (i + 1) });
    dot(s, i + 1, x + 0.2, y + 0.2, "wrong dot " + (i + 1));
    T(s, h, { x: x + 0.8, y: y + 0.18, w: 4.9, h: 0.45, fontSize: 17, bold: true, color: C.background1 });
    T(s, t, { x: x + 0.8, y: y + 0.65, w: 4.9, h: 1.15, fontSize: 14, color: C.accent6, valign: "top" });
  });
  T(s, "D6 AI log: 16 entries, 5 required. Two models from another family found a false argument in our ADR.",
    { x: 0.6, y: 6.42, w: 11.5, h: 0.4, fontSize: 14, color: C.accent2 });
  source(s, "D6_ai_log/D6-ai-log.md, D5_adr/S12-workshop.md", true);
}

// ---------------------------------------------------------------- write, then the theme colours
(async () => {
  await pres.writeFile({ fileName: OUT });
  if (process.env.APPLY_THEME) {
    const { applyTheme } = require(process.env.APPLY_THEME);
    await applyTheme(OUT, THEME);
  }
  console.log("wrote " + OUT);
})();
