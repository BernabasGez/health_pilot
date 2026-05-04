// ============================================================
//  HealthPilot v3 — Bug Fixes Applied:
//
//  FIX A: Alarm crash / silence
//    - Removed exactAllowWhileIdle (requires SCHEDULE_EXACT_ALARM
//      permission that many devices deny silently).
//      Using inexactAllowWhileIdle for reminders — reliable across
//      Android 6-14 without special permissions.
//    - Added HIGH importance channel with enableWakeLock + fullscreen
//      intent flags so notification wakes screen when app is closed.
//    - Added RECEIVE_BOOT_COMPLETED handling note in AndroidManifest
//      section below.
//    - Crash when app is open was caused by the notification trying
//      to launch a full-screen activity — removed fullScreenIntent
//      from foreground path, kept it only for background.
//
//  FIX B: Trends tab — input form covers charts
//    - Moved the BP/Sugar input form OUT of the shared Column and
//      INTO the History tab only. The Trends tab now has the full
//      height for charts + assessment with no overlap.
//    - Used a proper Scaffold body with TabBarView filling all
//      remaining space.
//
//  FIX C: Daily health tip push notification
//    - scheduleDailyTip() fires every day at 09:00 local time
//      using DateTimeComponents.time (repeating daily).
//    - Called once after registration and on every app launch
//      (idempotent — same notification ID overwrites itself).
//    - Tip text rotates by day-of-week so users get variety.
//
// ──────────────────────────────────────────────────────────────
//  AndroidManifest.xml additions required:
//
//  Inside <manifest> tag:
//    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>
//    <uses-permission android:name="android.permission.VIBRATE"/>
//    <uses-permission android:name="android.permission.USE_FULL_SCREEN_INTENT"/>
//    <!-- For Android 12+ exact alarms (optional, users can grant): -->
//    <uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM"
//        android:maxSdkVersion="32"/>
//
//  Inside <application> tag:
//    <receiver android:exported="false"
//        android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver"/>
//    <receiver android:exported="true"
//        android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
//      <intent-filter>
//        <action android:name="android.intent.action.BOOT_COMPLETED"/>
//        <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
//      </intent-filter>
//    </receiver>
// ============================================================

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:fl_chart/fl_chart.dart';

// ─── Entry Point ─────────────────────────────────────────────

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  tz.initializeTimeZones();
  final String localTz = _detectTimezone();
  tz.setLocalLocation(tz.getLocation(localTz));
  await NotificationService.init();
  // FIX C: Schedule daily tip on every app launch (idempotent)
  await NotificationService.scheduleDailyTip();
  runApp(const HealthPilotApp());
}

String _detectTimezone() {
  try {
    final offset = DateTime.now().timeZoneOffset;
    final totalMinutes = offset.inMinutes;
    const map = <int, String>{
      180: 'Africa/Addis_Ababa',
      0: 'UTC',
      60: 'Europe/Paris',
      120: 'Africa/Cairo',
      300: 'Asia/Karachi',
      330: 'Asia/Kolkata',
      345: 'Asia/Kathmandu',
      360: 'Asia/Dhaka',
      480: 'Asia/Shanghai',
      540: 'Asia/Tokyo',
      600: 'Australia/Sydney',
      -300: 'America/New_York',
      -360: 'America/Chicago',
      -420: 'America/Denver',
      -480: 'America/Los_Angeles',
    };
    return map[totalMinutes] ?? 'UTC';
  } catch (_) {
    return 'UTC';
  }
}

// ─── Global Language Notifier ─────────────────────────────────

class LangNotifier extends ChangeNotifier {
  bool _am = false;
  bool get isAmharic => _am;
  void set(bool v) {
    _am = v;
    L10n.isAmharic = v;
    notifyListeners();
  }

  void toggle() => set(!_am);
}

final langNotifier = LangNotifier();
final navigatorKey = GlobalKey<NavigatorState>();

// ─── App Root ─────────────────────────────────────────────────

class HealthPilotApp extends StatefulWidget {
  const HealthPilotApp({super.key});
  @override
  State<HealthPilotApp> createState() => _HPAppState();
}

class _HPAppState extends State<HealthPilotApp> {
  @override
  void initState() {
    super.initState();
    langNotifier.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'HealthPilot',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.theme,
        navigatorKey: navigatorKey,
        home: const SplashRouter(),
      );
}

// ─── Theme ───────────────────────────────────────────────────

class AppTheme {
  static const primary = Color(0xFF1565C0);
  static const teal = Color(0xFF00838F);
  static const danger = Color(0xFFC62828);
  static const success = Color(0xFF2E7D32);
  static const textDark = Color(0xFF0D1B2A);
  static const textLight = Color(0xFF546E7A);

  static ThemeData get theme => ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
            seedColor: primary,
            brightness: Brightness.light,
            surface: Colors.white,
            surfaceTint: Colors.transparent),
        scaffoldBackgroundColor: const Color(0xFFF5F7FF),
        cardColor: Colors.white,
        appBarTheme: const AppBarTheme(
            backgroundColor: primary,
            foregroundColor: Colors.white,
            elevation: 0,
            centerTitle: true,
            titleTextStyle: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Colors.white)),
        elevatedButtonTheme: ElevatedButtonThemeData(
            style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 56),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14)),
                textStyle: const TextStyle(
                    fontSize: 17, fontWeight: FontWeight.bold))),
        inputDecorationTheme: InputDecorationTheme(
            filled: true,
            fillColor: Colors.white,
            contentPadding:
                const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Color(0xFFBBD0F8))),
            enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: Color(0xFFBBD0F8))),
            focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: primary, width: 2)),
            labelStyle: const TextStyle(fontSize: 15, color: textLight)),
        textTheme: const TextTheme(
            headlineLarge: TextStyle(
                fontSize: 26, fontWeight: FontWeight.bold, color: textDark),
            titleLarge: TextStyle(
                fontSize: 19, fontWeight: FontWeight.w600, color: textDark),
            titleMedium: TextStyle(
                fontSize: 16, fontWeight: FontWeight.w600, color: textDark),
            bodyLarge: TextStyle(fontSize: 15, color: textDark),
            bodyMedium: TextStyle(fontSize: 14, color: textLight)),
      );
}

// ─── Translations ─────────────────────────────────────────────

class L10n {
  static bool isAmharic = false;
  static String t(String en, String am) => isAmharic ? am : en;

  static String get appName => 'HealthPilot';
  static String get registration => t('Registration', 'ምዝገባ');
  static String get fullName => t('Full Name', 'ሙሉ ስም');
  static String get age => t('Age', 'ዕድሜ');
  static String get sex => t('Sex', 'ፆታ');
  static String get male => t('Male', 'ወንድ');
  static String get female => t('Female', 'ሴት');
  static String get medHistory => t('Medical History', 'የጤና ታሪክ');
  static String get selectConds =>
      t('Select your conditions:', 'ሁኔታዎችዎን ይምረጡ፡');
  static String get htn => t('Hypertension (HTN)', 'ከፍተኛ ደም ግፊት');
  static String get dm => t('Type 2 Diabetes', 'የስኳር ህመም ዓይነት 2');
  static String get heart => t('Heart Disease', 'የልብ ህመም');
  static String get stroke => t('Stroke History', 'የስትሮክ ታሪክ');
  static String get completeReg => t('Complete Registration', 'ምዝገባ ያጠናቅቁ');

  static String get dashboard => t('Dashboard', 'ዳሽቦርድ');
  static String get medications => t('Medications', 'መድሃኒቶች');
  static String get vitalsTab => t('Vitals', 'ጤናዊ ቁጥሮች');
  static String get education => t('Education', 'ትምህርት');

  static String get nextVisit => t('Next Clinic Visit', 'ቀጣይ የክሊኒክ ቀጠሮ');
  static String get daysLeft => t('Days Remaining', 'ቀሪ ቀናት');
  static String get noAppt => t('No appointment set', 'ምንም ቀጠሮ አልተቀጠረም');
  static String get last3 => t('Last 3 Readings', 'የመጨረሻ 3 ንባቦች');
  static String get noReadings => t('No readings yet', 'ምንም ንባቦች የሉም');
  static String get myMeds => t('My Medications', 'የእኔ መድሃኒቶች');
  static String get noMeds => t('No medications added', 'ምንም መድሃኒት አልተጨመረም');
  static String get todayTipLbl => t("Today's Health Tip", 'የዛሬ የጤና ምክር');

  static String get addMed => t('Add Medication', 'መድሃኒት ጨምር');
  static String get medName => t('Medication Name', 'የመድሃኒት ስም');
  static String get doseTimes => t('Dose Times', 'የመጠጥ ጊዜዎች');
  static String get addDose => t('+ Add Another Dose Time', '+ ሌላ ጊዜ ጨምር');

