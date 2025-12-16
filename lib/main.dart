import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform, HttpHeaders, HttpClient, ContentType, HttpRequest, HttpServer, InternetAddress, HttpStatus;

import 'package:appsflyer_sdk/appsflyer_sdk.dart' as af_core;
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:device_info_plus/device_info_plus.dart';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodChannel, SystemChrome, SystemUiOverlayStyle, rootBundle, ByteData;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart' as r;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:logger/logger.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:url_launcher/url_launcher.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz_zone;

import 'loapdpusho.dart' show gold_captain_deckload;

// ============================================================================
// Константы (card/dice стиль)
// ============================================================================

const String cardConstLoadedOnceKey = "loaded_event_sent_once";
const String cardConstStatEndpoint = "https://data.dicecardx.space/stat";
const String cardConstCachedFcmKey = "cached_fcm_token";

// ============================================================================
// CardDeck — контейнер сервисов
// ============================================================================

class CardDeck {
  static final CardDeck cardSingleton = CardDeck._cardCtor();
  CardDeck._cardCtor();

  factory CardDeck() => cardSingleton;

  final FlutterSecureStorage cardSecure = const FlutterSecureStorage();
  final DiceLog diceLog = DiceLog();
  final Connectivity cardConnectivity = Connectivity();
}

class DiceLog {
  final Logger diceLogger = Logger();
  void diceInfo(Object diceMsg) => diceLogger.i(diceMsg);
  void diceWarn(Object diceMsg) => diceLogger.w(diceMsg);
  void diceError(Object diceMsg) => diceLogger.e(diceMsg);
}

// ============================================================================
// DiceNet — сеть
// ============================================================================

class DiceNet {
  final CardDeck cardDeck = CardDeck();

  Future<bool> diceIsOnline() async {
    final cardConn = await cardDeck.cardConnectivity.checkConnectivity();
    return cardConn != ConnectivityResult.none;
  }

  Future<void> dicePostJson(String cardUrl, Map<String, dynamic> cardBody) async {
    try {
      await http.post(
        Uri.parse(cardUrl),
        headers: {"Content-Type": "application/json"},
        body: jsonEncode(cardBody),
      );
    } catch (e) {
      cardDeck.diceLog.diceError("castBottleJson error: $e");
    }
  }
}

// ============================================================================
// DiceDevice — сведения об устройстве
// ============================================================================

class DiceDevice {
  String? cardDeviceId;
  String? cardSessionId = "mafia-one-off";
  String? cardPlatform;
  String? cardOsVersion;
  String? cardAppVersion;
  String? cardLanguage;
  String? cardTimezone;
  bool cardPushEnabled = true;

  Future<void> diceCollect() async {
    final diceInfo = DeviceInfoPlugin();
    if (Platform.isAndroid) {
      final a = await diceInfo.androidInfo;
      cardDeviceId = a.id;
      cardPlatform = "android";
      cardOsVersion = a.version.release;
    } else if (Platform.isIOS) {
      final i = await diceInfo.iosInfo;
      cardDeviceId = i.identifierForVendor;
      cardPlatform = "ios";
      cardOsVersion = i.systemVersion;
    }
    final info = await PackageInfo.fromPlatform();
    cardAppVersion = info.version;
    cardLanguage = Platform.localeName.split('_')[0];
    cardTimezone = tz_zone.local.name;
    cardSessionId = "voyage-${DateTime.now().millisecondsSinceEpoch}";
  }

  Map<String, dynamic> diceAsMap({String? cardFcm}) => {
    "fcm_token": cardFcm ?? 'missing_token',
    "device_id": cardDeviceId ?? 'missing_id',
    "app_name": "carddice",
    "instance_id": cardSessionId ?? 'missing_session',
    "platform": cardPlatform ?? 'missing_system',
    "os_version": cardOsVersion ?? 'missing_build',
    "app_version": cardAppVersion ?? 'missing_app',
    "language": cardLanguage ?? 'en',
    "timezone": cardTimezone ?? 'UTC',
    "push_enabled": cardPushEnabled,
  };
}

// ============================================================================
// DiceAppsFlyer — интеграция с AppsFlyer
// ============================================================================

class DiceAppsFlyer with ChangeNotifier {
  af_core.AppsFlyerOptions? diceAfOptions;
  af_core.AppsflyerSdk? diceAfSdk;

  String diceAfUid = "";
  String diceAfPayload = "";

  void diceInit(VoidCallback diceNudge) {
    final cardCfg = af_core.AppsFlyerOptions(
      afDevKey: "qsBLmy7dAXDQhowM8V3ca4",
      appId: "6756617031",
      showDebug: true,
      timeToWaitForATTUserAuthorization: 0,
    );
    diceAfOptions = cardCfg;
    diceAfSdk = af_core.AppsflyerSdk(cardCfg);

    diceAfSdk?.initSdk(
      registerConversionDataCallback: true,
      registerOnAppOpenAttributionCallback: true,
      registerOnDeepLinkingCallback: true,
    );
    diceAfSdk?.startSDK(
      onSuccess: () => CardDeck().diceLog.diceInfo("Consigliere hoisted"),
      onError: (int cardCode, String cardMsg) =>
          CardDeck().diceLog.diceError("Consigliere storm $cardCode: $cardMsg"),
    );
    diceAfSdk?.onInstallConversionData((cardLoot) {
      diceAfPayload = cardLoot.toString();
      diceNudge();
      notifyListeners();
    });
    diceAfSdk?.getAppsFlyerUID().then((cardVal) {
      diceAfUid = cardVal.toString();
      diceNudge();
      notifyListeners();
    });
  }
}

// ============================================================================
// Riverpod/Provider card/dice
// ============================================================================

final diceDeviceProvider = r.FutureProvider<DiceDevice>((cardRef) async {
  final cardDev = DiceDevice();
  await cardDev.diceCollect();
  return cardDev;
});

final diceAppsFlyerProvider = p.ChangeNotifierProvider<DiceAppsFlyer>(
  create: (_) => DiceAppsFlyer(),
);

// ============================================================================
// Фоновые сообщения FCM — dice
// ============================================================================

@pragma('vm:entry-point')
Future<void> diceOnBackgroundMessage(RemoteMessage diceMsg) async {
  CardDeck().diceLog.diceInfo("bg-parrot: ${diceMsg.messageId}");
  CardDeck().diceLog.diceInfo("bg-cargo: ${diceMsg.data}");
}

// ============================================================================
// DiceFcmBridge — мост получения токена из нативного канала
// ============================================================================

class DiceFcmBridge extends ChangeNotifier {
  final CardDeck cardDeck = CardDeck();
  String? diceToken;
  final List<void Function(String)> diceAwaiters = [];

  String? get diceGetToken => diceToken;

  DiceFcmBridge() {
    const MethodChannel('com.example.fcm/token').setMethodCallHandler((diceCall) async {
      if (diceCall.method == 'setToken') {
        final String cardVal = diceCall.arguments as String;
        if (cardVal.isNotEmpty) {
          diceSetToken(cardVal);
        }
      }
    });
    diceRestoreCached();
  }

  Future<void> diceRestoreCached() async {
    try {
      final cardPrefs = await SharedPreferences.getInstance();
      final cardCached = cardPrefs.getString(cardConstCachedFcmKey);
      if (cardCached != null && cardCached.isNotEmpty) {
        diceSetToken(cardCached, diceNotifyNative: false);
      } else {
        final cardSec = await cardDeck.cardSecure.read(key: cardConstCachedFcmKey);
        if (cardSec != null && cardSec.isNotEmpty) {
          diceSetToken(cardSec, diceNotifyNative: false);
        }
      }
    } catch (_) {}
  }

