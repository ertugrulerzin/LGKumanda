# Devam notu (17 Kasım 2026)

Kaldığımız yer ve sıradaki işler. Yeni oturumda önce bunu oku.

## App Store 1.0 (reklamsız)

- Mağaza adı: "Kumanda – webOS TV için" (tr), "Kumanda – Remote for webOS TV" (en-US).
  Ana ekran adı "Kumanda".
- Hazır: açıklamalar, anahtar kelimeler, alt başlık, destek ve gizlilik bağlantısı,
  5 ekran görüntüsü (6.9", tr + en-US), kategori Yardımcı Programlar / Eğlence,
  ücretsiz, 175 ülke, telif, yaş anketi (sınırsız web erişimi = evet),
  App Privacy "Data Not Collected" (yayınlandı), inceleme notu ve iletişim bilgisi,
  derleme 1.0 (23) sürüme bağlı, yayın şekli: elle (manual release).
- 18 Kasım: 1.0 (24) incelemeye gönderildi (WAITING_FOR_REVIEW, gönderim
  9b52bbe2-…). Engel olan iki uyum formu (güvenlik değerlendirmesi, AIGC) yalnızca
  Çin anakarası içindi; kullanıcı onayıyla Çin yayından çıkarıldı (174 ülke). ASC API `reviewSubmissions` 500 dönüyor; bir
  READY_FOR_REVIEW gönderimi oluşmuş olabilir (9b52bbe2-e523-4652-a7ce-0998cddc75e3).
  Arka planda `scratchpad/store/submitloop.py` 1 saat denedi; durum
  `GET /v1/appStoreVersions/8eae16a2-f5cf-47b0-9f9d-b900f004afea` ile kontrol edilir
  (PREPARE_FOR_SUBMISSION ise gönderilmedi).
- Kullanıcı App Store Connect'e web'den giriş yapamıyor (iCloud çalışıyor).
  Derleme 16 Kasım'da kabul edildiği için üyelik aktif. Sıradaki kontrol:
  developer.apple.com/account girişi ve bekleyen sözleşme (Agreements) uyarısı;
  giriş ekranındaki hata mesajı kullanıcıdan istenecek.
- İnceleme için kullanıcının gerçek TV ile çekeceği video önerildi (isteğe bağlı).

## 1.1: banner reklam (kod hazır, e71f884)

- `LGKumanda/Core/Ads.swift`: Google Mobile Ads + UMP onay formu; sekme çubuğu
  üstünde uyarlanabilir banner (Kumanda, Uygulamalar, Kanallar, Cihazlar).
  Klavye ve tarayıcıda reklam yok. Cihazlar'da "Reklam gizlilik seçenekleri".
- Release'de `KumandaBannerAdUnitID` boşken reklam yok; DEBUG Google test birimi.
  `GADApplicationIdentifier` şimdilik Google örnek kimliği.
- AdMob hesabı açıldı (18 Kasım; Google hesabı incelemede, ≤24 saat). Uygulama
  "Kumanda" iOS: `ca-app-pub-3117486801133085~3216899581`, banner birimi
  `ca-app-pub-3117486801133085/5570445232`; ikisi de project.yml'de.
  AdMob, uygulama App Store'da yayınlanınca mağazaya bağlanmalı (Apps > Kumanda >
  App settings > Add store).
- 1.1 (25) yüklendi (18 Kasım). TestFlight kurulumları Google test birimini
  kullanır (sandbox makbuzu); App Store kurulumu gerçek birimi. PRIVACY.md reklam
  bölümüyle güncellendi.