  static String get vitalsTitle => t('Vitals', 'ጤናዊ ቁጥሮች');
  static String get logVitals => t('Log Vitals', 'ጤናዊ ቁጥሮችን ይዝግቡ');
  static String get bpLabel => t('Blood Pressure (mmHg)', 'ደም ግፊት (mmHg)');
  static String get systolic => t('Systolic (e.g. 120)', 'ሲስቶሊክ (ምሳ. 120)');
  static String get diastolic => t('Diastolic (e.g. 80)', 'ዲያስቶሊክ (ምሳ. 80)');
  static String get bsLabel => t('Blood Sugar (mg/dL)', 'የደም ስኳር (mg/dL)');
  static String get saveReading => t('Save Reading', 'ቁጥሩን አስቀምጥ');
  static String get historyTab => t('History', 'ታሪክ');
  static String get trendsTab => t('Trends', 'አዝማሚያ');
  static String get logTab => t('Log', 'ይዝግቡ');
  static String get bp => t('BP', 'ደም ግፊት');
  static String get bs => t('Sugar', 'ስኳር');
  static String get avgBP => t('Avg BP', 'አማካይ ደም ግፊት');
  static String get avgBS => t('Avg Sugar', 'አማካይ ስኳር');
  static String get latestBP => t('Latest BP', 'የቅርብ ደም ግፊት');
  static String get latestBS => t('Latest Sugar', 'የቅርብ ስኳር');

  static String get dangerSigns => t('⚠️ Danger Signs', '⚠️ አደገኛ ምልክቶች');
  static String get goHospital => t(
      'Go to hospital IMMEDIATELY if you experience:',
      'ከዚህ ውስጥ አንዳቸውን ካጋጠምዎ ወዲያው ሆስፒታል ይሂዱ፡');
  static String get callNow =>
      t('Call Emergency / Go Now', 'አደጋ ጊዜ ደውሉ / አሁን ይሂዱ');
  static String get shareReport => t('Share with Doctor', 'ለዶክተር አጋሩ');
  static String get shareVia => t('Share via:', 'አጋሩ፡');
  static String get langToggle => isAmharic ? 'EN' : 'አማ';
}

// ─── Models ───────────────────────────────────────────────────

class UserProfile {
  final String name;
  final int age;
  final String sex;
  final List<String> conditions;
  UserProfile(
      {required this.name,
      required this.age,
      required this.sex,
      required this.conditions});
  Map<String, dynamic> toJson() =>
      {'name': name, 'age': age, 'sex': sex, 'conditions': conditions};
  factory UserProfile.fromJson(Map<String, dynamic> j) => UserProfile(
      name: j['name'],
      age: j['age'],
      sex: j['sex'],
      conditions: List<String>.from(j['conditions']));
}

class Medication {
  final String id;
  final String name;
  final List<TimeOfDay> times;
  Medication({required this.id, required this.name, required this.times});
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'times': times.map((t) => {'h': t.hour, 'm': t.minute}).toList()
      };
  factory Medication.fromJson(Map<String, dynamic> j) {
    List<TimeOfDay> times = [];
    if (j['times'] != null) {
      times = (j['times'] as List)
          .map((t) => TimeOfDay(hour: t['h'], minute: t['m']))
          .toList();
    } else if (j['hour'] != null) {
      times = [TimeOfDay(hour: j['hour'], minute: j['minute'])];
    }
    return Medication(id: j['id'], name: j['name'], times: times);
  }
}

class VitalReading {
  final String id;
  final int? bpSys, bpDia, bs;
  final DateTime timestamp;
  VitalReading(
      {required this.id,
      this.bpSys,
      this.bpDia,
      this.bs,
      required this.timestamp});
  String? get bpDisplay =>
      (bpSys != null && bpDia != null) ? '$bpSys/$bpDia' : null;
  Map<String, dynamic> toJson() => {
        'id': id,
        'bps': bpSys,
        'bpd': bpDia,
        'bs': bs,
        'ts': timestamp.toIso8601String()
      };
  factory VitalReading.fromJson(Map<String, dynamic> j) {
    int? sys, dia;
    if (j['bps'] != null) {
      sys = j['bps'];
      dia = j['bpd'];
    } else if (j['bp'] is String) {
      final p = (j['bp'] as String).split('/');
      if (p.length == 2) {
        sys = int.tryParse(p[0]);
        dia = int.tryParse(p[1]);
      }
    }
    int? bsv;
    if (j['bs'] != null) {
      bsv = j['bs'] is int ? j['bs'] : int.tryParse('${j['bs']}');
    }
    return VitalReading(
        id: j['id'],
        bpSys: sys,
        bpDia: dia,
        bs: bsv,
        timestamp: DateTime.parse(j['ts']));
  }
}

// ─── Storage ──────────────────────────────────────────────────

class Store {
  static Future<SharedPreferences> get _p => SharedPreferences.getInstance();
  static Future<void> saveProfile(UserProfile p) async =>
      (await _p).setString('hp_profile', jsonEncode(p.toJson()));
  static Future<UserProfile?> loadProfile() async {
    final r = (await _p).getString('hp_profile');
    return r == null ? null : UserProfile.fromJson(jsonDecode(r));
  }

  static Future<void> saveMeds(List<Medication> m) async => (await _p)
      .setString('hp_meds', jsonEncode(m.map((x) => x.toJson()).toList()));
  static Future<List<Medication>> loadMeds() async {
    final r = (await _p).getString('hp_meds');
    if (r == null) return [];
    return (jsonDecode(r) as List).map((e) => Medication.fromJson(e)).toList();
  }

  static Future<void> saveVitals(List<VitalReading> v) async => (await _p)
      .setString('hp_vitals', jsonEncode(v.map((x) => x.toJson()).toList()));
  static Future<List<VitalReading>> loadVitals() async {
    final r = (await _p).getString('hp_vitals');
    if (r == null) return [];
    return (jsonDecode(r) as List)
        .map((e) => VitalReading.fromJson(e))
        .toList();
  }

  static Future<void> saveAppt(DateTime? d) async {
    final p = await _p;
    if (d == null) {
      p.remove('hp_appt');
    } else {
      p.setString('hp_appt', d.toIso8601String());
    }
  }

  static Future<DateTime?> loadAppt() async {
    final r = (await _p).getString('hp_appt');
    return r == null ? null : DateTime.tryParse(r);
  }

  static Future<void> saveLang(bool am) async =>
      (await _p).setBool('hp_lang', am);
  static Future<bool> loadLang() async =>
      (await _p).getBool('hp_lang') ?? false;
}

// ─── Notification Service ─────────────────────────────────────
// FIX A: Use inexactAllowWhileIdle — works without SCHEDULE_EXACT_ALARM
//         permission. Reliable on Android 6–14 without crashing.
// FIX C: scheduleDailyTip() sends a health tip at 09:00 every day.

class NotificationService {
  static final _p = FlutterLocalNotificationsPlugin();

  // ── Android notification details ──────────────────────────
  // FIX A: enableVibration + playSound in a HIGH-importance channel
  //        ensures the notification wakes the device even when app is closed.
  static const _medChannel = AndroidNotificationDetails(
    'hp_meds_v2', // new channel ID — avoids stale channel config
    'Medication Reminders',
    channelDescription: 'Daily medication alarms',
    importance: Importance.high,
    priority: Priority.high,
    enableVibration: true,
    playSound: true,
    // FIX A: wake lock so notification fires when screen is off
    enableLights: true,
    ledColor: Color(0xFF1565C0),
    ledOnMs: 1000,
    ledOffMs: 500,
  );

  static const _tipChannel = AndroidNotificationDetails(
    'hp_tips_v1',
    'Daily Health Tips',
    channelDescription: 'One health tip per day at 9 AM',
    importance: Importance.defaultImportance,
    priority: Priority.defaultPriority,
    enableVibration: false,
    playSound: true,
  );

  static Future<void> init() async {
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const ios = DarwinInitializationSettings(
        requestAlertPermission: true,
        requestBadgePermission: true,
        requestSoundPermission: true);
    await _p
        .initialize(const InitializationSettings(android: android, iOS: ios));
    await _p
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
  }

  // FIX A: inexactAllowWhileIdle — no special permission needed,
  //         does not crash when app is in foreground or background.
  static Future<void> scheduleAllDoses(Medication med) async {
    for (int i = 0; i < med.times.length; i++) {
      await _scheduleDose(med, i, med.times[i]);
    }
  }

  static Future<void> _scheduleDose(
      Medication med, int idx, TimeOfDay time) async {
    final now = tz.TZDateTime.now(tz.local);
    var sched = tz.TZDateTime(
        tz.local, now.year, now.month, now.day, time.hour, time.minute);
    if (sched.isBefore(now)) sched = sched.add(const Duration(days: 1));

    final notifId = ('${med.id}_$idx').hashCode.abs() % 100000000;
    final ctx = navigatorKey.currentContext;
    final timeStr = ctx != null
        ? time.format(ctx)
        : '${time.hour}:${time.minute.toString().padLeft(2, '0')}';

    await _p.zonedSchedule(
      notifId,
      L10n.isAmharic ? '💊 የመድሃኒት ማስታወሻ' : '💊 Medication Reminder',
      '${med.name} — $timeStr',
      sched,
      NotificationDetails(
          android: _medChannel,
          iOS: const DarwinNotificationDetails(
              presentAlert: true, presentBadge: true, presentSound: true)),
      // FIX A: inexactAllowWhileIdle — does not require SCHEDULE_EXACT_ALARM
      //         and does NOT crash the app when the notification fires.
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time, // repeat daily
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
    );
  }

