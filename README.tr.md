# BuTTY

**0.5.0 · Deneysel sürüm · Apple Silicon · macOS 14 ve üzeri**

BuTTY, Windows’ta PuTTY kullanan ağ yöneticileri için bağımsız bir macOS terminal uygulamasıdır. Klasik **Session** ekranından SSH veya seri konsol bağlantısı açabilirsin. Ayarların büyük bölümü İngilizce, ek araçlar ve bazı uyarılar Türkçedir.

Yeni kurulumlarda terminal yazısı **14 punto** ile başlar. Daha önce seçtiğin boyut korunur. Değiştirmek için **Window → Appearance → Font settings** bölümünü aç.

## Kurulum ve otomatik güncellemeler

[BuTTY 0.5.0’i indir](https://github.com/Bunlu94/BuTTY/releases/download/v0.5.0/BuTTY-0.5.0-macOS-arm64.dmg). DMG’yi aç, BuTTY’yi Uygulamalar klasörüne sürükle ve disk görüntüsünü çıkar. 0.3.1 kullanıyorsan eski uygulamadan çıkıp aynı konumdaki kopyanın üzerine bir kez elle kur. Bu deneysel sürüm Apple noter onayı taşımadığı için macOS ilk açılışı engelleyebilir. [Apple’ın açıklamasına bak](https://support.apple.com/tr-tr/102445).

0.4.0’dan itibaren BuTTY açıkken her gün GitHub’daki imzalı sürüm listesini denetler. **BuTTY → Check for Updates…** ile hemen kontrol edebilir, **Automatically Check for Updates** ile günlük denetimi açıp kapatabilirsin. Projenin dağıtıma açılan deneme sürümleri de bu listede yer alır.

Sürüm notlarını inceleyip kuruluma onay verdiğinde BuTTY güncelleme paketinin imzasını doğrular. Oturumlar ve dosya aktarımları bitene kadar yeniden başlamayı erteler. Kayıtlı profillerin ve yazı boyutu gibi tercihlerin korunur. Denetim sırasında GitHub’a bağlantı profillerin veya terminal içeriğin gönderilmez.

## 0.5.0 ile gelenler

- **Profil ayarları.** Her profil için yazı tipi, renkler, klavye davranışı ve geçmiş uzunluğunu ayrı kaydedebilirsin. Mevcut profiller sen değiştirene kadar uygulama ayarlarını kullanır. Genel ayarları **⌘,** ile açabilirsin.
- **Canlı düzenleme.** İlgili sekmede **⌘K** ile ayarları açıp **Apply** düğmesine bas. Değişikliği profilde de tutmak için **Also save** seçeneğini işaretle. **Use App Defaults** ile genel ayarlara dönebilirsin. Bölgesel gösterge karakterlerinin genişliği yeni terminalde değişir.
- **Restart Session** sonlanan bağlantıyı aynı sekmede yeniden açar. Terminal geçmişi ve yan yana görünüm korunur. Normal çıkışlarda da sekmenin kalması için **Close window on exit** altında **Never** seç.
- **Session → Event Log** her sekmede son 256 olayı bellekte tutar. Çıkış kodunu ve istemci mesajlarından tespit edilebilen olası kopma nedenini gösterir. Terminal içeriğini kaydetmek için ayrı bir kayıt seçeneği bulunur.
- **Connection** bölümünde Plink, PSFTP ve OpenSSH için keepalive aralığını saniye cinsinden belirleyebilirsin. 0 değeri özelliği kapatır. Plink ve PSFTP her oturum için ayrı bir geçici ayar dosyası kullanır. Mevcut PuTTY sunucu anahtarları korunur.

## 0.4.1 sürümündeki düzeltmeler

- **Kullanıcı adı** boşsa SSH, SFTP, SCP ve Rlogin hedef kullanıcı adını terminalde `login as:` ile sorar. Adı yazıp Enter’a basabilir veya bağlantı başlamadan Ctrl+C ile vazgeçebilirsin. Adı önceden girdiğinde bağlantı doğrudan açılır. Eski SCP desteği korunur.
- **SFTP** seçiliyken Proxy ekranındaki **Use OpenSSH** düğmesi yalnızca SFTP istemcisini değiştirir. ProxyJump kullanmak için varsa PPK anahtarını önce OpenSSH biçimine dönüştür.
- **Copy All to Clipboard** ve **Export Terminal Output** ekrana sığmadığı için bölünen satırları birleştirir. Cihazdan gelen satır sonlarını korur. **Reset Terminal** normal ekran geçmişini koruyarak terminal modlarını sıfırlar. Geçmişi silmek için **Clear Scrollback** kullan.
- **Only on clean exit** seçiliyken beklenmedik seri bağlantı kopmalarında ve Raw veya Telnet bağlantısı TCP reset ile kesildiğinde sekme açık kalır. Son çıktıyı ve hata mesajını görebilirsin.

## Hızlı başlangıç

- **SSH** için `Host Name (or IP address)` alanına adresi veya `kullanıcı@sunucu` yaz. Portu kontrol edip **Open**’a bas. Yalnızca adres yazdıysan ve **Connection → Data → Auto-login username** boşsa, Plink ve OpenSSH bağlantıdan önce terminalde `login as:` sorar. Burada yazdığın adı profile kaydetmez. Boş bırakırsan Mac kullanıcı adını otomatik göndermez. İlk bağlantıda sunucu parmak izini güvenilir bir kaynaktan doğrula. Plink ve OpenSSH ayrı sunucu kayıtları kullanır.
- **Seri konsol** için kabloyu tak. **Serial**’ı seç, `Serial line` alanında USB portunu kontrol et, `Speed` alanına cihazın hızını yaz. Tek uygun port varsa otomatik seçilir. Boş ekranla karşılaşırsan Enter’a bas.
- **Akış denetimi** PuTTY varsayılanı olan XON/XOFF ile başlar. Akış denetimi istemeyen bir ağ cihazında sol ağaçtan **Connection → Serial** sayfasına gir. **9600 · 8N1** veya **115200 · 8N1** düğmesi 8 veri biti, paritesiz, 1 dur biti ve **Flow control → None** ayarlar.
- **Other** listesinden Telnet, Rlogin, Raw, SFTP veya yerel terminal seçebilirsin. Telnet, Rlogin ve Raw şifreleme sağlamaz. Raw için portu elle gir.
- **Saved Sessions** alanına ad yazıp **Save**’e bas. Listeden oturumu seçip **Load** ile düzenle. Çift tıklayarak doğrudan bağlan. **Default Settings** kaydına kaydettiğin bağlantı ayarları yeni oturumlara uygulanır. Hedef adresi ve USB portu bu kayıttan çıkarılır.
- **Paralel oturumlar** için ilk bağlantıdan itibaren **+ New Session** veya ⌘N ile yeni hedef aç. Aynı hedefe tekrar bağlanmak için **Duplicate Session** veya ⇧⌘D kullan. Her bağlantı ayrı sekmede çalışır. Aynı başlığın sonraki kopyalarında (2), (3) gibi numaralar görünür. Yeni bağlantı ekranındaki **Cancel** önceki sekmeye döner.
- **Kapatma** için sekmenin × düğmesini veya ⇧⌘W tuşlarını kullan. Sol üstteki kırmızı düğme ve ⌘Q tüm uygulamadan çıkar. Çalışan oturumlar varsa önce onay istenir.
- **Close window on exit** terminal oturumunu yönetir. `Only on clean exit` seçiliyken hatalı çıkıştan sonra mesajlar ekranda kalır. Son oturum kapanınca yapılandırma ekranına dönülür.

## Kısayollar ve ek özellikler

| İşlem | Kısayol |
| --- | --- |
| Yeni bağlantı | ⌘N |
| Açık sekmenin terminal ayarları | ⌘K |
| Seri bağlantı | ⌥⌘S |
| Profili kaydet | ⌘S |
| Yerel terminal | ⌘T |
| Oturumu çoğalt veya kapat | ⇧⌘D veya ⇧⌘W |
| Terminalde ara | ⌘F |
| Dosya aktarımı, anahtarlar, ping ve DNS | ⇧⌘U |
| Komut kitaplığı | ⇧⌘J |
| Oturum kenar çubuğunu açıp kapat | ⌘0 |

Terminalde metin seçmek kopyalar, sağ tıklamak yapıştırır. **Window → Selection** sayfasından değiştirebilirsin. Türkçe klavyede Option ile özel karakter yazamıyorsan **Terminal → Keyboard** altında Option tuşunun Meta işlevini kapat. Görüntü ve klavye ayarları bu Mac’te tüm oturumlar için saklanır.

**Session** menüsünde kopyalama, arama, kayıt, ekranı sıfırlama ve çıktı aktarımı bulunur. İki terminali yan yana görmek için ikinci sekmeye sağ tıklayıp **Show Side by Side**’ı seç. Seri, Telnet ve Raw bağlantılarında önce `Ctrl+]` tuşlarına basıp bırak. Ardından `q` bağlantıyı kapatır ve `?` yardım gösterir. Seri veya Telnet’te `b` Break sinyali gönderir ve cihazdaki işlemi kesebilir.

## PuTTY ile uyumluluk

| İçerik | Uygulama |
| --- | --- |
| SSH ve Rlogin | PuTTY Plink 0.85. SSH için OpenSSH de seçilebilir. |
| SSH anahtarları | **Connection → SSH → Auth → Credentials**. PPK dosyaları PuTTY araçlarını seçer. PuTTYgen iki yönde OpenSSH ve PPK dönüşümü yapar. |
| Dosya aktarımı | **Other → SFTP** altında PSFTP veya OpenSSH. Dosya seçimiyle aktarım için **More → Tools** altında PSCP ya da scp. Eski SCP seçeneği PSCP’de `-scp`, OpenSSH’de `-O` kullanır. |
| Tüneller | **Connection → SSH → Tunnels** altında yerel, uzak ve dinamik yönlendirme. Dinleme adresi 127.0.0.1. ProxyJump için OpenSSH seç. |
| Terminal | SwiftTerm 1.99.6, PuTTY renkleri, Courier New 14 punto ve 2.000 satır geçmiş. |
| Seri, Telnet, Raw | BuTTY’nin macOS için geliştirilmiş yardımcı programı. |
| Profil aktarımı | **File → Import Sessions** veya **More** üzerinden BuTTY JSON, Windows PuTTY Sessions dalı (.reg) ve OpenSSH config. |

İçe aktarım temel bağlantı alanlarını kapsar. Windows COM portu yerine Mac’teki USB portunu seç. OpenSSH joker desenleri, Match, Include ve komut yönergeleri aktarılmaz. Özel anahtar dosyaları taşınmaz. Oturum kaydı ve SSH agent yönlendirmesi içe aktarılan profillerde kapalı başlar. Profiller, komutlar ve günlükler şifrelenmez. Parola veya özel anahtar ekleme.

## Kaynaktan derleme

Apple Silicon bir Mac, Swift 6.4 içeren Xcode Command Line Tools ve Python 3 gerekir. Homebrew kurulumu gerekmez. İlk derleme SwiftTerm kaynaklarını ve PuTTY araçlarını indirmek için internet erişimi ister.

Depo kökünde çalıştır.

```sh
bash build.sh
bash test.sh
```

Derleme çıktısı `dist/BuTTY-macOS-arm64.zip` dosyasıdır. İlk kurulumda arşivi kullanacağın klasöre çıkar. Derleme ve testler geçici uygulama kopyalarını işlem bittiğinde kaldırır. Bu sürüm yerel olarak ad hoc imzalanır ve Apple noter onayı taşımaz. macOS güvenlik ayarlarını değiştirmeden kendi Mac’inde derle.

## Kaynak koddan mevcut kurulumu güncelleme

Bu Mac’te BuTTY, proje dizininin yanındaki **Uygulamalar** klasöründedir. Oturumlarını bitirip BuTTY’den çıktıktan sonra proje dizininde şu komutu çalıştır.

```sh
bash build.sh --update
```

Komut yeni sürümü derler, iki uygulamanın kimlik ve imzalarını denetler, ardından **../Uygulamalar/BuTTY.app** paketini aynı konumda tek işlemde değiştirir. Uygulama açıksa veya hedef bulunamazsa durur. İkinci bir uygulama oluşturmaz. Profil ve ayar dosyalarına dokunmaz.

Güncelleme testleri geçici bir klasörde önce sürüm yükseltmeyi, sonra aynı sürümü yeniden kurmayı dener. Yalnız bu kontroller için normal derlemeden sonra `bash test.sh --update-only` çalıştır.

## Kaynak ve test kapsamı

BuTTY, PuTTY 0.85’in özgün uygulama simgesini kullanır. `Resources/putty.ico` Windows paketindeki `windows/putty.ico` dosyasıdır. `Resources/putty.svg` aynı sürümdeki `icons/mksvg.py putty_icon -o putty.svg` komutunun çıktısıdır. Küçük simgeler ICO’dan, büyük boyutlar vektör çiziminden alınır. Simgenin telif ve izin bilgileri [PuTTY lisansında](Licenses/PuTTY.txt) yer alır.

[PuTTY 0.85 kaynak arşivinden](https://the.earth.li/~sgtatham/putty/0.85/putty-0.85.tar.gz) üretilen `PuTTYLayout.swift`, İngilizce panel başlıklarını ve Windows pencere oranlarını içerir. Aşağıdaki komut arşivin SHA-256 değerini, yapılandırma tablosunu, lisansını ve kullanılan komut seçeneklerini doğrular.

```sh
python3 Tools/putty_layout.py --fetch --check
```

Uyarlama `config.c`, `windows/dialog.c`, `windows/putty-common.rc2`, `conf.h`, `settings.c` ve ilgili komut satırı tanımlarını temel alır. Dört PuTTY aracı doğrulanmış Homebrew paketinden alınır. [PuTTY lisansı](Licenses/PuTTY.txt) ve SwiftTerm lisansı uygulama içindeki **Help** ekranında da bulunur.

BuTTY bağımsız bir uyarlamadır. PuTTY’nin tüm gelişmiş SSH ayarlarını, X11, SUPDUP ve Pageant arayüzlerini içermez. Testler SSH kullanıcı adı istemini ve girilen adın doğru programa aktarılmasını, profil doğrulamasını, komut seçenekleri, sanal seri port, yerel Telnet ve Raw TCP ile Plink, PSCP ve PSFTP üzerinden SSH sürüm satırı alışverişini kapsar. PuTTYgen geçici bir test anahtarını PPK ve OpenSSH biçimleri arasında dönüştürür ve parmak izinin aynı kaldığını kontrol eder. Gerçek cihazla giriş, fiziksel seri kablo ve dosya aktarımı ayrıca doğrulanmalıdır.
