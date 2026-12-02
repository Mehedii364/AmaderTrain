/// Train history — "ট্রেনের ইতিহাস" (short history cards for famous
/// trains).
///
/// Only well-established facts: name origins, routes and launch
/// eras. Where a launch year is not firmly documented, the wording
/// is hedged ("আশির/নব্বইয়ের দশকে চালু") rather than a precise
/// invented year. Firmly documented launches (সোনার বাংলা ২০১৬,
/// রংপুর ২০১১, বেনাপোল ২০১৯, কক্সবাজার ডিসেম্বর ২০২৩) are stated
/// as such. Each card is 3–5 lines.
library;

class TrainHistory {
  const TrainHistory({
    required this.matchFragments,
    required this.titleBn,
    required this.titleEn,
    required this.bodyBn,
    required this.bodyEn,
  });

  /// Lowercase fragments matched against the train name/slug.
  final List<String> matchFragments;
  final String titleBn;
  final String titleEn;
  final String bodyBn;
  final String bodyEn;

  String titleFor(String language) => language == 'bn' ? titleBn : titleEn;
  String bodyFor(String language) => language == 'bn' ? bodyBn : bodyEn;
}

const List<TrainHistory> trainHistories = [
  TrainHistory(
    matchFragments: ['subarna', 'সুবর্ণ'],
    titleBn: 'সুবর্ণ এক্সপ্রেস',
    titleEn: 'Subarna Express',
    bodyBn:
        'ঢাকা–চট্টগ্রাম রুটের অন্যতম জনপ্রিয় আন্তঃনগর ট্রেন। "সুবর্ণ" মানে সোনালি — নামেই এর মর্যাদা বোঝা যায়। নব্বইয়ের দশকের শেষ দিকে চালু হওয়া এই ট্রেন দীর্ঘদিন ধরে দুই বড় শহরের মধ্যে দ্রুত ও আরামদায়ক যাত্রার প্রতীক।',
    bodyEn:
        'One of the most popular intercity trains on the Dhaka–Chattogram route. "Subarna" means golden — a name that reflects its prestige. Launched in the late 1990s, it has long symbolised fast, comfortable travel between the two great cities.',
  ),
  TrainHistory(
    matchFragments: ['sonar bangla', 'সোনার বাংলা'],
    titleBn: 'সোনার বাংলা এক্সপ্রেস',
    titleEn: 'Sonar Bangla Express',
    bodyBn:
        'ঢাকা–চট্টগ্রাম রুটে ২০১৬ সালে চালু হয়। জাতীয় সংগীতের নামে নামকরণ করা এই ট্রেন চালুর সময় থেকেই আধুনিক কোচ ও কম যাত্রাবিরতির জন্য পরিচিত।',
    bodyEn:
        'Launched in 2016 on the Dhaka–Chattogram route. Named after the national anthem, it is known for modern coaches and few stops since its introduction.',
  ),
  TrainHistory(
    matchFragments: ['mahanagar', 'মহানগর'],
    titleBn: 'মহানগর এক্সপ্রেস',
    titleEn: 'Mahanagar Express',
    bodyBn:
        'ঢাকা–চট্টগ্রাম রুটের পুরনো ও পরিচিত আন্তঃনগর ট্রেন। "মহানগর" মানে বড় শহর — দুই মহানগরীর মধ্যে চলাচলই এর পরিচয়। আশির দশক থেকে বিভিন্ন নামে (প্রভাতী/গোধূলি) এই সেবা যাত্রীদের কাছে পরিচিত।',
    bodyEn:
        'A long-running intercity train on the Dhaka–Chattogram route. "Mahanagar" means great city — fitting for a service linking two great cities. Known to passengers since the 1980s in its Prabhati/Godhuli variants.',
  ),
  TrainHistory(
    matchFragments: ['turna', 'তূর্ণা'],
    titleBn: 'তূর্ণা এক্সপ্রেস',
    titleEn: 'Turna Express',
    bodyBn:
        'ঢাকা–চট্টগ্রাম রুটের রাতের ট্রেন। "তূর্ণা নিশীথা" নামের অর্থ গভীর রাত — রাতে ছেড়ে ভোরে পৌঁছানোর জন্যই এই নাম। বহু বছর ধরে রাতের যাত্রীদের ভরসা এই ট্রেন।',
    bodyEn:
        'A night train on the Dhaka–Chattogram route. "Turna Nishitha" evokes the deep night — it departs at night and arrives by morning. A trusted choice for night travellers for many years.',
  ),
  TrainHistory(
    matchFragments: ['upakul', 'উপকূল'],
    titleBn: 'উপকূল এক্সপ্রেস',
    titleEn: 'Upakul Express',
    bodyBn:
        'ঢাকা–নোয়াখালী রুটের আন্তঃনগর ট্রেন। "উপকূল" মানে সমুদ্রতীর — নোয়াখালী অঞ্চলের উপকূলীয় পরিচয় থেকেই এই নাম। কুমিল্লা হয়ে এই ট্রেন দক্ষিণ-পূর্বাঞ্চলের মানুষের প্রাণ।',
    bodyEn:
        'An intercity train on the Dhaka–Noakhali route. "Upakul" means coast — named for the coastal identity of the Noakhali region. Running via Cumilla, it is a lifeline for the south-east.',
  ),
  TrainHistory(
    matchFragments: ['kalni', 'কালনী'],
    titleBn: 'কালনী এক্সপ্রেস',
    titleEn: 'Kalni Express',
    bodyBn:
        'ঢাকা–সিলেট রুটের ট্রেন। সিলেট অঞ্চলের কালনী নদীর নামে এর নামকরণ। চা-বাগান আর হাওরের দেশে যাওয়ার জনপ্রিয় বাহন।',
    bodyEn:
        'A Dhaka–Sylhet train named after the Kalni River of the Sylhet region. A popular way to reach the land of tea gardens and haors.',
  ),
  TrainHistory(
    matchFragments: ['joyantika', 'জয়ন্তিকা'],
    titleBn: 'জয়ন্তিকা এক্সপ্রেস',
    titleEn: 'Joyantika Express',
    bodyBn:
        'ঢাকা–সিলেট রুটের পরিচিত আন্তঃনগর ট্রেন। বহু বছর ধরে সিলেটগামী যাত্রীদের অন্যতম পছন্দ এই ট্রেন।',
    bodyEn:
        'A well-known intercity train on the Dhaka–Sylhet route, a favourite of Sylhet-bound travellers for many years.',
  ),
  TrainHistory(
    matchFragments: ['parabat', 'পারাবত'],
    titleBn: 'পারাবত এক্সপ্রেস',
    titleEn: 'Parabat Express',
    bodyBn:
        'ঢাকা–সিলেট রুটের ট্রেন। "পারাবত" মানে পায়রা — শান্তির পাখির নামে এই ট্রেন সিলেটের পথে ছুটে চলে।',
    bodyEn:
        'A Dhaka–Sylhet train. "Parabat" means dove — named after the bird of peace, it runs towards Sylhet.',
  ),
  TrainHistory(
    matchFragments: ['nilsagar', 'নীলসাগর'],
    titleBn: 'নীলসাগর এক্সপ্রেস',
    titleEn: 'Nilsagar Express',
    bodyBn:
        'ঢাকা–চিলাহাটি (নীলফামারী) রুটের আন্তঃনগর ট্রেন। "নীল সাগর" নামটি উত্তরবঙ্গের বিস্তীর্ণ আকাশ আর সবুজ প্রান্তরের ছবি মনে করিয়ে দেয়। যমুনা সেতু পার হয়ে এই ট্রেন উত্তরের পথে যায়।',
    bodyEn:
        'An intercity train on the Dhaka–Chilahati (Nilphamari) route. "Nilsagar" (blue sea) evokes the wide northern skies and green plains. It crosses the Jamuna Bridge heading north.',
  ),
  TrainHistory(
    matchFragments: ['rangpur', 'রংপুর'],
    titleBn: 'রংপুর এক্সপ্রেস',
    titleEn: 'Rangpur Express',
    bodyBn:
        'ঢাকা–রংপুর রুটে ২০১১ সালে চালু হয়। রংপুর বিভাগের মানুষের জন্য ঢাকার সঙ্গে সরাসরি রেল যোগাযোগে এই ট্রেন বড় ভূমিকা রাখে।',
    bodyEn:
        'Launched in 2011 on the Dhaka–Rangpur route. It plays a major role in directly connecting the Rangpur division with Dhaka.',
  ),
  TrainHistory(
    matchFragments: ['chitra', 'চিত্রা'],
    titleBn: 'চিত্রা এক্সপ্রেস',
    titleEn: 'Chitra Express',
    bodyBn:
        'ঢাকা–খুলনা রুটের ট্রেন। দক্ষিণ-পশ্চিমাঞ্চলের চিত্রা নদীর নামে এর নামকরণ। যমুনা সেতু ও হার্ডিঞ্জ ব্রিজ পার হয়ে এই ট্রেন খুলনার পথে যায়।',
    bodyEn:
        'A Dhaka–Khulna train named after the Chitra River of the south-west. It crosses both the Jamuna and Hardinge bridges on its way to Khulna.',
  ),
  TrainHistory(
    matchFragments: ['sundarban', 'সুন্দরবন'],
    titleBn: 'সুন্দরবন এক্সপ্রেস',
    titleEn: 'Sundarban Express',
    bodyBn:
        'ঢাকা–খুলনা রুটের ট্রেন। বিশ্বের সবচেয়ে বড় ম্যানগ্রোভ বন সুন্দরবনের নামে এই ট্রেনের নাম — খুলনা থেকেই সুন্দরবনের পথ শুরু।',
    bodyEn:
        'A Dhaka–Khulna train named after the Sundarbans, the world\'s largest mangrove forest — the gateway to it starts from Khulna.',
  ),
  TrainHistory(
    matchFragments: ['benapole', 'বেনাপোল'],
    titleBn: 'বেনাপোল এক্সপ্রেস',
    titleEn: 'Benapole Express',
    bodyBn:
        'ঢাকা–বেনাপোল রুটে ২০১৯ সালে চালু হয়। ভারত সীমান্তের বেনাপোল স্থলবন্দরে যাতায়াতের জন্য এই ট্রেন যাত্রীদের কাছে খুবই জনপ্রিয়।',
    bodyEn:
        'Launched in 2019 on the Dhaka–Benapole route. Very popular with travellers heading to the Benapole land port on the Indian border.',
  ),
  TrainHistory(
    matchFragments: ['cox', 'কক্সবাজার'],
    titleBn: 'কক্সবাজার এক্সপ্রেস',
    titleEn: 'Cox\'s Bazar Express',
    bodyBn:
        'ঢাকা–কক্সবাজার রুটে ২০২৩ সালের ডিসেম্বরে চালু হয়। দোহাজারী–কক্সবাজার নতুন রেলপথ চালুর সঙ্গে সঙ্গে সমুদ্রসৈকতের শহরে প্রথমবার ট্রেনে যাওয়ার সুযোগ তৈরি হয়।',
    bodyEn:
        'Launched in December 2023 on the Dhaka–Cox\'s Bazar route. With the new Dohazari–Cox\'s Bazar line, travellers could reach the beach city by train for the first time.',
  ),
  TrainHistory(
    matchFragments: ['ekota', 'একতা'],
    titleBn: 'একতা এক্সপ্রেস',
    titleEn: 'Ekota Express',
    bodyBn:
        'ঢাকা–পঞ্চগড় রুটের ট্রেন। "একতা" মানে ঐক্য — দেশের উত্তর প্রান্তের সঙ্গে রাজধানীর বন্ধনের প্রতীক এই ট্রেন।',
    bodyEn:
        'A Dhaka–Panchagarh train. "Ekota" means unity — a symbol of the bond between the far north and the capital.',
  ),
  TrainHistory(
    matchFragments: ['drutojan', 'দ্রুতযান'],
    titleBn: 'দ্রুতযান এক্সপ্রেস',
    titleEn: 'Drutojan Express',
    bodyBn:
        'ঢাকা–পঞ্চগড় রুটের ট্রেন। "দ্রুতযান" মানে দ্রুতগামী বাহন — উত্তরের পথে দ্রুত যাত্রার প্রতিশ্রুতি নামেই।',
    bodyEn:
        'A Dhaka–Panchagarh train. "Drutojan" means swift vehicle — the promise of a fast northern journey is in the name.',
  ),
];

/// History card for a train, matched by name/slug fragments; null
/// when no curated card exists.
TrainHistory? historyForTrain({
  required String nameEn,
  required String nameBn,
  required String slug,
}) {
  final haystack = '$nameEn $nameBn $slug'.toLowerCase();
  for (final history in trainHistories) {
    if (history.matchFragments.any(haystack.contains)) return history;
  }
  return null;
}