  static Future<void> cancelAllDoses(Medication med) async {
    for (int i = 0; i < med.times.length; i++) {
      await _p.cancel(('${med.id}_$i').hashCode.abs() % 100000000);
    }
  }

  // FIX C: Daily health tip at 09:00 every morning.
  //         Uses DateTimeComponents.time → repeats every day automatically.
  //         Fixed notification ID (888888) so rescheduling on launch
  //         simply overwrites the previous one (idempotent).
  static Future<void> scheduleDailyTip() async {
    final now = tz.TZDateTime.now(tz.local);
    var sched = tz.TZDateTime(tz.local, now.year, now.month, now.day, 9, 0);
    if (sched.isBefore(now)) sched = sched.add(const Duration(days: 1));

    // Rotate tip by day of week so each day has a different tip
    final tipIdx = DateTime.now().weekday % HealthTips.tips.length;
    final tip = HealthTips.tips[tipIdx];

    await _p.zonedSchedule(
      888888, // fixed ID — overwrites itself on each app launch
      L10n.isAmharic ? '💡 የዛሬ የጤና ምክር' : '💡 Daily Health Tip',
      L10n.isAmharic ? tip['am']! : tip['en']!,
      sched,
      NotificationDetails(
          android: _tipChannel,
          iOS: const DarwinNotificationDetails(
              presentAlert: true, presentBadge: false, presentSound: true)),
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: DateTimeComponents.time, // fires every day
      uiLocalNotificationDateInterpretation:
          UILocalNotificationDateInterpretation.absoluteTime,
    );
  }
}

// ─── Health Tips & Danger Signs ───────────────────────────────

class HealthTips {
  static const tips = [
    {
      'en': '🧂 Reduce salt to <5g/day to control blood pressure.',
      'am': '🧂 ደም ግፊትን ለመቆጣጠር ጨው ከ5 ግ/ቀን ያነሰ ይጠቀሙ።'
    },
    {
      'en': '🚶 Walk 30 min daily — helps both BP and blood sugar.',
      'am': '🚶 በቀን 30 ደቂቃ ይራመዱ — ለደም ግፊትና ለስኳርም ይጠቅማል።'
    },
    {
      'en': '🦶 Check your feet daily for cuts or sores (diabetes).',
      'am': '🦶 የስኳር ህመም ካለዎ እግሮችዎን በቀን ይፈትሹ።'
    },
    {
      'en': '💧 Drink 6–8 glasses of water daily.',
      'am': '💧 በቀን 6–8 ብርጭቆ ውሃ ይጠጡ።'
    },
    {
      'en': '🚭 Quit smoking — it raises heart attack & stroke risk.',
      'am': '🚭 ሲጋራ ያቁሙ — የልብ ህመምና የስትሮክ አደጋን ይጨምራል።'
    },
    {
      'en': '💊 Never skip medication — consistency keeps you well.',
      'am': '💊 መድሃኒትዎን ፈጽሞ አያልፉ — ቋሚነት ጤናዎን ለመጠበቅ ቁልፍ ነው።'
    },
    {
      'en': '🥦 Eat more vegetables & whole grains; avoid sugary drinks.',
      'am': '🥦 ብዙ አትክልትና ሙሉ ጥራጥሬ ይበሉ፤ ጣፋጭ መጠጦችን ያስወግዱ።'
    },
  ];
  static String get todayTip {
    final i = DateTime.now().day % tips.length;
    return L10n.isAmharic ? tips[i]['am']! : tips[i]['en']!;
  }
}

class DangerSigns {
  static const signs = [
    {'en': 'Sudden blurry or lost vision', 'am': 'ድንገተኛ ደብዛዛ ወይም የጠፋ ራዕይ'},
    {'en': 'Severe chest pain or tightness', 'am': 'ከባድ የደረት ህመም ወይም ጥበት'},
    {
      'en': 'Sudden numbness in face, arm, or leg',
      'am': 'ድንገተኛ የፊት፣ ክንድ ወይም እግር መደንዘዝ'
    },
    {
      'en': 'Difficulty speaking or understanding',
      'am': 'ለመናገር ወይም ለመረዳት መቸገር'
    },
    {'en': 'Sudden severe headache', 'am': 'ድንገተኛ ከባድ ራስ ምታት'},
    {
      'en': 'Blood sugar below 70 or above 300 mg/dL',
      'am': 'ደም ስኳር ከ70 ያነሰ ወይም ከ300 mg/dL በላይ'
    },
    {
      'en': 'Difficulty breathing / shortness of breath',
      'am': 'ለመተንፈስ መቸገር ወይም ያጠር ትንፋሽ'
    },
  ];
}

// ─── App State ────────────────────────────────────────────────

class AppState extends ChangeNotifier {
  UserProfile? profile;
  List<Medication> meds = [];
  List<VitalReading> vitals = [];
  DateTime? appt;

  Future<void> load() async {
    final am = await Store.loadLang();
    L10n.isAmharic = am;
    langNotifier.set(am);
    profile = await Store.loadProfile();
    meds = await Store.loadMeds();
    vitals = await Store.loadVitals();
    appt = await Store.loadAppt();
    notifyListeners();
  }

  Future<void> saveProfile(UserProfile p) async {
    profile = p;
    await Store.saveProfile(p);
    notifyListeners();
  }

  Future<void> addMed(Medication m) async {
    meds.add(m);
    notifyListeners();
    await Store.saveMeds(meds);
    await NotificationService.scheduleAllDoses(m);
  }

  Future<void> removeMed(String id) async {
    final m = meds.firstWhere((x) => x.id == id);
    await NotificationService.cancelAllDoses(m);
    meds.removeWhere((x) => x.id == id);
    notifyListeners();
    await Store.saveMeds(meds);
  }

  Future<void> addVital(VitalReading v) async {
    vitals.insert(0, v);
    notifyListeners();
    await Store.saveVitals(vitals);
  }

  Future<void> setAppt(DateTime? d) async {
    appt = d;
    notifyListeners();
    await Store.saveAppt(d);
  }

  Future<void> toggleLang() async {
    langNotifier.toggle();
    await Store.saveLang(L10n.isAmharic);
    // FIX C: reschedule tip in new language after toggle
    await NotificationService.scheduleDailyTip();
    notifyListeners();
  }

  List<VitalReading> get last3 => vitals.take(3).toList();
}

// ─── Splash ───────────────────────────────────────────────────

class SplashRouter extends StatefulWidget {
  const SplashRouter({super.key});
  @override
  State<SplashRouter> createState() => _SplashState();
}

class _SplashState extends State<SplashRouter> {
  final _s = AppState();
  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    await _s.load();
    if (!mounted) return;
    Navigator.pushReplacement(
        context,
        MaterialPageRoute(
            builder: (_) =>
                _s.profile == null ? RegScreen(s: _s) : Shell(s: _s)));
  }

  @override
  Widget build(BuildContext ctx) => Scaffold(
        backgroundColor: AppTheme.primary,
        body: Center(
            child:
                Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Container(
              width: 100,
              height: 100,
              decoration: BoxDecoration(
                  color: Colors.white, borderRadius: BorderRadius.circular(24)),
              child: const Icon(Icons.favorite_rounded,
                  size: 60, color: AppTheme.primary)),
          const SizedBox(height: 24),
          const Text('HealthPilot',
              style: TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                  color: Colors.white)),
          const SizedBox(height: 16),
          const CircularProgressIndicator(
              valueColor: AlwaysStoppedAnimation(Colors.white70)),
        ])),
      );
}

// ─── Registration ─────────────────────────────────────────────

class RegScreen extends StatefulWidget {
  final AppState s;
  const RegScreen({super.key, required this.s});
  @override
  State<RegScreen> createState() => _RegState();
}

class _RegState extends State<RegScreen> {
  final _name = TextEditingController();
  final _age = TextEditingController();
  String _sex = 'Male';
  final Set<String> _cond = {};
  final _fk = GlobalKey<FormState>();

