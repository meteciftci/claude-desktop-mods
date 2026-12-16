# ai-limits

Claude Code'da mesaj kutusunun üstünde, Claude, Codex ve Gemini'nin 5 saatlik ve haftalık kullanım limitlerinden **kullanılanı** gösteren bir şerit. Değerler doğrudan her aracın kendi CLI'ından okunur.

[English](README.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/band-dark.svg">
  <img alt="ai-limits şeridi: Claude, Codex ve Gemini satırlarında 5 saatlik ve haftalık çubuklar, kullanılan yüzde ve yenilenmeye kalan süre; altında çalışan ajanlar" src="docs/band-light.svg">
</picture>

*Örnek değerlerle.*

## Ne gösterir

- Verisi olan **her araç için bir satır**: 5 saatlik dönem ve hafta için birer çubuk. Masaüstü uygulamasında her çubuk, kullanılan her yüzde için bir tane olmak üzere 100 küçük karedir; limit harcandıkça kareler soldan dolar. Terminalde blok karakterler görünür. Kareler ve yüzde, %0 kullanımda yeşilden %100'de kırmızıya döner. Yanında dönemin yenilenmesine kalan süre yazar (`2h 18m`, `3d 23h`; Türkçede `2sa 18dk`). Yenilenme zamanı geçmiş bir dönem %0 görünür.
- Açık projede [sidekicks](../sidekicks/) eklentisiyle başlatılmış işler çalışıyorsa **`Ajanlar` satırı**: ad, ajan ve ne kadar süredir çalıştığı. En fazla üçü yazılır, kalanı `+N` olarak gösterilir.

Limitler 5 dakikada bir okunur; Claude limiti ayrıca Claude Code her kullanım bildirdiğinde güncellenir. Çalışan işler 10 saniyede bir kontrol edilir.

## Bildirimler

Bir dönemin %90'ından fazlası kullanıldığında, o dönem için bir kez, yenilenmeye kalan süreyle birlikte bildirim gelir. Dönem yenilenene kadar tekrarlanmaz.

Uyarı Claude Code'un bildirim kanalından (masaüstü uygulamasının ya da terminalinizin) gider; kanal yoksa kısa bir uyarı (toast) olarak görünür.

Biten ajan işinin bildirimi [sidekicks](../sidekicks/) eklentisinin kendisinden gelir.

## Değerler nereden gelir

Başka bir şey kurmanız gerekmez; her araca doğrudan sorulur.

| Satır | Kaynak | Gereken |
| - | - | - |
| Claude | Claude Code'un kendi kullanım bilgisi | hiçbir şey |
| Codex | `codex app-server`, `account/rateLimits/read` yöntemi | oturum açılmış Codex CLI |
| Gemini | `agy -p /usage --output-format json` (Gemini model grubu) | oturum açılmış Antigravity CLI |

- `agy` çağrısı `/usage` komutunu konuşma başlatmadan yanıtlar, kota harcamaz. Linux'ta `agy`, token dosyasındaki oturumu yalnız SSH oturumunda okur; SSH değişkenleri yoksa ve dosya varsa çağrı `SSH_CONNECTION` değişkenini ayarlar.
- Masaüstü uygulaması giriş kabuğunuzun `PATH`'i olmadan başlar; eklenti bu yüzden `PATH`'i giriş kabuğunuza (`$SHELL -lc`) sorar, ayrıca `/opt/homebrew/bin`, `/usr/local/bin` ve `~/.local/bin` klasörlerine bakar. Homebrew, npm ya da bir Node sürüm yöneticisiyle kurulmuş CLI'lar bulunur.
- Kurulu olmayan, oturumu açık olmayan ya da yavaş bir araç ötekileri bekletmez; yanıt verene kadar satırı görünmez. Bir dönemi eksik gelen okuma, o dönemin son değerini korur.

## Kontroller

- Şeridin sağ üst köşesindeki **↻**, bir sonraki 5 dakikalık okumayı beklemeden bütün araçları ve çalışan işleri hemen yeniden okur. Okuma sürerken `…` görünür (Codex okuması yaklaşık 6 saniye sürer).
- Yanındaki **×** şeridi gizler; geriye şeridi yeniden gösteren soluk bir satır, **▸ AI limitleri**, kalır. Slash komutu değil düğme olduğu için ajan çalışırken de ajanı kesmeden çalışır. Tercih oturumlar arasında hatırlanır.

## Dil

Eklenti İngilizce kurulur. Türkçe için:

```bash
echo '{"language":"tr"}' | claude plugin configure ai-limits@desktop-mods --values-stdin
```

İngilizceye dönmek için aynı komutu `"en"` ile çalıştırın. Terminaldeki `claude` içinde `/config` menüsünden de seçilebilir. Ardından yeni bir oturum açın ya da `/reload-plugins` yazın.

## Gerekenler

- Masaüstü uygulamasında ya da terminalde Claude Code.
- macOS ya da Linux: Codex, Gemini ve Ajanlar satırları küçük `/bin/sh` betikleri çalıştırır. Windows'ta yalnızca Claude satırı görünür.

## Kurulum

Homebrew kurulu bir macOS'ta kurulumun tamamı:

```bash
brew install --cask codex antigravity-cli      # kullanmadığınızı atlayın
codex login                                    # tarayıcıda Codex'e giriş
agy                                            # tarayıcıda Antigravity'ye giriş, ardından Ctrl+C
claude plugin marketplace add meteciftci/claude-desktop-mods
claude plugin install ai-limits@desktop-mods
```

Ardından yeni bir Claude Code oturumu açın ya da `/reload-plugins` çalıştırın. İlk okuma birkaç saniye sürer.

Her CLI'ın eklentinin sorduğu şekilde yanıt verdiğini kontrol edin:

```bash
codex login status                         # "Logged in ..."
agy -p /usage --output-format json         # içinde "groups" olan JSON
```

Adım adım kurulum, Linux notları ve sorun giderme [depo README'sinde](../README.tr.md#sıfırdan-kurulum).

## Gizlilik

- Eklenti yalnızca kullanım yüzdelerini ve yenilenme zamanlarını okur. Codex yanıtı hesap bilgisi de taşır; bunlar okunurken atılır.
- Her aracın son okuması ve hangi azalan limit bildirimlerinin gönderildiği, bilgisayarınızda Claude Code'un eklenti deposunda tutulur.
- Eklenti üzerinden bilgisayarınızdan veri çıkmaz; CLI'lar her zamanki gibi kendi servisleriyle konuşur.

## Geliştirme

```bash
claude plugin validate ai-limits
claude plugin test ai-limits
```

Kod tek bir hooks modülüdür: `hooks/register.tsx`. Testleri `hooks/register.test.tsx`, durum tipleri `types/index.d.ts` içindedir.

## Lisans

MIT