- Kalan (1.0 incelemesi bitince, ASC'de yeni sürüm açılabildiğinde): 1.1 sürümünü
  oluştur, derleme 25'i bağla, App Privacy'yi reklam verileriyle güncelle (web
  arayüzü), yaş anketinde advertising=true, "Yenilikler" metni, incelemeye gönder.
  Ödeme/vergi bilgisi kullanıcıda.

## Diğer

- Multicast entitlement (PK7RAMVV73) 20 Kasım'da onaylandı: App ID'de açıldı, yeni App Store profili
  "LG Kumanda App Store Multicast" (eskisi geçersiz), `CODE_SIGN_ENTITLEMENTS` project.yml'de. Dışa aktarma: `build/TestFlight/opts-26.plist`.
- Klavye: webOS `insertText` `"replace": 0` ile hiç yanıt vermiyor (TV tarayıcısında test edildi); `false` gönderiliyor.
  1.1 (26) TestFlight'a yüklendi.
- Tanıtım videosu: `ScreenshotTests.testDemoVideo` (önizleme modu, TV gerekmez);
  App Store ekran görüntüleri: `testAppStoreScreenshots` (6.9" simülatör,
  `simctl status_bar` 9:41).
- ASC yardımcıları: `node scripts/asc.mjs GET|POST|PATCH /v1|v2/...`.

## 27 Kasım 2026 — 1.0 onaylandı ve yayınlandı
- Apple 1.0 (29)'u onayladı (manuel yayın). 27 Kasım'da API ile yayınlandı: READY_FOR_SALE.
- 27 Kasım 18:28'de TR mağazada göründü. 28 Kasım: AdMob iOS uygulaması App Store kaydına bağlandı (Add store kaydedildi). Android Play'de olmadığı için bağlanmadı.
- AdMob doğrulaması app-ads.txt bekliyor: dosya https://ertugrulerzin.github.io/app-ads.txt adresinde yayında. Mağazada pazarlama URL'si boş olduğu için AdMob bulamıyor; 1.1'de marketingUrl = https://ertugrulerzin.github.io (tr, en). 1.1 yayınlanınca AdMob > Apps > Kumanda iOS > Check for updates.
- 1.1 ASC'de hazırlanıyor (PREPARE_FOR_SUBMISSION, derleme 30, manuel yayın): Yenilikler metni (tr, en), marketingUrl, yaş anketinde advertising=true tamam. kumanda-app/PRIVACY.md reklam bölümüyle güncellendi.
- App Privacy 28 Kasım'da yayınlandı (web arayüzü): Coarse Location, Device ID, Product Interaction, Advertising Data, Crash Data, Performance Data, Other Diagnostic Data; amaçlar Third-Party Advertising, Analytics, App Functionality; hiçbiri kimliğe bağlı değil, izleme yok.
- 1.1 (30) 27 Kasım 21:35Z'de incelemeye gönderildi: WAITING_FOR_REVIEW, manuel yayın. Kalan: AdMob hesabının yeniden incelenmesi (kullanıcı); 1.1 yayınlanınca AdMob > Check for updates (app-ads.txt).
- 30 Kasım: 1.1 onaylandı ve yayınlandı (READY_FOR_SALE, release request API ile). AdMob iOS > Verify app > Check for updates basıldı; mağaza sayfası henüz 1.0 ve pazarlama URL'si göstermiyor, doğrulama mağaza güncellenince (en çok ~24 sa) tekrar denenmeli. app-ads.txt satırı AdMob'un istediğiyle birebir aynı. Hesap kartı: "Your account isn't approved yet" (inceleme sürüyor).
- 1 Aralık 10:17: mağaza web sayfası 1.1 ve https://ertugrulerzin.github.io gösteriyor; iTunes lookup API hâlâ 1.0, sellerUrl yok (AdMob büyük ihtimalle bunu okuyor). Check for updates tekrar basıldı: hâlâ "We couldn't verify". Hesap kartı aynı. Aynı gün 16:43'te tekrar denenecek.
- 1 Aralık 16:43: lookup API artık 1.1 ve sellerUrl https://ertugrulerzin.github.io gösteriyor (TR ve US). Check for updates basıldı; sayfa hâlâ "We couldn't verify", liste "Verify app to lift limit". AdMob taraması eşzamansız; 2 Aralık 10:23'te tekrar bakılacak.
- 2 Aralık 10:23: liste hâlâ "Requires review / Verify app to lift limit"; Check for updates tekrar basıldı. app-ads.txt 200 text/plain, satır doğru; lookup API 1.1 + sellerUrl doğru. Hesap kartı aynı. Bizden yapılacak bir şey kalmadı; AdMob taraması günler sürebilir, otomatik deneme kurulmadı. Birkaç gün sonra liste elle kontrol edilecek.
- 5 Aralık: AdMob hesabı onaylandı, kimlik doğrulandı. iOS uygulaması "Ready / Ad serving enabled"; reklam geliri başladı (dün TRY1,00, bu ay TRY1,37). Kalan: 10 $'a ulaşınca ödeme yöntemi; isteğe bağlı vergi bilgisi. Android AdMob uygulaması Play'de olmadığı için "Requires review / Add store".

## 26 Kasım 2026 — AdMob reddi
- AdMob hesabı (pub-3117486801133085) 25 Kasım'da e-postayla reddedildi: "program kriterlerine uygun değil", gerekçe yok. Panelde iki uygulama "Add store" bekliyor; büyük olasılıkla yayında uygulama olmadığı için.
- Yapılacak: 1.0 App Store'da yayınlanınca AdMob > Apps > Kumanda iOS > Add store ile App Store kaydını bağla, sonra hesabın yeniden incelenmesini iste. Onay gelene kadar 1.1'in banner reklamları boş kalır.

## 25 Kasım 2026 — 5.2.1 ikinci red
- Apple 1.0 (29)'u yine 5.2.1 ile reddetti ("LG TV içeriği veya LG donanımını kontrol etme"). Uygulama, metinler ve ekran görüntüleri temizdi. LG yalnızca mağazadaki destek ve gizlilik bağlantılarında kalmıştı: bu deponun adı (LGKumanda), tanımı ve PRIVACY.md'si.
- Markasız yeni herkese açık depo açıldı: github.com/ertugrulerzin/kumanda-app (README = destek, PRIVACY.md; e-posta yok, iletişim Issues). Destek URL'si (tr, en) ve gizlilik URL'si (tr, en) oraya çevrildi.
- Apple'a cevap yazıldı ve 25 Kasım 18:28Z'de yeniden gönderildi: WAITING_FOR_REVIEW. 1.1'de de bu iki bağlantı kullanılmalı; 1.1 reklam içerdiği için kumanda-app/PRIVACY.md o sürümle birlikte güncellenmeli.
- Yine reddederse: Meet with Apple randevusu (salı/perşembe). Kalan olası işaret: uygulama renginin LG kırmızısına benzemesi.

## 23 Kasım 2026 — 5.2.1 (fikri mülkiyet) reddi ve yeniden gönderim
- Apple 1.0 (24)'ü 5.2.1 ile reddetti. Uygulamada "Ağda LG TV ara" ve "LG webOS" yazıları vardı. LG'den izin belgesi olmadığı için markalar kaldırıldı.
- Uygulama: LG, webOS, SIMPLINK, Android TV ve Google TV adları kullanıcıya görünen hiçbir metinde yok. Adı bilinmeyen TV "Akıllı TV", kutu "TV kutusu" olarak görünüyor.
- 1.0 (29) `release/1.0` dalında hazırlandı. Dal 1726ea5 + 945e143; build 24'ün reklamsız kodu.
- Mağaza: açıklama, anahtar kelimeler ve tanıtım metni (tr ve en) markasız. 6-cihazlar ekran görüntüsü yeniden çekildi. İnceleme notu da markasız.
- Apple'a cevap yazıldı ve 23 Kasım 17:53Z'de yeniden gönderildi: WAITING_FOR_REVIEW.
- Ana dalda (1.1) aynı metin değişiklikleri var. 1.1 (30) TestFlight iç ve dış gruplarda (23 Kasım). 1.1 mağaza açıklaması ve "Yenilikler" metni de markasız olmalı.

## 20 Kasım 2026 — 1.0 reddi ve yeniden gönderim
- Apple 1.0 (24)'ü reddetti: 5.2.5 (ad/alt başlıktaki "webOS" tvOS'a benziyor) ve 2.3.10 (alt başlıkta "Android").
- Ad/alt başlık markasız yapıldı: TR "Kumanda – TV Uzaktan Kumanda" / "Akıllı TV ve TV kutuları için";
  EN "Kumanda – TV Remote Control" / "For smart TVs and TV boxes". Açıklama ve anahtar kelimeler aynı.
