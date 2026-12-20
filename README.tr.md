<p align="center">
  <img src="images/icon.png" width="96" alt="">
</p>
<h1 align="center">Sound Mixer</h1>
<p align="center">Uygulama seslerini, giriş ve çıkış aygıtlarını ve AirPods özelliklerini Mac’in menü çubuğundan yönetin.</p>
<p align="center"><strong>macOS 26+</strong> · Apple Silicon ve Intel · <a href="README.md">English</a> · <a href="PRIVACY.md#türkçe">Gizlilik</a> · <a href="LICENSE">GPL-3.0-only</a></p>

<p align="center">
  <img src="images/mixer-tr.png" width="46%" alt="Music, QuickTime Player ve Safari için ayrı ses sürgüleri ve çıkış seçimi">
  &nbsp;
  <img src="images/headphones-tr.png" width="46%" alt="Şeffaf Mod, Sabit Uzamsal Ses ve açık Sohbet Farkındalığı seçenekleri">
</p>
<p align="center"><em>Aynı panelin iki bölümü, örnek aygıtlar ve ses düzeyleriyle gösterilmiştir.</em></p>

Bir video izlerken müziği kısabilir veya tarayıcının sesini tamamen kapatabilirsiniz. Sound Mixer her uygulamanın ses düzeyini Mac’inizde hatırlar. Aynı panelden mikrofonu ve ses çıkışını da seçebilirsiniz.

## Kurulum

