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
