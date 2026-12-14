"""Compare D2-schema.dbml with a database built from D2-schema.sql: tables, columns with types, FK columns.
Usage: python3 -I work/dbml-vs-schema.py D2_schema/D2-schema.dbml <container>   (the container holds the schema in db postgres)"""
import re, subprocess, sys
dbml = open(sys.argv[1]).read(); box = sys.argv[2]
tables, refs = {}, set()
for m in re.finditer(r'^Table (\w+) \{(.*?)^\}', dbml, re.S | re.M):
    cols = []
    for line in m.group(2).splitlines():
        line = line.strip()
        if not line or line.startswith(('indexes', 'Note', '(', '}', "'", 'EXCLUDE', '(needs')): continue
        cm = re.match(r'(\w+)\s+(\S+)', line)
        if cm: cols.append((cm.group(1), cm.group(2)))
    tables[m.group(1)] = cols
for m in re.finditer(r'^Ref: (\w+)\.(\(?[\w, ]+\)?) > (\w+)\.', dbml, re.M):
    for c in m.group(2).strip('()').split(','): refs.add((m.group(1), c.strip()))
def q(sql):
    return subprocess.run(['docker', 'exec', box, 'psql', '-U', 'postgres', '-tAF|', '-c', sql], capture_output=True, text=True, check=True).stdout.splitlines()
TYPES = {'integer': 'int', 'bigint': 'bigint', 'text': 'text', 'boolean': 'boolean', 'date': 'date', 'time without time zone': 'time', 'timestamp with time zone': 'timestamptz'}
db = {}
for row in q("select table_name,column_name,data_type,character_maximum_length,numeric_precision,numeric_scale,column_default from information_schema.columns where table_schema='public' order by table_name,ordinal_position"):
    t, c, dt, clen, prec, scale, dflt = row.split('|')
    ty = f'char({clen})' if dt == 'character' else f'numeric({prec},{scale})' if dt == 'numeric' else ('serial' if dt == 'integer' else 'bigserial') if dflt.startswith('nextval(') else TYPES.get(dt, dt)
    db.setdefault(t, []).append((c, ty))
ok = True
for t in sorted(set(tables) | set(db)):
    if tables.get(t) != db.get(t): ok = False; print('DIFFER', t, '\n  dbml:', tables.get(t), '\n  sql: ', db.get(t))
dbrefs = {tuple(r.split('|')) for r in q("select tc.table_name,kcu.column_name from information_schema.table_constraints tc join information_schema.key_column_usage kcu using(constraint_name,table_schema) where tc.constraint_type='FOREIGN KEY' and tc.table_schema='public'")}
if refs != dbrefs: ok = False; print('FK DIFFER only dbml:', refs - dbrefs, ' only sql:', dbrefs - refs)
print(f'{len(tables)} tables, {sum(len(v) for v in tables.values())} columns with types, {len(refs)} distinct FK columns:', 'DBML matches the database' if ok else 'MISMATCH')
