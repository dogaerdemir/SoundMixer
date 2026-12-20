# Sound Mixer privacy

[English](#english) · [Türkçe](#türkçe)

## English

Sound Mixer works locally. It has no user accounts, advertising, analytics SDK or built-in crash reporting service.

| Data | How Sound Mixer uses it |
| --- | --- |
| System audio | A Core Audio process tap supplies samples for the apps whose levels you lower. The mixer scales the samples in memory and sends them to the output. It does not write recordings to disk or send audio to a server. |
| Apps and processes | The mixer reads local process identifiers, bundle identifiers, executable paths and icons to group audio activity by app. Adjusted levels persist in macOS preferences. The key may contain a local path when no bundle identifier is available. |
| Audio devices | The app reads local device names, identifiers, transport types and volume settings to list devices and select the output or microphone. It can change system-wide defaults when you select a device. |
| Bluetooth | With a compatible Bluetooth output selected, the app uses local device identifiers to match battery and listening information to that output. Changes to headphone settings can persist on the headphones. |

**Permissions.** System audio access enables per-app volume control. Some audio paths may also require audio input access. The mixer selects its playback tap for processing. It does not intentionally record microphone audio or capture screen images. To change a permission, use System Settings → Privacy & Security. You can still use available device controls without per-app mixing.

**Local preferences.** Return a slider to its maximum to clear that app’s saved attenuation. To remove all saved settings for the standard bundle, quit Sound Mixer and run `defaults delete com.dogaerdemir.SoundMixer`. This resets the app’s local settings. Manage login items separately under System Settings → General → Login Items & Extensions.

**Network access.** The distributed app includes Sparkle starting with version 1.0.1. It checks GitHub Releases daily while running and downloads and installs updates automatically by default. You can disable automatic installation or all automatic checks in the menu. Manual checks also contact GitHub. The default local source build omits Sparkle. That request exposes normal network information such as the IP address and HTTP client information to GitHub and its delivery providers. Sparkle system profiling is disabled by default. Audio, device identifiers, app lists and mixer levels are never part of the update request. See [GitHub’s privacy statement](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement).

When reporting a problem, remove personal device names, local paths, Bluetooth addresses and serial numbers from screenshots and logs.

## Türkçe

Sound Mixer yerel olarak çalışır. Kullanıcı hesabı, reklam, analiz SDK’sı veya uygulamaya ait bir çökme raporlama servisi yoktur.

| Veri | Kullanım biçimi |
| --- | --- |
| Sistem sesi | Sesini kıstığınız uygulamalardan Core Audio ile alınan ses örnekleri bellekte işlenir ve çıkışa iletilir. Ses kaydı diske yazılmaz ve sunucuya gönderilmez. |
| Uygulamalar ve süreçler | Uygulama eşleştirmesi için süreç ve paket kimlikleri, çalıştırılabilir dosya yolları ve simgeler okunur. Değiştirdiğiniz ses düzeyleri macOS tercihlerinde saklanır. Paket kimliği bulunamadığında anahtar yerel dosya yolu içerebilir. |
| Ses aygıtları | Aygıtları listelemek ve seçim yapmak için adlar, kimlikler, bağlantı türleri ve ses düzeyleri okunur. Seçiminiz macOS’un saptanmış mikrofonunu veya ses çıkışını değiştirebilir. |
| Bluetooth | Uyumlu bir Bluetooth çıkışı seçildiğinde kulaklık bilgileri yerel aygıt kimlikleriyle eşleştirilir. Yaptığınız ayarlar kulaklıkta kalabilir. |

**İzinler.** Uygulama başına ses ayarı için sistem sesi erişimi gerekir. Bazı ses yollarında macOS ses girişi izni de isteyebilir. Sound Mixer, işlemek için uygulamanın oynattığı ses akışını seçer. Mikrofonu kaydetmez ve ekran görüntüsü almaz. İzinleri Sistem Ayarları → Gizlilik ve Güvenlik bölümünde değiştirebilirsiniz. Uygulama sesini ayrı ayrı ayarlamasanız da kullanılabilir aygıt denetimlerine erişebilirsiniz.

**Yerel tercihler.** Bir uygulamanın kaydedilmiş ses ayarını silmek için sürgüsünü en sağa taşıyın. Standart sürümün tüm yerel tercihlerini silmek isterseniz Sound Mixer’dan çıkıp Terminal’de `defaults delete com.dogaerdemir.SoundMixer` komutunu çalıştırın. Oturum açma öğelerini Sistem Ayarları → Genel → Oturum Açma Öğeleri ve Genişletmeler bölümünden ayrıca yönetebilirsiniz.

**Ağ erişimi.** 1.0.1’den itibaren dağıtılan uygulama Sparkle içerir. Uygulama açıkken GitHub Releases üzerinden günlük denetim yapar. Otomatik indirme ve yükleme başlangıçta açıktır. Menüden otomatik yüklemeyi veya tüm otomatik denetimleri kapatabilirsiniz. Elle denetim de GitHub’a istek gönderir. Kaynak kodun varsayılan yerel derlemesi Sparkle içermez. Bu istek sırasında GitHub ve içerik dağıtım hizmetleri IP adresi ve HTTP istemci bilgileri gibi standart ağ bilgilerini görür. Sparkle sistem profili paylaşımı saptanmış olarak kapalıdır. İstek ses, aygıt kimliği, uygulama listesi veya ses düzeyi içermez. [GitHub gizlilik bildirimini](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement) inceleyebilirsiniz.

Sorun bildirirken görüntülerden ve günlüklerden kişisel aygıt adlarını, yerel dosya yollarını, Bluetooth adreslerini ve seri numaralarını kaldırın.