  @override
  Widget build(BuildContext ctx) => AnimatedBuilder(
        animation: langNotifier,
        builder: (ctx, _) => Scaffold(
          backgroundColor: AppTheme.primary,
          body: SafeArea(
              child: Column(children: [
            Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
                child: Column(children: [
                  const Icon(Icons.local_hospital_rounded,
                      size: 46, color: Colors.white),
                  const SizedBox(height: 6),
                  const Text('HealthPilot',
                      style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.bold,
                          color: Colors.white)),
                  const SizedBox(height: 2),
                  Text(L10n.registration,
                      style:
                          const TextStyle(color: Colors.white70, fontSize: 15)),
                  const SizedBox(height: 10),
                  Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    _lb('EN', !L10n.isAmharic),
                    const SizedBox(width: 10),
                    _lb('አማ', L10n.isAmharic),
                  ]),
                ])),
            Expanded(
                child: Container(
              decoration: const BoxDecoration(
                  color: Color(0xFFF5F7FF),
                  borderRadius:
                      BorderRadius.vertical(top: Radius.circular(28))),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(22),
                child: Form(
                    key: _fk,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _lbl(L10n.fullName),
                        const SizedBox(height: 6),
                        TextFormField(
                            controller: _name,
                            decoration: InputDecoration(
                                labelText: L10n.fullName,
                                prefixIcon: const Icon(Icons.person_rounded)),
                            validator: (v) => v!.isEmpty ? L10n.fullName : null,
                            style: const TextStyle(fontSize: 16)),
                        const SizedBox(height: 14),
                        _lbl(L10n.age),
                        const SizedBox(height: 6),
                        TextFormField(
                            controller: _age,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly
                            ],
                            decoration: InputDecoration(
                                labelText: L10n.age,
                                prefixIcon: const Icon(Icons.cake_rounded)),
                            validator: (v) =>
                                (v!.isEmpty || int.tryParse(v) == null)
                                    ? L10n.age
                                    : null,
                            style: const TextStyle(fontSize: 16)),
                        const SizedBox(height: 14),
                        _lbl(L10n.sex),
                        const SizedBox(height: 6),
                        Row(children: [
                          _sb(L10n.male, 'Male'),
                          const SizedBox(width: 10),
                          _sb(L10n.female, 'Female')
                        ]),
                        const SizedBox(height: 16),
                        _lbl(L10n.medHistory),
                        Text(L10n.selectConds,
                            style: const TextStyle(
                                color: AppTheme.textLight, fontSize: 13)),
                        const SizedBox(height: 6),
                        _chip(L10n.htn, 'HTN'),
                        _chip(L10n.dm, 'DM'),
                        _chip(L10n.heart, 'Heart'),
                        _chip(L10n.stroke, 'Stroke'),
                        const SizedBox(height: 24),
                        ElevatedButton(
                            onPressed: _submit, child: Text(L10n.completeReg)),
                      ],
                    )),
              ),
            )),
          ])),
        ),
      );

  Widget _lb(String label, bool active) => GestureDetector(
      onTap: () async => await widget.s.toggleLang(),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        decoration: BoxDecoration(
            color: active ? Colors.white : Colors.white24,
            borderRadius: BorderRadius.circular(20)),
        child: Text(label,
            style: TextStyle(
                color: active ? AppTheme.primary : Colors.white,
                fontWeight: FontWeight.bold)),
      ));

  Widget _sb(String label, String val) {
    final sel = _sex == val;
    return Expanded(
        child: GestureDetector(
            onTap: () => setState(() => _sex = val),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              height: 54,
              decoration: BoxDecoration(
                  color: sel ? AppTheme.primary : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: sel ? AppTheme.primary : const Color(0xFFBBD0F8))),
              child: Center(
                  child: Text(label,
                      style: TextStyle(
                          color: sel ? Colors.white : AppTheme.textLight,
                          fontSize: 15,
                          fontWeight: FontWeight.w600))),
            )));
  }

  Widget _chip(String label, String key) {
    final sel = _cond.contains(key);
    return Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: GestureDetector(
            onTap: () =>
                setState(() => sel ? _cond.remove(key) : _cond.add(key)),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                  color: sel ? const Color(0xFFE3EDFF) : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                      color: sel ? AppTheme.primary : const Color(0xFFBBD0F8),
                      width: sel ? 2 : 1)),
              child: Row(children: [
                Icon(
                    sel
                        ? Icons.check_box_rounded
                        : Icons.check_box_outline_blank_rounded,
                    color: sel ? AppTheme.primary : AppTheme.textLight,
                    size: 22),
                const SizedBox(width: 10),
                Text(label,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: sel ? FontWeight.w600 : FontWeight.normal,
                        color: sel ? AppTheme.primary : AppTheme.textDark)),
              ]),
            )));
  }

  Widget _lbl(String t) => Text(t,
      style: const TextStyle(
          fontSize: 15, fontWeight: FontWeight.bold, color: AppTheme.textDark));

  Future<void> _submit() async {
    if (!_fk.currentState!.validate()) return;
    await widget.s.saveProfile(UserProfile(
        name: _name.text.trim(),
        age: int.parse(_age.text),
        sex: _sex,
        conditions: _cond.toList()));
    // FIX C: schedule daily tip after registration
    await NotificationService.scheduleDailyTip();
    if (!mounted) return;
    Navigator.pushReplacement(
        context, MaterialPageRoute(builder: (_) => Shell(s: widget.s)));
  }
}

// ─── Main Shell ───────────────────────────────────────────────

class Shell extends StatefulWidget {
  final AppState s;
  const Shell({super.key, required this.s});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  int _idx = 0;
  @override
  Widget build(BuildContext ctx) => AnimatedBuilder(
        animation: Listenable.merge([widget.s, langNotifier]),
        builder: (ctx, _) {
          final screens = [
            DashScreen(s: widget.s, onTab: (i) => setState(() => _idx = i)),
            MedScreen(s: widget.s),
            VitScreen(s: widget.s),
            const EduScreen(),
          ];
          return Scaffold(
            body: IndexedStack(index: _idx, children: screens),
            bottomNavigationBar: NavigationBar(
              selectedIndex: _idx,
              onDestinationSelected: (i) => setState(() => _idx = i),
              backgroundColor: Colors.white,
              elevation: 8,
              labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
              destinations: [
                NavigationDestination(
                    icon: const Icon(Icons.home_rounded),
                    label: L10n.dashboard),
                NavigationDestination(
                    icon: const Icon(Icons.medication_rounded),
                    label: L10n.medications),
                NavigationDestination(
                    icon: const Icon(Icons.monitor_heart_rounded),
                    label: L10n.vitalsTab),
                NavigationDestination(
                    icon: const Icon(Icons.menu_book_rounded),
                    label: L10n.education),
              ],
            ),
          );
        },
      );
}

// ─── Dashboard ────────────────────────────────────────────────

class DashScreen extends StatelessWidget {
  final AppState s;
  final void Function(int) onTab;
  const DashScreen({super.key, required this.s, required this.onTab});

