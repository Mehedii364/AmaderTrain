#!/usr/bin/env python3
"""
Merge missing-stations research (2026-12-03) into the Amader Train dataset.

Adds category-A (15) and category-B (63) stations from
missing_stations_2026-12-03.json to flutter/assets/data/stations.json,
with a new `status` column (index 7) carrying explicit service flags so
the app never implies a train stops where none is confirmed:

  null                  normal station with dataset trains
  schedule_pending      A station: stoppage confirmed by research, but the
                        serving trains/times are not in the dataset yet
                        (Ovijatri 135/136 pending, CU shuttle, Faujdarhat,
                        Elenga) — no stop rows added
  stoppage_unverified   B station: existence confirmed, stoppage unconfirmed
  no_service            B station: no current passenger service
                        (discontinued local / cargo only)
  closed                B station: station closed
  line_closed           B station: line closed, rehabilitation under way

Stop rows are added only for A stations whose trains the research
identifies. Times are added only where sourced (Muksudpur on 828:
arr 12:07 dep 12:09 per APPRAIL via research); other new stops carry
null times and are presented by the app as "সময় যাচাই বাকি" — never
invented. B stations get NO stop rows (no fabricated timetable rows,
no fares). B "Panchpir" is skipped: it is dataset station 450
(Panchpir Mazar, Kurigram line), already present with TT-54 stops.

Also applies research fixes: station 116 renamed to Darshana Junction;
Dohazari coordinates updated to the new station.

Idempotent. Run: python3 tools/merge_stations_2026-12-03.py
Then: python3 tools/snap_new_stations.py && python3 tools/build_fares_v208.py
"""
import json, os, re, gzip, collections

BASE = os.path.expanduser('~/workspace/train-tracker-2in1')
DATA = BASE + '/flutter/assets/data'

research = json.load(open(BASE + '/missing_stations_2026-12-03.json'))
stations_j = json.load(open(DATA + '/stations.json'))
sched_j = json.load(open(DATA + '/schedules.json'))
trains_j = json.load(open(DATA + '/trains.json'))

SCOLS = stations_j['columns']
if 'status' not in SCOLS:
    SCOLS = SCOLS + ['status']
    stations_j['columns'] = SCOLS
    for r in stations_j['stations']:
        r.append(None)
S = {r[0]: dict(zip(SCOLS, r)) for r in stations_j['stations']}
slug2id = {s['slug']: sid for sid, s in S.items()}

def slugify(name):
    return re.sub(r'[^a-z0-9]+', '-', name.lower()).strip('-')

# ---------------------------------------------------------------- fixes
# 116 Darshana Halt -> Darshana Junction (coords are the junction node)
d116 = S[116]
if d116['name_en'] == 'Darshana Halt':
    d116['name_en'] = 'Darshana Junction'
    d116['name_bn'] = 'দর্শনা জংশন'
    del slug2id[d116['slug']]
    d116['slug'] = 'darshana-junction'
    slug2id['darshana-junction'] = 116
    print('renamed 116 -> Darshana Junction (slug darshana-junction)')
else:
    assert d116['name_en'] == 'Darshana Junction', d116
    print('116 already Darshana Junction')

# Dohazari: new station coordinates (build script keeps this via override)
doh = S[131]
assert doh['name_en'] == 'Dohazari'
doh['lat'], doh['lng'] = 22.1701825, 92.0661832
print('Dohazari coords -> new station 22.1701825, 92.0661832')

# ---------------------------------------------------------------- statuses
LINE_CLOSED = {'Chhatak Bazar', 'Afzalabad', 'Satpur Halt', 'Khazanchigaon'}
CLOSED = {'Belpukur', 'Kalia Haripur', 'Godkhali', 'Dhopakhola',
          'Taltala Hat', 'Shiromoni', 'Mollapara'}
NO_SERVICE = {'Bengura', 'Dhalghat', 'Chakrashala', 'Kharna',
              'Kanchannagar', 'Khanhat', 'Hashimpur', 'Khanmohan', 'Rooppur'}
SCHEDULE_PENDING_A = {'Keraniganj', 'Nagarkanda', 'Maheshpur', 'Elenga',
                      'Chittagong University', 'Faujdarhat'}
CODES = {'Elenga': 'ELE', 'Faujdarhat': 'FJT', 'Mirsharai': 'MRS',
         'Mollapara': 'MLF'}
SKIP = {'Panchpir': 'already dataset station 450 (Panchpir Mazar, Kurigram line)'}

def status_for(s):
    n = s['name_en']
    if s['category'] == 'A':
        return 'schedule_pending' if n in SCHEDULE_PENDING_A else None
    if n in LINE_CLOSED: return 'line_closed'
    if n in CLOSED: return 'closed'
    if n in NO_SERVICE: return 'no_service'
    return 'stoppage_unverified'

