# BuTTY

**0.1.0 · Deneysel sürüm · Apple Silicon · macOS 14 ve üzeri**

BuTTY, ağ cihazlarına SSH veya USB konsol kablosuyla bağlanmak için geliştirilmiş, Türkçe arayüzlü bağımsız bir macOS uygulamasıdır. Bir adres yazıp doğrudan bağlanabilir, sık kullandığın cihazları profillere kaydedebilir ve iki terminali yan yana izleyebilirsin.

Yeni SSH bağlantıları varsayılan olarak **PuTTY Plink 0.85** ile açılır. **SSH ayarları** bölümünde macOS’un OpenSSH istemcisini de seçebilirsin. Terminal görünümünü **SwiftTerm 1.99.6** sağlar. BuTTY, PuTTY projesinin resmî macOS sürümü değildir.

## İlk bağlantı

**SSH** için `⌘N` ile yeni bir bağlantı aç. Sunucu adını, IP adresini veya `kullanıcı@sunucu` yaz. Portu ayrı alana gir ve **Bağlan**’a bas. Plink’te kullanıcı adını boş bırakırsan terminal sorar. İlk bağlantıda sunucu anahtarının parmak izini güvenilir bir kaynaktan doğrula. Plink ve OpenSSH, daha önce onaylanan sunucuları ayrı tutar.

**Seri konsol** için kabloyu tak ve `⌥⌘S` tuşlarına bas. Listede USB seri portunu seç. Cihazın kılavuzuna göre **9600 · 8N1** veya **115200 · 8N1** önayarını kullan. Her ikisi de 8 veri biti, parite yok, 1 dur biti ve akış denetimi kapalı olarak ayarlanır. **Bağlan**’a bas. Ekran boşsa Enter’a basmayı dene. Karakterler bozuksa önce hızı kontrol et.

**Seri**, **Telnet** ve **Raw TCP** oturumlarında önce `Ctrl+]` tuşlarına basıp bırak, ardından aşağıdaki tuşlardan birini kullan.

| Tuş | İşlev |
| --- | --- |
| `q` | Bağlantıyı kapatır. |
| `?` | Kısayolları gösterir. |
| `b` | Seri veya Telnet bağlantısına Break gönderir. Cihazın çalışmasını kesintiye uğratabilir. |
| `Ctrl+]` | Tuş birleşimini doğrudan cihaza iletir. |

Telnet ve Raw TCP trafiği şifrelenmez. Yalnızca güvendiğin ağlarda kullan.

## Günlük kullanım

| İşlem | Kısayol |
| --- | --- |
| Hızlı bağlantı ekranı | `⌘K` |
| Profili kaydet | `⌘S` |
| Yerel zsh terminali | `⌘T` |
| Oturumu çoğalt / kapat | `⇧⌘D` / `⌥⌘W` |
| Terminalde ara | `⌘F` |
| Dosya aktarımı, SSH anahtarları, ping ve DNS | `⇧⌘U` |
| Komut kitaplığı | `⇧⌘J` |
| Yazı tipi, renkler ve klavye ayarları | `⌘,` |

Kayıtlı bir profile tek tıklayarak ayarlarını aç, çift tıklayarak bağlan. İkinci açık sekmeye sağ tıklayıp **Yan yana göster**’i seçerek iki cihazın çıktısını karşılaştırabilirsin.

- **Anahtarlar.** SSH için bir `.ppk` dosyası seçtiğinde BuTTY otomatik olarak Plink kullanır. OpenSSH, SFTP ve SCP için anahtarını **Araçlar → SSH anahtarları → PPK → OpenSSH** yoluyla dönüştür. Paket içindeki PuTTYgen ters yönde dönüşümü de destekler.
- **Tüneller.** SSH profilinde **Tüneller → Tünel ekle** ile yerel, uzak veya dinamik SOCKS yönlendirmesi oluştur. ProxyJump ve canlı tutma aralığı için OpenSSH’yi seç.
- **Dosyalar.** SFTP sekmesinde `ls`, `get`, `put` ve `exit` komutlarını kullan. Dosya veya klasör seçerek aktarım yapmak için **Araçlar → Dosya aktarımı** bölümünü aç. SFTP desteklemeyen cihazlarda **Eski SCP protokolü** seçeneği `scp -O` kullanır.

## Profilleri taşıma ve kayıtlar

**Kayıtlı Oturumlar → … → İçe aktar** ile BuTTY JSON arşivi, PuTTY’nin Windows kayıt defterinden dışa aktarılan `Sessions` dalı (`.reg`) veya OpenSSH `config` dosyası seç. İçe aktarma mevcut profilleri korur. Bağlanmadan önce hedefi ve SSH istemcisini kontrol et. Windows’taki COM portu yerine Mac’teki USB portunu yeniden seç.

Aktarım temel bağlantı ayarlarını kapsar. OpenSSH joker desenleri, `Match`, `Include` ve komut yönergeleri içe aktarılmaz. Özel anahtar dosyaları taşınmaz. İçe aktarılan profillerde günlük kaydı ve SSH agent yönlendirmesi kapalı başlar.

**Günlükler** düğmesi kayıt klasörünü açar. Oturum kaydı isteğe bağlıdır ve terminale gelen çıktıyı saklar. Bu çıktı hassas bilgi içerebilir. Profil arşivleri, notlar ve komut parçaları şifrelenmez. Parola veya özel anahtar ekleme. Komut kitaplığındaki **Kopyala** düğmesi metni panoya alır, cihaza göndermez.

## Kaynaktan derleme

Apple Silicon bir Mac, Swift 6.4 içeren Xcode Command Line Tools ve Python 3 gerekir. Homebrew kurulumu gerekmez. İlk derleme SwiftTerm kaynaklarını ve PuTTY araçlarını indirmek için internet erişimi ister.

Depo kökünde çalıştır.

```sh
bash build.sh
bash test.sh
```

Derleme çıktısı `dist/BuTTY.app` olur. Paketi kendi Uygulamalar klasörüne kopyalayıp açabilirsin. Bu sürüm yerel olarak ad hoc imzalanır ve Apple noter onayı taşımaz. macOS güvenlik ayarlarını değiştirmeden kendi Mac’inde derle.

## Kapsam ve testler

Bu sürüm PuTTY’nin tüm ayarlarını kapsamaz. Testler profil doğrulamasını, içe aktarmayı ve sanal seri uçları kapsar. Yerel ağ testleri aynı Mac üzerinde çalışır. Plink denemesi SSH sürüm satırında sonlanır. Gerçek cihazla seri bağlantı, kimlik doğrulama ve dosya aktarımı ayrıca doğrulanmalıdır.

SwiftTerm ve PuTTY’nin lisans metinlerine uygulamadaki **BuTTY Yardım** penceresinden ulaşabilirsin.