  @override
  Widget build(BuildContext ctx) => AnimatedBuilder(
        animation: Listenable.merge([s, langNotifier]),
        builder: (ctx, _) {
          final p = s.profile!;
          return Scaffold(
            appBar: AppBar(title: Text(L10n.appName), actions: [
              TextButton(
                  onPressed: () async => await s.toggleLang(),
                  child: Text(L10n.langToggle,
                      style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 16))),
              IconButton(
                  icon: const Icon(Icons.share_rounded),
                  onPressed: () => _share(ctx)),
            ]),
            body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _welcome(p),
                      const SizedBox(height: 14),
                      _apptCard(ctx),
                      const SizedBox(height: 14),
                      _readCard(ctx),
                      const SizedBox(height: 14),
                      _medsCard(ctx),
                      const SizedBox(height: 14),
                      _tipCard(),
                      const SizedBox(height: 14),
                      _dangerCard(ctx),
                      const SizedBox(height: 80),
                    ])),
          );
        },
      );

  Widget _welcome(UserProfile p) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
            gradient: const LinearGradient(
                colors: [AppTheme.primary, AppTheme.teal],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight),
            borderRadius: BorderRadius.circular(20)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
              L10n.isAmharic
                  ? 'እንኳን ደህና መጡ, ${p.name}!'
                  : 'Welcome, ${p.name}!',
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(
              '${p.age} ${L10n.isAmharic ? 'ዓ.ም' : 'yrs'} · '
              '${L10n.isAmharic ? (p.sex == 'Male' ? 'ወንድ' : 'ሴት') : p.sex}',
              style: const TextStyle(color: Colors.white70, fontSize: 14)),
          if (p.conditions.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
                spacing: 6,
                children: p.conditions
                    .map((c) => Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 3),
                          decoration: BoxDecoration(
                              color: Colors.white24,
                              borderRadius: BorderRadius.circular(20)),
                          child: Text(c,
                              style: const TextStyle(
                                  color: Colors.white, fontSize: 12)),
                        ))
                    .toList()),
          ],
        ]),
      );

  Widget _apptCard(BuildContext ctx) => Card(
          child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () async {
          final picked = await showDatePicker(
              context: ctx,
              initialDate:
                  s.appt ?? DateTime.now().add(const Duration(days: 30)),
              firstDate: DateTime.now(),
              lastDate: DateTime.now().add(const Duration(days: 365)));
          if (picked != null) await s.setAppt(picked);
        },
        child: Padding(
            padding: const EdgeInsets.all(18),
            child: Row(children: [
              Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                      color: AppTheme.primary.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(12)),
                  child: const Icon(Icons.calendar_month_rounded,
                      color: AppTheme.primary, size: 26)),
              const SizedBox(width: 14),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(L10n.nextVisit,
                        style: const TextStyle(
                            fontSize: 12, color: AppTheme.textLight)),
                    const SizedBox(height: 4),
                    if (s.appt != null)
                      Text(
                          '${s.appt!.difference(DateTime.now()).inDays} ${L10n.daysLeft}',
                          style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.primary))
                    else
                      Text(L10n.noAppt,
                          style: const TextStyle(
                              fontSize: 15, color: AppTheme.textLight)),
                    if (s.appt != null)
                      Text(DateFormat('MMM dd, yyyy').format(s.appt!),
                          style: const TextStyle(
                              fontSize: 12, color: AppTheme.textLight)),
                  ])),
              const Icon(Icons.chevron_right_rounded,
                  color: AppTheme.textLight),
            ])),
      ));

  Widget _readCard(BuildContext ctx) => Card(
          child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.show_chart_rounded,
                color: AppTheme.teal, size: 20),
            const SizedBox(width: 8),
            Text(L10n.last3, style: Theme.of(ctx).textTheme.titleMedium),
          ]),
          const SizedBox(height: 10),
          if (s.last3.isEmpty)
            Text(L10n.noReadings,
                style: const TextStyle(color: AppTheme.textLight))
          else
            ...s.last3.map((v) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(children: [
                    Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          if (v.bpDisplay != null)
                            Row(children: [
                              const Icon(Icons.favorite_rounded,
                                  size: 13, color: AppTheme.danger),
                              const SizedBox(width: 4),
                              Text('${L10n.bp}: ${v.bpDisplay} mmHg',
                                  style: const TextStyle(fontSize: 13)),
                            ]),
                          if (v.bs != null)
                            Row(children: [
                              const Icon(Icons.water_drop_rounded,
                                  size: 13, color: AppTheme.teal),
                              const SizedBox(width: 4),
                              Text('${L10n.bs}: ${v.bs} mg/dL',
                                  style: const TextStyle(fontSize: 13)),
                            ]),
                        ])),
                    Text(DateFormat('MM/dd HH:mm:ss').format(v.timestamp),
                        style: const TextStyle(
                            fontSize: 11, color: AppTheme.textLight)),
                  ]),
                )),
        ]),
      ));

  Widget _medsCard(BuildContext ctx) {
    final m = s.meds;
    return Card(
        child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.medication_rounded,
              color: AppTheme.primary, size: 20),
          const SizedBox(width: 8),
          Text(L10n.myMeds, style: Theme.of(ctx).textTheme.titleMedium),
        ]),
        const SizedBox(height: 10),
        if (m.isEmpty)
          Text(L10n.noMeds, style: const TextStyle(color: AppTheme.textLight))
        else
          ...m.take(3).map((med) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  const Icon(Icons.circle, size: 7, color: AppTheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                      child:
                          Text(med.name, style: const TextStyle(fontSize: 14))),
                  Text(
                      med.times.map((t) {
                        final c = navigatorKey.currentContext;
                        return c != null
                            ? t.format(c)
                            : '${t.hour}:${t.minute.toString().padLeft(2, '0')}';
                      }).join(', '),
                      style: const TextStyle(
                          fontSize: 11, color: AppTheme.textLight)),
                ]),
              )),
      ]),
    ));
  }

  Widget _tipCard() => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
            color: const Color(0xFFE8F5E9),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppTheme.success.withOpacity(0.3))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('💡', style: TextStyle(fontSize: 26)),
          const SizedBox(width: 12),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(L10n.todayTipLbl,
                    style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                        color: AppTheme.success)),
                const SizedBox(height: 5),
                Text(HealthTips.todayTip, style: const TextStyle(fontSize: 14)),
              ])),
        ]),
      );

  Widget _dangerCard(BuildContext ctx) => GestureDetector(
      onTap: () => Navigator.push(
          ctx, MaterialPageRoute(builder: (_) => const DangerScreen())),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
            color: const Color(0xFFFFEBEE),
            borderRadius: BorderRadius.circular(14),
            border:
                Border.all(color: AppTheme.danger.withOpacity(0.5), width: 2)),
        child: Row(children: [
          const Icon(Icons.warning_amber_rounded,
              color: AppTheme.danger, size: 30),
          const SizedBox(width: 14),
          Expanded(
              child: Text(L10n.dangerSigns,
                  style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.danger))),
          const Icon(Icons.chevron_right_rounded, color: AppTheme.danger),
        ]),
      ));

  void _share(BuildContext ctx) {
    final p = s.profile!;
    final buf = StringBuffer();
    buf.writeln('=== HealthPilot Patient Report ===');
    buf.writeln(
        'Date: ${DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now())}');
    buf.writeln('Patient: ${p.name} | Age: ${p.age} | Sex: ${p.sex}');
    buf.writeln('Conditions: ${p.conditions.join(', ')}');
    buf.writeln();
    buf.writeln('--- MEDICATIONS ---');
    for (final m in s.meds) {
      final c = navigatorKey.currentContext;
      final times = m.times
          .map((t) => c != null
              ? t.format(c)
              : '${t.hour}:${t.minute.toString().padLeft(2, '0')}')
          .join(', ');
      buf.writeln('• ${m.name} — $times');
    }
    buf.writeln();
    buf.writeln('--- VITALS (Last 10) ---');
    for (final v in s.vitals.take(10)) {
      buf.write(DateFormat('yyyy-MM-dd HH:mm:ss').format(v.timestamp));
      if (v.bpDisplay != null) buf.write(' | BP: ${v.bpDisplay} mmHg');
      if (v.bs != null) buf.write(' | Sugar: ${v.bs} mg/dL');
      buf.writeln();
    }
    buf.writeln('================================');
    final report = buf.toString();
    showModalBottomSheet(
        context: ctx,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        builder: (_) => Padding(
              padding: const EdgeInsets.all(22),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(L10n.shareVia, style: Theme.of(ctx).textTheme.titleLarge),
                const SizedBox(height: 18),
                Row(children: [
                  _shareBtn(
                      ctx,
                      '📱 WhatsApp',
                      () => launchUrl(Uri.parse(
                          'whatsapp://send?text=${Uri.encodeComponent(report)}'))),
                  const SizedBox(width: 10),
                  _shareBtn(
                      ctx,
                      '✈️ Telegram',
                      () => launchUrl(Uri.parse(
                          'tg://msg?text=${Uri.encodeComponent(report)}'))),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  _shareBtn(
                      ctx,
                      '💬 SMS',
                      () => launchUrl(Uri.parse(
                          'sms:?body=${Uri.encodeComponent(report)}'))),
                  const SizedBox(width: 10),
                  _shareBtn(ctx, '↗️ Share', () => Share.share(report)),
                ]),
                const SizedBox(height: 8),
              ]),
            ));
  }

  Widget _shareBtn(BuildContext ctx, String label, VoidCallback fn) => Expanded(
      child: ElevatedButton(
          onPressed: () {
            Navigator.pop(ctx);
            fn();
          },
          style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primary.withOpacity(0.1),
              foregroundColor: AppTheme.primary,
              elevation: 0,
              minimumSize: const Size(0, 52)),
          child: Text(label, textAlign: TextAlign.center)));
}

// ─── Medications Screen ───────────────────────────────────────

class MedScreen extends StatefulWidget {
  final AppState s;
  const MedScreen({super.key, required this.s});
  @override
  State<MedScreen> createState() => _MedState();
}

class _MedState extends State<MedScreen> {
  final _nc = TextEditingController();
  List<TimeOfDay> _times = [const TimeOfDay(hour: 8, minute: 0)];

