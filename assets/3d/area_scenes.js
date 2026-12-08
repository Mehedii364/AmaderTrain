// ============================================================
// Amader Train — Area-based graphics layer (v2.18.2 graphics round 2)
// District character, railway bridge scenes, richer station scenes,
// ambience selection. Data-honest: landmarks only where tied to
// verified station/bridge records; scenery is labelled illustration
// in the UI. Position stays timetable-estimate ("আনুমানিক").
// Credits: MD. MEHEDI HASAN · Mehedi364 · WAFA ZONE
// ============================================================

// District -> local character. `verified` landmarks are tied to a
// major bridge record or the district's own verified stations;
// everything else is generic scenery shown as illustration.
var AREA_LANDMARKS = {
  'Sirajganj':  { kind:'jamuna-bridge', labelBn:'যমুনা সেতু এলাকা', verified:true },
  'Tangail':    { kind:'jamuna-bridge', labelBn:'যমুনা সেতু এলাকা', verified:true },
  'Kushtia':    { kind:'hardinge',      labelBn:'হার্ডিঞ্জ ব্রিজ (পাকশী)', verified:true },
  'Pabna':      { kind:'hardinge',      labelBn:'হার্ডিঞ্জ ব্রিজ এলাকা', verified:true },
  'Kishoreganj':{ kind:'bhairab',       labelBn:'ভৈরব সেতু (মেঘনা)', verified:true },
  'Brahmanbaria':{kind:'bhairab',       labelBn:'ভৈরব সেতু এলাকা', verified:true },
  "Cox's Bazar":{ kind:'coast',         labelBn:'কক্সবাজার উপকূল', verified:true },
  'Sylhet':     { kind:'tea',           labelBn:'সিলেটের চা-বাগান', verified:false },
  'Moulvibazar':{ kind:'tea',           labelBn:'চা-বাগান এলাকা', verified:false },
  'Habiganj':   { kind:'tea',           labelBn:'চা-বাগান এলাকা', verified:false },
  'Rajshahi':   { kind:'padma',         labelBn:'পদ্মা তীর, রাজশাহী', verified:false },
  'Chattogram': { kind:'port-hills',    labelBn:'চট্টগ্রাম বন্দর ও পাহাড়', verified:false },
  'Khulna':     { kind:'river-port',    labelBn:'খুলনা নদীবন্দর', verified:false },
  'Barishal':   { kind:'river',         labelBn:'বরিশালের নদী এলাকা', verified:false },
  'Dhaka':      { kind:'city',          labelBn:'ঢাকা মহানগর', verified:false },
  'Gazipur':    { kind:'city',          labelBn:'গাজীপুর শিল্প এলাকা', verified:false },
  'Narayanganj':{ kind:'river-city',    labelBn:'শীতলক্ষ্যা তীর', verified:false },
  'Gaibandha':  { kind:'char-fields',   labelBn:'যমুনার চর ও মাঠ', verified:false },
  'Rangpur':    { kind:'fields',        labelBn:'রংপুরের মাঠ', verified:false },
  'Dinajpur':   { kind:'fields',        labelBn:'দিনাজপুরের মাঠ', verified:false },
  'Cumilla':    { kind:'fields',        labelBn:'কুমিল্লার মাঠ', verified:false },
  'Mymensingh': { kind:'river',         labelBn:'ব্রহ্মপুত্র তীর', verified:false },
  'Jamalpur':   { kind:'river',         labelBn:'যমুনা তীর', verified:false },
  'Natore':     { kind:'fields',        labelBn:'নাটোরের মাঠ', verified:false },
  'Chapai Nawabganj': { kind:'padma',   labelBn:'পদ্মা তীর', verified:false }
};

function areaLandmarkFor(districtEn){
  if(!districtEn) return null;
  return AREA_LANDMARKS[districtEn] || null;
}

// Bridge structure type from verified length (major records).
// Long river bridges in BD are steel truss; mid spans truss/arch;
// short spans girder. Type is a rendering class, labelled as
// illustration unless the record itself is a verified major bridge.
function bridgeTypeFor(b){
  var len = (b && b.lengthM) || Math.round(((b&&b.toKm||0)-(b&&b.fromKm||0))*1000) || 100;
  if(len >= 900) return 'truss-long';
  if(len >= 250) return 'truss';
  if(len >= 80)  return 'arch';
  return 'girder';
}

var areaState = { districtBn:null, districtEn:null, landmark:null,
                  onBridge:false, bridgeNameBn:'', riverBn:'',
                  rain:false, lastCrossingKm:-1, sentKey:'' };

function areaForKm(km){
  // District of the segment the train is in: last stop passed
  // (district comes from the verified station record; stops
  // without a verified district yield null -> banner hides).
  var cur = null;
  for(var i=0;i<STOPS.length;i++){
    if(STOPS[i].effKm <= km + 0.001) cur = STOPS[i];
    else break;
  }
  if(!cur) cur = STOPS[0];
  return cur;
}

