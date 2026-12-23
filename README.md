# Kadraj

iPhone için kadraj koçu olan kamera uygulaması. Vizörde ana konuyu bulur, onu nereye yerleştirmen gerektiğini sarı çerçeveyle gösterir ve hizalanınca haber verir. **Tara** düğmesi sahneyi Apple'ın cihaz üstü modeline okutur ve neyi, nasıl çekeceğini söyler. Çekilen fotoğrafa isteğe bağlı dış çerçeve ekler.

Her şey cihaz üstünde çalışır: internet, hesap ya da ücret gerekmez; fotoğraf telefondan çıkmaz.

Gereken: iOS 27. Tara için ayrıca Apple Intelligence açık olmalıdır; kapalıysa uygulamanın geri kalanı yine çalışır.

## Kullanım

1. Telefonu konuya doğrult. Beyaz köşeler konunun şu anki yerini, **sarı çerçeve** olması gereken yeri gösterir.
2. Alttaki ipucunu izle: *Sola çevir*, *Yukarı kaldır*, *Yaklaş ya da zoom yap*, *Telefonu düzelt*.
3. Köşeler sarı çerçeveye oturup ufuk düzelince her şey **yeşile** döner ve telefon hafifçe titrer: *Şimdi çek*.
4. Deklanşöre ya da ses tuşlarından birine bas. Fotoğraf Fotoğraflar'a kaydedilir.

Ekrandaki diğer kontroller:

- **Üst sıra**: fotoğraf oranı (3:4, 4:5, 1:1, 9:16). Telefon yan tutulursa oran da yan döner (4:3, 16:9...).
- **Yuvarlak sayılar**: lens / zoom. İki parmakla da zoom yapılır.
- **Yok / Beyaz / Kağıt / Tarih**: fotoğrafa eklenecek dış çerçeve.
  - *Beyaz*: galeri tarzı eşit beyaz kenarlık.
  - *Kağıt*: altı geniş, kırık beyaz baskı kağıdı; altta tarih.
  - *Tarih*: fotoğrafın köşesinde turuncu film tarihi damgası.
- **Ekrana dokun**: o noktaya odaklan ve pozla.
- **Sağ üstteki simge**: koçu aç / kapat. **Sol alttaki küçük resim**: son fotoğraf.

## Tara

Sağ alttaki **Tara** düğmesi o anki kareyi Apple'ın cihaz üstü modeline gösterir. Birkaç saniye sonra bir kart çıkar:

- sahnedeki en fotojenik konu ve kadrajın hangi bölümünde olduğu (kesikli sarı kutu),
- tek cümlelik çekim önerisi,
- gerekiyorsa mesafe (*Konuya yaklaş*), açı (*Kamerayı alçalt*, *Bir adım sola geç*) ve ışık (*Işık arkadan geliyor*) notları.

Karta dokununca kapanır. Model küçüktür: önerisi bir fikir olarak alınmalı, her seferinde isabetli olmayabilir.

## Işık uyarısı

Koç açıkken ışık sürekli ölçülür ve sorun varsa ipucunun üstünde turuncu bir uyarı çıkar: *Işık arkadan geliyor* (konu arka plandan çok daha karanlık), *Ortam çok karanlık*, *Parlak alan patlıyor*. Arkadan ışıkta konuya dokunup pozu ona göre ayarlamak ya da yer değiştirmek işe yarar.

## Koç neye bakar

- İnsan varsa: kişiyi üçte bir çizgisine alır, başın üstünde uygun boşluk bırakır; yakın portrede gözleri üst üçte bire koyar.
- İnsan yoksa: göze en çok çarpan nesneyi en yakın üçler kesişimine alır.
- Konu çok küçükse yaklaştırır, kadraja sığmıyorsa uzaklaştırır.
- Ufuk eğikse düzeltmeni ister. Telefon yere ya da göğe bakarken terazi gizlenir.

## Kurulum

Uygulama App Store'da değildir. GitHub Actions'ın derlediği `.ipa`, AltStore ile yüklenir.

1. Depoda **Actions** sekmesinden en son başarılı **build** çalışmasını aç.
2. **Artifacts** bölümünden `Kadraj-ipa` dosyasını indir, zip'i aç; içinden `Kadraj.ipa` çıkar.
3. iPhone'u kabloyla bilgisayara bağla, AltServer çalışırken `Kadraj.ipa` dosyasını AltStore ile yükle.
4. İlk açılışta kamera ve Fotoğraflar'a ekleme izinlerini ver.

Ücretsiz Apple ID sınırları: uygulama 7 günde bir yenilenmelidir; aynı anda en fazla 3 yan yüklenmiş uygulama olabilir.

## Geliştirme

- `Packages/CoachCore`: kadraj kuralları, geometri, ışık ölçümü kuralları ve çerçeve çizimi. Testler `swift test --package-path Packages/CoachCore` ile çalışır (macOS).
- `Packages/KadrajUI`: kamera ekranının tamamı: SwiftUI arayüzü, kamera oturumu (AVFoundation), konu algılama (Vision) ve sahne okuma (Foundation Models, `SceneAdvisor.swift`). Dışarıya tek şey açar: `CameraScreen`. Kütüphane olduğu için başka bir uygulamanın içine de konabilir; telefonda Tarayici uygulamasının bir bölümü olarak çalışır (`CameraScreen(onClose:)`).
- `App`: bağımsız Kadraj uygulamasının girişi, simgesi ve `Info.plist`'i. CI'da test ve ekran görüntüsü için derlenir.
- `project.yml`: XcodeGen proje tanımı. Proje dosyası depoda tutulmaz; `xcodegen` üretir.
- CI, Xcode 27 imajında (`runs-on: xcode-27`) her push'ta testleri çalıştırır, örnek çerçeve görüntülerini (`Kadraj-renders`) ve simülatör ekran görüntülerini (`Kadraj-screens`) artifact olarak yükler.