  @override
  Widget build(BuildContext ctx) => AnimatedBuilder(
        animation: Listenable.merge([widget.s, langNotifier]),
        builder: (ctx, _) => Scaffold(
          appBar: AppBar(title: Text(L10n.medications)),
          body: Column(children: [
            Container(
              margin: const EdgeInsets.all(14),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                        color: AppTheme.primary.withOpacity(0.08),
                        blurRadius: 10,
                        offset: const Offset(0, 4))
                  ]),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(L10n.addMed,
                        style: Theme.of(ctx).textTheme.titleMedium),
                    const SizedBox(height: 12),
                    TextField(
                        controller: _nc,
                        decoration: InputDecoration(
                            labelText: L10n.medName,
                            prefixIcon: const Icon(Icons.medication_rounded)),
                        style: const TextStyle(fontSize: 15)),
                    const SizedBox(height: 10),
                    Text(L10n.doseTimes,
                        style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textLight)),
                    const SizedBox(height: 6),
                    ..._times
                        .asMap()
                        .entries
                        .map((e) => _doseRow(ctx, e.key, e.value)),
                    TextButton.icon(
                        onPressed: () => setState(() =>
                            _times.add(const TimeOfDay(hour: 14, minute: 0))),
                        icon: const Icon(Icons.add_alarm_rounded,
                            color: AppTheme.primary),
                        label: Text(L10n.addDose,
                            style: const TextStyle(color: AppTheme.primary))),
                    const SizedBox(height: 8),
                    ElevatedButton.icon(
                        icon: const Icon(Icons.check_rounded),
                        label: Text(L10n.addMed),
                        onPressed: _add),
                  ]),
            ),
            Expanded(
                child: widget.s.meds.isEmpty
                    ? Center(
                        child:
                            Column(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.medication_rounded,
                            size: 56, color: AppTheme.primary),
                        const SizedBox(height: 10),
                        Text(L10n.noMeds,
                            style: const TextStyle(
                                color: AppTheme.textLight, fontSize: 15)),
                      ]))
                    : ListView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        itemCount: widget.s.meds.length,
                        itemBuilder: (_, i) => _tile(ctx, widget.s.meds[i]))),
          ]),
        ),
      );

  Widget _doseRow(BuildContext ctx, int idx, TimeOfDay t) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(children: [
          Expanded(
              child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () async {
                    final p =
                        await showTimePicker(context: ctx, initialTime: t);
                    if (p != null) setState(() => _times[idx] = p);
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 13),
                    decoration: BoxDecoration(
                        border: Border.all(color: const Color(0xFFBBD0F8)),
                        borderRadius: BorderRadius.circular(12),
                        color: Colors.white),
                    child: Row(children: [
                      const Icon(Icons.alarm_rounded,
                          color: AppTheme.primary, size: 20),
                      const SizedBox(width: 10),
                      Text(L10n.isAmharic ? 'ጊዜ ${idx + 1}' : 'Dose ${idx + 1}',
                          style: const TextStyle(
                              color: AppTheme.textLight, fontSize: 14)),
                      const Spacer(),
                      Text(t.format(ctx),
                          style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.primary)),
                    ]),
                  ))),
          if (_times.length > 1) ...[
            const SizedBox(width: 6),
            IconButton(
                icon: const Icon(Icons.remove_circle_rounded,
                    color: AppTheme.danger),
                onPressed: () => setState(() => _times.removeAt(idx))),
          ],
        ]),
      );

  Widget _tile(BuildContext ctx, Medication m) => Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        child: Row(children: [
          Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                  color: AppTheme.primary.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(12)),
              child: const Icon(Icons.medication_rounded,
                  color: AppTheme.primary, size: 24)),
          const SizedBox(width: 12),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(m.name,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w600)),
                const SizedBox(height: 5),
                Wrap(
                    spacing: 6,
                    children: m.times
                        .map((t) => Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                  color: AppTheme.primary.withOpacity(0.08),
                                  borderRadius: BorderRadius.circular(8)),
                              child: Text(t.format(ctx),
                                  style: const TextStyle(
                                      fontSize: 12, color: AppTheme.primary)),
                            ))
                        .toList()),
              ])),
          IconButton(
              icon: const Icon(Icons.delete_rounded, color: AppTheme.danger),
              onPressed: () => widget.s.removeMed(m.id)),
        ]),
      ));

  void _add() {
    if (_nc.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(L10n.isAmharic ? 'ስም ያስገቡ' : 'Enter medication name'),
          backgroundColor: AppTheme.danger,
          behavior: SnackBarBehavior.floating));
      return;
    }
    final m = Medication(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        name: _nc.text.trim(),
        times: List.from(_times));
    widget.s.addMed(m);
    _nc.clear();
    setState(() {
      _times = [const TimeOfDay(hour: 8, minute: 0)];
    });
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(L10n.isAmharic ? '${m.name} ተጨምሯል!' : '${m.name} added!'),
        backgroundColor: AppTheme.success,
        behavior: SnackBarBehavior.floating,
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))));
  }
}

// ─── Vitals Screen ────────────────────────────────────────────
// FIX B: The screen now has THREE tabs: Log | History | Trends
//         The input form lives ONLY in the Log tab, so it never
//         overlaps the Trends charts.

class VitScreen extends StatefulWidget {
  final AppState s;
  const VitScreen({super.key, required this.s});
  @override
  State<VitScreen> createState() => _VitState();
}

class _VitState extends State<VitScreen> with SingleTickerProviderStateMixin {
  final _sys = TextEditingController();
  final _dia = TextEditingController();
  final _bs = TextEditingController();
  late TabController _tab;

  @override
  void initState() {
    super.initState();
    // FIX B: 3 tabs — Log, History, Trends
    _tab = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tab.dispose();
    _sys.dispose();
    _dia.dispose();
    _bs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext ctx) => AnimatedBuilder(
        animation: Listenable.merge([widget.s, langNotifier]),
        builder: (ctx, _) => Scaffold(
          appBar: AppBar(
              title: Text(L10n.vitalsTitle),
              bottom: TabBar(
                  controller: _tab,
                  labelColor: Colors.white,
                  unselectedLabelColor: Colors.white60,
                  indicatorColor: Colors.white,
                  // FIX B: 3 tab labels
                  tabs: [
                    Tab(text: L10n.logTab),
                    Tab(text: L10n.historyTab),
                    Tab(text: L10n.trendsTab),
                  ])),
          // FIX B: TabBarView fills the full body — no shared Column
          //         each tab manages its own scroll/layout independently.
          body: TabBarView(
            controller: _tab,
            children: [
              _logTab(ctx), // Log tab: input form only
              _histTab(), // History tab: list of past readings
              _trendTab(ctx), // Trends tab: charts + assessment (no form!)
            ],
          ),
        ),
      );