# ---------------------------------------------------------------- add stations
added = {}
next_id = max(S) + 1
for s in research['stations']:
    if s['category'] not in ('A', 'B'):
        continue
    n = s['name_en']
    if n in SKIP:
        print(f'skip {n}: {SKIP[n]}')
        continue
    slug = slugify(n)
    if slug in slug2id:
        print(f'already present: {n} ({slug}) id {slug2id[slug]}')
        added[n] = slug2id[slug]
        continue
    assert slug not in slug2id, slug
    row = {'id': next_id, 'name_en': n, 'name_bn': s['name_bn'],
           'code': CODES.get(n), 'slug': slug,
           'lat': s.get('lat'), 'lng': s.get('lng'),
           'status': status_for(s)}
    S[next_id] = row
    slug2id[slug] = next_id
    added[n] = next_id
    next_id += 1
print(f'stations added: {len(added)}; total now {len(S)}')

stations_j['stations'] = [[S[i][c] for c in SCOLS] for i in sorted(S)]

# ---------------------------------------------------------------- stop rows
T = {r[0]: dict(zip(trains_j['columns'], r)) for r in trains_j['trains']}
num2tid = {t['number']: tid for tid, t in T.items()}
name2id = {}
for i in sorted(S):
    name2id.setdefault(S[i]['name_en'], i)
stops = collections.defaultdict(list)
for r in sched_j['stops']:
    stops[r[0]].append(list(r))
for k in stops:
    stops[k].sort(key=lambda x: x[2])

# (train_number, station, after_station, arrival, departure) — route order
INSERTIONS = [
    ('828', 'Muksudpur', 'Bhanga Junction', '12:07:00', '12:09:00'),
    ('827', 'Muksudpur', 'Kashiani', None, None),
    ('95', 'Digraj', 'Mongla', None, None),
    ('95', 'Bhaga', 'Digraj', None, None),
    ('95', 'Arangghata', 'Mohammadnagar', None, None),
    ('96', 'Arangghata', 'Fultala', None, None),
    ('96', 'Bhaga', 'Chulkati Bazar', None, None),
    ('96', 'Digraj', 'Bhaga', None, None),
    ('31', 'Atrai', 'Ahsanganj', None, None),
    ('31', 'Dangapara', 'Birampur', None, None),
    ('32', 'Dangapara', 'Phulbari', None, None),
    ('32', 'Atrai', 'Sahagola', None, None),
    ('23', 'Atrai', 'Ahsanganj', None, None),
    ('23', 'Dangapara', 'Birampur', None, None),
    ('24', 'Dangapara', 'Phulbari', None, None),
    ('24', 'Atrai', 'Sahagola', None, None),
    ('5', 'Korotia', 'Maheda', None, None),
    ('53', 'Khulna Junction', 'Khulna', None, None),
    ('53', 'Daulatpur College', 'Khulna Junction', None, None),
    ('54', 'Daulatpur College', 'Daulatpur', None, None),
    ('54', 'Khulna Junction', 'Daulatpur College', None, None),
]

n_inserted = 0
for num, stname, after, arr, dep in INSERTIONS:
    tid = num2tid[num]
    sid_new = added[stname]
    ss = stops[tid]
    if any(r[1] == sid_new for r in ss):
        print(f'stop already present: train {num} at {stname}')
        continue
    after_id = name2id[after] if after not in added else added[after]
    idx = [r[1] for r in ss].index(after_id)
    day_off = ss[idx][6]
    ss.insert(idx + 1, [tid, sid_new, 0, arr, dep, None, day_off])
    for k, r in enumerate(ss):
        r[2] = k + 1
    n_inserted += 1
    print(f'inserted stop: train {num} at {stname} after {after} '
          f'arr={arr} dep={dep} day_offset={day_off}')
print(f'stops inserted: {n_inserted}')

sched_j['stops'] = [r for tid in sorted(stops) for r in stops[tid]]

# ---------------------------------------------------------------- write
def write_json_gz(path, obj):
    txt = json.dumps(obj, ensure_ascii=False, separators=(',', ':'))
    with open(path, 'w', encoding='utf-8') as f:
        f.write(txt)
    with gzip.open(path + '.gz', 'wt', encoding='utf-8', compresslevel=9) as f:
        f.write(txt)
    print(f'  {os.path.basename(path)}: {len(txt)} bytes')

write_json_gz(DATA + '/stations.json', stations_j)
write_json_gz(DATA + '/schedules.json', sched_j)

# ---------------------------------------------------------------- validate
slugs = [r[4] for r in stations_j['stations']]
assert len(slugs) == len(set(slugs)), 'duplicate slugs'
ids = [r[0] for r in stations_j['stations']]
assert len(ids) == len(set(ids)), 'duplicate ids'
pairs = [(r[0], r[1]) for r in sched_j['stops']]
assert len(pairs) == len(set(pairs)), 'duplicate (train,station) stops'
for tid, ss in stops.items():
    assert [r[2] for r in ss] == list(range(1, len(ss) + 1)), f'seq broken train {tid}'
print(f'validation ok: {len(ids)} stations, {len(pairs)} stops')
print('status counts:', collections.Counter(S[i]['status'] for i in S))
print('DONE')
