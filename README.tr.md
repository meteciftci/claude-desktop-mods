# claude-desktop-mods

[Claude Code](https://claude.com/claude-code) için, birden çok yapay zekâ kodlama aracıyla aynı anda çalışmayı kolaylaştıran eklentiler: her aracın kullanım limitinin ne kadarının kullanıldığını görün, Claude'un içinden OpenAI Codex CLI'a ya da Google Antigravity CLI'a iş verin.

[English](README.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="ai-limits/docs/band-dark.svg">
  <img alt="ai-limits şeridi: Claude, Codex ve Gemini satırlarında 5 saatlik ve haftalık çubuklar, kullanılan yüzde ve yenilenmeye kalan süre; altında çalışan ajanlar" src="ai-limits/docs/band-light.svg">
</picture>

*Claude Code'da mesaj kutusunun üstündeki ai-limits şeridi (örnek değerlerle).*

| Eklenti | Ne yapar |
| - | - |
| [ai-limits](ai-limits/) | Claude, Codex ve Gemini'nin 5 saatlik ve haftalık limitlerinden kullanılanı Claude Code'da mesaj kutusunun üstünde bir şerit olarak gösterir; değerleri doğrudan her aracın kendi CLI'ından okur. Çalışan sidekicks işlerini listeler, bir limit dolmak üzereyken bildirim gönderir. |
| [sidekicks](sidekicks/) | Codex CLI'ı ya da Antigravity CLI'ı (`agy`) arka planda yardımcı ajan olarak çalıştırır: adlandırılmış paralel oturumlara iş verin, bağlamı koruyarak sürdürün, bağımsız denetimleri ve çürütme incelemelerini yapılandırılmış bulgular olarak alın. Yazma işleri kendi git worktree'lerinde çalışabilir; iş projeye alınınca worktree silinir. Bir iş bitince bildirim ve kısa bir sesle haber verir. |
| [grill](grill/) | Planınızı sorgular: Claude kendi soru penceresiyle sorar; açıklamalı seçenekler, önerilen cevap, karar haritası, karar belgesi ve isteğe bağlı olarak Codex ya da Antigravity'den ikinci görüş. |

ai-limits ve sidekicks ayrı ayrı çalışır, birlikte daha kullanışlıdır: ikisi de kuruluysa şerit hangi sidekicks işinin çalıştığını gösterir; sıradaki işi vermeden önce hangi aracın limitinin yettiğini bir bakışta görürsünüz.

## Sıfırdan kurulum

Aşağıdaki adımlar [Homebrew](https://brew.sh) kurulu bir macOS içindir; Linux ve Windows notları sonda. Kontrolü zaten çalışan adımı atlayın.

### 1. Claude Code

Claude masaüstü uygulamasını (Code sekmesi) kullanın ya da terminal sürümünü kurun:

```bash
brew install --cask claude-code
```

Kontrol: `claude --version`. Bir kez açıp Claude hesabınızla oturum açın.

### 2. Codex CLI (Codex satırı ve sidekicks'in varsayılan ajanı için)

```bash
brew install --cask codex
codex login
```

`codex login` tarayıcıyı açar; ChatGPT hesabınızla oturum açın (ya da bir OpenAI API anahtarı kullanın). Kontrol:

```bash
codex login status     # "Logged in ..." yazmalı
```

### 3. Antigravity CLI (Gemini satırı ve isteğe bağlı ikinci ajan için)

```bash
brew install --cask antigravity-cli
agy
```

İlk `agy` çalıştırması tarayıcıda Google hesabınızla oturum açmanızı ister; ardından Ctrl+C ile çıkın. Kontrol:

```bash
agy models                                  # kullanabileceğiniz modelleri listeler
agy -p /usage --output-format json          # ai-limits'in okuduğu kota
```

### 4. jq ve git

sidekicks, `agy`'yi yönetmek için `jq`'ya, işleri için git'e ihtiyaç duyar (worktree işlerini bu arada sizin de değiştirdiğiniz dosyalarla birleştirmek için git 2.40 ya da üstü). macOS git ile gelir; daha yenisi Homebrew'dan:

```bash
brew install jq git
```

### 5. Eklentiler

```bash
claude plugin marketplace add meteciftci/claude-desktop-mods
claude plugin install ai-limits@desktop-mods
claude plugin install sidekicks@desktop-mods
claude plugin install grill@desktop-mods
```

Yalnızca istediklerinizi kurun. Ardından yeni bir Claude Code oturumu açın ya da açık oturumda `/reload-plugins` çalıştırın.

### 6. Kontrol

- **ai-limits:** şerit birkaç saniye içinde mesaj kutusunun üstünde görünür. Satırı olmayan araç kurulu değildir, oturumu açık değildir ya da bulunamamıştır; [Sorun giderme](#sorun-giderme) bölümüne bakın.
- **sidekicks:** oturum açılınca eksikleri (Codex ya da `agy`, oturum, `jq`) bir bildirimle söyler. Projenizde `/sidekicks:setup` yazın: kontrolün tamamını gösterir ve Claude'un her seferinde söylenmeden bunları kullanması için projenin `CLAUDE.md` dosyasına kısa bir bölüm eklemeyi teklif eder. Sonra deneyin: *"Codex'e kendi worktree'sinde ayrıştırıcı için bir birim testi yazdır."*

### Linux ve Windows

- **Codex CLI:** `npm install -g @openai/codex` (Node.js gerekir), ardından `codex login`.
- **Claude Code:** `npm install -g @anthropic-ai/claude-code`.
- **Antigravity CLI:** Google'ın sisteminiz için verdiği kurulum aracını kullanın, ardından oturum açmak için bir kez `agy` çalıştırın.
- **ai-limits** Linux'ta üç satırı da gösterir. Windows'ta yalnızca Claude satırını gösterir; öteki satırlar küçük `/bin/sh` betikleri çalıştırır.
- **sidekicks** Linux ve WSL'de bash ile, yerel Windows'ta PowerShell 7 ya da Windows ile gelen PowerShell 5.1 ve Git for Windows ile çalışır.

## ai-limits değerleri nasıl alır

Başka bir şey kurmanız ya da açık tutmanız gerekmez: her araca 5 dakikada bir doğrudan sorulur.

| Satır | Nereden | Gereken |
| - | - | - |
| Claude | Claude Code'un kendi kullanım bilgisi | hiçbir şey |
| Codex | `codex app-server` (`account/rateLimits/read`) | oturum açılmış Codex CLI |
| Gemini | `agy -p /usage --output-format json` | oturum açılmış Antigravity CLI |

`agy` çağrısı konuşma başlatmaz, kota harcamaz. Masaüstü uygulaması terminalinizin `PATH`'ini almaz; eklenti bu yüzden `PATH`'i giriş kabuğunuza sorar. Homebrew, npm ya da bir Node sürüm yöneticisiyle kurulmuş CLI'lar bulunur.

## Sorun giderme

| Sorun | Ne kontrol edilmeli |
| - | - |
| Şerit hiç yok | `/reload-plugins` çalıştırın ya da yeni oturum açın. Şerit gizlenmiş olabilir: yeniden göstermek için **▸ AI limitleri**'ne tıklayın. |
| Codex satırı yok | `codex login status` oturumun açık olduğunu söylemeli. `codex login` çalıştırın. |
| Gemini satırı yok | `agy -p /usage --output-format json`, içinde `groups` olan bir JSON yazmalı. Oturum açmak için bir kez `agy` çalıştırın. |
| CLI kurulu ama bulunamıyor | Yeni bir terminalde `command -v codex agy` bir yol yazmalı. Kabuğunuz `PATH`'i yalnızca `.zshrc` içinde ayarlıyorsa o satırı `.zprofile` dosyasına taşıyın. |
| sidekicks: `'codex' not found on PATH` | Yukarıdakiyle aynı; ardından `/sidekicks:setup`. |
| sidekicks işi `exit=1` ile bitiyor, `err0.log` içinde `401 Unauthorized` var | Codex'te oturum açık değil: `codex login`. |
| `land` değişikliklerin çakıştığını söylüyor | Siz ve ajan aynı satırları değiştirmişsiniz. Hiçbir şey değişmedi, worktree saklandı. Claude'dan çözmesini isteyin ya da `.sidekicks-runs/<ad>/land.patch` dosyasına bakın. |

## Güncelleme ve kaldırma

```bash
claude plugin marketplace update desktop-mods
claude plugin update ai-limits@desktop-mods
claude plugin update sidekicks@desktop-mods
```

```bash
claude plugin uninstall ai-limits@desktop-mods
claude plugin uninstall sidekicks@desktop-mods
claude plugin marketplace remove desktop-mods
```

## Gizlilik

- Hiçbir eklentinin kendine ait bir sunucusu ya da ağ kodu yoktur. Sizin kurduğunuz CLI'ları kendi hesaplarınızla çalıştırırlar.
- ai-limits yalnızca kullanım oranlarını okur. Bir sonraki oturumda şerit hemen görünsün diye son okumayı bilgisayarınızda Claude Code'un eklenti deposunda tutar.
- sidekicks görev metnini ve ajanın okuduğu kodu seçtiğiniz ajanın sağlayıcısına (Codex için OpenAI, Antigravity için Google) gönderir; CLI'ı kendiniz çalıştırdığınızda olduğu gibi. Yazdığı her şey projenizde git'in yok saydığı `.sidekicks-runs/` altında kalır.

## Depo düzeni

```
.claude-plugin/marketplace.json   eklenti kaynağı: eklentileri listeler
ai-limits/                        limit şeridi (TypeScript ile yazılmış bir Claude Code hooks modülü)
sidekicks/                        yardımcı ajan eklentisi (skill'ler, bash ve PowerShell betikleri, biten iş bildirimi)
grill/                            plan sorgusu (tek bir skill)
.github/workflows/test.yml        her push'ta çalışan testler
```

Ayrıntılar her eklentinin kendi README dosyasında: [ai-limits](ai-limits/README.tr.md), [sidekicks](sidekicks/README.tr.md).

## Testler

```bash
bash sidekicks/tests/run.sh        # iki betik de, sahte codex ve agy ile
claude plugin test ai-limits       # şerit, benzetilmiş bir Claude Code motoruna karşı
claude plugin validate ai-limits
claude plugin test sidekicks       # biten iş bildirimi
claude plugin validate grill
```

Hiçbiri hesap gerektirmez, kota harcamaz. GitHub Actions her push'ta bunları Ubuntu ve macOS üzerinde çalıştırır.

## Lisans

MIT, her eklentinin `LICENSE` dosyasına bakın. Bunlar bağımsız projelerdir; Anthropic, OpenAI ya da Google ile bağlantılı değildir ve onlar tarafından desteklenmez.
