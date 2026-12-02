#!/usr/bin/env python3
"""
Snap newly added A stations (with stop rows + verified coordinates) to
the OSM track graph used by tools/build_fares_v208.py, so fare/physical
distances for their legs use real track distances instead of haversine
splits. A snap is accepted only when:
  - nearest track-graph node is within 300 m of the station, and
  - OSM track distance to every schedule neighbour is plausible
    (0.95x..2.2x straight-line + 5 km, matching the build's guard).
Rejected snaps are dropped (the build falls back to bracket splits).
Output: station_node_extra_2026-12-03.json {station_id: osm_node_id}.
"""
import json, os, math, heapq, collections

BASE = os.path.expanduser('~/workspace/train-tracker-2in1')
DATA = BASE + '/flutter/assets/data'
OUT = BASE + '/fare-build-2026-12-02/output'

stations_j = json.load(open(DATA + '/stations.json'))
S = {r[0]: dict(zip(stations_j['columns'], r)) for r in stations_j['stations']}
sched_j = json.load(open(DATA + '/schedules.json'))
stops = collections.defaultdict(list)
for r in sched_j['stops']:
    stops[r[0]].append(r)
for k in stops:
    stops[k].sort(key=lambda x: x[2])
nbrs = collections.defaultdict(set)
for tid, ss in stops.items():
    ids = [r[1] for r in ss]
    for x, y in zip(ids, ids[1:]):
        nbrs[x].add(y); nbrs[y].add(x)

cadj = {int(k): [tuple(x) for x in v]
        for k, v in json.load(open(OUT + '/osm_cadj.json')).items()}
node_coord = {int(k): tuple(v)
              for k, v in json.load(open(OUT + '/osm_node_coord.json')).items()}
station_node = {int(k): v
                for k, v in json.load(open(OUT + '/osm_station_node.json')).items()}
station_nodes = set(station_node.values())

def hav(a, b):
    p1, p2 = math.radians(a[0]), math.radians(b[0])
    dp = math.radians(b[0] - a[0]); dl = math.radians(b[1] - a[1])
    h = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * 6371.0 * math.asin(math.sqrt(h))

def dijkstra(src, targets):
    dist = {src: 0.0}; pq = [(0.0, src)]; out = {}
    rem = set(targets)
    while pq and rem:
        d, u = heapq.heappop(pq)
        if d > dist.get(u, 1e18):
            continue
        if u in rem:
            out[u] = d; rem.discard(u)
        for v, w, _bw in cadj.get(u, []):
            nd = d + w
            if nd < dist.get(v, 1e18):
                dist[v] = nd; heapq.heappush(pq, (nd, v))
    return out

# candidate stations: new ids (>=451) with coords and schedule neighbours
cadj_nodes = [n for n in cadj if n in node_coord]
extra = {}
for sid in sorted(S):
    s = S[sid]
    if sid < 451 or s['lat'] is None or sid in station_node:
        continue
    if not nbrs.get(sid):
        continue
    c = (s['lat'], s['lng'])
    best, bestd = None, 1e18
    for n in cadj_nodes:
        d = hav(c, node_coord[n])
        if d < bestd:
            best, bestd = n, d
    if bestd > 0.30:
        print(f"{s['name_en']}: nearest track node {bestd*1000:.0f} m > 300 m — no snap")
        continue
    # validate against neighbours that have station_node entries
    targets = {station_node[n]: n for n in nbrs[sid] if n in station_node}
    if not targets:
        print(f"{s['name_en']}: no snapped neighbours to validate — no snap")
        continue
    res = dijkstra(best, set(targets))
    ok = True
    for node, n in targets.items():
        track = res.get(node)
        straight = hav(c, (S[n]['lat'], S[n]['lng'])) if S[n]['lat'] is not None else None
        if track is None or straight is None:
            ok = False
            print(f"{s['name_en']} -> {S[n]['name_en']}: no OSM path")
            break
        ratio = track / straight if straight > 0 else 99
        if track < 0.95 * straight or track > 2.2 * straight + 5:
            ok = False
            print(f"{s['name_en']} -> {S[n]['name_en']}: track {track:.2f} km vs "
                  f"straight {straight:.2f} km (ratio {ratio:.2f}) — implausible")
            break
        print(f"{s['name_en']} -> {S[n]['name_en']}: track {track:.2f} km, "
              f"straight {straight:.2f} km, ratio {ratio:.2f} ok")
    if ok:
        extra[str(sid)] = best
        print(f"{s['name_en']}: snapped to node {best} ({bestd*1000:.0f} m)")

json.dump(extra, open(BASE + '/station_node_extra_2026-12-03.json', 'w'), indent=1)
print(f'snaps accepted: {len(extra)} -> station_node_extra_2026-12-03.json')
