# Kumanda – webOS TV için: Gizlilik Politikası

Son güncelleme: 18 Kasım 2026

Kumanda (eski adıyla LG Kumanda), ev ağındaki LG webOS televizyonu ve Android TV kutularını iPhone'dan kumanda eden bağımsız bir uygulamadır. LG Electronics veya kutu üreticilerinin resmi ürünü değildir.

## Toplanan veriler

Uygulamanın kendi sunucusu yoktur; geliştirici hiçbir kişisel veri toplamaz, saklamaz ve satmaz. Hesap, analitik veya çökme raporlama hizmeti kullanılmaz.

## Reklamlar (sürüm 1.1 ve sonrası)

Uygulama, ücretsiz kalabilmek için ekranın altında Google AdMob banner reklamı gösterir. Klavye ve tarayıcı ekranlarında reklam yoktur.

- Reklamı göstermek için Google Mobile Ads SDK; IP adresi, cihaz ve işletim sistemi bilgisi, uygulama içindeki reklam etkileşimleri (gösterim, dokunma), reklam performansı ve çökme bilgisi gibi verileri doğrudan Google'a gönderebilir. Bu veriler reklam sunmak, ölçmek ve kötüye kullanımı önlemek için kullanılır.
- Uygulama App Tracking Transparency izni istemez; bu yüzden reklam kimliği (IDFA) paylaşılmaz ve seni başka şirketlerin uygulama veya sitelerinde izlemek için kullanılmaz.
- AB, Birleşik Krallık ve İsviçre gibi onay gerektiren bölgelerde ilk açılışta Google'ın onay formu gösterilir. Seçimini Cihazlar bölümündeki "Reklam gizlilik seçenekleri" ile değiştirebilirsin.
- Google'ın verileri nasıl kullandığı: https://policies.google.com/technologies/partner-sites

## Cihazda kalan bilgiler

Kumandanın çalışması için şu bilgiler yalnızca iPhone'da saklanır:

- Eklediğin televizyonların ve kutuların adı, yerel IP adresi, MAC adresi ve bağlı olduğu TV girişi.
- TV'nin verdiği eşleştirme anahtarı, TV sertifika özeti ve kutu eşleştirmesi için üretilen istemci sertifikası (iOS Anahtar Zinciri'nde).
- Kısayollar ve uygulama ayarları.
- Bağlantı ve TV'yi açma kayıtları (sürüm 1.3 ve sonrası; en fazla yaklaşık 1 MB). Kayıtlar telefondan çıkmaz; yalnızca Cihazlar > Kayıtları paylaş ile kendin gönderirsen paylaşılır. Dosyada TV'nin ve kutunun yerel ağ adresi ile MAC adresi bulunur.

Bu bilgiler uygulama silindiğinde iPhone'dan kaldırılır. Cihazlar bölümünden TV'yi veya kutuyu kaldırarak da silebilirsin.

## Ağ bağlantıları

- Uygulama yalnızca aynı yerel ağdaki televizyon ve kutularla doğrudan konuşur (Yerel Ağ izni bu yüzden istenir). TV'yi uyandırmak için yerel ağa Wake-on-LAN paketi gönderilebilir.
- Uygulama içi tarayıcıda açtığın web sayfaları ve arama kutusuna yazdığın sorgular (Google araması) doğrudan ilgili siteye gider; bu sitelerin kendi gizlilik politikaları geçerlidir. Uygulama bu içerikleri kaydetmez.

## İletişim

Sorular için: ertugrul.erzin@gmail.com

---

# Kumanda – Remote for webOS TV: Privacy Policy (English summary)

Kumanda's developer collects no personal data; there is no server, account, analytics or crash reporting. From version 1.1 the app shows Google AdMob banner ads (not on the keyboard or browser screens). The Google Mobile Ads SDK may send Google data such as IP address, device and OS information, ad interactions, ad performance and crash data to serve and measure ads and prevent fraud. The app does not request App Tracking Transparency, so the advertising identifier (IDFA) is not shared and no cross-app tracking takes place. Where required (EEA, UK, Switzerland) Google's consent form is shown, and the choice can be changed under Devices > Ad privacy options. See https://policies.google.com/technologies/partner-sites. Saved TVs, boxes, pairing keys and settings stay on the iPhone (keys in the iOS Keychain). From version 1.3 a small connection log (up to about 1 MB, including local TV/box addresses and MAC addresses) is kept on the iPhone and leaves it only if the user shares it from Devices > Share logs. The app talks only to TVs and Android TV boxes on the user's local network; web pages and searches opened in the in-app browser go directly to those sites. Contact: ertugrul.erzin@gmail.com