function ambienceFor(state, area){
  if(areaState.onBridge) return 'river';
  if(areaState.rain) return 'rain';
  var hour = Math.floor(simMin/60) % 24;
  var night = hour >= 19 || hour < 5;
  if(state.phase === 'dwell'){
    var st = STOPS[state.at];
    if(st && (st.junction || st.districtEn === 'Dhaka' || st.districtEn === 'Chattogram')) return 'market';
    return night ? 'crickets' : 'station';
  }
  if(night) return 'crickets';
  return 'field';
}

function sendArea(state){
  var area = areaForKm(state.km);
  var lm = area ? areaLandmarkFor(area.districtEn) : null;
  var amb = ambienceFor(state, area);
  var key = [area?area.districtEn:'', lm?lm.kind:'', amb,
             areaState.onBridge?areaState.bridgeNameBn:'', areaState.rain?'rain':''].join('|');
  areaState.districtBn = area ? area.districtBn : null;
  areaState.districtEn = area ? area.districtEn : null;
  areaState.landmark = lm;
  // HUD banner (in-page)
  var bn = document.getElementById('areaBanner');
  if(bn){
    if(areaState.onBridge){
      bn.textContent = '🌉 ' + areaState.bridgeNameBn + (areaState.riverBn ? ' — ' + areaState.riverBn : '');
      bn.style.display = 'block';
    } else if(area && area.districtBn){
      bn.textContent = '📍 ' + area.districtBn + ' জেলা' + (lm ? ' · ' + lm.labelBn : '');
      bn.style.display = 'block';
    } else bn.style.display = 'none';
  }
  if(key === areaState.sentKey) return;
  areaState.sentKey = key;
  bridge({ type:'area',
    districtBn: areaState.districtBn || '', districtEn: areaState.districtEn || '',
    landmark: lm ? lm.labelBn : '', landmarkKind: lm ? lm.kind : '',
    landmarkVerified: lm ? !!lm.verified : false,
    ambience: amb, onBridge: areaState.onBridge,
    bridgeNameBn: areaState.bridgeNameBn, riverBn: areaState.riverBn,
    rain: areaState.rain });
}

function updateBridgesAndCrossings(state){
  var km = state.km;
  var on = false, name = '', river = '';
  (DATA.bridges || []).forEach(function(b){
    if(km >= b.fromKm && km <= b.toKm){ on = true; name = b.nameBn || b.nameEn || ''; river = b.riverBn || ''; }
  });
  if(on !== areaState.onBridge || name !== areaState.bridgeNameBn){
    areaState.onBridge = on; areaState.bridgeNameBn = name; areaState.riverBn = river;
    bridge({ type:'bridgeState', on:on, nameBn:name, riverBn:river });
    areaState.sentKey = ''; // force area resend
  }
  // Level crossing bell: ring once when approaching a crossing
  // whose verified OSM record carries a bell.
  (DATA.crossings || []).forEach(function(c){
    var ahead = c.km - km;
    if(ahead > 0 && ahead < 0.25 && Math.abs(c.km - areaState.lastCrossingKm) > 0.01){
      areaState.lastCrossingKm = c.km;
      bridge({ type:'crossing', bell: !!c.bell, barrier: !!c.barrier, lights: !!c.lights, km: c.km });
    }
  });
}

// ---------- 3D builders ----------
function steelMat(){ return new THREE.MeshLambertMaterial({ color:0x5b6b7a }); }