[Mac için Sound Mixer 1.0.1’i indir](https://github.com/dogaerdemir/SoundMixer/releases/download/v1.0.1/SoundMixer-1.0.1.dmg) · [Tüm sürümler](https://github.com/dogaerdemir/SoundMixer/releases) · [SHA-256](https://github.com/dogaerdemir/SoundMixer/releases/download/v1.0.1/SoundMixer-1.0.1.dmg.sha256)

Disk görüntüsünü açın, **Sound Mixer**’ı **Uygulamalar** klasörüne sürükleyin ve oradan çalıştırın. Aynı dosya macOS 26 veya üzerini kullanan Apple Silicon ve Intel Mac’lerde çalışır. Uygulama ve disk görüntüsü Developer ID ile imzalanmış ve Apple’ın noter denetiminden geçmiştir. Xcode yalnızca kaynak koddan derlemek için gerekir.

## Güncellemeler

**1.0.0 kullanıyorsanız** Sound Mixer’dan çıkın ve Uygulamalar’daki kopyayı yeni disk görüntüsündeki uygulamayla değiştirin. 1.0.0 sürümünde güncelleyici bulunmadığı için bu ilk geçişi elle yapmanız gerekir.

1.0.1’den itibaren dağıtılan uygulama açıkken GitHub Releases üzerinden günde bir kez güncellemeleri denetler. Sparkle imzaları doğrular ve güncellemeleri otomatik yükleyebilir. macOS onay vermenizi veya uygulamayı yeniden başlatmanızı isteyebilir. Elle denetlemek için menü çubuğundaki simgeye sağ tıklayıp **Güncellemeleri Denetle…** seçeneğini kullanın. Her güncellemeyi önce incelemek için **Güncellemeleri Otomatik Yükle** seçeneğini, yalnızca elle denetlemek için **Güncellemeleri Otomatik Denetle** seçeneğini kapatın.

## Kaynak koddan derleme

macOS 26 veya daha yeni bir sürüm ve Xcode 27.3 veya üzeri gerekir. Xcode ayarlarında komut satırı araçları için tam Xcode kurulumunu seçin. Varsayılan derleme yerel imza kullanır. Geliştirici hesabı gerektirmez ve ek paket indirmez.

1. Kaynak arşivini indirip açın veya depoyu klonlayın.
2. `SoundMixer.xcodeproj` dosyasını açın. Xcode’da **SoundMixer** şemasını ve **My Mac** hedefini seçip uygulamayı çalıştırın. Terminal kullanıyorsanız depo kökünde aşağıdaki komutu çalıştırabilirsiniz.

```sh
./script/build_and_run.sh
```

Uygulamayı açmadan yerel bir Release derlemesi almak için aşağıdaki komutu kullanın.

```sh
CONFIGURATION=Release ./script/build_and_run.sh --build-only
```

Derleme `build/DerivedData/Build/Products/Release/Sound Mixer.app` konumuna çıkar. Çalıştırmadan önce açık olan diğer kopyaları kapatın. **Sistem açılışında başlat** seçeneğini kullanacaksanız uygulamayı önce Uygulamalar’a taşıyın. Yerel imzalı bir kopyayı yeniden derlediğinizde macOS tekrar izin isteyebilir.

## Kullanım

- Menü çubuğundaki hoparlör veya kulaklık simgesini açın. En üstteki sürgü seçili çıkışın ses düzeyini ayarlar. Ses çalan uygulamalar panelde görünür ve oynatma durunca kısa bir süre daha listede kalır.
- Uygulamanın sesini kapatmak için sürgüyü en sola taşıyın. En sağa taşıdığınızda uygulama kendi ses düzeyine döner ve Sound Mixer bu uygulamanın sesini işlemeyi bırakır.
- **Çıkış** veya **Giriş** bölümünde bir aygıt seçerek macOS’un saptanmış aygıtını değiştirin. Kendi çıkış ayarı olan oynatıcılar seçtikleri aygıtı kullanmaya devam edebilir.
- Simgeye sağ tıklayarak açılışta başlatmayı yönetebilir, uygulama bilgilerine ulaşabilir veya Sound Mixer’dan çıkabilirsiniz. Uygulama Dock’ta görünmez.

## İzinler ve gizlilik

macOS, uygulamaların sesini ayrı ayrı ayarlamak için sistem sesi kaydı izni ister. Sound Mixer, [Core Audio](https://developer.apple.com/documentation/coreaudio/capturing-system-audio-with-core-audio-taps) ile sesi bellekte işler. Ses kaydı saklamaz veya göndermez. Kulaklık bilgileri için Bluetooth izni, bazı aygıtlarda ise ses girişi izni gerekebilir.

Bir uygulamanın sesi değişmiyorsa **Sistem Ayarları → Gizlilik ve Güvenlik → Ekran ve Sistem Sesi Kaydı** bölümünde çalıştırdığınız kopyanın sistem sesine erişimini kontrol edin. İzin verdikten sonra uygulamayı kapatıp yeniden açın. Ses mikseri ekran görüntüsü veya Erişilebilirlik izni gerektirmez. Ayrıntılar [gizlilik açıklamasında](PRIVACY.md#türkçe) yer alır.

## Uyumluluk

| Özellik | Kullanılabildiği durumlar |
| --- | --- |
| Uygulama sesi | Stereo ses akışı desteklenen uygulamalar. Aynı ses sürecini kullanan uygulamalar tek sürgüde birleşebilir. |
| Genel ses | Ses düzeyini macOS üzerinden değiştirmeye izin veren çıkışlar. Bazı ekran ve dijital çıkışlarda ses düzeyi sabittir. |
| Pil | Pil bilgisi sağlayan Bluetooth kulaklıklar. Sağ, sol ve kutu bilgileri ayrı gösterilebilir. |
| Dinleme Modu | Uyumlu aygıtlarda Kapalı, Şeffaf Mod, Uyarlanabilir ve Gürültü Engelleme. Aygıt yazılımı ve ayarları bazı seçimleri sınırlayabilir. |
| Uzamsal Ses | Desteklenen bir kulaklık ve içerik gerekir. Kapalı, Sabit ve Kafa İzleme seçenekleri uygulamaya ve oynatılan içeriğe bağlıdır. |
| Sohbet Farkındalığı | Durumunu bildiren ve değişiklikleri kabul eden uyumlu Bluetooth çıkışları. Seçili satır aygıttan okunan değeri gösterir. |

Kulaklık özellikleri deneyseldir. Belgelenmemiş macOS arayüzleri sürümler arasında değişebilir. Uygulamalarla ses süreçlerini eşleştirme ve izin durumunu sorgulama da bazı özel sistem işlevlerinden yararlanır. Dağıtımdan önce [teknik notları](BUILDING.md#compatibility-boundaries) inceleyin.

Sound Mixer, SwiftUI, AppKit ve Core Audio kullanır. Ses işleme için geçici ses aygıtları oluşturur. Ek sürücü kurmaz. Türkçe ve İngilizce arayüz sistem dilini izler. Aygıt ve uygulama adlarını macOS sağlar.

## Dağıtım ve lisans

[Derleme kılavuzu](BUILDING.md) disk görüntüsü oluşturmayı, Developer ID ile imzalamayı ve imzalı Sparkle güncellemelerini açıklar. Varsayılan derleme güncelleme sorgusu yapmaz.

Telif hakkı © 2026 Doğa Erdemir. Sound Mixer, yalnızca [GNU Genel Kamu Lisansı sürüm 3](LICENSE) (`GPL-3.0-only`) koşullarıyla, garanti verilmeksizin dağıtılır. Apple, Mac, macOS ve AirPods, Apple Inc. şirketinin ticari markalarıdır. Sound Mixer bağımsız bir projedir.