- Aynı derleme (24) 20 Kasım 14:28Z'de yeniden gönderildi: WAITING_FOR_REVIEW.
- 1.1 için de ad/alt başlıkta webOS/Android kullanılmamalı.

## 5 Aralık 2026 — 1.2 hazırlığı (AirPlay web ekranı, IP kurtarma)
- iOS: AirPlay Ekran Yansıtma'da telefonda açılan sayfa TV'de tam ekran (TVScreen); kaydırma, adres değişimi ve video TV'ye gider. Simülatörün harici ekranında uçtan uca doğrulandı; gerçek TV'de henüz denenmedi.
- IP kurtarma: SSDP ile hızlı arama, kapalı/uyanan TV'yi yeni adreste bulma, UUID'siz kayıtlarda pin + MAC. iOS ve Flutter (Android/masaüstü).
- Masaüstü: AdMob yok; banner yerinde App Store tanıtımı (+ KUMANDA_SUPPORT_URL varsa "Destek ol").
- 1.2 (31) yüklendi, ASC'de 1.2 sürümü (b515f2b6-…) PREPARE_FOR_SUBMISSION, derleme bağlı, Yenilikler (tr, en) LG'siz.
- Mağaza görselleri: 6 adet 6,9" (tr, en-US), LG logolu TV çerçevesi yalnızca görsellerde; açıklamalarda LG yok. Tanıtım videosu 24 sn (886x1920, piksel oranı 1:1 olmalı; ilk yükleme SAR yüzünden ASSET_FAILED oldu). Üretim: scripts/store-shots.sh, store-art.swift, store-video.sh; yükleme: scripts/asc-media.mjs.
- Risk: LG görselleri 5.2.1 reddine yol açabilir; kullanıcı "red gelirse değiştiririz" dedi.
- Kalan: kullanıcı TestFlight 31'i gerçek TV ile denesin, onay verince incelemeye gönder.
- Android + Mac: web'i TV'de gösterme (lib/core/tv_screen.dart, kanal lgkumanda/tvscreen). Android: Presentation API, TV kablosuz ekran olarak bağlıyken (Miracast/Smart View) kendiliğinden açık; emülatörde overlay ekranla (`adb shell settings put global overlay_display_devices 1280x720/240`) sayfa, kaydırma, video, duraklat/sar, sayfaya dön doğrulandı. Mac: AirPlay "ayrı ekran" olarak bağlı TV'ye çerçevesiz tam ekran pencere; kullanıcı tarayıcıdaki anahtarla açar. Bu Mac'te tek ekran olduğu için debug'da KUMANDA_TV_SCREEN_TEST=1 + tool/tv_screen_check.dart ile küçük pencerede doğrulandı (sanal ekran macOS 27'de oluşmadı). Gerçek TV'de henüz denenmedi. Windows'ta yok.