function buildBridgeScenes(){
  (DATA.bridges || []).forEach(function(b){
    var midKm = (b.fromKm + b.toKm) / 2;
    var u = TOTAL_KM > 0 ? midKm / TOTAL_KM : 0;
    var p = curvePoint(u), t = curveTangent(u);
    var n = new THREE.Vector3(-t.z, 0, t.x).normalize();
    var spanLen = Math.max(14, Math.min(120, (b.toKm - b.fromKm) * 40));
    var type = bridgeTypeFor(b);
    var grp = new THREE.Group();
    // river below (wide reflective plane, illustration)
    var river = new THREE.Mesh(new THREE.PlaneGeometry(220, spanLen * 1.6),
      new THREE.MeshLambertMaterial({ color:0x2e7fb8, transparent:true, opacity:0.85 }));
    river.rotation.x = -Math.PI/2;
    river.position.set(p.x, -0.6, p.z);
    river.rotation.z = Math.atan2(t.x, t.z);
    grp.add(river);
    // piers
    var pierMat = new THREE.MeshLambertMaterial({ color:0x9aa3ab });
    var piers = Math.max(2, Math.round(spanLen / 16));
    for(var i=0;i<piers;i++){
      var off = -spanLen/2 + (i + 0.5) * (spanLen / piers);
      var pier = new THREE.Mesh(new THREE.BoxGeometry(2.2, 3.2, 2.2), pierMat);
      pier.position.copy(p).addScaledVector(t, off); pier.position.y = 0.4;
      grp.add(pier);
    }
    // deck
    var deck = new THREE.Mesh(new THREE.BoxGeometry(4.6, 0.5, spanLen), steelMat());
    deck.position.copy(p); deck.position.y = 2.2;
    deck.lookAt(deck.position.x + t.x, 2.2, deck.position.z + t.z);
    grp.add(deck);
    if(type === 'truss-long' || type === 'truss'){
      // Warren-style truss sides
      [-2.2, 2.2].forEach(function(side){
        var segs = Math.max(4, Math.round(spanLen / 6));
        for(var s2=0;s2<segs;s2++){
          var o1 = -spanLen/2 + s2 * (spanLen/segs);
          var o2 = o1 + spanLen/segs;
          var a = p.clone().addScaledVector(t, o1).addScaledVector(n, side); a.y = 2.4;
          var b2 = p.clone().addScaledVector(t, o2).addScaledVector(n, side); b2.y = 6.4;
          var c2 = p.clone().addScaledVector(t, o2).addScaledVector(n, side); c2.y = 2.4;
          grp.add(beamBetween(a, b2)); grp.add(beamBetween(b2, c2));
          var top = p.clone().addScaledVector(t, o2).addScaledVector(n, side); top.y = 6.4;
          grp.add(beamBetween(b2, top));
        }
      });
    } else if(type === 'arch'){
      [-2.2, 2.2].forEach(function(side){
        var pts = [];
        for(var s3=0;s3<=10;s3++){
          var oo = -spanLen/2 + spanLen * s3/10;
          var yy = 2.4 + Math.sin(Math.PI * s3/10) * 4.2;
          var v = p.clone().addScaledVector(t, oo).addScaledVector(n, side); v.y = yy;
          pts.push(v);
        }
        grp.add(new THREE.Line(new THREE.BufferGeometry().setFromPoints(pts),
          new THREE.LineBasicMaterial({ color:0x5b6b7a })));
      });
    }
    // bridge name board (real name + river from verified record)
    var label = (b.nameBn || b.nameEn || 'সেতু') + (b.riverBn ? ' · ' + b.riverBn : '');
    var board = textBoard(label, 12, 1.8, '#0b3b4f', '#f5c86b');
    var bp = p.clone().addScaledVector(t, -spanLen/2 - 4).addScaledVector(n, 5);
    board.position.set(bp.x, 3.6, bp.z);
    board.lookAt(board.position.x + n.x, 3.6, board.position.z + n.z);
    grp.add(board);
    worldGroup.add(grp);
  });
}

function beamBetween(a, b){
  var dir = b.clone().sub(a); var len = dir.length();
  var mesh = new THREE.Mesh(new THREE.CylinderGeometry(0.12, 0.12, len, 5), steelMat());
  mesh.position.copy(a).addScaledVector(dir, 0.5);
  mesh.quaternion.setFromUnitVectors(new THREE.Vector3(0,1,0), dir.normalize());
  return mesh;
}

function buildStationExtras(){
  COORD_STOPS.forEach(function(s){
    var p = curvePoint(s.u), t = curveTangent(s.u);
    var n = new THREE.Vector3(-t.z, 0, t.x).normalize();
    var grp = new THREE.Group();
    // tea stall (টং দোকান) — small kiosk with kettle-colour roof
    var stall = new THREE.Group();
    var sBase = new THREE.Mesh(new THREE.BoxGeometry(1.8, 1.4, 2.6),
      new THREE.MeshLambertMaterial({ color:0xf59e0b }));
    sBase.position.y = 0.7; stall.add(sBase);
    var sRoof = new THREE.Mesh(new THREE.BoxGeometry(2.2, 0.15, 3.0),
      new THREE.MeshLambertMaterial({ color:0x991b1b }));
    sRoof.position.y = 1.65; stall.add(sRoof);
    var kettle = new THREE.Mesh(new THREE.CylinderGeometry(0.22, 0.28, 0.4, 8),
      new THREE.MeshLambertMaterial({ color:0xd1d5db }));
    kettle.position.set(0.4, 1.55, 0.6); stall.add(kettle);
    stall.position.copy(p).addScaledVector(n, 7.2).addScaledVector(t, 7);
    stall.position.y = 0.7;
    stall.lookAt(stall.position.x + t.x, 0.7, stall.position.z + t.z);
    grp.add(stall);
    // waiting passenger silhouettes (illustration figures)
    var figMat = new THREE.MeshLambertMaterial({ color:0x334155 });
    var rngS = mulberry32(hashStr(s.nameEn || s.nameBn || 'st'));
    var figs = 3 + Math.floor(rngS() * 4);
    for(var i=0;i<figs;i++){
      var fig = new THREE.Group();
      var body = new THREE.Mesh(new THREE.CylinderGeometry(0.22, 0.3, 1.1, 6), figMat);
      body.position.y = 0.85; fig.add(body);
      var head = new THREE.Mesh(new THREE.SphereGeometry(0.21, 8, 6), figMat);
      head.position.y = 1.6; fig.add(head);
      fig.position.copy(p).addScaledVector(n, 4.4 + rngS()*1.2)
        .addScaledVector(t, -8 + rngS()*16);
      fig.position.y = 0.7;
      grp.add(fig);
    }
    // footbridge at junction stations (verified junction flag)
    if(s.junction){
      var fb = new THREE.Group();
      var deck = new THREE.Mesh(new THREE.BoxGeometry(14, 0.3, 1.6), steelMat());
      deck.position.y = 5.2; fb.add(deck);
      [-6.4, 6.4].forEach(function(off){
        var leg = new THREE.Mesh(new THREE.BoxGeometry(0.5, 5.2, 1.6), steelMat());
        leg.position.set(off, 2.6, 0); fb.add(leg);
        var stair = new THREE.Mesh(new THREE.BoxGeometry(3.4, 0.25, 1.4), steelMat());
        stair.position.set(off + (off<0?-1.6:1.6), 2.6, 0);
        stair.rotation.z = off<0 ? 0.7 : -0.7; fb.add(stair);
      });
      var fbSign = textBoard(s.nameBn + ' জংশন', 8, 1.4, '#065f46', '#ffffff');
      fbSign.position.set(0, 6.6, 0); fb.add(fbSign);
      fb.position.copy(p).addScaledVector(t, -4);
      fb.lookAt(fb.position.x + t.x, 0, fb.position.z + t.z);
      grp.add(fb);
    }
    // district entry board at first stop of each district
    worldGroup.add(grp);
  });
  // district boards: where consecutive stops change district
  for(var i=1;i<COORD_STOPS.length;i++){
    var a = COORD_STOPS[i-1], b = COORD_STOPS[i];
    if(!b.districtBn || b.districtBn === a.districtBn) continue;
    var u = (a.u + b.u) / 2;
    var p = curvePoint(u), t = curveTangent(u);
    var n = new THREE.Vector3(-t.z, 0, t.x).normalize();
    var board = textBoard(b.districtBn + ' জেলা', 10, 1.7, '#0b3b4f', '#f5c86b');
    var bp = p.clone().addScaledVector(n, 6);
    board.position.set(bp.x, 3.4, bp.z);
    board.lookAt(board.position.x + n.x, 3.4, board.position.z + n.z);
    worldGroup.add(board);
  }
}

