import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/app_state.dart';

/// Help & FAQ — answers to the most common questions, in the user's
/// language. Content lives here (not in app_strings) because it is
/// long-form help text, not UI chrome.
class HelpFaqScreen extends StatelessWidget {
  const HelpFaqScreen({super.key});

  static const List<({String qEn, String aEn, String qBn, String aBn})>
      _faqs = [
    (
      qEn: 'Is this app official?',
      aEn:
          'No. Amader Train is not official and is not affiliated with Bangladesh Railway. Timetables come from the published Time Table No. 54; live positions come only from passengers sharing their GPS.',
      qBn: 'এই অ্যাপটি কি সরকারি?',
      aBn:
          'না। আমাদের ট্রেন সরকারি নয় এবং বাংলাদেশ রেলওয়ের সাথে সংযুক্ত নয়। সময়সূচি প্রকাশিত টাইম টেবিল নং ৫৪ থেকে; লাইভ অবস্থান শুধু যাত্রীদের শেয়ার করা GPS থেকে আসে।',
    ),
    (
      qEn: 'Why does it say "No live data"?',
      aEn:
          'Live data appears only when a passenger on that train is sharing their location. When nobody shares, the app shows the timetable only — it never invents a live position.',
      qBn: '"লাইভ তথ্য নেই" কেন দেখায়?',
      aBn:
          'কোনো যাত্রী ওই ট্রেনে নিজের অবস্থান শেয়ার করলেই লাইভ তথ্য দেখা যায়। কেউ শেয়ার না করলে অ্যাপ শুধু সময়সূচি দেখায় — কখনো লাইভ অবস্থান বানিয়ে দেখায় না।',
    ),
    (
      qEn: 'Is sharing my location safe?',
      aEn:
          'Sharing is optional and anonymous: other users see only the train\'s position, never your name or phone number. A report expires after 10 minutes and sharing stops when you leave the share screen.',
      qBn: 'আমার অবস্থান শেয়ার করা কি নিরাপদ?',
      aBn:
          'শেয়ার করা ঐচ্ছিক ও অ্যানোনিমাস: অন্যরা শুধু ট্রেনের অবস্থান দেখে, আপনার নাম বা ফোন নম্বর নয়। রিপোর্ট ১০ মিনিট পর মুছে যায় এবং শেয়ার স্ক্রিন ছাড়লেই শেয়ার বন্ধ হয়।',
    ),
    (
      qEn: 'Why is there no platform number?',
      aEn:
          'The timetable source has no platform data, and the app never invents one. Platform numbers come only from passenger votes — when at least 3 passengers agree, the majority is shown.',
      qBn: 'প্ল্যাটফর্ম নম্বর কেন নেই?',
      aBn:
          'সময়সূচির উৎসে প্ল্যাটফর্মের তথ্য নেই, আর অ্যাপ কখনো বানিয়ে দেয় না। প্ল্যাটফর্ম নম্বর শুধু যাত্রীদের ভোট থেকে আসে — কমপক্ষে ৩ জন একমত হলে সংখ্যাগরিষ্ঠ উত্তর দেখানো হয়।',
    ),
    (
      qEn: 'Are fares current prices?',
      aEn:
          'No. Fares come from official Bangladesh Railway fare lists (mostly 2016, excluding VAT). Each fare shows its source date — check the current fare at the station before travelling.',
      qBn: 'ভাড়া কি বর্তমান দাম?',
      aBn:
          'না। ভাড়া বাংলাদেশ রেলওয়ের সরকারি ভাড়া তালিকা থেকে (বেশিরভাগ ২০১৬ সালের, ভ্যাট ছাড়া)। প্রতিটি ভাড়ার উৎসের তারিখ দেখানো হয় — ভ্রমণের আগে স্টেশনে বর্তমান ভাড়া যাচাই করুন।',
    ),
    (
      qEn: 'How do points work?',
      aEn:
          'You earn points for contributing: sharing live location, reporting delays or crowding, voting, rating journeys and helpful chat or Lost & Found posts. Points are community rewards, not an official score. The leaderboard shows contributors.',
      qBn: 'পয়েন্ট কীভাবে কাজ করে?',
      aBn:
          'অবদান রাখলে পয়েন্ট পাবেন: লাইভ অবস্থান শেয়ার, বিলম্ব/ভিড়ের রিপোর্ট, ভোট, যাত্রার রেটিং, সহায়ক চ্যাট বা হারানো-পাওয়া পোস্ট। পয়েন্ট কমিউনিটি পুরস্কার, সরকারি স্কোর নয়। লিডারবোর্ডে অবদানকারীদের দেখা যায়।',
    ),
    (
      qEn: 'Can I use the app without an account?',
      aEn:
          'Yes. Search, timetables, station boards and the live map work without an account. Profile, points sync, chat posting, Lost & Found posting and ratings need sign-in.',
      qBn: 'অ্যাকাউন্ট ছাড়া কি অ্যাপ ব্যবহার করা যায়?',
      aBn:
          'হ্যাঁ। সার্চ, সময়সূচি, স্টেশন বোর্ড ও লাইভ ম্যাপ অ্যাকাউন্ট ছাড়াই চলে। প্রোফাইল, পয়েন্ট সিঙ্ক, চ্যাট পোস্ট, হারানো-পাওয়া পোস্ট ও রেটিংয়ের জন্য সাইন-ইন লাগে।',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final strings = appState.strings;
    final isBn = appState.language == 'bn';

    return Scaffold(
      appBar: AppBar(title: Text(strings.get('help_faq'))),
      body: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: _faqs.length,
        itemBuilder: (context, index) {
          final faq = _faqs[index];
          return Card(
            child: ExpansionTile(
              title: Text(isBn ? faq.qBn : faq.qEn),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: Text(isBn ? faq.aBn : faq.aEn),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