## 6 Aralık 2026 — kapalı TV'yi açma düzeltmesi (iOS 1.2 (32), Flutter)
- Hata: açılıştaki bağlantı denemesi + adres araması sürerken güç tuşuna basılınca, arama "bulunamadı" ile bitince disconnect() uyandırma izlemesini iptal ediyordu (iOS). Flutter'da aynı yarış + wake() nesil sayacı değiştiği için sessizce çıkıyordu; ayrıca bağlanırken güç tuşu devre dışıydı.
- Düzeltme: uyandırma önce süren denemeyi/aramayı keser; arama sonucu o anki uyandırma durumuna göre değerlendirilir; TV bulunamazsa hata yerine "TV kapalı görünüyor" + kendiliğinden bağlanan izleme (TV kendi kumandasıyla açılsa da bağlanır); uyandırma paketi ilk 20 sn'de 3 sn'de bir yeniden gönderilir; uyandırma zaman aşımında da izleme sürer.
- Testler: iOS 83 (2 yeni), Flutter 57 (3 yeni, test/power_watch_test.dart). Gerçek TV'de denenmedi (bu oturumda yerel ağ erişimi verilmedi).
- 6 Aralık: 1.2 (32) incelemeye gönderildi (review submission 73183b81-…, WAITING_FOR_REVIEW). Kullanıcı kapalı TV açma düzeltmesini gerçek TV ile doğruladı.
- iPhone yine açmadı (kullanıcı, 6 Aralık). 1.2 (33): iOS her bağlantıda etkin ağ kartının MAC adresini yeniden okuyup kaydeder (önceden yalnız boşsa); uyandırma soketi IP_BOUND_IF ile en0'a bağlı (mobil veri açıkken yayın hücresele gitmesin); tüm Wi-Fi alt ağ yayınları + /24 tahmini. MacBook Pro'daki çalışan kayıt: MAC D0:CD:BF:5D:FB:9A, IP 192.168.1.9.