function buildLandmarks(){
  // One silhouette set per district present on this route,
  // placed near that district's first coord stop.
  var seen = {};
  COORD_STOPS.forEach(function(s){
    if(!s.districtEn || seen[s.districtEn]) return;
    var lm = areaLandmarkFor(s.districtEn);
    if(!lm) return;
    seen[s.districtEn] = true;
    var p = curvePoint(s.u), t = curveTangent(s.u);
    var n = new THREE.Vector3(-t.z, 0, t.x).normalize();
    var base = p.clone().addScaledVector(n, -34).addScaledVector(t, 10);
    var grp = new THREE.Group();
    var sil = new THREE.MeshLambertMaterial({ color:0x1e4d5c });
    if(lm.kind === 'tea'){
      for(var r=0;r<4;r++){
        var hill = new THREE.Mesh(new THREE.SphereGeometry(10 - r, 12, 8), 
          new THREE.MeshLambertMaterial({ color:0x2f7d4f }));
        hill.scale.y = 0.32;
        hill.position.set(base.x + r*7, 0, base.z + (r%2)*6);
        grp.add(hill);
      }
    } else if(lm.kind === 'coast'){
      var sea = new THREE.Mesh(new THREE.PlaneGeometry(120, 40),
        new THREE.MeshLambertMaterial({ color:0x1d7fb8, transparent:true, opacity:0.9 }));
      sea.rotation.x = -Math.PI/2; sea.position.set(base.x, -0.4, base.z - 20);
      grp.add(sea);
      var sand = new THREE.Mesh(new THREE.PlaneGeometry(120, 8),
        new THREE.MeshLambertMaterial({ color:0xe8d8a8 }));
      sand.rotation.x = -Math.PI/2; sand.position.set(base.x, -0.2, base.z - 2);
      grp.add(sand);
    } else if(lm.kind === 'city' || lm.kind === 'river-city' || lm.kind === 'port-hills'){
      for(var b2=0;b2<9;b2++){
        var h = 4 + ((b2*37) % 11);
        var tower = new THREE.Mesh(new THREE.BoxGeometry(3, h, 3), sil);
        tower.position.set(base.x + b2*4.2, h/2, base.z + (b2%3)*4);
        grp.add(tower);
      }
      if(lm.kind === 'port-hills'){
        var crane = new THREE.Mesh(new THREE.BoxGeometry(0.5, 9, 0.5), sil);
        crane.position.set(base.x + 14, 4.5, base.z + 8); grp.add(crane);
        var jib = new THREE.Mesh(new THREE.BoxGeometry(8, 0.4, 0.4), sil);
        jib.position.set(base.x + 17, 8.8, base.z + 8); grp.add(jib);
      }
    } else if(lm.kind === 'padma' || lm.kind === 'river' || lm.kind === 'river-port' || lm.kind === 'char-fields'){
      var water = new THREE.Mesh(new THREE.PlaneGeometry(120, 26),
        new THREE.MeshLambertMaterial({ color:0x2e7fb8, transparent:true, opacity:0.85 }));
      water.rotation.x = -Math.PI/2; water.position.set(base.x, -0.5, base.z - 14);
      grp.add(water);
      var boat = new THREE.Mesh(new THREE.BoxGeometry(5, 0.8, 1.6),
        new THREE.MeshLambertMaterial({ color:0x8d6e63 }));
      boat.position.set(base.x + 8, 0.1, base.z - 12); grp.add(boat);
    }
    // jamuna-bridge / hardinge / bhairab are rendered as bridge
    // scenes from their verified bridge records (buildBridgeScenes).
    var tag = textBoard(lm.labelBn + (lm.verified ? '' : ' (চিত্রায়ণ)'), 13, 1.7, '#0b3b4f', '#f5c86b');
    tag.position.set(base.x, 6.5, base.z);
    grp.add(tag);
    worldGroup.add(grp);
  });
}