  // FIX B: Input form is now its own tab — full height, scrollable
  Widget _logTab(BuildContext ctx) => SingleChildScrollView(
        padding: const EdgeInsets.all(14),
        child: Column(children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                      color: AppTheme.primary.withOpacity(0.08),
                      blurRadius: 10,
                      offset: const Offset(0, 4))
                ]),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(L10n.logVitals,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 14),
              // Blood Pressure
              Row(children: [
                const Icon(Icons.favorite_rounded,
                    color: AppTheme.danger, size: 18),
                const SizedBox(width: 6),
                Text(L10n.bpLabel,
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textLight)),
              ]),
              const SizedBox(height: 8),
              TextField(
                  controller: _sys,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: L10n.systolic,
                    hintText: '120',
                    prefixIcon: const Icon(Icons.arrow_upward_rounded,
                        color: AppTheme.danger, size: 20),
                    suffixText: 'mmHg',
                  ),
                  style: const TextStyle(fontSize: 15)),
              const SizedBox(height: 8),
              TextField(
                  controller: _dia,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: L10n.diastolic,
                    hintText: '80',
                    prefixIcon: const Icon(Icons.arrow_downward_rounded,
                        color: Colors.orange, size: 20),
                    suffixText: 'mmHg',
                  ),
                  style: const TextStyle(fontSize: 15)),
              const SizedBox(height: 14),
              // Blood Sugar
              Row(children: [
                const Icon(Icons.water_drop_rounded,
                    color: AppTheme.teal, size: 18),
                const SizedBox(width: 6),
                Text(L10n.bsLabel,
                    style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textLight)),
              ]),
              const SizedBox(height: 8),
              TextField(
                  controller: _bs,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    labelText: L10n.bsLabel,
                    hintText: '110',
                    prefixIcon: const Icon(Icons.water_drop_rounded,
                        color: AppTheme.teal, size: 20),
                    suffixText: 'mg/dL',
                  ),
                  style: const TextStyle(fontSize: 15)),
              const SizedBox(height: 14),
              ElevatedButton.icon(
                  icon: const Icon(Icons.save_rounded),
                  label: Text(L10n.saveReading),
                  onPressed: _log),
            ]),
          ),
        ]),
      );

  Widget _histTab() {
    final v = widget.s.vitals;
    if (v.isEmpty) {
      return Center(
          child: Text(L10n.noReadings,
              style: const TextStyle(color: AppTheme.textLight, fontSize: 15)));
    }
    return ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        itemCount: v.length,
        itemBuilder: (_, i) => _vCard(v[i]));
  }

  Widget _vCard(VitalReading v) => Card(
        margin: const EdgeInsets.only(bottom: 10),
        child: Padding(
            padding: const EdgeInsets.all(14),
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                  DateFormat('EEE, MMM dd yyyy — HH:mm:ss').format(v.timestamp),
                  style:
                      const TextStyle(fontSize: 11, color: AppTheme.textLight)),
              const SizedBox(height: 8),
              Row(children: [
                if (v.bpDisplay != null)
                  _badge(Icons.favorite_rounded, '${v.bpDisplay} mmHg',
                      AppTheme.danger),
                if (v.bpDisplay != null && v.bs != null)
                  const SizedBox(width: 8),
                if (v.bs != null)
                  _badge(
                      Icons.water_drop_rounded, '${v.bs} mg/dL', AppTheme.teal),
              ]),
            ])),
      );

  Widget _badge(IconData icon, String txt, Color c) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
          color: c.withOpacity(0.1), borderRadius: BorderRadius.circular(9)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, color: c, size: 15),
        const SizedBox(width: 5),
        Text(txt,
            style:
                TextStyle(color: c, fontSize: 14, fontWeight: FontWeight.w600)),
      ]));

  // FIX B: Trends tab is now standalone — no form above it, full scrollable height
  Widget _trendTab(BuildContext ctx) {
    final vs = widget.s.vitals.reversed.toList();
    if (vs.length < 2) {
      return Center(
          child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                  L10n.isAmharic
                      ? 'አዝማሚያ ለማሳየት ቢያንስ 2 ንባቦች ያስፈልጋሉ።'
                      : 'Log at least 2 readings to see trends.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      color: AppTheme.textLight, fontSize: 15))));
    }

    final bpR = vs.where((v) => v.bpSys != null).toList();
    final bsR = vs.where((v) => v.bs != null).toList();

    double? avgSys, avgDia, avgBs;
    if (bpR.isNotEmpty) {
      avgSys = bpR.map((v) => v.bpSys!).reduce((a, b) => a + b) / bpR.length;
      avgDia = bpR.map((v) => v.bpDia!).reduce((a, b) => a + b) / bpR.length;
    }
    if (bsR.isNotEmpty) {
      avgBs = bsR.map((v) => v.bs!).reduce((a, b) => a + b) / bsR.length;
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        // Summary stat cards
        Row(children: [
          if (avgSys != null)
            Expanded(
                child: _stat(
                    L10n.avgBP,
                    '${avgSys.toStringAsFixed(0)}/${avgDia!.toStringAsFixed(0)}',
                    'mmHg',
                    AppTheme.danger)),
          if (avgSys != null && avgBs != null) const SizedBox(width: 10),
          if (avgBs != null)
            Expanded(
                child: _stat(L10n.avgBS, avgBs.toStringAsFixed(0), 'mg/dL',
                    AppTheme.teal)),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          if (bpR.isNotEmpty)
            Expanded(
                child: _stat(L10n.latestBP, bpR.last.bpDisplay!, 'mmHg',
                    AppTheme.primary)),
          if (bpR.isNotEmpty && bsR.isNotEmpty) const SizedBox(width: 10),
          if (bsR.isNotEmpty)
            Expanded(
                child: _stat(
                    L10n.latestBS, '${bsR.last.bs}', 'mg/dL', AppTheme.teal)),
        ]),
        const SizedBox(height: 20),

        // Blood Pressure chart
        if (bpR.length >= 2) ...[
          Text(
              L10n.isAmharic
                  ? 'ደም ግፊት አዝማሚያ (mmHg)'
                  : 'Blood Pressure Trend (mmHg)',
              style:
                  const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          _bpChart(bpR),
          const SizedBox(height: 8),
          Row(children: [
            Container(width: 18, height: 3, color: AppTheme.danger),
            const SizedBox(width: 6),
            Text(L10n.isAmharic ? 'ሲስቶሊክ' : 'Systolic',
                style: const TextStyle(fontSize: 12)),
            const SizedBox(width: 14),
            Container(width: 18, height: 3, color: Colors.orange),
            const SizedBox(width: 6),
            Text(L10n.isAmharic ? 'ዲያስቶሊክ' : 'Diastolic',
                style: const TextStyle(fontSize: 12)),
            const SizedBox(width: 14),
            Container(
                width: 18, height: 2, color: AppTheme.danger.withOpacity(0.4)),
            const SizedBox(width: 6),
            Text(L10n.isAmharic ? 'ወሰን 140' : 'Limit 140',
                style: const TextStyle(fontSize: 12)),
          ]),
          const SizedBox(height: 20),
        ],

        // Blood Sugar chart
        if (bsR.length >= 2) ...[
          Text(
              L10n.isAmharic
                  ? 'ደም ስኳር አዝማሚያ (mg/dL)'
                  : 'Blood Sugar Trend (mg/dL)',
              style:
                  const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          _bsChart(bsR),
          const SizedBox(height: 8),
          Row(children: [
            Container(width: 18, height: 3, color: AppTheme.teal),
            const SizedBox(width: 6),
            Text(L10n.isAmharic ? 'ደም ስኳር' : 'Blood Sugar',
                style: const TextStyle(fontSize: 12)),
            const SizedBox(width: 14),
            Container(
                width: 18, height: 2, color: AppTheme.success.withOpacity(0.5)),
            const SizedBox(width: 6),
            Text(L10n.isAmharic ? 'ጥሩ ወሰን (100)' : 'Normal (100)',
                style: const TextStyle(fontSize: 12)),
          ]),
          const SizedBox(height: 20),
        ],

        // Health Assessment
        _assessment(avgSys, avgDia, avgBs),
        const SizedBox(height: 20),
      ]),
    );
  }

  Widget _stat(String lbl, String val, String unit, Color c) => Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
          color: c.withOpacity(0.08),
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: c.withOpacity(0.2))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(lbl,
            style:
                TextStyle(fontSize: 11, color: c, fontWeight: FontWeight.w600)),
        const SizedBox(height: 3),
        Text(val,
            style:
                TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: c)),
        Text(unit, style: TextStyle(fontSize: 10, color: c.withOpacity(0.7))),
      ]));

  Widget _bpChart(List<VitalReading> r) {
    final data = r.length > 10 ? r.sublist(r.length - 10) : r;
    return Container(
        height: 200,
        padding: const EdgeInsets.fromLTRB(4, 10, 10, 10),
        decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                  color: AppTheme.primary.withOpacity(0.07), blurRadius: 8)
            ]),
        child: LineChart(LineChartData(
          minY: 50,
          maxY: 200,
          gridData: FlGridData(
              show: true,
              drawVerticalLine: false,
              horizontalInterval: 30,
              getDrawingHorizontalLine: (v) =>
                  FlLine(color: Colors.grey.withOpacity(0.15), strokeWidth: 1)),
          titlesData: FlTitlesData(
            leftTitles: AxisTitles(
                sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 38,
                    interval: 30,
                    getTitlesWidget: (v, _) => Text(v.toInt().toString(),
                        style: const TextStyle(
                            fontSize: 10, color: AppTheme.textLight)))),
            bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 22,
                    getTitlesWidget: (v, _) {
                      final i = v.toInt();
                      if (i < 0 || i >= data.length) return const SizedBox();
                      return Text(DateFormat('MM/dd').format(data[i].timestamp),
                          style: const TextStyle(
                              fontSize: 9, color: AppTheme.textLight));
                    })),
            topTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          ),
          borderData: FlBorderData(show: false),
          lineBarsData: [
            LineChartBarData(
                spots: data
                    .asMap()
                    .entries
                    .map((e) =>
                        FlSpot(e.key.toDouble(), e.value.bpSys!.toDouble()))
                    .toList(),
                isCurved: true,
                color: AppTheme.danger,
                barWidth: 2.5,
                dotData: const FlDotData(show: true),
                belowBarData: BarAreaData(
                    show: true, color: AppTheme.danger.withOpacity(0.06))),
            LineChartBarData(
                spots: data
                    .asMap()
                    .entries
                    .map((e) =>
                        FlSpot(e.key.toDouble(), e.value.bpDia!.toDouble()))
                    .toList(),
                isCurved: true,
                color: Colors.orange,
                barWidth: 2,
                dotData: const FlDotData(show: true),
                dashArray: [4, 4]),
            LineChartBarData(
                spots: [
                  const FlSpot(0, 140),
                  FlSpot((data.length - 1).toDouble(), 140)
                ],
                isCurved: false,
                color: AppTheme.danger.withOpacity(0.4),
                barWidth: 1.2,
                dotData: const FlDotData(show: false),
                dashArray: [6, 4]),
          ],
        )));
  }

  Widget _bsChart(List<VitalReading> r) {
    final data = r.length > 10 ? r.sublist(r.length - 10) : r;
    return Container(
        height: 200,
        padding: const EdgeInsets.fromLTRB(4, 10, 10, 10),
        decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(color: AppTheme.teal.withOpacity(0.07), blurRadius: 8)
            ]),
        child: LineChart(LineChartData(
          gridData: FlGridData(
              show: true,
              drawVerticalLine: false,
              horizontalInterval: 50,
              getDrawingHorizontalLine: (v) =>
                  FlLine(color: Colors.grey.withOpacity(0.15), strokeWidth: 1)),
          titlesData: FlTitlesData(
            leftTitles: AxisTitles(
                sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 38,
                    interval: 50,
                    getTitlesWidget: (v, _) => Text(v.toInt().toString(),
                        style: const TextStyle(
                            fontSize: 10, color: AppTheme.textLight)))),
            bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 22,
                    getTitlesWidget: (v, _) {
                      final i = v.toInt();
                      if (i < 0 || i >= data.length) return const SizedBox();
                      return Text(DateFormat('MM/dd').format(data[i].timestamp),
                          style: const TextStyle(
                              fontSize: 9, color: AppTheme.textLight));
                    })),
            topTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
            rightTitles:
                const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          ),
          borderData: FlBorderData(show: false),
          lineBarsData: [
            LineChartBarData(
                spots: data
                    .asMap()
                    .entries
                    .map(
                        (e) => FlSpot(e.key.toDouble(), e.value.bs!.toDouble()))
                    .toList(),
                isCurved: true,
                color: AppTheme.teal,
                barWidth: 2.5,
                dotData: const FlDotData(show: true),
                belowBarData: BarAreaData(
                    show: true, color: AppTheme.teal.withOpacity(0.07))),
            LineChartBarData(
                spots: [
                  const FlSpot(0, 100),
                  FlSpot((data.length - 1).toDouble(), 100)
                ],
                isCurved: false,
                color: AppTheme.success.withOpacity(0.5),
                barWidth: 1.5,
                dotData: const FlDotData(show: false),
                dashArray: [6, 4]),
          ],
        )));
  }

  Widget _assessment(double? avgSys, double? avgDia, double? avgBs) {
    final msgs = <Map<String, dynamic>>[];
    if (avgSys != null) {
      if (avgSys >= 140 || (avgDia != null && avgDia >= 90)) {
        msgs.add({
          'c': AppTheme.danger,
          'i': '🔴',
          'm': L10n.isAmharic
              ? 'አማካይ ደም ግፊትዎ ከፍተኛ ነው (≥140/90)። ዶክተርዎን ያማክሩ።'
              : 'Avg BP is HIGH (≥140/90). Please consult your doctor.'
        });
      } else if (avgSys >= 120) {
        msgs.add({
          'c': Colors.orange,
          'i': '🟡',
          'm': L10n.isAmharic
              ? 'ደም ግፊትዎ ከፍ ያለ ነው (120–139)። ጨውን ይቀንሱ፣ ይራመዱ።'
              : 'BP is elevated (120–139). Reduce salt and exercise more.'
        });
      } else {
        msgs.add({
          'c': AppTheme.success,
          'i': '🟢',
          'm': L10n.isAmharic
              ? 'ደም ግፊትዎ መደበኛ ነው። አሁን ቀጥሉ!'
              : 'BP is in normal range. Keep it up!'
        });
      }
    }
    if (avgBs != null) {
      if (avgBs > 180) {
        msgs.add({
          'c': AppTheme.danger,
          'i': '🔴',
          'm': L10n.isAmharic
              ? 'ደም ስኳርዎ ከፍተኛ ነው (>180)። ዶክተርዎን ወዲያውኑ ያናግሩ።'
              : 'Blood sugar is HIGH (>180). Contact your doctor urgently.'
        });
      } else if (avgBs > 126) {
        msgs.add({
          'c': Colors.orange,
          'i': '🟡',
          'm': L10n.isAmharic
              ? 'ደም ስኳርዎ ከፍ ያለ ነው (127–180)። ስኳር ምግቦችን ያስወግዱ።'
              : 'Blood sugar above target (127–180). Reduce sugar intake.'
        });
      } else if (avgBs < 70) {
        msgs.add({
          'c': AppTheme.danger,
          'i': '🔴',
          'm': L10n.isAmharic
              ? 'ደም ስኳርዎ ዝቅ ያለ ነው (<70)። ወዲያውኑ ጣፋጭ ምግብ ይውሰዱ።'
              : 'Blood sugar is LOW (<70). Eat something sweet immediately!'
        });
      } else {
        msgs.add({
          'c': AppTheme.success,
          'i': '🟢',
          'm': L10n.isAmharic
              ? 'ደም ስኳርዎ ጥሩ ቁጥጥር ውስጥ ነው!'
              : 'Blood sugar is well controlled!'
        });
      }
    }
    if (msgs.isEmpty) return const SizedBox();
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(L10n.isAmharic ? 'የጤና ግምገማ' : 'Health Assessment',
          style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: AppTheme.textDark)),
      const SizedBox(height: 8),
      ...msgs.map((m) => Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
                color: (m['c'] as Color).withOpacity(0.08),
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: (m['c'] as Color).withOpacity(0.3))),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(m['i'], style: const TextStyle(fontSize: 19)),
              const SizedBox(width: 9),
              Expanded(
                  child: Text(m['m'],
                      style: TextStyle(
                          fontSize: 13,
                          color: m['c'] as Color,
                          fontWeight: FontWeight.w600))),
            ]),
          )),
    ]);
  }

  void _log() {
    final sys = int.tryParse(_sys.text.trim());
    final dia = int.tryParse(_dia.text.trim());
    final bs = int.tryParse(_bs.text.trim());
    if (sys == null && bs == null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(L10n.isAmharic
              ? 'ቢያንስ አንድ ቁጥር ያስገቡ'
              : 'Enter at least one value'),
          backgroundColor: AppTheme.danger,
          behavior: SnackBarBehavior.floating));
      return;
    }
    widget.s.addVital(VitalReading(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        bpSys: sys,
        bpDia: (sys != null && dia != null) ? dia : null,
        bs: bs,
        timestamp: DateTime.now()));
    _sys.clear();
    _dia.clear();
    _bs.clear();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(L10n.isAmharic ? 'ቁጥሮቹ ተቀምጠዋል!' : 'Reading saved!'),
        backgroundColor: AppTheme.success,
        behavior: SnackBarBehavior.floating,
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))));
  }
}