## 22 Aralık 2026 — 1.2 (32) yayında
- 1.2 (32) PENDING_DEVELOPER_RELEASE iken kullanıcı isteğiyle yayınlandı (READY_FOR_SALE). Build 33 (iPhone Wi-Fi uyandırma düzeltmesi) mağazada yok; sonraki sürümle (1.2.1/1.3) gönderilecek.
- 22 Aralık: arayüz sadeleştirildi (tek ekran kumanda, "Daha fazla" sayfası, kutuya uygulama açma: RemoteAppLinkLaunchRequest alan 90, Ara 84, Tüm uygulamalar 284). Henüz yüklenmedi; build 33 düzeltmesiyle birlikte bir sonraki sürümde gidecek.
- 22 Aralık: 1.3 (34) TestFlight'a yüklendi (tek ekran arayüz + build 33 Wi-Fi uyandırma). Yükleme: `sh scripts/testflight.sh`.
- 22 Aralık: reklam şeridi gezinti yığınının dışındaydı, içerik yüksekliğini bilmiyordu ve tuşları örtüyordu. Şerit artık her sekmenin NavigationStack içinde; kumanda tuş boyunu ölçülen boşluğa göre ayarlıyor. Test: RemoteLayoutTests.testLateAdDoesNotCoverKeys (UITEST_FAKE_AD). 1.3 (35) TestFlight.
- 22 Aralık: Cihazlar > Kayıtları paylaş (AppLog: Application Support/Logs/kumanda.log, 512 KB + .1 yedek; tv/wake/watch/box/error/notice satırları, WoL hedef başına sendto sonucu). Mac'ten 192.168.1.255'e WoL TV'yi 9 sn'de açtı (TV ayarı ve MAC doğru); iPhone açamıyor, kayıt bekleniyor. 1.3 (36) TestFlight.