function buildAreaScenes(){
  buildBridgeScenes();
  buildStationExtras();
  buildLandmarks();
}

function updateArea(state){
  updateBridgesAndCrossings(state);
  sendArea(state);
}

function setRainMode(on){
  areaState.rain = !!on;
  areaState.sentKey = '';
  var btn = document.getElementById('rainBtn');
  if(btn) btn.classList.toggle('on', areaState.rain);
  showHint(areaState.rain ? '🌧 বৃষ্টির আবহ চালু (চিত্রায়ণ)' : 'বৃষ্টির আবহ বন্ধ');
}

// ============================================================
// Area graphics expansion (user order 2026-12-08 13:42 "All"):
// corridors + palettes, bridge detail, station life, weather.
// Same honesty rules: verified records drive landmarks/bridges;
// scenery labelled illustration; position আনুমানিক.
// ============================================================

var CORRIDORS = [
  { key:'sylhet',   match:['Sylhet','Moulvibazar','Habiganj'], labelBn:'সিলেট করিডোর — চা-বাগান ও হাওর',
    day:{sky:0xbfe3f2, fog:0xd8ecf5, ground:0x9fce7a}, night:{sky:0x0d2136, fog:0x12283f, ground:0x3d5c3a} },
  { key:'coxsbazar',match:["Cox's Bazar",'Chattogram'], labelBn:'কক্সবাজার করিডোর — সাগর ও পাহাড়',
    day:{sky:0xa8dcf5, fog:0xcfeaf7, ground:0xa8d68a}, night:{sky:0x0b1e33, fog:0x10263f, ground:0x3a5a3c} },
  { key:'chattogram',match:['Chattogram','Feni','Cumilla'], labelBn:'চট্টগ্রাম করিডোর — কর্ণফুলী ও বন্দর',
    day:{sky:0xb8e0f0, fog:0xd4eaf4, ground:0x9cc97c}, night:{sky:0x0d2136, fog:0x12283f, ground:0x3d5c3a} },
  { key:'khulna',   match:['Khulna','Bagerhat','Jashore'], labelBn:'খুলনা করিডোর — সুন্দরবনের প্রান্ত',
    day:{sky:0xb5dfd8, fog:0xd2ece6, ground:0x8fc98a}, night:{sky:0x0b2233, fog:0x10283c, ground:0x37563e} },
  { key:'rajshahi', match:['Rajshahi','Chapainawabganj','Chapai Nawabganj'], labelBn:'রাজশাহী করিডোর — পদ্মা তীর',
    day:{sky:0xc4e6f5, fog:0xe2f0f7, ground:0xb5d68a}, night:{sky:0x0e2238, fog:0x142a42, ground:0x425e3c} },
  { key:'north',    match:['Rangpur','Lalmonirhat','Kurigram','Gaibandha'], labelBn:'উত্তর করিডোর — রংপুর-লালমনিরহাটের মাঠ',
    day:{sky:0xc0e4f2, fog:0xdceef6, ground:0xaed47e}, night:{sky:0x0d2136, fog:0x12283f, ground:0x3f5e3b} },
  { key:'mymensingh',match:['Mymensingh','Jamalpur','Netrokona'], labelBn:'ময়মনসিংহ করিডোর — ব্রহ্মপুত্র',
    day:{sky:0xbde2f0, fog:0xd8edf5, ground:0xa2cd7f}, night:{sky:0x0d2136, fog:0x12283f, ground:0x3d5c3a} }
];

function corridorFor(){
  var dest = STOPS[STOPS.length-1];
  var districts = {};
  STOPS.forEach(function(s){ if(s.districtEn) districts[s.districtEn]=true; });
  for(var i=0;i<CORRIDORS.length;i++){
    var c = CORRIDORS[i];
    if(dest && c.match.indexOf(dest.districtEn) >= 0) return c;
  }
  for(var j=0;j<CORRIDORS.length;j++){
    var c2 = CORRIDORS[j];
    for(var k=0;k<c2.match.length;k++) if(districts[c2.match[k]]) return c2;
  }
  return null;
}

var weatherState = { mode:'auto', effective:'clear', sentKey:'' };
var rainPoints = null, lampMats = [];

function effectiveWeather(){
  if(weatherState.mode !== 'auto') return weatherState.mode;
  var h = Math.floor(simMin/60) % 24, m = Math.floor(simMin) % 60;
  var t = h + m/60;
  if(t >= 19 || t < 5) return 'night';
  if(t >= 16.5 && t < 19) return 'golden';
  if(t >= 5 && t < 7.5) return 'fog';
  return 'clear';
}