  void diceSetToken(String cardNew, {bool diceNotifyNative = true}) async {
    diceToken = cardNew;
    try {
      final cardPrefs = await SharedPreferences.getInstance();
      await cardPrefs.setString(cardConstCachedFcmKey, cardNew);
      await cardDeck.cardSecure.write(key: cardConstCachedFcmKey, value: cardNew);
    } catch (_) {}
    for (final cardCb in List.of(diceAwaiters)) {
      try {
        cardCb(cardNew);
      } catch (e) {
        cardDeck.diceLog.diceWarn("parrot-waiter error: $e");
      }
    }
    diceAwaiters.clear();
    notifyListeners();
  }

  Future<void> diceAwaitToken(Function(String diceT) cardOnToken) async {
    try {
      await FirebaseMessaging.instance.requestPermission(alert: true, badge: true, sound: true);
      if (diceToken != null && diceToken!.isNotEmpty) {
        cardOnToken(diceToken!);
        return;
      }
      diceAwaiters.add(cardOnToken);
    } catch (e) {
      cardDeck.diceLog.diceError("ParrotBridge awaitFeather: $e");
    }
  }
}

// ============================================================================
// DiceLoaderWidget — новый лоадер: кубик и три карты
// ============================================================================

class DiceLoaderWidget extends StatefulWidget {
  const DiceLoaderWidget({super.key});

  @override
  State<DiceLoaderWidget> createState() => DiceLoaderWidgetState();
}

class DiceLoaderWidgetState extends State<DiceLoaderWidget>
    with SingleTickerProviderStateMixin {
  late AnimationController diceController;
  late Animation<Color?> diceColorAnimation;

  @override
  void initState() {
    super.initState();
    diceController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )..repeat(reverse: true);

    diceColorAnimation = ColorTween(
      begin: Colors.red,
      end: Colors.black,
    ).animate(diceController);
  }

  @override
  void dispose() {
    diceController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: diceController,
      builder: (context, child) {
        final diceColor = diceColorAnimation.value ?? Colors.red;

        return Container(
          color: Colors.black,
          width: double.infinity,
          height: double.infinity,
          alignment: Alignment.center,
          child: CustomPaint(
            size: const Size(200, 200),
            painter: DiceLoaderPainter(diceColor: diceColor),
          ),
        );
      },
    );
  }
}

class DiceLoaderPainter extends CustomPainter {
  final Color diceColor;

  DiceLoaderPainter({required this.diceColor});

  @override
  void paint(Canvas canvas, Size size) {
    final cardCenter = Offset(size.width / 2, size.height / 2);

    final cardPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = Colors.white.withOpacity(0.8);

    final cardWidth = 120.0;
    final cardHeight = 170.0;

    final cardRect1 = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: cardCenter.translate(-25, -10),
        width: cardWidth,
        height: cardHeight,
      ),
      const Radius.circular(12),
    );

    final cardRect2 = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: cardCenter.translate(0, -20),
        width: cardWidth,
        height: cardHeight,
      ),
      const Radius.circular(12),
    );

    final cardRect3 = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: cardCenter.translate(25, -10),
        width: cardWidth,
        height: cardHeight,
      ),
      const Radius.circular(12),
    );

    canvas.save();
    canvas.rotate(-0.20);
    canvas.drawRRect(cardRect1, cardPaint);
    canvas.restore();

    canvas.save();
    canvas.drawRRect(cardRect2, cardPaint);
    canvas.restore();

    canvas.save();
    canvas.rotate(0.20);
    canvas.drawRRect(cardRect3, cardPaint);
    canvas.restore();

    final diceSize = 80.0;
    final diceRect = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: cardCenter.translate(0, 40),
        width: diceSize,
        height: diceSize,
      ),
      const Radius.circular(16),
    );

    final dicePaint = Paint()
      ..style = PaintingStyle.fill
      ..color = diceColor;

    canvas.drawRRect(diceRect, dicePaint);

    final diceDotPaint = Paint()
      ..style = PaintingStyle.fill
      ..color = Colors.white;

    final diceDotRadius = 6.0;

    final dx = diceSize / 4;
    final dy = diceSize / 4;

    final diceTopLeft =
    cardCenter.translate(-dx, 40 - dy);
    final diceTopRight =
    cardCenter.translate(dx, 40 - dy);
    final diceCenter =
    cardCenter.translate(0, 40);
    final diceBottomLeft =
    cardCenter.translate(-dx, 40 + dy);
    final diceBottomRight =
    cardCenter.translate(dx, 40 + dy);
    final diceMidLeft =
    cardCenter.translate(-dx, 40);
    final diceMidRight =
    cardCenter.translate(dx, 40);

    canvas.drawCircle(diceTopLeft, diceDotRadius, diceDotPaint);
    canvas.drawCircle(diceTopRight, diceDotRadius, diceDotPaint);
    canvas.drawCircle(diceCenter, diceDotRadius, diceDotPaint);
    canvas.drawCircle(diceBottomLeft, diceDotRadius, diceDotPaint);
    canvas.drawCircle(diceBottomRight, diceDotRadius, diceDotPaint);
    canvas.drawCircle(diceMidLeft, diceDotRadius, diceDotPaint);
    canvas.drawCircle(diceMidRight, diceDotRadius, diceDotPaint);
  }

  @override
  bool shouldRepaint(covariant DiceLoaderPainter oldDelegate) {
    return oldDelegate.diceColor != diceColor;
  }
}

// ============================================================================
// CardSplash — стартовый экран с новым лоадером
// ============================================================================

class CardSplash extends StatefulWidget {
  const CardSplash({Key? key}) : super(key: key);

  @override
  State<CardSplash> createState() => CardSplashState();
}

class CardSplashState extends State<CardSplash> {
  final DiceFcmBridge diceFcmBridge = DiceFcmBridge();
  bool cardOnce = false;
  Timer? diceFallbackTimer;
  bool cardCoverMute = false;

  @override
  void initState() {
    super.initState();

    SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
      statusBarColor: Colors.black,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
    ));

    diceFcmBridge.diceAwaitToken((cardSig) => cardGo(cardSig));
    diceFallbackTimer = Timer(const Duration(seconds: 8), () => cardGo(''));

    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => cardCoverMute = true);
    });
  }

  void cardGo(String cardSig) {
    if (cardOnce) return;
    cardOnce = true;
    diceFallbackTimer?.cancel();
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (context) => CardHarbor(cardSignal: cardSig)),
    );
  }

  @override
  void dispose() {
    diceFallbackTimer?.cancel();
    diceFcmBridge.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: const Stack(
        children: [
          Center(child: DiceLoaderWidget()),
        ],
      ),
    );
  }
}

// ============================================================================
// CardBosunViewModel + DiceCourier — MVVM прослойка
// ============================================================================

class CardBosunViewModel with ChangeNotifier {
  final DiceDevice diceDevice;
  final DiceAppsFlyer diceAf;

  CardBosunViewModel({required this.diceDevice, required this.diceAf});

  Map<String, dynamic> cardDevicePayload(String? diceToken) =>
      diceDevice.diceAsMap(cardFcm: diceToken);

  Map<String, dynamic> cardAfPayload(String? diceToken) => {
    "content": {
      "af_data": diceAf.diceAfPayload,
      "af_id": diceAf.diceAfUid,
      "fb_app_name": "carddice",
      "app_name": "carddice",
      "deep": null,
      "bundle_identifier": "com.cad.goila.cardvsdice",
      "app_version": "1.0.0",
      "apple_id": "6756617031",
      "fcm_token": diceToken ?? "no_token",
      "device_id": diceDevice.cardDeviceId ?? "no_device",
      "instance_id": diceDevice.cardSessionId ?? "no_instance",
      "platform": diceDevice.cardPlatform ?? "no_type",
      "os_version": diceDevice.cardOsVersion ?? "no_os",
      "app_version": diceDevice.cardAppVersion ?? "no_app",
      "language": diceDevice.cardLanguage ?? "en",
      "timezone": diceDevice.cardTimezone ?? "UTC",
      "push_enabled": diceDevice.cardPushEnabled,
      "useruid": diceAf.diceAfUid,
    },
  };
}