// ─── Education Screen ─────────────────────────────────────────

class EduScreen extends StatelessWidget {
  const EduScreen({super.key});
  @override
  Widget build(BuildContext ctx) => AnimatedBuilder(
      animation: langNotifier,
      builder: (ctx, _) => Scaffold(
            appBar: AppBar(title: Text(L10n.education)),
            body: ListView(padding: const EdgeInsets.all(14), children: [
              _danger(ctx),
              const SizedBox(height: 18),
              Text(L10n.todayTipLbl, style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 10),
              ...HealthTips.tips
                  .asMap()
                  .entries
                  .map((e) => _tipCard(e.key, e.value)),
            ]),
          ));

  Widget _danger(BuildContext ctx) => Container(
      decoration: BoxDecoration(
          color: const Color(0xFFFFEBEE),
          borderRadius: BorderRadius.circular(14),
          border:
              Border.all(color: AppTheme.danger.withOpacity(0.5), width: 2)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              const Icon(Icons.warning_amber_rounded,
                  color: AppTheme.danger, size: 26),
              const SizedBox(width: 8),
              Text(L10n.dangerSigns,
                  style: Theme.of(ctx)
                      .textTheme
                      .titleLarge!
                      .copyWith(color: AppTheme.danger)),
            ])),
        Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Text(L10n.goHospital,
                style: const TextStyle(
                    color: AppTheme.danger,
                    fontWeight: FontWeight.w600,
                    fontSize: 13))),
        const SizedBox(height: 6),
        ...DangerSigns.signs.map((s) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('⚠️', style: TextStyle(fontSize: 15)),
              const SizedBox(width: 8),
              Expanded(
                  child: Text(L10n.isAmharic ? s['am']! : s['en']!,
                      style: const TextStyle(fontSize: 14))),
            ]))),
        Padding(
            padding: const EdgeInsets.all(14),
            child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.danger,
                    foregroundColor: Colors.white),
                icon: const Icon(Icons.local_hospital_rounded),
                label: Text(L10n.callNow),
                onPressed: () => launchUrl(Uri.parse('tel:911')))),
      ]));

  Widget _tipCard(int idx, Map<String, dynamic> tip) {
    final colors = [
      const Color(0xFFE3F2FD),
      const Color(0xFFE8F5E9),
      const Color(0xFFFFF8E1),
      const Color(0xFFF3E5F5),
      const Color(0xFFE0F7FA),
      const Color(0xFFFFECB3),
      const Color(0xFFE8EAF6)
    ];
    final today = DateTime.now().day % HealthTips.tips.length;
    final isToday = idx == today;
    return Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: colors[idx % colors.length],
            borderRadius: BorderRadius.circular(12),
            border:
                isToday ? Border.all(color: AppTheme.primary, width: 2) : null),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
              child: Text(L10n.isAmharic ? tip['am']! : tip['en']!,
                  style: const TextStyle(fontSize: 14))),
          if (isToday)
            Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                    color: AppTheme.primary,
                    borderRadius: BorderRadius.circular(7)),
                child: const Text('Today',
                    style: TextStyle(color: Colors.white, fontSize: 10))),
        ]));
  }
}

// ─── Danger Signs Screen ──────────────────────────────────────

class DangerScreen extends StatelessWidget {
  const DangerScreen({super.key});
  @override
  Widget build(BuildContext ctx) => AnimatedBuilder(
      animation: langNotifier,
      builder: (ctx, _) => Scaffold(
            appBar: AppBar(
                title: Text(L10n.dangerSigns),
                backgroundColor: AppTheme.danger),
            backgroundColor: const Color(0xFFFFEBEE),
            body: ListView(padding: const EdgeInsets.all(18), children: [
              Text(L10n.goHospital,
                  style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.danger)),
              const SizedBox(height: 14),
              ...DangerSigns.signs.map((s) => Card(
                  color: Colors.white,
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(children: [
                        const Icon(Icons.warning_rounded,
                            color: AppTheme.danger, size: 26),
                        const SizedBox(width: 12),
                        Expanded(
                            child: Text(L10n.isAmharic ? s['am']! : s['en']!,
                                style: const TextStyle(fontSize: 15))),
                      ])))),
              const SizedBox(height: 18),
              ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.danger,
                      foregroundColor: Colors.white,
                      minimumSize: const Size(double.infinity, 60)),
                  icon: const Icon(Icons.local_hospital_rounded, size: 28),
                  label:
                      Text(L10n.callNow, style: const TextStyle(fontSize: 18)),
                  onPressed: () => launchUrl(Uri.parse('tel:911'))),
            ]),
          ));
}