function applyWeather(){
  var w = effectiveWeather();
  var corridor = corridorFor();
  var night = (w === 'night');
  var pal = corridor ? (night ? corridor.night : corridor.day) : null;
  if(w === 'fog'){
    scene.background = new THREE.Color(0xcfd8dc);
    scene.fog.color.setHex(0xcfd8dc); scene.fog.near = 30; scene.fog.far = 260;
    sun.intensity = 0.55;
  } else if(w === 'golden'){
    scene.background = new THREE.Color(0xf7c873);
    scene.fog.color.setHex(0xf2c98a);
    sun.intensity = 1.15; sun.color.setHex(0xffb84d);
  } else if(w === 'night'){
    scene.background = new THREE.Color(pal ? pal.sky : 0x0d2136);
    scene.fog.color.setHex(pal ? pal.fog : 0x12283f);
    sun.intensity = 0.35; sun.color.setHex(0x9db8e8);
  } else {
    scene.background = new THREE.Color(pal ? pal.sky : 0xbfe3f2);
    scene.fog.color.setHex(pal ? pal.fog : 0xd8ecf5);
    sun.intensity = 1.0; sun.color.setHex(0xffffff);
  }
  if(w !== 'fog'){ var diag = Math.sqrt(bbox.w*bbox.w + bbox.h*bbox.h); scene.fog.near = diag*0.4; scene.fog.far = diag*1.9; }
  // tint the gradient sky dome (it covers scene.background)
  var skyTint = w === 'night' ? 0x2a4460 : w === 'golden' ? 0xffbe78 : w === 'fog' ? 0xd7dee2 : 0xffffff;
  scene.traverse(function(o){
    if(o.isMesh && o.material && o.material.side === THREE.BackSide){
      o.material.color.setHex(skyTint);
    }
  });
  hemi.intensity = w === 'night' ? 0.35 : w === 'fog' ? 0.6 : 0.95;
  // station lamps glow at night / fog
  lampMats.forEach(function(mt){ mt.color.setHex(night || w==='fog' ? 0xffd98a : 0x8a94a0); });
  if(rainPoints) rainPoints.visible = (w === 'rain' || areaState.rain);
  if(w !== weatherState.effective){
    weatherState.effective = w;
    var labels = { clear:'পরিষ্কার', fog:'কুয়াশা', rain:'বৃষ্টি', golden:'সন্ধ্যার সোনালি আলো', night:'রাত' };
    bridge({ type:'weather', mode:w, labelBn:labels[w] || w,
             corridor: corridor ? corridor.labelBn : '' });
  }
}

function setWeatherMode(mode){
  weatherState.mode = mode;
  document.querySelectorAll('.wxchip').forEach(function(x){ x.classList.toggle('on', x.dataset.w === mode); });
  applyWeather();
}

function buildRain(){
  var N = 900;
  var pos = new Float32Array(N*3);
  for(var i=0;i<N;i++){ pos[i*3]=(Math.random()-0.5)*120; pos[i*3+1]=Math.random()*40; pos[i*3+2]=(Math.random()-0.5)*120; }
  var geo = new THREE.BufferGeometry();
  geo.setAttribute('position', new THREE.BufferAttribute(pos, 3));
  rainPoints = new THREE.Points(geo, new THREE.PointsMaterial({ color:0xbfe0f5, size:0.35, transparent:true, opacity:0.7 }));
  rainPoints.visible = false;
  scene.add(rainPoints);
}

function stationSize(s){
  if(s.junction) return 'major';
  var dwell = (s.arrM !== null && s.depM !== null) ? (s.depM - s.arrM) : 0;
  if(dwell >= 3) return 'medium';
  return 'small';
}