class DiceCourier {
  final CardBosunViewModel cardModel;
  final InAppWebViewController Function() cardGetWeb;

  DiceCourier({required this.cardModel, required this.cardGetWeb});

  Future<void> cardSaveDeviceToLocalStorage(String? diceToken) async {
    final cardMap = cardModel.cardDevicePayload(diceToken);
    await cardGetWeb().evaluateJavascript(source: '''
localStorage.setItem('app_data', JSON.stringify(${jsonEncode(cardMap)}));
''');
  }

  Future<void> cardSendRawToWeb(String? diceToken) async {
    final cardPayload = cardModel.cardAfPayload(diceToken);
    final diceJson = jsonEncode(cardPayload);
    CardDeck().diceLog.diceInfo("SendRawData: $diceJson");
    await cardGetWeb().evaluateJavascript(source: "sendRawData(${jsonEncode(diceJson)});");
  }
}

// ============================================================================
// Переходы/статистика — card/dice
// ============================================================================

Future<String> cardResolveFinalUrl(String cardStart, {int diceMaxHops = 10}) async {
  final diceClient = HttpClient();

  try {
    var diceCurrent = Uri.parse(cardStart);
    for (int diceI = 0; diceI < diceMaxHops; diceI++) {
      final diceReq = await diceClient.getUrl(diceCurrent);
      diceReq.followRedirects = false;
      final diceRes = await diceReq.close();
      if (diceRes.isRedirect) {
        final diceLoc = diceRes.headers.value(HttpHeaders.locationHeader);
        if (diceLoc == null || diceLoc.isEmpty) break;
        final diceNext = Uri.parse(diceLoc);
        diceCurrent = diceNext.hasScheme ? diceNext : diceCurrent.resolveUri(diceNext);
        continue;
      }
      return diceCurrent.toString();
    }
    return diceCurrent.toString();
  } catch (e) {
    debugPrint("chartFinalUrl error: $e");
    return cardStart;
  } finally {
    diceClient.close(force: true);
  }
}

Future<void> cardPostStat({
  required String cardEvent,
  required int cardTimeStart,
  required String cardUrl,
  required int cardTimeFinish,
  required String cardAppSid,
  int? cardFirstPageTs,
}) async {
  try {
    final diceFinalUrl = await cardResolveFinalUrl(cardUrl);
    final dicePayload = {
      "event": cardEvent,
      "timestart": cardTimeStart,
      "timefinsh": cardTimeFinish,
      "url": diceFinalUrl,
      "appleID": "6756617031",
      "open_count": "$cardAppSid/$cardTimeStart",
    };

    print("loadingstatinsic $dicePayload");
    final diceRes = await http.post(
      Uri.parse("$cardConstStatEndpoint/$cardAppSid"),
      headers: {"Content-Type": "application/json"},
      body: jsonEncode(dicePayload),
    );
    print(" ur _loaded$cardConstStatEndpoint/$cardAppSid");
    debugPrint("_postStat status=${diceRes.statusCode} body=${diceRes.body}");
  } catch (e) {
    debugPrint("_postStat error: $e");
  }
}

// ============================================================================
// CardHarbor — главный WebView
// ============================================================================

class CardHarbor extends StatefulWidget {
  final String? cardSignal;
  const CardHarbor({super.key, required this.cardSignal});

  @override
  State<CardHarbor> createState() => CardHarborState();
}

class CardHarborState extends State<CardHarbor> with WidgetsBindingObserver {
  late InAppWebViewController cardWebCtrl;
  bool diceBusy = false;
  final String cardHome = "https://data.dicecardx.space/";
  final DiceDevice diceDevice = DiceDevice();
  final DiceAppsFlyer diceAf = DiceAppsFlyer();

  int diceHatch = 0;
  DateTime? diceSleepAt;
  bool cardVeil = false;
  double cardProgress = 0.0;
  late Timer cardProgressTimer;
  final int cardWarmSeconds = 6;
  bool cardCover = true;

  bool cardLoadedOnceSent = false;
  int? cardFirstPageTs;

  DiceCourier? diceCourier;
  CardBosunViewModel? cardBosun;

  String diceCurrentUrl = "";
  var cardStartLoadTs = 0;

  final Set<String> cardSchemes = {
    'tg',
    'telegram',
    'whatsapp',
    'viber',
    'skype',
    'fb-messenger',
    'sgnl',
    'tel',
    'mailto',
    'bnl',
    'fb',
    'instagram',
    'twitter',
    'x',
  };

