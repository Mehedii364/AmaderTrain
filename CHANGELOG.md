# CHANGELOG — আমাদের ট্রেন (Amader Train)

## 2.18.3 — 2026-12-08 (সম্মিলিত টেস্ট সংস্করণ: যাত্রার অনুভূতি + এলাকাভিত্তিক গ্রাফিক্স / Combined test candidate)

- **যাত্রার অনুভূতি (নতুন)** — ট্রেনে বসে যাত্রা করলে যা অনুভব করা যায়: সিটের জানালা, দরজা, কোচের ভিতরে ও বাইরের দৃশ্য; জানালা খোলা/বন্ধ/এসি কোচ (বন্ধ জানালায় বাইরের দৃশ্য ঝাপসা ও শব্দ মৃদু); লাইনের জয়েন্টের ঝাঁকুনি, ট্রেনের শব্দ (ঘোষণায় এআই কণ্ঠ), লেভেল ক্রসিং, সেতু পার হওয়ার শব্দ, দিন/রাতের আলো। যাত্রা বেছে নেওয়া ট্রেনের **প্রতিটি নির্ধারিত স্টেশনে থামে** (টাইমটেবিল ৫৪), যাত্রাবিরতির সময়সহ। অবস্থান সময়সূচি অনুযায়ী **আনুমানিক** — জিপিএস নয়; যাত্রীর লাইভ রিপোর্ট থাকলে বিলম্ব অনুযায়ী ঘড়ি ও পৌঁছানোর সময় সরে। সাপ্তাহিক বন্ধের দিনে "আজ চলবে না" ও পরের চলাচলের দিন দেখিয়ে সময়সূচি প্রিভিউ চলে। স্টেশনের তালিকায় চাপ দিলে সেই স্টেশন থেকে যাত্রা শুরু হয়। ফোনে চালু না হলে 3D রাইড ও লাইভ ম্যাপের বোতামসহ ব্যাখ্যা দেখায় — অ্যাপ কখনো ভাঙে না।
- **এলাকাভিত্তিক দৃশ্য ও আবহ (নতুন)** — যাত্রার অনুভূতি ও 3D রাইডে জেলা ব্যানার ও জেলা প্রবেশ বোর্ড (যাচাইকৃত স্টেশন রেকর্ড থেকে; জেলা না থাকলে ব্যানার লুকায়), ৭টি করিডোরের দিন/রাতের রঙ (সিলেট চা-বাগান+হাওর, কক্সবাজার সাগর+পাহাড়, চট্টগ্রাম কর্ণফুলী, খুলনা সুন্দরবন প্রান্ত, রাজশাহী পদ্মা, উত্তর মাঠ, ময়মনসিংহ ব্রহ্মপুত্র — দৃশ্য চিত্রায়ণ), সেতুর বিস্তারিত দৃশ্য ও নামবোর্ড (যমুনা/হার্ডিঞ্জ/ভৈরবসহ যাচাইকৃত সেতু), স্টেশনের জীবন (ভিড়, হকার, রিকশা স্ট্যান্ড, জংশনে ফুটব্রিজ, রাতের ল্যাম্প, চায়ের দোকান), আবহ সিস্টেম (স্বয়ংক্রিয়/কুয়াশা/বৃষ্টি/সন্ধ্যার সোনালি আলো/রাত) আর ২১টি সিন্থেসাইজড সাউন্ডস্কেপ। **একটাই শব্দ নিয়ন্ত্রণ** — আবহের শব্দেও জানালা বন্ধের মৃদুতা কাজ করে (বৃষ্টিতে ছাদের শব্দ জোরালো হয়)। সব শব্দ অফলাইন তৈরি, কোনো রেকর্ডিং নয়।
- **Journey Feel (new)** — the passenger-seat experience of the journey: seat-window, door, inside-coach and outside views; window open/closed/AC (closed glass blurs the view and muffles the sound); rail-joint vibration, synthesized train sounds (AI-voice announcements), level crossings, bridge rumble and day/night light. The journey stops at **every scheduled station** of the selected train (Timetable 54) with stoppage times. Position is a timetable **estimate** — not GPS; a passenger live-report delay shifts the clock and ETA. On the weekly off-day it opens with "Not running today", the next running day, and a timetable preview.
- **Area scenes & weather (new)** — district banners and district-entry boards from verified station records (hidden when a station has no district), seven day/night corridor palettes (Sylhet tea gardens + haor, Cox's Bazar sea + hills, Chattogram Karnaphuli, Khulna Sundarbans edge, Rajshahi Padma, northern fields, Mymensingh Brahmaputra — scenery is illustrative), detailed bridges with nameboards (verified bridges incl. Jamuna/Hardinge/Bhairab), station life (crowds, vendors, rickshaw stands, junction footbridges, night lamps, tea stalls), a weather system (auto/fog/rain/golden evening/night) and 21 synthesized soundscapes. **One sound control** — window-closed muffling applies to weather sounds too (rain on the roof grows stronger). All sounds are synthesized offline.
- Credits: MD. MEHEDI HASAN · Mehedi364 · WAFA ZONE

## 2.15.1 — 2026-12-04 (ভাড়া হালনাগাদ: 807/808 চালু + বর্তমান নিয়মে ভাড়া)
- **807 পাবনা গোধূলি / 808 পাবনা প্রভাতী এক্সপ্রেস চালু** — 20 Nov 2026 থেকে চলমান নতুন ঢাকা–পাবনা সার্ভিস এখন অ্যাপে সক্রিয়: সঠিক নাম, স্টপ (জয়দেবপুর ও ঈশ্বরদীসহ), সময় (ঢাকা 15:25 → পাবনা 21:20; পাবনা 08:00 → ঢাকা 14:10; জয়দেবপুর/ঈশ্বরদীর সময় অপ্রকাশিত — "সময় যাচাই বাকি")।
- **807/808-এর ভাড়া যোগ** — সরকারি কিলোমিটার হারে হিসাবকৃত, বাংলাদেশ রেলওয়ের প্রকাশিত স্টপ-ভিত্তিক ভাড়া ও eticket-এর সঙ্গে মিলিয়ে যাচাইকৃত (ঢাকা–পাবনা শোভন চেয়ার 425, স্নিগ্ধা 817, এসি সিট 978; ঢাকা–চাটমোহর 360)।
- **ভাড়া বর্তমান নিয়মে** — দূরত্ব-ছাড় (rebate) বাতিল (4 May 2024) ও সেতু পন্টেজ (20 Dec 2025) সহ হিসাব; যমুনা করিডোরে শহীদ এম. মনসুর আলী/উল্লাপাড়া/বরাল ব্রিজের ভাড়া প্রকাশিত তালিকার সঙ্গে মিলিয়ে সংশোধিত (যেমন ঢাকা–উল্লাপাড়া স্নিগ্ধা 616)। মূল কিলোমিটার হার (2016-এর 0.39 টাকা) বাংলাদেশ রেলওয়ে এখনো বদলায়নি — সেটাই সরকারি হার।

## 2.0.4 — 2026-12-01 (রেল নিরাপত্তা, লাইভ ট্র্যাকিং বিস্তারিত, 3D রাইড: দিন/রাত + ক্যামেরা ভিউ + স্যাটেলাইট, লাইভ তালিকা, রাডার, নিচের নেভিগেশন)
- **রেল নিরাপত্তা** — নতুন স্ক্রিন: ১১টি ছোট পাঠ, ধাপে ধাপে (১/১১ … ১১/১১), প্রতিটিতে "করবেন" ও "করবেন না" — যেমন রেললাইনে হাঁটবেন না, গেট বন্ধ থাকলে পার হবেন না, চলন্ত ট্রেনে ওঠা-নামা করবেন না, হলুদ লাইনের পেছনে দাঁড়ান, জরুরি নম্বর মনে রাখুন। হোম স্ক্রিন থেকে খোলা যায়। সাধারণ নিরাপত্তা নির্দেশনা — রেলওয়ের অফিসিয়াল প্রকাশনা নয়, স্ক্রিনে সেটা লেখা আছে।
- **লাইভ ট্র্যাকিং বিস্তারিত** — যাত্রা স্ক্রিনে এখন হেডার কার্ড: পরের স্টেশন + দূরত্ব, বিলম্ব ("৫৮ মি বিলম্বে" / "সময়মতো"), বর্তমান গতি, বাকি পথ, অগ্রগতি %; লাইভ থাকলে "লাইভ" ব্যাজ, না থাকলে "আনুমানিক" চিহ্ন। দুটি ট্যাব: **পুরো রুট** (সব স্টপ, সময়সূচি অনুযায়ী) ও **অগ্রগতি** (প্রগ্রেস বার, পরিসংখ্যান, সাম্প্রতিক বিলম্ব)। দূরত্ব সময়সূচিতে না থাকলে (যেমন একতা ৭০৫ ও মহানগর প্রভাতী ৭০৪-এর সব স্টপে distance_km নেই) "যাচাই বাকি" দেখায় — দূরত্ব বানানো হয় না।
- **3D রাইড** — দিন/রাত বোতাম (রাতে অন্ধকার আকাশ, জ্বলন্ত জানালা, হেডলাইটের আলো), ক্যামেরা ভিউ: **চেজ ভিউ** (ট্রেনের পেছন থেকে সামনের পথ) ও **পাশ থেকে** (সাইড প্রোফাইল), জুম +/− বোতাম, শব্দ বোতাম (অ্যালার্টের শব্দ চালু/বন্ধ — সেটিংসের সঙ্গে যুক্ত)। **স্যাটেলাইট ব্যাকগ্রাউন্ড** — Esri স্যাটেলাইট ছবির উপর স্টাইলাইজড 3D ট্রেন আঁকা (2D/3D লেয়ার সুইচার; আসল 3D স্যাটেলাইট ইঞ্জিন নয়, স্ক্রিনে লেখা আছে); অবস্থান না পেলে ম্যাপ বাংলাদেশের উপর কেন্দ্রীভূত হয়। নিচে নতুন কার্ড: পরের স্টেশন, দূরত্ব, ETA, বিলম্ব/গতি, অগ্রগতি, **বিস্তারিত** ও **চ্যাট** বোতাম। 3D এখনো স্কিম্যাটিক (CustomPainter, আসল 3D ইঞ্জিন নয়); অ্যাম্বিয়েন্ট ট্রেন অডিও এই সংস্করণে নেই।
- **নিচের নেভিগেশন** — হোম / লাইভ / রাডার / চ্যাট / প্রোফাইল — পাঁচটি মূল বিভাগ এখন নিচের বার থেকে খোলা যায়।
- **হোম লাইভ পরিসংখ্যান** — উপরে কার্ড: **লাইভ এখন** (সক্রিয় GPS রিপোর্ট থাকা ট্রেন), **সময়মতো**, **বিলম্বিত** — সব সংখ্যা আসল ডেটা থেকে গণনা করা, কখনো হার্ড-কোড করা নয়। লাইভ রিপোর্ট না থাকলে তিনটিই ০, সঙ্গে ছোট নোট। পাশে **কাছের স্টেশন** কার্ড — GPS থেকে কাছের যাচাইকৃত স্টেশন (নাম, দূরত্ব মি/কি.মি., কোড), পরিবর্তনের অপশনসহ (ম্যানুয়াল পছন্দ সংরক্ষিত থাকে)।
- **লাইভ ট্রেন তালিকা** (নতুন স্ক্রিন, নিচের "লাইভ") — এখন চলমান সব ট্রেন: ফিল্টার (সবগুলো / সময়মতো / বিলম্বিত), সর্ট (কাছাকাছি / সর্বশেষ আপডেট), নাম/নম্বর দিয়ে খোঁজা। প্রতিটি কার্ডে নাম (EN+BN), নম্বর, রুট, বিলম্ব ব্যাজ (+১১ মি / সময়মতো / বিলম্ব জানা যায়নি), অগ্রগতি %, পরের স্টপ + প্রত্যাশিত সময়, গতি ও **3D ভিউ** বোতাম। বিলম্ব শুধু লাইভ রিপোর্ট + স্টপের দূরত্ব থাকলে জানা যায় — TT-54-এ বেশিরভাগ ট্রেনের distance_km নেই, তাই অনেক ক্ষেত্রে "বিলম্ব জানা যায়নি" দেখায়।
- **ট্রেন বিবরণ (আপগ্রেড)** — লাইভ হেডার: বিলম্ব, গতি, বাকি পথ, "লাইভ · এইমাত্র" ব্যাজ (লাইভ GPS থাকলেই, নইলে "অনুমান"), উৎস → গন্তব্য + সময়সহ প্রগ্রেস বার, বর্তমান অবস্থান (লাইভ GPS থেকে কাছের যাচাইকৃত স্টেশন — আনুমানিক, বানানো নাম নয়)। তিনটি ট্যাব: **স্টপ** (স্টপ, ভাড়া, ভোট, ভিড়, রেটিং), **3D** (3D রাইড খোলে), **চ্যাট** (সাম্প্রতিক বার্তা + চ্যাট খোলার বোতাম)। বোতাম: **আমি এই ট্রেনে আছি** (GPS শেয়ার), **স্টেশনে আছি?** (ট্রেনের আগমন/প্রস্থান রিপোর্ট — ৩টি রিপোর্টে নিশ্চিত হয়, ভোটের নিয়মেই), **আমাকে জানান** (৪ ধরনের অ্যালার্ট সেটআপে যায়)।
- **রাডার** (নতুন স্ক্রিন, নিচের "রাডার") — পুরো বাংলাদেশের ম্যাপে চলমান সব ট্রেন **দিকের তীর** হিসেবে (লাল = বিলম্বিত, সবুজ = সময়মতো, ধূসর = অনুমান), সঙ্গে ৭১টি যাচাইকৃত স্টেশনের বিন্দু। ফিল্টার: সবগুলো / বিলম্বিত / সময়মতো / আপ (ঢাকাগামী — গন্তব্য ঢাকা হলে)। নিচে লেজেন্ড লাইন (তীর = দিক, আপডেটের সময়সহ)। ট্রেনে চাপ দিলে বিবরণ খোলে। শুধু অবস্থান নির্ণয়যোগ্য ট্রেনই ম্যাপে দেখায়।
- **পুরো রুট এক ম্যাপে** — লাইভ ম্যাপে ট্রেন বেছে নিলে **পুরো রুট** বোতাম: স্যাটেলাইট ম্যাপে পুরো রুট জুম-আউট করে সব স্টপসহ দেখায়; বন্ধ করলে আগের ম্যাপ টাইপ ফিরে আসে।
- **যাত্রার টাইমলাইন (আপগ্রেড)** — প্রতিটি স্টপে নির্ধারিত সময় **ও** প্রত্যাশিত সময় (বর্তমান বিলম্ব অনুযায়ী সরে — যেমন ৭:২৩ নির্ধারিত / ৭:৩৪ প্রত্যাশিত), পার হওয়া / এখন / আসন্ন অবস্থা, ভাঁজ করা যায় এমন "ইতিমধ্যে পার হওয়া স্টেশন দেখান" অংশ, আর **ট্রেনে যান** বোতাম (লাইভ অবস্থানে স্ক্রল করে)।
- **ট্রেন চ্যাট তালিকা (আপগ্রেড)** — সক্রিয় ট্রেন চ্যাটের তালিকা: খোঁজা যায়, শেষ বার্তা + সময়, অপঠিত ব্যাজ, প্রতি ট্রেনে সদস্য সংখ্যা (এই ডিভাইসে সংরক্ষিত বার্তার ভিন্ন প্রেরকদের গণনা — সার্ভার সংখ্যা নয়, নোটে লেখা আছে)। চ্যানেল খুললে অপঠিত চিহ্ন মুছে যায়।
- নতুন টেস্ট: `test/rail_safety_test.dart`, `test/journey_detail_test.dart`, `test/live_trains_test.dart`, `test/station_events_test.dart`, `test/chat_channels_test.dart` (CI-তে প্রথম রান হবে — এখানে Flutter SDK নেই, তাই চালানো হয়নি)।

## 2.0.3 — 2026-12-01 (লাইভ ম্যাপ: স্যাটেলাইট ভিউ, ট্রেনের নাম, চলন্ত ট্রেন)
- লাইভ ম্যাপে এখন **৪ ধরনের ম্যাপ** বেছে নেওয়া যায় — সাধারণ (OpenStreetMap), স্যাটেলাইট (Esri World Imagery), হাইব্রিড (স্যাটেলাইট + নাম/সীমানা), ভূখণ্ড (OpenTopoMap) — সব ফ্রি, কোনো API key লাগে না; পছন্দ ডিভাইসে সংরক্ষিত থাকে।
- মার্কারে এখন **ট্রেনের নাম + নম্বর** লেখা থাকে (যেমন "লালমনি এক্সপ্রেস ৭৫১") — শুধু নম্বর নয়। ট্রেনে চাপ দিলে নিচে বিস্তারিত কার্ড আসে: পরের স্টপ, গতি/রিপোর্টের সময়, **"আমি এই ট্রেনে আছি"** বোতাম, আর রুটের রেখা (polyline)।
- মার্কার এখন **মসৃণভাবে চলে** — নতুন অবস্থান পেলে আগের জায়গা থেকে নতুন জায়গায় অ্যানিমেশন হয়, রুটের রেখা ধরে ট্রেন চলতে দেখা যায়।
- লাইভ রিপোর্ট নেই এমন চলন্ত ট্রেনের জন্য **সময়সূচি অনুযায়ী অনুমান** (ধূসর, ড্যাশ করা মার্কার, "অনুমান — সময়সূচি অনুযায়ী") — লাইভ বলে চালানো হয় না।
- **যাচাই করা স্থানাঙ্ক:** ৭১টি বড় স্টেশনের আসল স্থানাঙ্ক OpenStreetMap থেকে যাচাই করে যোগ করা হয়েছে (`flutter/assets/data/station_coordinates.json`)। বাকি ৩৭৭টি স্টেশনের (রংপুর, যশোর, পীরগাছা, উল্লাপাড়া, তিস্তা, ব্রাহ্মণবাড়িয়া, কুলাউড়া, শায়েস্তাগঞ্জ, বুড়িমারী, ঠাকুরগাঁও রোড, রাজবাড়ী, নোয়াখালী, লাকসাম, বরাল ব্রিজসহ) এখনো যাচাই করা স্থানাঙ্ক নেই — সেগুলো ম্যাপে বসানো হয় না, অনুমানও দেখানো হয় না।
- ম্যাপ লোড না হলে (ইন্টারনেট নেই) **অফলাইন ভিউ** — মার্কার সাদা পটভূমিতে দেখায়, "ম্যাপ লোড হয়নি — অফলাইন ভিউ" নোটিশ + আবার চেষ্টার বোতাম।
- নতুন টেস্ট: `test/map_type_test.dart`, `test/estimated_position_test.dart` (CI-তে প্রথম রান হবে — এখানে Flutter SDK নেই, তাই চালানো হয়নি)।

- Settings-এ **ট্রেনের রং** বেছে নেওয়া যায় (৮টি রং) — লাইভ ম্যাপের ট্রেন মার্কার, 3D রাইডের ট্রেন আর যাত্রার প্রগ্রেস বারে সেই রং দেখায়; পছন্দ ডিভাইসে সংরক্ষিত থাকে। v1-এ রং শুধু নিজের ডিভাইসে প্রযোজ্য।
- ঠিক করা হয়েছে: ৩টি টেস্ট ফাইলে ভুল প্যাকেজ নাম (`train_tracker_bd_2in1`) ছিল — আসল প্যাকেজ `train_tracker_bd`-তে ঠিক করা হয়েছে।

## 2.0.1 — 2026-12-01 (নাম পরিবর্তন)
- অ্যাপের নাম বদলে **আমাদের ট্রেন 🚆 / Amader Train** করা হয়েছে (আগে: Train Tracker BD)। লঞ্চার লেবেল, হোম স্ক্রিন, সেটিংস, FAQ ও ডকস — সব জায়গায় নতুন নাম। প্যাকেজ নাম ও ফিচার অপরিবর্তিত।

## 2.0.0 — 2026-12-01 (2-in-1 build)

Combines the best features of TrainJatra and BD Train Tracking
(Gatishil) into one app, on top of the Phase 1 base
(search, schedules, station boards, live map).

### Added

- **Offline-first bundled dataset** — 309 trains, 448 stations, 4,239
  stops, 80,120 fares converted from TT-54 seed SQL into
  `flutter/assets/data/*.json` (`tools/convert_seeds.py`). Search,
  timetables, station boards and fares work without internet.
  `TrainRepository` (extends `ApiService`) serves local data first and
  falls back to the server only when local data cannot answer.
- **"I'm on the train" — anonymous live sharing.** No login required.
  GPS report validated (Bangladesh bbox, speed 0–160 km/h, train runs
  today, 10-minute expiry). Merges local + server reports, newest
  first. When nobody shares, the app says clearly there is NO live data.
- **Journey progress screen** — progress along the route, next station,
  estimated speed, delay, stop-by-stop timeline (scheduled vs expected),
  recent delays. Refreshes every 30 s.
- **3D Ride (headline feature)** — the train moving on a 3D perspective
  track (CustomPainter, vanishing point). Stations placed by route
  distance — honestly labelled a schematic, not a real map (no station
  coordinates exist in the dataset).
- **Station alerts — all 4 types:** distance (10 km / 5 km / custom),
  arrival, departure, pre-departure reminder (15/30/60 min / custom).
  Distance alerts are gated behind verified station coordinates
  (currently none — the UI explains this instead of guessing).
  Alerts fire once and land in an alerts inbox.
- **Coach-stop + platform voting** — where the ক coach stops and which
  platform; majority shown only after 3+ votes, ties show nothing.
- **Favourites** — trains + stations, persisted on-device.
- **Community chat ("Msg")** — per-train + general channels, anonymous
  nicknames, 24h expiry, report → 3 reports hides a message, banned
  words blocked, phone numbers rejected.
- **Lost & Found** — lost/found posts, labelled "unverified user claim";
  no phone numbers in posts; owner can mark returned / delete.
- **Delay history** — per-train lateness pattern by weekday (bar chart)
  + recent observations, from local delay records.
- **Crowding reports** — per-coach levels (খালি / মোটামুটি / ভিড় /
  ঠাসাঠাসি), majority of fresh (2h) reports.
- **Shop** — travel-gear catalogue page only (8 demo products, demo
  prices). No ordering or payment.
- **Bangla-first** — Bangla default on first launch; English toggle;
  dark + light theme; 12/24-hour clock setting.
- **Live-report backend contract** — `docs/live-api.md` (live reports,
  alerts, votes, crowding, chat, Lost & Found, delay history). Spec
  only; no server built.
- **GitHub Actions CI** — `.github/workflows/build-apk.yml`
  (analyze + test + debug/release APK; system `gradle`, wrapper
  generated in CI, not `./gradlew`).
- **BUILD-BANGLA.md** — Bangla build guide (Android Studio + GitHub
  Actions) + how to load the seed data.
- **Tests** — 9 new unit-test files: journey progress, live validation,
  vote tally, alert evaluation (all 4 triggers), community features
  (crowd tally, delay chart, chat validation), rating summary,
  points ledger + dedupe, RBAC matrix.
- **User profile** — profile screen with display name, optional
  phone/email, home station, favourite trains/stations, personal stats
  (trips tracked, reports sent, points). Edit profile + photo
  (`image_picker`, stored on-device in v1).
- **Rating system** — rate a journey (punctuality, crowding,
  cleanliness 1–5); averages on train pages, labelled user-reported;
  moderation-rejected ratings excluded from averages.
- **Points system** — earn for live sharing (10), delay/crowding
  reports (5), votes (2), ratings (3), chat (3), Lost & Found (5);
  per-day dedupe by refId; points on profile + leaderboard
  (local-only in v1, labelled as such).
- **Admin panel + RBAC** — Admin role with dashboard (total users,
  live sharers, pending reports, chat flags, Lost & Found posts),
  user management (list/view/block), moderation queue (chat,
  Lost & Found, ratings), report verification, data management
  (changes audit-logged with who/when), announcements, points rules
  config. **AuthN separate from AuthZ**: 401 = not logged in,
  403 = logged in but not allowed; server-side permission checks on
  every action (spec in `docs/live-api.md` §9); UI gating only hides
  buttons. Demo preview when not staff, actions disabled.
- **GPS + tracker** — \"I'm on the train\" sharing uses phone GPS,
  validated against the route, shown on the live map; consent dialog
  on first share, GPS accuracy shown while sharing, own position
  marker on the live map, sharing always optional and anonymous.
- **Complete account set** — change password, notification settings
  (which alerts on/off), search/trip history, my reports + my Lost &
  Found posts, my ratings, help/FAQ, feedback / report-a-problem,
  logout, delete my account (password confirm + local data wipe).
  **Sign-in optional** — guests use search, schedules and the live
  map without an account.
- **Backend contract extended** — `docs/live-api.md` §9 (RBAC + admin
  endpoints, 401/403 semantics, audit) and §10 (points, ratings,
  profile, feedback, announcements endpoints).

### Changed

- Version 1.0.0+1 → **2.0.0+2**.
- `AppState.load()` defaults to Bangla on first launch; added clock
  format (12/24h).
- `Station` gained nullable `lat`/`lng` (all null in the bundled data).
- `ShareLocationScreen` no longer requires login (anonymous sharing).
- Train detail screen: favourite heart, action chips (Journey, 3D Ride,
  Msg, Alerts, Lost & Found, Delay history), fare-source note,
  coach/platform vote card, crowding card, rating card.
- Home screen: quick links for Favourites, Alerts, Msg, Shop,
  Lost & Found, Profile, Leaderboard, Admin (staff only), About;
  active-announcements banner (dismissible). Settings: clock format,
  notification settings, change password, Help/FAQ, feedback,
  logout, delete account, About link.
- Share screen: GPS consent dialog on first share, GPS accuracy
  display, points award + trip-history record. Journey screen:
  trip-history record on open, notification settings passed to alert
  evaluation, delay-report points. Live map: own-position marker +
  "you are sharing" chip. Vote/crowd cards, chat and Lost & Found:
  points awards; chat + posting are sign-in gated (guests browse only).

### Honest limits (unchanged from README)

- No APK compiled here (local Android builds blocked; Java TLS
  egress blackholed). Build via CI or Android Studio.
- Live data needs real users sharing.
- Community features are on-device in v1 (no server yet).
- Station alerts are evaluated in-app in v1 (no background alarms).
- Shop is catalogue-only.
- `flutter analyze` / `flutter test` NOT run here (no Flutter SDK on
  this machine) — CI is the first run.
- Station coordinates: none. Distance alerts + geometric snap-to-route
  are pending verified coordinates.
- Admin actions are client-side in v1 (local demo stores); real
  enforcement needs the server from `docs/live-api.md` §9.
- Profile photos are stored on-device in v1; the upload endpoint is
  specified in `docs/live-api.md` §10.