function buildStationLife(){
  COORD_STOPS.forEach(function(s){
    var size = stationSize(s);
    var p = curvePoint(s.u), t = curveTangent(s.u);
    var n = new THREE.Vector3(-t.z, 0, t.x).normalize();
    var grp = new THREE.Group();
    var rngS = mulberry32(hashStr((s.nameEn||'') + 'life'));
    // crowd density by verified station size
    var crowdN = size === 'major' ? 14 : size === 'medium' ? 8 : 3;
    var figMat = new THREE.MeshLambertMaterial({ color:0x475569 });
    var figMat2 = new THREE.MeshLambertMaterial({ color:0x7c3aed });
    for(var i=0;i<crowdN;i++){
      var fig = new THREE.Group();
      var body = new THREE.Mesh(new THREE.CylinderGeometry(0.22, 0.3, 1.1, 6), i%3 ? figMat : figMat2);
      body.position.y = 0.85; fig.add(body);
      var head = new THREE.Mesh(new THREE.SphereGeometry(0.21, 8, 6), figMat);
      head.position.y = 1.6; fig.add(head);
      fig.position.copy(p).addScaledVector(n, 4.2 + rngS()*1.6).addScaledVector(t, -12 + rngS()*24);
      fig.position.y = 0.7;
      grp.add(fig);
    }
    // platform vendors with baskets (major/medium)
    if(size !== 'small'){
      for(var v=0;v<2;v++){
        var vend = new THREE.Group();
        var vb = new THREE.Mesh(new THREE.CylinderGeometry(0.22, 0.3, 1.1, 6), figMat2);
        vb.position.y = 0.85; vend.add(vb);
        var basket = new THREE.Mesh(new THREE.CylinderGeometry(0.45, 0.35, 0.3, 8),
          new THREE.MeshLambertMaterial({ color:0xd97706 }));
        basket.position.y = 1.95; vend.add(basket);
        vend.position.copy(p).addScaledVector(n, 5.0).addScaledVector(t, -6 + v*11);
        vend.position.y = 0.7;
        grp.add(vend);
      }
    }
    // rickshaw stand outside major stations (silhouettes)
    if(size === 'major'){
      for(var r2=0;r2<3;r2++){
        var rk = new THREE.Group();
        var seat = new THREE.Mesh(new THREE.BoxGeometry(1.2, 0.5, 0.9),
          new THREE.MeshLambertMaterial({ color:0x16a34a }));
        seat.position.y = 0.7; rk.add(seat);
        var hood = new THREE.Mesh(new THREE.BoxGeometry(1.2, 0.15, 0.9),
          new THREE.MeshLambertMaterial({ color:0x0ea5e9 }));
        hood.position.set(0, 1.35, -0.2); hood.rotation.x = 0.4; rk.add(hood);
        var wheel = new THREE.Mesh(new THREE.CylinderGeometry(0.35, 0.35, 0.08, 10),
          new THREE.MeshLambertMaterial({ color:0x1f2937 }));
        wheel.rotation.z = Math.PI/2; wheel.position.set(0.5, 0.35, 0.5); rk.add(wheel);
        rk.position.copy(p).addScaledVector(n, 12.5).addScaledVector(t, -6 + r2*4);
        rk.position.y = 0.1;
        rk.lookAt(rk.position.x + t.x, 0.1, rk.position.z + t.z);
        grp.add(rk);
      }
    }
    // name-board style: small stations get the classic yellow board
    if(size === 'small'){
      var yb = textBoard(s.nameBn, 7, 1.4, '#facc15', '#1f2937');
      var ybp = p.clone().addScaledVector(n, 5.2).addScaledVector(t, 9);
      yb.position.set(ybp.x, 3.0, ybp.z);
      yb.lookAt(yb.position.x + n.x, 3.0, yb.position.z + n.z);
      grp.add(yb);
    }
    // platform lamps (glow at night/fog)
    [-10, 0, 10].forEach(function(off){
      var lampMat = new THREE.MeshLambertMaterial({ color:0x8a94a0 });
      lampMats.push(lampMat);
      var pole = new THREE.Mesh(new THREE.CylinderGeometry(0.07, 0.09, 3.6, 5),
        new THREE.MeshLambertMaterial({ color:0x374151 }));
      var lp2 = p.clone().addScaledVector(n, 4.6).addScaledVector(t, off);
      pole.position.set(lp2.x, 2.5, lp2.z); grp.add(pole);
      var bulb = new THREE.Mesh(new THREE.SphereGeometry(0.22, 8, 6), lampMat);
      bulb.position.set(lp2.x, 4.35, lp2.z); grp.add(bulb);
    });
    worldGroup.add(grp);
  });
}

function buildBridgeDetail(){
  (DATA.bridges || []).forEach(function(b){
    var midKm = (b.fromKm + b.toKm) / 2;
    var u = TOTAL_KM > 0 ? midKm / TOTAL_KM : 0;
    var p = curvePoint(u), t = curveTangent(u);
    var n = new THREE.Vector3(-t.z, 0, t.x).normalize();
    var type = bridgeTypeFor(b);
    var grp = new THREE.Group();
    // approach signals both ends (green aspect)
    [-1, 1].forEach(function(dir){
      var sp = p.clone().addScaledVector(t, dir * ((b.toKm-b.fromKm)*20 + 6)).addScaledVector(n, 3.4);
      var post = new THREE.Mesh(new THREE.CylinderGeometry(0.08, 0.1, 3.4, 5),
        new THREE.MeshLambertMaterial({ color:0x374151 }));
      post.position.set(sp.x, 1.7, sp.z); grp.add(post);
      var head2 = new THREE.Mesh(new THREE.BoxGeometry(0.5, 0.9, 0.3),
        new THREE.MeshLambertMaterial({ color:0x111827 }));
      head2.position.set(sp.x, 3.6, sp.z); grp.add(head2);
      var green = new THREE.Mesh(new THREE.SphereGeometry(0.13, 8, 6),
        new THREE.MeshLambertMaterial({ color:0x22c55e }));
      green.position.set(sp.x, 3.85, sp.z); grp.add(green);
      var red = new THREE.Mesh(new THREE.SphereGeometry(0.13, 8, 6),
        new THREE.MeshLambertMaterial({ color:0x7f1d1d }));
      red.position.set(sp.x, 3.4, sp.z); grp.add(red);
    });
    // boats + reflection streak on verified major river bridges
    if(b.major){
      for(var bt=0;bt<2;bt++){
        var boat = new THREE.Group();
        var hull = new THREE.Mesh(new THREE.BoxGeometry(4.5, 0.7, 1.4),
          new THREE.MeshLambertMaterial({ color:0x8d6e63 }));
        boat.add(hull);
        var cabin = new THREE.Mesh(new THREE.BoxGeometry(1.6, 0.8, 1.1),
          new THREE.MeshLambertMaterial({ color:0xf5f0e6 }));
        cabin.position.y = 0.7; boat.add(cabin);
        boat.position.copy(p).addScaledVector(n, -14 + bt*20).addScaledVector(t, -8 + bt*14);
        boat.position.y = -0.2;
        boat.lookAt(boat.position.x + t.x, -0.2, boat.position.z + t.z);
        grp.add(boat);
      }
      var streak = new THREE.Mesh(new THREE.PlaneGeometry(10, 60),
        new THREE.MeshBasicMaterial({ color:0xffffff, transparent:true, opacity:0.18 }));
      streak.rotation.x = -Math.PI/2;
      streak.position.set(p.x, -0.35, p.z);
      grp.add(streak);
    }
    // road passing under short bridges (arch/girder)
    if(type === 'arch' || type === 'girder'){
      var road = new THREE.Mesh(new THREE.PlaneGeometry(90, 5),
        new THREE.MeshLambertMaterial({ color:0x4b5563 }));
      road.rotation.x = -Math.PI/2;
      road.rotation.z = Math.atan2(n.x, n.z) + Math.PI/2;
      road.position.set(p.x, -0.55, p.z);
      grp.add(road);
    }
    // concrete girder parapet
    if(type === 'girder'){
      var spanLen = Math.max(14, Math.min(120, (b.toKm - b.fromKm) * 40));
      [-2.3, 2.3].forEach(function(side){
        var par = new THREE.Mesh(new THREE.BoxGeometry(0.3, 0.8, spanLen),
          new THREE.MeshLambertMaterial({ color:0xb6bec7 }));
        var pp = p.clone().addScaledVector(n, side);
        par.position.set(pp.x, 2.8, pp.z);
        par.lookAt(par.position.x + t.x, 2.8, par.position.z + t.z);
        grp.add(par);
      });
    }
    worldGroup.add(grp);
  });
}