  final Set<String> diceExternalHosts = {
    't.me',
    'telegram.me',
    'telegram.dog',
    'wa.me',
    'api.whatsapp.com',
    'chat.whatsapp.com',
    'm.me',
    'signal.me',
    'bnl.com',
    'www.bnl.com',
    'x.com',
    'www.x.com',
    'twitter.com',
    'www.twitter.com',
    'facebook.com',
    'www.facebook.com',
    'm.facebook.com',
    'instagram.com',
    'www.instagram.com',
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    cardFirstPageTs = DateTime.now().millisecondsSinceEpoch;

    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => cardCover = false);
    });
    Future.delayed(const Duration(seconds: 3), () {
      if (!mounted) return;
    });
    Future.delayed(const Duration(seconds: 7), () {
      if (!mounted) return;
      setState(() => cardVeil = true);
    });

    diceBoot();
  }

  Future<void> diceLoadLoadedFlag() async {
    final cardPrefs = await SharedPreferences.getInstance();
    cardLoadedOnceSent = cardPrefs.getBool(cardConstLoadedOnceKey) ?? false;
  }

  Future<void> diceSaveLoadedFlag() async {
    final cardPrefs = await SharedPreferences.getInstance();
    await cardPrefs.setBool(cardConstLoadedOnceKey, true);
    cardLoadedOnceSent = true;
  }

  Future<void> diceSendLoadedOnce({required String cardUrl, required int cardStart}) async {
    if (cardLoadedOnceSent) {
      print("Loaded already sent, skipping");
      return;
    }
    final diceNow = DateTime.now().millisecondsSinceEpoch;
    await cardPostStat(
      cardEvent: "Loaded",
      cardTimeStart: cardStart,
      cardTimeFinish: diceNow,
      cardUrl: cardUrl,
      cardAppSid: diceAf.diceAfUid,
      cardFirstPageTs: cardFirstPageTs,
    );
    await diceSaveLoadedFlag();
  }

  void diceBoot() {
    diceWarmProgress();
    diceBindFcm();
    diceAf.diceInit(() => setState(() {}));
    diceBindNotificationChannel();
    dicePrepareDevice();

    Future.delayed(const Duration(seconds: 6), () async {
      await dicePushDevice();
      await dicePushAf();
    });
  }

  void diceBindFcm() {
    FirebaseMessaging.onMessage.listen((cardMsg) {
      final cardLink = cardMsg.data['uri'];
      if (cardLink != null) {
        diceNavigate(cardLink.toString());
      } else {
        diceResetHome();
      }
    });
    FirebaseMessaging.onMessageOpenedApp.listen((cardMsg) {
      final cardLink = cardMsg.data['uri'];
      if (cardLink != null) {
        diceNavigate(cardLink.toString());
      } else {
        diceResetHome();
      }
    });
  }

  void diceBindNotificationChannel() {
    MethodChannel('com.example.fcm/notification').setMethodCallHandler((cardCall) async {
      if (cardCall.method == "onNotificationTap") {
        final Map<String, dynamic> dicePayload = Map<String, dynamic>.from(cardCall.arguments);
        if (dicePayload["uri"] != null && !dicePayload["uri"].contains("Нет URI")) {
          Navigator.pushAndRemoveUntil(
            context,
            MaterialPageRoute(builder: (context) => gold_captain_deckload(dicePayload["uri"].toString())),
                (route) => false,
          );
        }
      }
    });
  }

  Future<void> dicePrepareDevice() async {
    try {
      await diceDevice.diceCollect();
      await diceRequestPushPerms();
      cardBosun = CardBosunViewModel(diceDevice: diceDevice, diceAf: diceAf);
      diceCourier = DiceCourier(cardModel: cardBosun!, cardGetWeb: () => cardWebCtrl);
      await diceLoadLoadedFlag();
    } catch (e) {
      CardDeck().diceLog.diceError("prepare-quartermaster fail: $e");
    }
  }

  Future<void> diceRequestPushPerms() async {
    FirebaseMessaging diceFm = FirebaseMessaging.instance;
    await diceFm.requestPermission(alert: true, badge: true, sound: true);
  }

  void diceNavigate(String cardLink) async {
    if (mounted) {
      await cardWebCtrl.loadUrl(urlRequest: URLRequest(url: WebUri(cardLink)));
    }
  }

  void diceResetHome() async {
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) {
        cardWebCtrl.loadUrl(urlRequest: URLRequest(url: WebUri(cardHome)));
      }
    });
  }

  Future<void> dicePushDevice() async {
    CardDeck().diceLog.diceInfo("TOKEN ship ${widget.cardSignal}");
    if (!mounted) return;
    setState(() => diceBusy = true);
    try {
      await diceCourier?.cardSaveDeviceToLocalStorage(widget.cardSignal);
    } finally {
      if (mounted) setState(() => diceBusy = false);
    }
  }

  Future<void> dicePushAf() async {
    await diceCourier?.cardSendRawToWeb(widget.cardSignal);
  }

  void diceWarmProgress() {
    int diceT = 0;
    cardProgress = 0.0;
    cardProgressTimer = Timer.periodic(const Duration(milliseconds: 100), (cardTimer) {
      if (!mounted) return;
      setState(() {
        diceT++;
        cardProgress = diceT / (cardWarmSeconds * 10);
        if (cardProgress >= 1.0) {
          cardProgress = 1.0;
          cardProgressTimer.cancel();
        }
      });
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState diceState) {
    if (diceState == AppLifecycleState.paused) {
      diceSleepAt = DateTime.now();
    }
    if (diceState == AppLifecycleState.resumed) {
      if (Platform.isIOS && diceSleepAt != null) {
        final diceNow = DateTime.now();
        final diceDrift = diceNow.difference(diceSleepAt!);
        if (diceDrift > const Duration(minutes: 25)) {
          diceReboard();
        }
      }
      diceSleepAt = null;
    }
  }

  void diceReboard() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (context) => CardHarbor(cardSignal: widget.cardSignal)),
            (route) => false,
      );
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    cardProgressTimer.cancel();
    super.dispose();
  }

  bool diceLooksLikeBareEmail(Uri diceUri) {
    final cardScheme = diceUri.scheme;
    if (cardScheme.isNotEmpty) return false;
    final diceRaw = diceUri.toString();
    return diceRaw.contains('@') && !diceRaw.contains(' ');
  }

  Uri cardMakeMailto(Uri diceUri) {
    final diceFull = diceUri.toString();
    final diceParts = diceFull.split('?');
    final diceEmail = diceParts.first;
    final diceQ =
    diceParts.length > 1 ? Uri.splitQueryString(diceParts[1]) : <String, String>{};
    return Uri(scheme: 'mailto', path: diceEmail, queryParameters: diceQ.isEmpty ? null : diceQ);
  }

  bool cardIsPlatformish(Uri diceU) {
    final diceScheme = diceU.scheme.toLowerCase();
    if (cardSchemes.contains(diceScheme)) return true;

    if (diceScheme == 'http' || diceScheme == 'https') {
      final cardHost = diceU.host.toLowerCase();
      if (diceExternalHosts.contains(cardHost)) return true;
      if (cardHost.endsWith('t.me')) return true;
      if (cardHost.endsWith('wa.me')) return true;
      if (cardHost.endsWith('m.me')) return true;
      if (cardHost.endsWith('signal.me')) return true;
      if (cardHost.endsWith('x.com')) return true;
      if (cardHost.endsWith('twitter.com')) return true;
      if (cardHost.endsWith('facebook.com')) return true;
      if (cardHost.endsWith('instagram.com')) return true;
    }
    return false;
  }

  Uri diceNormalizeToHttp(Uri diceU) {
    final diceS = diceU.scheme.toLowerCase();

    if (diceS == 'tg' || diceS == 'telegram') {
      final diceQ = diceU.queryParameters;
      final diceDomain = diceQ['domain'];
      if (diceDomain != null && diceDomain.isNotEmpty) {
        return Uri.https('t.me', '/$diceDomain', {if (diceQ['start'] != null) 'start': diceQ['start']!});
      }
      final dicePath = diceU.path.isNotEmpty ? diceU.path : '';
      return Uri.https('t.me', '/$dicePath', diceU.queryParameters.isEmpty ? null : diceU.queryParameters);
    }

    if ((diceS == 'http' || diceS == 'https') && diceU.host.toLowerCase().endsWith('t.me')) {
      return diceU;
    }

    if (diceS == 'viber') return diceU;

    if (diceS == 'whatsapp') {
      final diceQ = diceU.queryParameters;
      final dicePhone = diceQ['phone'];
      final diceText = diceQ['text'];
      if (dicePhone != null && dicePhone.isNotEmpty) {
        return Uri.https(
          'wa.me',
          '/${diceOnlyDigits(dicePhone)}',
          {if (diceText != null && diceText.isNotEmpty) 'text': diceText},
        );
      }
      return Uri.https(
        'wa.me',
        '/',
        {if (diceText != null && diceText.isNotEmpty) 'text': diceText},
      );
    }

    if ((diceS == 'http' || diceS == 'https') &&
        (diceU.host.toLowerCase().endsWith('wa.me') || diceU.host.toLowerCase().endsWith('whatsapp.com'))) {
      return diceU;
    }

    if (diceS == 'skype') return diceU;

    if (diceS == 'fb-messenger') {
      final dicePath = diceU.pathSegments.isNotEmpty ? diceU.pathSegments.join('/') : '';
      final diceQ = diceU.queryParameters;
      final diceId = diceQ['id'] ?? diceQ['user'] ?? dicePath;
      if (diceId.isNotEmpty) {
        return Uri.https('m.me', '/$diceId', diceU.queryParameters.isEmpty ? null : diceU.queryParameters);
      }
      return Uri.https('m.me', '/', diceU.queryParameters.isEmpty ? null : diceU.queryParameters);
    }

    if (diceS == 'sgnl') {
      final diceQ = diceU.queryParameters;
      final dicePhone = diceQ['phone'];
      final diceUser = diceU.queryParameters['username'];
      if (dicePhone != null && dicePhone.isNotEmpty) {
        return Uri.https('signal.me', '/#p/${diceOnlyDigits(dicePhone)}');
      }
      if (diceUser != null && diceUser.isNotEmpty) {
        return Uri.https('signal.me', '/#u/$diceUser');
      }
      final dicePath = diceU.pathSegments.join('/');
      if (dicePath.isNotEmpty) {
        return Uri.https('signal.me', '/$dicePath', diceU.queryParameters.isEmpty ? null : diceU.queryParameters);
      }
      return diceU;
    }

    if (diceS == 'tel') {
      return Uri.parse('tel:${diceOnlyDigits(diceU.path)}');
    }

    if (diceS == 'mailto') return diceU;

    if (diceS == 'bnl') {
      final diceNew = diceU.path.isNotEmpty ? diceU.path : '';
      return Uri.https('bnl.com', '/$diceNew', diceU.queryParameters.isEmpty ? null : diceU.queryParameters);
    }

    if ((diceS == 'http' || diceS == 'https')) {
      final cardHost = diceU.host.toLowerCase();
      if (cardHost.endsWith('x.com') ||
          cardHost.endsWith('twitter.com') ||
          cardHost.endsWith('facebook.com') ||
          cardHost.startsWith('m.facebook.com') ||
          cardHost.endsWith('instagram.com')) {
        return diceU;
      }
    }

    if (diceS == 'fb' || diceS == 'instagram' || diceS == 'twitter' || diceS == 'x') {
      return diceU;
    }

    return diceU;
  }

  Future<bool> diceOpenMail(Uri diceMailto) async {
    final diceGmail = diceGmailize(diceMailto);
    return await diceOpenWeb(diceGmail);
  }

  Uri diceGmailize(Uri diceM) {
    final diceQ = diceM.queryParameters;
    final Map<String, String> diceParams = <String, String>{
      'view': 'cm',
      'fs': '1',
      if (diceM.path.isNotEmpty) 'to': diceM.path,
      if ((diceQ['subject'] ?? '').isNotEmpty) 'su': diceQ['subject']!,
      if ((diceQ['body'] ?? '').isNotEmpty) 'body': diceQ['body']!,
      if ((diceQ['cc'] ?? '').isNotEmpty) 'cc': diceQ['cc']!,
      if ((diceQ['bcc'] ?? '').isNotEmpty) 'bcc': diceQ['bcc']!,
    };
    return Uri.https('mail.google.com', '/mail/', diceParams);
  }

  Future<bool> diceOpenWeb(Uri diceU) async {
    try {
      if (await launchUrl(diceU, mode: LaunchMode.inAppBrowserView)) return true;
      return await launchUrl(diceU, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('openInAppBrowser error: $e; url=$diceU');
      try {
        return await launchUrl(diceU, mode: LaunchMode.externalApplication);
      } catch (_) {
        return false;
      }
    }
  }

  String diceOnlyDigits(String diceS) => diceS.replaceAll(RegExp(r'[^0-9+]'), '');

  @override
  Widget build(BuildContext context) {
    diceBindNotificationChannel();

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            if (cardCover)
              const DiceLoaderWidget()
            else
              Container(
                color: Colors.black,
                child: Stack(
                  children: [
                    InAppWebView(
                      key: ValueKey(diceHatch),
                      initialSettings: InAppWebViewSettings(
                        javaScriptEnabled: true,
                        disableDefaultErrorPage: true,
                        mediaPlaybackRequiresUserGesture: false,
                        allowsInlineMediaPlayback: true,
                        allowsPictureInPictureMediaPlayback: true,
                        useOnDownloadStart: true,
                        javaScriptCanOpenWindowsAutomatically: true,
                        useShouldOverrideUrlLoading: true,
                        supportMultipleWindows: true,
                        transparentBackground: true,
                      ),
                      initialUrlRequest: URLRequest(url: WebUri(cardHome)),
                      onWebViewCreated: (diceC) {
                        cardWebCtrl = diceC;

                        cardBosun ??= CardBosunViewModel(diceDevice: diceDevice, diceAf: diceAf);
                        diceCourier ??=
                            DiceCourier(cardModel: cardBosun!, cardGetWeb: () => cardWebCtrl);

                        cardWebCtrl.addJavaScriptHandler(
                          handlerName: 'onServerResponse',
                          callback: (cardArgs) async {
                            final cardServer = await _startUnityServer(port: 8080);
                            try {
                              final diceSaved = cardArgs.isNotEmpty &&
                                  cardArgs[0] is Map &&
                                  cardArgs[0]['savedata'].toString() == "false";

                              print("Load True " + cardArgs[0].toString());
                              if (diceSaved) {
                                Navigator.pushAndRemoveUntil(
                                  context,
                                  MaterialPageRoute(
                                      builder: (context) => UnityWebGLApp(
                                        server: cardServer,
                                      )),
                                      (route) => false,
                                );
                              }
                            } catch (_) {}
                            if (cardArgs.isEmpty) return null;
                            try {
                              return cardArgs.reduce((diceCurr, diceNext) => diceCurr + diceNext);
                            } catch (_) {
                              return cardArgs.first;
                            }
                          },
                        );
                      },
                      onLoadStart: (diceC, diceU) async {
                        setState(() {
                          cardStartLoadTs = DateTime.now().millisecondsSinceEpoch;
                        });
                        setState(() => diceBusy = true);
                        final diceV = diceU;
                        if (diceV != null) {
                          if (diceLooksLikeBareEmail(diceV)) {
                            try {
                              await diceC.stopLoading();
                            } catch (_) {}
                            final diceMailto = cardMakeMailto(diceV);
                            await diceOpenMail(diceMailto);
                            return;
                          }
                          final diceScheme = diceV.scheme.toLowerCase();
                          if (diceScheme != 'http' && diceScheme != 'https') {
                            try {
                              await diceC.stopLoading();
                            } catch (_) {}
                          }
                        }
                      },
                      onLoadError: (diceController, diceUrl, diceCode, diceMessage) async {
                        final diceNow = DateTime.now().millisecondsSinceEpoch;
                        final cardEv =
                            "InAppWebViewError(code=$diceCode, message=$diceMessage)";
                        await cardPostStat(
                          cardEvent: cardEv,
                          cardTimeStart: diceNow,
                          cardTimeFinish: diceNow,
                          cardUrl: diceUrl?.toString() ?? '',
                          cardAppSid: diceAf.diceAfUid,
                          cardFirstPageTs: cardFirstPageTs,
                        );
                        if (mounted) setState(() => diceBusy = false);
                      },
                      onReceivedHttpError:
                          (diceController, diceRequest, diceErrorResponse) async {
                        final diceNow = DateTime.now().millisecondsSinceEpoch;
                        final cardEv =
                            "HTTPError(status=${diceErrorResponse.statusCode}, reason=${diceErrorResponse.reasonPhrase})";
                        await cardPostStat(
                          cardEvent: cardEv,
                          cardTimeStart: diceNow,
                          cardTimeFinish: diceNow,
                          cardUrl: diceRequest.url?.toString() ?? '',
                          cardAppSid: diceAf.diceAfUid,
                          cardFirstPageTs: cardFirstPageTs,
                        );
                      },
                      onReceivedError:
                          (diceController, diceRequest, diceError) async {
                        final diceNow = DateTime.now().millisecondsSinceEpoch;
                        final diceDesc = (diceError.description ?? '').toString();
                        final cardEv =
                            "WebResourceError(code=${diceError}, message=$diceDesc)";
                        await cardPostStat(
                          cardEvent: cardEv,
                          cardTimeStart: diceNow,
                          cardTimeFinish: diceNow,
                          cardUrl: diceRequest.url?.toString() ?? '',
                          cardAppSid: diceAf.diceAfUid,
                          cardFirstPageTs: cardFirstPageTs,
                        );
                      },
                      onLoadStop: (diceC, diceU) async {
                        await diceC.evaluateJavascript(source: "console.log('Harbor up!');");
                        await dicePushDevice();
                        await dicePushAf();

                        setState(() => diceCurrentUrl = diceU.toString());

                        Future.delayed(const Duration(seconds: 20), () {
                          diceSendLoadedOnce(
                              cardUrl: diceCurrentUrl.toString(),
                              cardStart: cardStartLoadTs);
                        });

                        if (mounted) setState(() => diceBusy = false);
                      },
                      shouldOverrideUrlLoading: (diceC, cardAction) async {
                        final diceUri = cardAction.request.url;
                        if (diceUri == null) return NavigationActionPolicy.ALLOW;

                        if (diceLooksLikeBareEmail(diceUri)) {
                          final diceMailto = cardMakeMailto(diceUri);
                          await diceOpenMail(diceMailto);
                          return NavigationActionPolicy.CANCEL;
                        }

                        final diceScheme = diceUri.scheme.toLowerCase();

                        if (diceScheme == 'mailto') {
                          await diceOpenMail(diceUri);
                          return NavigationActionPolicy.CANCEL;
                        }

                        if (diceScheme == 'tel') {
                          await launchUrl(diceUri, mode: LaunchMode.externalApplication);
                          return NavigationActionPolicy.CANCEL;
                        }

                        if (cardIsPlatformish(diceUri)) {
                          final diceWeb = diceNormalizeToHttp(diceUri);

                          final cardHost =
                          (diceWeb.host.isNotEmpty ? diceWeb.host : diceUri.host)
                              .toLowerCase();
                          final cardIsSocial = cardHost.endsWith('x.com') ||
                              cardHost.endsWith('twitter.com') ||
                              cardHost.endsWith('facebook.com') ||
                              cardHost.startsWith('m.facebook.com') ||
                              cardHost.endsWith('instagram.com') ||
                              cardHost.endsWith('t.me') ||
                              cardHost.endsWith('telegram.me') ||
                              cardHost.endsWith('telegram.dog');

                          if (cardIsSocial) {
                            await diceOpenWeb(diceWeb.scheme == 'http' ||
                                diceWeb.scheme == 'https'
                                ? diceWeb
                                : diceUri);
                            return NavigationActionPolicy.CANCEL;
                          }

                          if (diceWeb.scheme == 'http' || diceWeb == diceUri) {
                            await diceOpenWeb(diceWeb);
                          } else {
                            try {
                              if (await canLaunchUrl(diceUri)) {
                                await launchUrl(diceUri,
                                    mode: LaunchMode.externalApplication);
                              } else if (diceWeb != diceUri &&
                                  (diceWeb.scheme == 'http' ||
                                      diceWeb.scheme == 'https')) {
                                await diceOpenWeb(diceWeb);
                              }
                            } catch (_) {}
                          }
                          return NavigationActionPolicy.CANCEL;
                        }

                        if (diceScheme != 'http' && diceScheme != 'https') {
                          return NavigationActionPolicy.CANCEL;
                        }

                        return NavigationActionPolicy.ALLOW;
                      },
                      onCreateWindow: (diceC, diceReq) async {
                        final diceUri = diceReq.request.url;
                        if (diceUri == null) return false;

                        if (diceLooksLikeBareEmail(diceUri)) {
                          final diceMailto = cardMakeMailto(diceUri);
                          await diceOpenMail(diceMailto);
                          return false;
                        }

                        final diceScheme = diceUri.scheme.toLowerCase();

                        if (diceScheme == 'mailto') {
                          await diceOpenMail(diceUri);
                          return false;
                        }

                        if (diceScheme == 'tel') {
                          await launchUrl(diceUri, mode: LaunchMode.externalApplication);
                          return false;
                        }

                        if (cardIsPlatformish(diceUri)) {
                          final diceWeb = diceNormalizeToHttp(diceUri);

                          final cardHost =
                          (diceWeb.host.isNotEmpty ? diceWeb.host : diceUri.host)
                              .toLowerCase();
                          final cardIsSocial = cardHost.endsWith('x.com') ||
                              cardHost.endsWith('twitter.com') ||
                              cardHost.endsWith('facebook.com') ||
                              cardHost.startsWith('m.facebook.com') ||
                              cardHost.endsWith('instagram.com') ||
                              cardHost.endsWith('t.me') ||
                              cardHost.endsWith('telegram.me') ||
                              cardHost.endsWith('telegram.dog');

                          if (cardIsSocial) {
                            await diceOpenWeb(diceWeb.scheme == 'http' ||
                                diceWeb.scheme == 'https'
                                ? diceWeb
                                : diceUri);
                            return false;
                          }

                          if (diceWeb.scheme == 'http' || diceWeb == diceUri) {
                            await diceOpenWeb(diceWeb);
                          } else {
                            try {
                              if (await canLaunchUrl(diceUri)) {
                                await launchUrl(diceUri,
                                    mode: LaunchMode.externalApplication);
                              } else if (diceWeb != diceUri &&
                                  (diceWeb.scheme == 'http' ||
                                      diceWeb.scheme == 'https')) {
                                await diceOpenWeb(diceWeb);
                              }
                            } catch (_) {}
                          }
                          return false;
                        }

                        if (diceScheme == 'http' || diceScheme == 'https') {
                          diceC.loadUrl(urlRequest: URLRequest(url: diceUri));
                        }
                        return false;
                      },
                      onDownloadStartRequest: (diceC, diceReq) async {
                        await diceOpenWeb(diceReq.url);
                      },
                    ),
                    Visibility(
                      visible: !cardVeil,
                      child: const DiceLoaderWidget(),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ============================================================================
// CardExternalDeck — отдельный WebView для внешней ссылки
// ============================================================================

class CardExternalDeck extends StatefulWidget with WidgetsBindingObserver {
  final String diceUrl;
  const CardExternalDeck(this.diceUrl, {super.key});

  @override
  State<CardExternalDeck> createState() => CardExternalDeckState();
}

class CardExternalDeckState extends State<CardExternalDeck>
    with WidgetsBindingObserver {
  late InAppWebViewController diceDeckCtrl;

  final Set<String> cardSchemes = {
    'tg',
    'telegram',
    'whatsapp',
    'viber',
    'skype',
    'fb-messenger',
    'sgnl',
    'tel',
    'mailto',
    'bnl',
    'fb',
    'instagram',
    'twitter',
    'x',
  };

  final Set<String> diceExternalHosts = {
    't.me',
    'telegram.me',
    'telegram.dog',
    'wa.me',
    'api.whatsapp.com',
    'chat.whatsapp.com',
    'm.me',
    'signal.me',
    'bnl.com',
    'www.bnl.com',
    'x.com',
    'www.x.com',
    'twitter.com',
    'www.twitter.com',
    'facebook.com',
    'www.facebook.com',
    'm.facebook.com',
    'instagram.com',
    'www.instagram.com',
  };

  bool diceLooksLikeBareEmail(Uri diceU) {
    final diceS = diceU.scheme;
    if (diceS.isNotEmpty) return false;
    final diceRaw = diceU.toString();
    return diceRaw.contains('@') && !diceRaw.contains(' ');
  }

  Uri cardMakeMailto(Uri diceU) {
    final diceFull = diceU.toString();
    final diceParts = diceFull.split('?');
    final diceEmail = diceParts.first;
    final diceQ =
    diceParts.length > 1 ? Uri.splitQueryString(diceParts[1]) : <String, String>{};
    return Uri(scheme: 'mailto', path: diceEmail, queryParameters: diceQ.isEmpty ? null : diceQ);
  }

  bool cardIsPlatformish(Uri diceU) {
    final diceS = diceU.scheme.toLowerCase();
    if (cardSchemes.contains(diceS)) return true;

    if (diceS == 'http' || diceS == 'https') {
      final diceH = diceU.host.toLowerCase();
      if (diceExternalHosts.contains(diceH)) return true;
      if (diceH.endsWith('t.me')) return true;
      if (diceH.endsWith('wa.me')) return true;
      if (diceH.endsWith('m.me')) return true;
      if (diceH.endsWith('signal.me')) return true;
      if (diceH.endsWith('x.com')) return true;
      if (diceH.endsWith('twitter.com')) return true;
      if (diceH.endsWith('facebook.com')) return true;
      if (diceH.endsWith('instagram.com')) return true;
    }
    return false;
  }

  Uri diceNormalizeToHttp(Uri diceU) {
    final diceS = diceU.scheme.toLowerCase();

    if (diceS == 'tg' || diceS == 'telegram') {
      final diceQ = diceU.queryParameters;
      final diceDomain = diceQ['domain'];
      if (diceDomain != null && diceDomain.isNotEmpty) {
        return Uri.https('t.me', '/$diceDomain', {if (diceQ['start'] != null) 'start': diceQ['start']!});
      }
      final dicePath = diceU.path.isNotEmpty ? diceU.path : '';
      return Uri.https('t.me', '/$dicePath', diceU.queryParameters.isEmpty ? null : diceU.queryParameters);
    }

    if ((diceS == 'http' || diceS == 'https') && diceU.host.toLowerCase().endsWith('t.me')) {
      return diceU;
    }

    if (diceS == 'viber') return diceU;

    if (diceS == 'whatsapp') {
      final diceQ = diceU.queryParameters;
      final dicePhone = diceQ['phone'];
      final diceText = diceQ['text'];
      if (dicePhone != null && dicePhone.isNotEmpty) {
        return Uri.https(
          'wa.me',
          '/${diceOnlyDigits(dicePhone)}',
          {if (diceText != null && diceText.isNotEmpty) 'text': diceText},
        );
      }
      return Uri.https(
        'wa.me',
        '/',
        {if (diceText != null && diceText.isNotEmpty) 'text': diceText},
      );
    }

    if ((diceS == 'http' || diceS == 'https') &&
        (diceU.host.toLowerCase().endsWith('wa.me') ||
            diceU.host.toLowerCase().endsWith('whatsapp.com'))) {
      return diceU;
    }

    if (diceS == 'skype') return diceU;

    if (diceS == 'fb-messenger') {
      final dicePath = diceU.pathSegments.isNotEmpty ? diceU.pathSegments.join('/') : '';
      final diceQ = diceU.queryParameters;
      final diceId = diceQ['id'] ?? diceQ['user'] ?? dicePath;
      if (diceId.isNotEmpty) {
        return Uri.https('m.me', '/$diceId', diceU.queryParameters.isEmpty ? null : diceU.queryParameters);
      }
      return Uri.https('m.me', '/', diceU.queryParameters.isEmpty ? null : diceU.queryParameters);
    }

    if (diceS == 'sgnl') {
      final diceQ = diceU.queryParameters;
      final dicePh = diceQ['phone'];
      final diceUn = diceU.queryParameters['username'];
      if (dicePh != null && dicePh.isNotEmpty) {
        return Uri.https('signal.me', '/#p/${diceOnlyDigits(dicePh)}');
      }
      if (diceUn != null && diceUn.isNotEmpty) {
        return Uri.https('signal.me', '/#u/$diceUn');
      }
      final dicePath = diceU.pathSegments.join('/');
      if (dicePath.isNotEmpty) {
        return Uri.https('signal.me', '/$dicePath', diceU.queryParameters.isEmpty ? null : diceU.queryParameters);
      }
      return diceU;
    }

    if (diceS == 'tel') {
      return Uri.parse('tel:${diceOnlyDigits(diceU.path)}');
    }

    if (diceS == 'mailto') return diceU;

    if (diceS == 'bnl') {
      final diceNewPath = diceU.path.isNotEmpty ? diceU.path : '';
      return Uri.https(
          'bnl.com', '/$diceNewPath', diceU.queryParameters.isEmpty ? null : diceU.queryParameters);
    }

    if ((diceS == 'http' || diceS == 'https')) {
      final diceHost = diceU.host.toLowerCase();
      if (diceHost.endsWith('x.com') ||
          diceHost.endsWith('twitter.com') ||
          diceHost.endsWith('facebook.com') ||
          diceHost.startsWith('m.facebook.com') ||
          diceHost.endsWith('instagram.com')) {
        return diceU;
      }
    }

    if (diceS == 'fb' || diceS == 'instagram' || diceS == 'twitter' || diceS == 'x') {
      return diceU;
    }

    return diceU;
  }

  Future<bool> diceOpenMail(Uri diceMailto) async {
    final diceGmail = diceGmailize(diceMailto);
    return await diceOpenWeb(diceGmail);
  }

  Uri diceGmailize(Uri diceM) {
    final diceQ = diceM.queryParameters;
    final Map<String, String> diceParams = <String, String>{
      'view': 'cm',
      'fs': '1',
      if (diceM.path.isNotEmpty) 'to': diceM.path,
      if ((diceQ['subject'] ?? '').isNotEmpty) 'su': diceQ['subject']!,
      if ((diceQ['body'] ?? '').isNotEmpty) 'body': diceQ['body']!,
      if ((diceQ['cc'] ?? '').isNotEmpty) 'cc': diceQ['cc']!,
      if ((diceQ['bcc'] ?? '').isNotEmpty) 'bcc': diceQ['bcc']!,
    };
    return Uri.https('mail.google.com', '/mail/', diceParams);
  }

  Future<bool> diceOpenWeb(Uri diceU) async {
    try {
      if (await launchUrl(diceU, mode: LaunchMode.inAppBrowserView)) return true;
      return await launchUrl(diceU, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('openInAppBrowser error: $e; url=$diceU');
      try {
        return await launchUrl(diceU, mode: LaunchMode.externalApplication);
      } catch (_) {
        return false;
      }
    }
  }

  String diceOnlyDigits(String diceS) => diceS.replaceAll(RegExp(r'[^0-9+]'), '');

  @override
  Widget build(BuildContext context) {
    final diceDark = MediaQuery.of(context).platformBrightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: diceDark ? SystemUiOverlayStyle.dark : SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: InAppWebView(
          initialSettings: InAppWebViewSettings(
            javaScriptEnabled: true,
            disableDefaultErrorPage: true,
            mediaPlaybackRequiresUserGesture: false,
            allowsInlineMediaPlayback: true,
            allowsPictureInPictureMediaPlayback: true,
            useOnDownloadStart: true,
            javaScriptCanOpenWindowsAutomatically: true,
            useShouldOverrideUrlLoading: true,
            supportMultipleWindows: true,
          ),
          initialUrlRequest: URLRequest(url: WebUri(widget.diceUrl)),
          onWebViewCreated: (diceC) => diceDeckCtrl = diceC,
          shouldOverrideUrlLoading: (diceC, cardAction) async {
            final diceUri = cardAction.request.url;
            if (diceUri == null) return NavigationActionPolicy.ALLOW;

            if (diceLooksLikeBareEmail(diceUri)) {
              final diceMailto = cardMakeMailto(diceUri);
              await diceOpenMail(diceMailto);
              return NavigationActionPolicy.CANCEL;
            }

            final diceScheme = diceUri.scheme.toLowerCase();

            if (diceScheme == 'mailto') {
              await diceOpenMail(diceUri);
              return NavigationActionPolicy.CANCEL;
            }

            if (diceScheme == 'tel') {
              await launchUrl(diceUri, mode: LaunchMode.externalApplication);
              return NavigationActionPolicy.CANCEL;
            }

            if (cardIsPlatformish(diceUri)) {
              final diceWeb = diceNormalizeToHttp(diceUri);

              final diceHost =
              (diceWeb.host.isNotEmpty ? diceWeb.host : diceUri.host).toLowerCase();
              final cardIsSocial = diceHost.endsWith('x.com') ||
                  diceHost.endsWith('twitter.com') ||
                  diceHost.endsWith('facebook.com') ||
                  diceHost.startsWith('m.facebook.com') ||
                  diceHost.endsWith('instagram.com') ||
                  diceHost.endsWith('t.me') ||
                  diceHost.endsWith('telegram.me') ||
                  diceHost.endsWith('telegram.dog');

              if (cardIsSocial) {
                await diceOpenWeb(diceWeb.scheme == 'http' || diceWeb.scheme == 'https'
                    ? diceWeb
                    : diceUri);
                return NavigationActionPolicy.CANCEL;
              }

              if (diceWeb.scheme == 'http' || diceWeb == diceUri) {
                await diceOpenWeb(diceWeb);
              } else {
                try {
                  if (await canLaunchUrl(diceUri)) {
                    await launchUrl(diceUri, mode: LaunchMode.externalApplication);
                  } else if (diceWeb != diceUri &&
                      (diceWeb.scheme == 'http' || diceWeb.scheme == 'https')) {
                    await diceOpenWeb(diceWeb);
                  }
                } catch (_) {}
              }
              return NavigationActionPolicy.CANCEL;
            }

            if (diceScheme != 'http' && diceScheme != 'https') {
              return NavigationActionPolicy.CANCEL;
            }

            return NavigationActionPolicy.ALLOW;
          },
          onCreateWindow: (diceC, diceReq) async {
            final diceUri = diceReq.request.url;
            if (diceUri == null) return false;

            if (diceLooksLikeBareEmail(diceUri)) {
              final diceMailto = cardMakeMailto(diceUri);
              await diceOpenMail(diceMailto);
              return false;
            }

            final diceScheme = diceUri.scheme.toLowerCase();

            if (diceScheme == 'mailto') {
              await diceOpenMail(diceUri);
              return false;
            }

            if (diceScheme == 'tel') {
              await launchUrl(diceUri, mode: LaunchMode.externalApplication);
              return false;
            }

            if (cardIsPlatformish(diceUri)) {
              final diceWeb = diceNormalizeToHttp(diceUri);

              final diceHost =
              (diceWeb.host.isNotEmpty ? diceWeb.host : diceUri.host).toLowerCase();
              final cardIsSocial = diceHost.endsWith('x.com') ||
                  diceHost.endsWith('twitter.com') ||
                  diceHost.endsWith('facebook.com') ||
                  diceHost.startsWith('m.facebook.com') ||
                  diceHost.endsWith('instagram.com') ||
                  diceHost.endsWith('t.me') ||
                  diceHost.endsWith('telegram.me') ||
                  diceHost.endsWith('telegram.dog');

              if (cardIsSocial) {
                await diceOpenWeb(diceWeb.scheme == 'http' || diceWeb.scheme == 'https'
                    ? diceWeb
                    : diceUri);
                return false;
              }

              if (diceWeb.scheme == 'http' || diceWeb == diceUri) {
                await diceOpenWeb(diceWeb);
              } else {
                try {
                  if (await canLaunchUrl(diceUri)) {
                    await launchUrl(diceUri, mode: LaunchMode.externalApplication);
                  } else if (diceWeb != diceUri &&
                      (diceWeb.scheme == 'http' || diceWeb.scheme == 'https')) {
                    await diceOpenWeb(diceWeb);
                  }
                } catch (_) {}
              }
              return false;
            }

            if (diceScheme == 'http' || diceScheme == 'https') {
              diceC.loadUrl(urlRequest: URLRequest(url: diceUri));
            }
            return false;
          },
          onDownloadStartRequest: (diceC, diceReq) async {
            await diceOpenWeb(diceReq.url);
          },
        ),
      ),
    );
  }
}

// ============================================================================
// main()
// ============================================================================

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await Firebase.initializeApp();
  FirebaseMessaging.onBackgroundMessage(diceOnBackgroundMessage);

  if (Platform.isAndroid) {
    await InAppWebViewController.setWebContentsDebuggingEnabled(true);
  }
  tz_data.initializeTimeZones();

  runApp(
    p.MultiProvider(
      providers: [
        diceAppsFlyerProvider,
      ],
      child: r.ProviderScope(
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          home: const CardSplash(),
        ),
      ),
    ),
  );
}

// ============================================================================
// Unity локальный сервер
// ============================================================================

Future<UnityAssetServer> _startUnityServer({required int port}) async {
  final manifestJson = await rootBundle.loadString('AssetManifest.json');
  final manifest = Map<String, dynamic>.from(json.decode(manifestJson));
  final availableAssets = manifest.keys.toSet();

  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  debugPrint('Unity asset server listening on http://localhost:$port');

  server.listen((HttpRequest request) async {
    final originalPath =
    request.uri.path == '/' ? '/unity/index.html' : request.uri.path;
    final decodedPath = Uri.decodeComponent(originalPath);

    final assetCandidates = <String>[
      'assets$decodedPath',
      if (decodedPath.endsWith('.data')) 'assets${decodedPath}.unityweb',
      if (decodedPath.endsWith('.wasm')) 'assets${decodedPath}.unityweb',
      if (decodedPath.endsWith('.js')) 'assets${decodedPath}.unityweb',
    ];

    ByteData? byteData;
    String? hitPath;

    for (final candidate in assetCandidates) {
      if (availableAssets.contains(candidate)) {
        hitPath = candidate;
        byteData = await rootBundle.load(candidate);
        break;
      }
    }

    if (byteData == null) {
      debugPrint('404 -> $decodedPath (candidates: $assetCandidates)');
      request.response.statusCode = HttpStatus.notFound;
      request.response.write('Not found: $decodedPath');
      await request.response.close();
      return;
    }

    final headers = request.response.headers;
    headers.set(HttpHeaders.cacheControlHeader, 'public, max-age=31536000');

    void addEncoding(String encoding) {
      headers.add(HttpHeaders.contentEncodingHeader, encoding);
    }

    if (hitPath!.endsWith('.html')) {
      headers.contentType = ContentType.html;
    } else if (hitPath.endsWith('.js') || hitPath.endsWith('.js.unityweb')) {
      headers.contentType =
          ContentType('application', 'javascript', charset: 'utf-8');
    } else if (hitPath.endsWith('.css')) {
      headers.contentType = ContentType('text', 'css', charset: 'utf-8');
    } else if (hitPath.endsWith('.wasm') ||
        hitPath.endsWith('.wasm.unityweb')) {
      headers.contentType = ContentType('application', 'wasm');
    } else if (hitPath.endsWith('.data') ||
        hitPath.endsWith('.data.unityweb')) {
      headers.contentType = ContentType('application', 'octet-stream');
    } else {
      headers.contentType = ContentType.binary;
    }

    if (hitPath.endsWith('.unityweb')) {
      addEncoding('gzip');
    }

    debugPrint('200 <- $decodedPath (served: $hitPath)');
    request.response.add(byteData.buffer.asUint8List());
    await request.response.close();
  });

  return UnityAssetServer(server);
}

// ============================================================================
// Unity WebGL оболочка
// ============================================================================

class UnityWebGLApp extends StatelessWidget {
  const UnityWebGLApp({super.key, required this.server});
  final UnityAssetServer server;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Unity WebGL (assets)',
      theme: ThemeData(useMaterial3: true, colorSchemeSeed: Colors.indigo),
      home: UnityWebGLPage(server: server),
    );
  }
}

class UnityWebGLPage extends StatefulWidget {
  const UnityWebGLPage({super.key, required this.server});
  final UnityAssetServer server;

  @override
  State<UnityWebGLPage> createState() => _UnityWebGLPageState();
}

class _UnityWebGLPageState extends State<UnityWebGLPage> {
  InAppWebViewController? controller;
  double progress = 0;

  @override
  void dispose() {
    widget.server.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final unityUrl =
    WebUri('http://localhost:${widget.server.port}/unity/index.html');

    return Scaffold(
      body: InAppWebView(
        initialUrlRequest: URLRequest(url: unityUrl),
        initialSettings: InAppWebViewSettings(
          javaScriptEnabled: true,
          mediaPlaybackRequiresUserGesture: false,
          useHybridComposition: true,
        ),
        onWebViewCreated: (ctrl) => controller = ctrl,
        onProgressChanged: (_, value) =>
            setState(() => progress = value / 100),
        onConsoleMessage: (_, msg) =>
            debugPrint('WebView console: $msg'),
        onLoadError: (_, url, code, msg) =>
            debugPrint('Load error [$code] $msg for $url'),
      ),
    );
  }
}

// ============================================================================
// UnityAssetServer wrapper
// ============================================================================

class UnityAssetServer {
  UnityAssetServer(this._server);
  final HttpServer _server;
  int get port => _server.port;

  Future<void> stop() async => _server.close(force: true);
}