## 26 Aralık 2026 — Fotoğraf ve video gönderme (iOS, 1.3 (37))
- Kumanda araç çubuğunda ve "Daha fazla"da "Fotoğraf ve video gönder". Sistem seçicisi (PhotosPicker) yalnız seçileni verir; fotoğraf kitaplığı izni istenmez.
- Gönderme DLNA/UPnP AVTransport ile: TV'nin medya oynatıcısı SSDP ile (TV IP'sine tekil + grup) bulunur, telefon dosyayı kendi küçük HTTP sunucusundan (MediaServer, rastgele yol, Range destekli, yalnız Wi-Fi) sunar, TV SetAVTransportURI + Play ile açar. Ses (RenderingControl) hiç kullanılmaz.
- Fotoğraflar (HEIC dahil) dik JPEG, en çok 3840 px. Videolar yeniden kodlamadan MP4'e sarılır (olmazsa özgün dosya).
- Önceki/sonraki, 6 sn slayt gösterisi, video için oynat/duraklat, konum çubuğu, 10 sn geri/30 sn ileri, durdur. Videolarda ayrıca "AirPlay ile oynat" (sistem oynatıcısı).
- Kayıtlar "cast" alanında (renderer adresi, HTTP istekleri, hata nedenleri).
- Testler: MediaCastTests (9; sahte TV ile SOAP akışı, sunucu Range, JPEG). Gerçek TV'de denenmedi.
- 26 Aralık (kullanıcı: fotoğraf TV'de açıldı): seçip uygulamaya alma kaldırıldı. Ekranda "Fotoğraflar" (fotoğraf arşivi uygulama içinde, yeniden eskiye; dokununca TV'de; NSPhotoLibraryUsageDescription, sınırlı erişimde "Değiştir") ve "Dosyalar" (fileImporter; dosya bulunduğu yerden, güvenlik kapsamlı erişimle sunulur, iCloud'dakiler önce indirilir). Videolar ve 4K altı dik JPEG/PNG olduğu gibi sunulur; HEIC ve büyük resimler bellekte JPEG'e çevrilir. MOV "video/mp4" olarak bildirilir. 1.3 (38).
- 26 Aralık: iPhone kaydı (afcclient --container com.ertugrul.LGKumanda, Pro'ya USB ile bağlı telefondan) gösterdi ki iPhone hiç WoL göndermiyor: kayıtlı MAC boş ("MAC adresi kayıtlı olmalı" hatası). Bağlantıdan sonra MAC hiç kaydedilmemiş. 1.3 (39): MAC okuma bağlantının hemen başında ayrı görevde (önceden kütüphane + işaretçi adımlarından sonra; işaretçi ping'i zaman aşımsızdı, artık 5 sn); IP eşleşmezse tek "connected" adaptörün MAC'i alınır; her adım [mac] satırıyla kayda yazılır.
- Kayıt alma: `ssh ertugrulerzin@<pro> 'afcclient --container com.ertugrul.LGKumanda get "/Library/Application Support/Logs/kumanda.log" /tmp/kumanda.log'` (/opt/homebrew/bin, TestFlight derlemesinde de çalışıyor).
- 26 Aralık, 39 kaydı: TV getStatus'a 404 veriyor; getinfo wired D0:CD:BF:5D:FB:9A, wifi 90:7A:BE:6D:A1:82, p2p 92:… döndü; hangisinin kullanıldığı bilinemediği için hiçbiri kaydedilmedi, DIAL probu da boş döndü. 1.3 (40): durum yoksa kablo + Wi-Fi MAC'leri "D0:…,90:…" olarak kaydedilir, WoL her MAC için gönderilir, adres kurtarma herhangi biriyle eşleşir, Cihazı düzenle virgüllü listeyi kabul eder. (39'daki ping zaman aşımı gereksizdi; ping(timeout: 3 sn) zaten vardı, geri alındı.)
- Bilinen küçük sorun: TV beklemedeyken 3001 açık kalıyor; izleme 4 sn'de bir bağlanmayı deneyip "TV açıldı, bağlanılıyor…" yazıyor (bağlantı 60 ms'de düşüyor).
- 26 Aralık: kullanıcı 1.3 (40) ile iPhone'dan kapalı TV'yi açtı (çoklu MAC düzeltmesi doğrulandı). Flutter wakeIdentity aynı mantıkta; Android/Windows bu TV'de aynı sorunu yaşayabilir.
- 26 Aralık: 1.3 (40) incelemeye gönderildi (version e5083e16-…, submission 61c70abb-…, WAITING_FOR_REVIEW, releaseType AFTER_APPROVAL: onaylanınca kendiliğinden yayınlanır). Yenilikler tr/en LG'siz; inceleme notuna fotoğraf/video (DLNA, fotoğraf izni) eklendi.
- Flutter: çoklu MAC (wakeMacs/wakeMacList; getStatus yoksa kablo+Wi-Fi, tek bağlı adaptör; WoL her MAC'e; kurtarma herhangi biriyle; cihaz düzenleme virgüllü liste). Beklemede açık port: "TV açıldı, bağlanılıyor…" yazmıyor.
- iOS 1.3 (41): bekleme izlemesinde "TV kapalı" notu kalıyor, yalnız uyandırmada "TV açıldı" yazıyor; 3 reddedilen denemeden sonra 10 sn aralık (watchRetry).
- 26 Aralık: Android 1.3.0 (41) faturabota gönderildi. Tüm ABI'li APK 60 MB → Telegram 413 (bot sınırı 50 MB); `flutter build apk --release --split-per-abi --target-platform android-arm64` (22.8 MB, versionCode 2041) + `bash ~/Projects/yakala-android/scripts/faturabot.sh <apk> "altyazı"`.
- 26 Aralık: iOS 1.3 (42): AirPlay ekranı yokken sayfada oynat'a basılınca video doğrudan TV oynatıcısına (DLNA, adres olduğu gibi; HLS "application/x-mpegURL") gider, altta WebCastBar; olmazsa media.viewer/open, o da olmazsa "Web videoları" listesi. PhoneBrowserTests.testVideoSourcesAndPhoneOnlyFallbackAreReachable bu değişiklikten önce de başarısızdı.
- Android 1.3.0 (42): fotoğraf/video gönderme (lib/core/dlna.dart, media_server.dart, media_cast.dart, ui/media_cast.dart; android MediaLibrary.kt: MediaStore listesi, küçük resim, OPEN_DOCUMENT, yerinden okuma, gerekirse JPEG). Sürüm derlemesi açılışta çöküyordu (R8 WorkDatabase_Impl'i budamış; 41 de etkilenmiş olmalı) → android/app/proguard-rules.pro.
- 26 Aralık: Android 1.3.0 (42) faturabota gönderildi (HTTP 200). Emülatör bu oturumda açılmadı; yerel Android kodu (MediaLibrary.kt) yalnızca derlendi, cihazda denenmedi. test/media_cast_page_test.dart sahte kanal ile ekranı doğruluyor.
- 26 Aralık: Android 1.3.0 (42) gerçek telefonda (Samsung A72, Android 14, Mac mini'ye USB) denendi: açılış, TV'yi IP + iki MAC ile ekleme, 'Seçili TV'yi uyandır' TV'yi açtı (çoklu MAC), galeri izni penceresi ve izin verilmeyen ekran, Dosyalar'dan seçilen JPEG ve MP4 TV'de açıldı (TV konumu 0:10/0:20 bildirdi), duraklat (0:05'te kaldı) ve durdur çalıştı. Galeri izni verilmedi (kişisel fotoğraflar); galeri ızgarası gerçek cihazda denenmedi. Deneme dosyaları telefondan silindi.
- 26 Aralık: Windows'a fotoğraf/video (lib/core/desktop_library.dart: Resimler + Videolar klasörleri yerinden, file_selector ile dosya seçimi, JPEG/PNG ve mp4/mov/mkv/webm/avi/ts; FileReader sıralı okuma). Testler 68. Seda'da Flutter yok, VS 2026'da C++ masaüstü bileşeni yok (vswhere VC.Tools boş), C: 15 GB boş — derleme için kullanıcı onayı bekleniyor.
- 26 Aralık: Windows 1.3.0 Seda'da derlendi (VS 2026 C++ bileşeni + Flutter 3.50.0 + C: sers ser	ools
uget.exe; kod C: sers ser\src\kumanda). Uygulama açılıyor, Dart tarafı hatasız; ama pencere Seda'da bembeyaz: Impeller (varsayılan) ve Skia (debug, FLUTTER_ENGINE_SWITCH enable-impeller=false) ikisi de beyaz (Intel Iris Xe; Yakala WPF'teki aynı Seda çizim sorunu). Fotoğraf/video ekranı Windows'ta görsel olarak denenemedi. Zip: C: sers ser\Kumanda-Windows-1.3.0.zip (13,7 MB). Seda'nın ekranı uyurken GDI ekran görüntüleri eski kalıyor (saat 21:32'de takılı).
- 26 Aralık: Seda'daki beyaz pencere uygulama hatası değil: kullanıcı dizüstünün kendi ekranında Kumanda'yı düzgün gördü; RouteDesk, GDI CopyFromScreen, PrintWindow(2) ve _flutter.screenshot (Impeller GLES) Flutter'ın GPU yüzeyini yakalayamıyor. VM servisiyle debugDumpApp arayüzün kurulduğunu gösterdi. Seda güç ayarı: ekran/uyku zaman aşımı 0, kapak eylemi 'hiçbir şey'.
- 26 Aralık: iOS 1.3 (43) yeni görünüm (kullanıcının gönderdiği koyu tema kumanda örneğinden esinlenme, birebir değil): uygulama koyu, kumanda sayfasında lacivert ışıma (RemoteBackdrop), cam tuşlar (Glass), başlıkta TV adı + durum + Daha fazla + yeşil halkalı güç (PowerKey), kısayollar üçlü kutular (TV'nin kendi simgeleri: TVItem.icon, launch point largeIcon/icon, yalnız TV'nin adresinden), Tuşlar/Dokunmatik seçici + kalem + sessiz, CH solda SES sağda, simgeli tuş satırları. Yıldız düğmesi kaldırıldı (kalem). NavigationTests gerçek TV ister, simülatörde geçmez.
- 26 Aralık: iOS 1.3 (44): kısayol kutuları uygulamanın rengiyle (TVShortcut.knownTint: Netflix, YouTube, Spotify, Prime, Disney, tarayıcı, Exxen, BluTV, tabii, TOD, Gain…; bilinmeyende TV simgesinin ortalama rengi, TileTints). Ayarlar tuşu (kullanıcı: 'açılmıyor'): QMENU yerine system.launcher/launch com.palm.app.settings, olmazsa QMENU; işaretçi gerekmez.

## 2026-12-27 sabah: kapalı TV'ye bağlanma 30+ sn
- iPhone logu: açılışta bağlantı 3 sn'de düştü, ardından alt ağ taraması 36 sn sürdü; "TV kapalı görünüyor" ancak sonra çıktı. Güç tuşundan bağlantıya 18 sn (TV'nin açılışı).
- Düzeltme (iOS + Flutter): 4 sn içinde bulunamayan TV "kapalı görünüyor" olarak gösterilir, güç izlemesi başlar; tarama arka planda sürer, taşınmış TV bulunursa ona bağlanır.
- 1.3 (40) App Store'da yayında (READY_FOR_SALE). iOS 1.3.1 (45) TestFlight'a yüklendi.
- Pro'daki Mac uygulaması eski: 1.0.0 (33), 6 Aralık. Log tutmuyor.

## 2026-12-27 akşam: turkuaz görünüm her yerde, 1.3.1
- iOS 1.3.1 (46): kullanıcının gönderdiği tasarıma göre turkuaz koyu kumanda (TV kartı, kare kısayollar + kesikli "+", yön tuşları paneli içinde Tuşlar/Dokunmatik, tek şeritte medya + sessiz; giriş çipleri kaldı, mikrofon yok). App Store'a gönderildi: sürüm 1a75bd15-66e7-4c6a-ae17-eeb09eb44747, inceleme b7c1b602-fa4d-4e8e-839b-39520c102805 (WAITING_FOR_REVIEW, AFTER_APPROVAL).
- Flutter 1.3.1+43: aynı görünüm (lib/ui/remote_style.dart, remote.dart); az kullanılan tuşlar, kontrol hedefi, web sayfası ve kutu kumandası "…" sayfasında; fotoğraf/video üst çubukta. Görsel kontrol: KUMANDA_SHOT=1 flutter test --update-goldens test/shots/remote_shot_test.dart (png commit edilmez).
- Android APK faturabota gitti; Mac Pro'ya kuruldu (1.3.1); Windows Seda'da derlendi ve açıldı, zip: C:\Users\User\Kumanda-Windows-1.3.1.zip.