function buildCorridorLandmarks(){
  var corridor = corridorFor();
  if(!corridor) return;
  var mid = COORD_STOPS[Math.floor(COORD_STOPS.length/2)];
  if(!mid) return;
  var p = curvePoint(mid.u), t = curveTangent(mid.u);
  var n = new THREE.Vector3(-t.z, 0, t.x).normalize();
  var base = p.clone().addScaledVector(n, -40);
  var grp = new THREE.Group();
  if(corridor.key === 'sylhet'){
    // haor water fields + tea hills
    var haor = new THREE.Mesh(new THREE.PlaneGeometry(140, 40),
      new THREE.MeshLambertMaterial({ color:0x3f9db8, transparent:true, opacity:0.8 }));
    haor.rotation.x = -Math.PI/2; haor.position.set(base.x, -0.4, base.z);
    grp.add(haor);
  } else if(corridor.key === 'khulna'){
    // Sundarbans mangrove silhouettes
    for(var i=0;i<10;i++){
      var tree = new THREE.Mesh(new THREE.ConeGeometry(2.2, 6, 6),
        new THREE.MeshLambertMaterial({ color:0x14532d }));
      tree.position.set(base.x + i*5 - 20, 3, base.z + (i%3)*4);
      grp.add(tree);
    }
  } else if(corridor.key === 'coxsbazar'){
    for(var h=0;h<3;h++){
      var hill = new THREE.Mesh(new THREE.SphereGeometry(14-h*3, 12, 8),
        new THREE.MeshLambertMaterial({ color:0x2f7d4f }));
      hill.scale.y = 0.4;
      hill.position.set(base.x + h*16 - 10, 0, base.z + 6);
      grp.add(hill);
    }
  } else if(corridor.key === 'mymensingh'){
    var river2 = new THREE.Mesh(new THREE.PlaneGeometry(160, 34),
      new THREE.MeshLambertMaterial({ color:0x2e7fb8, transparent:true, opacity:0.85 }));
    river2.rotation.x = -Math.PI/2; river2.position.set(base.x, -0.45, base.z);
    grp.add(river2);
  }
  var tag = textBoard(corridor.labelBn + ' (চিত্রায়ণ)', 16, 1.8, '#0b3b4f', '#f5c86b');
  tag.position.set(base.x, 8, base.z);
  grp.add(tag);
  worldGroup.add(grp);
}

var lastPassingKm = -10;
function updateExpansion(state){
  applyWeather();
  if(rainPoints && rainPoints.visible){
    var pos = rainPoints.geometry.attributes.position;
    for(var i=0;i<pos.count;i++){
      var y = pos.getY(i) - 0.9;
      if(y < 0) y = 40;
      pos.setY(i, y);
    }
    pos.needsUpdate = true;
    var hp = curvePoint(kmToU(state.km));
    rainPoints.position.set(hp.x, 0, hp.z);
  }
  // passing-train sound effect roughly every 2.5 km while moving
  if(state.phase === 'run' && state.speed > 20 && state.km - lastPassingKm > 2.5){
    lastPassingKm = state.km;
    bridge({ type:'passing' });
  }
}

function buildExpansion(){
  lampMats = [];
  buildStationLife();
  buildBridgeDetail();
  buildCorridorLandmarks();
  buildRain();
  applyWeather();
}
window.setWeatherMode = setWeatherMode;
