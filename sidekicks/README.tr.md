# sidekicks

OpenAI Codex CLI'ı Claude Code içinden arka planda çalışan bir yardımcı ajan olarak kullanın. Claude lider ajan olarak kalır: planlar, işi böler, derler ve doğrular. Codex ise arka planda, istediğiniz kadar adlandırılmış oturumda kod yazar ve değişiklikleri denetler. Google Antigravity CLI (`agy`) da aynı şekilde kullanılabilir.

[English](README.md)

## Neden

- **Limitler ayrıdır.** İki aracın kullanım limitleri ayrıdır; biri azalınca diğeriyle devam edilir.
- **Farklı model, farklı göz demektir.** Başka bir modelin yaptığı denetim, modelin kendi işini denetlerken kaçırdığı hataları yakalar.
- **Paralel çalışma.** Codex arka planda kod yazarken Claude derler, test eder ve sonucu kontrol eder.

Eklentinin Claude'a öğrettiği kural: işi yapan ile doğrulayan ayrı olsun. Claude, Codex'in çıktısını kendisi derleyip test eder ve denetim bulgularını uygulamadan önce çürütmeye çalışır.

## Gerekenler

- Kurulu ve oturum açılmış [Codex CLI](https://github.com/openai/codex): macOS'ta `brew install --cask codex` ya da `npm install -g @openai/codex`, ardından `codex login`.
- İsteğe bağlı: kurulu ve oturum açılmış Antigravity CLI (`agy`). macOS, Linux ve WSL'de ayrıca `jq` gerekir.
- macOS, Linux veya WSL: bash ve git. Bir worktree işini, bu arada sizin de değiştirdiğiniz dosyalara uygulamak için git 2.40 ya da üstü gerekir.
- Yerel Windows: Git for Windows ve PowerShell 7 ya da Windows ile gelen PowerShell 5.1.

Oturum açılınca eklenti bunları kontrol eder (macOS ve Linux) ve eksikleri bir bildirimle söyler: bir kez, sonra yalnızca liste değişirse. `/sidekicks:setup` kontrolün tamamını ve nasıl düzeltileceğini gösterir; `scripts/sidekicks.sh doctor` aynısını terminale yazar. Claude Code eklentilerinin ayrı bir kurulum adımı yoktur ve sizin yerinize hiçbir şey kurulmaz.

## Kurulum

sidekicks, [meteciftci/claude-desktop-mods](https://github.com/meteciftci/claude-desktop-mods) deposunun `sidekicks/` klasöründedir; deponun eklenti kaynağının adı `desktop-mods`.

**1. Codex CLI'ı kurun** (`codex --version` zaten çalışıyorsa geçin):

```bash
brew install --cask codex        # macOS; elsewhere: npm install -g @openai/codex
codex login
```

`codex login` oturum açmak için tarayıcıyı açar; `codex login status` doğrular. Antigravity için: `brew install --cask antigravity-cli` ve `brew install jq`, ardından oturum açmak için bir kez `agy`. Adım adım kurulum ve sorun giderme [depo README'sinde](../README.tr.md#sıfırdan-kurulum).

**2. Eklentiyi ekleyin.** Terminalden:

```
claude plugin marketplace add meteciftci/claude-desktop-mods
claude plugin install sidekicks@desktop-mods
```

**3. Kurulumu kontrol edin.** Projenizde yeni bir Claude Code oturumu başlatın (ya da `/reload-plugins` çalıştırın) ve şunu yazın:

```
/sidekicks:setup
```

Nelerin kurulu ve oturumun açık olduğunu kontrol eder ve Claude'un her seferinde istenmeden Codex kullanması için projenin `CLAUDE.md` dosyasına bir bölüm eklemeyi teklif eder.

### Güncelleme ve kaldırma

```
claude plugin marketplace update desktop-mods
claude plugin update sidekicks@desktop-mods
claude plugin uninstall sidekicks@desktop-mods
```

## Dil

Eklenti İngilizce kurulur. Türkçe için:

```bash
echo '{"language":"tr"}' | claude plugin configure sidekicks@desktop-mods --values-stdin
```

İngilizceye dönmek için aynı komutu `"en"` ile çalıştırın. Terminaldeki `claude` içinde `/config` menüsünden de seçilebilir. Ardından yeni bir oturum açın ya da `/reload-plugins` yazın.

## Komutlar

Bunları yazabilir ya da doğrudan isteyebilirsiniz ("testleri sen yazarken ayrıştırıcıyı Codex'e yazdır", "bu değişiklik için ikinci bir görüş al"); Claude uygun olanı seçer.

| Komut | Ne yapar |
| - | - |
| `/sidekicks:run [ad] [write\|read] <görev>` | Arka planda yeni bir Codex oturumu başlatır |
| `/sidekicks:resume <ad> <takip>` | Aynı oturuma devam eder; Codex bağlamı korur |
| `/sidekicks:audit [ad] <odak>` | Serbest odaklı salt okunur denetim, yapılandırılmış bulgular |
| `/sidekicks:challenge [ad] [--uncommitted \| --commit SHA \| --base DAL] [odak]` | Bir değişikliğin yanlış olduğunu göstermeye çalışan çürütme denetimi |
| `/sidekicks:review [ad] [hedef] [talimat]` | Codex'in hazır `codex review` komutu; hedef verilmezse işlenmemiş değişiklikler |
| `/sidekicks:status [ad]` | Çalışan ve biten işleri araç ve süreyle gösterir; tek ad verilirse ayrıntı |
| `/sidekicks:cancel <ad>` | Çalışan bir işi ve başlattığı süreçleri durdurur |
| `/sidekicks:land <ad>` | Worktree'de çalışan bir işin değişikliklerini projeye uygular, worktree'yi siler |
| `/sidekicks:setup` | Codex kurulumunu kontrol eder; `CLAUDE.md` bölümü önerir |

### Komut kullanmak zorunda değilsiniz

Slash komutları yalnızca kısayoldur. Normal sohbette "bu işi Codex'e ver", "backend için Codex'i alt ajan olarak kullan" ya da "bu değişiklik için Codex'ten ikinci görüş al" gibi cümleler yeterlidir; Claude ilgili skill'i kendisi yükler ve betiği çalıştırır. Yalnızca `/sidekicks:setup` komut olarak yazılmalıdır.

Varsayılan olarak Claude, siz Codex'ten söz ettiğinizde ona başvurur. Claude'un bir projenin her oturumunda, siz her seferinde istemeden Codex'e kendiliğinden iş dağıtmasını istiyorsanız projenin `CLAUDE.md` dosyasında "Lead agent notes" bölümü bulunmalıdır. `/sidekicks:setup` bu bölümü eklemeyi teklif eder.

## Nasıl çalışır

Eklenti, `codex exec`, `codex exec resume`, `codex review` ve `agy` print modunu saran küçük bir betik içerir: `scripts/sidekicks.sh` (bash) ve `scripts/sidekicks.ps1` (PowerShell 7 veya 5.1). Her işin bir adı ve proje kökünde kendi klasörü vardır, `.sidekicks-runs/<ad>/`:

| Dosya | İçerik |
| - | - |
| `out<n>.md` | Codex'in son raporu (`audit` ve `challenge` için JSON) |
| `events<n>.jsonl` | Codex'in olay akışı |
| `err<n>.log` | stderr |
| `session` | `resume` için kullanılan Codex oturum kimliği |
| `model<n>` | Kullanılan model ve düşünme düzeyi |
| `agent` | `codex` veya `agy`; `resume` bunu kullanır |
| `done` | İş bitince çıkış koduyla birlikte yazılır |

İşler ayrı süreç olarak başlar, bu yüzden başlatan kabuk kapansa da sürer. Claude'a her işten sonra `wait <ad>` komutunu arka plan görevi olarak başlatması söylenir; böylece iş bitince Claude Code ona bildirim gönderir. Raporlar diskte kalır: çıktının tamamı sohbete basılmaz, Claude yalnız gerektiği kadarını okur. `.sidekicks-runs/` klasörü kendini git dışında tutar.

`audit` ve `challenge`, bulguları sabit bir JSON biçiminde döndürür (`scripts/findings.schema.json`): P1-P3 önem derecesi, başlık, dosya, satır, senaryo ve güven düzeyi.

### Antigravity (agy)

Varsayılan ajan Codex'tir. `agy` için bunu söylemeniz ("bu işi Antigravity'ye ver", "Gemini'den görüş al"), `-a agy` (Windows'ta `-Agent agy`) vermeniz ya da `SIDEKICKS_AGENT=agy` tanımlamanız yeterli. Komutlar, iş klasörleri ve bulgu biçimi aynıdır; `resume` işi oluşturan ajanla devam eder. Sınırları ise farklıdır:

- **MCP araçları** hiçbir modda verilmez (agy'de `lore` adlı bir Lore sunucusunun üç okuma aracı hariç: `get_context`, `search`, `read`; yazma araçları ve diğer tüm sunucular yine reddedilir; Lore yoksa hiçbir şey değişmez); shell de yalnız macOS'taki `write` işlerinde vardır. `audit`, `challenge`, `review` ve `read` işlerinde dosya da yazamaz. Betik bunu yalnız o iş için verilen bir ayar dosyasıyla yapar; kendi agy ayarlarınız değişmez. `--dangerously-skip-permissions` hiç kullanılmaz. [`SIDEKICKS_SANDBOX=off`](#sunucular-ve-konteynerler) bu sınırları gevşetir.
- **macOS'taki shell**, agy'nin terminal sandbox'ında çalışır (`--sandbox`); böylece agy kendi işini derleyip test edebilir. agy 1.5.21 ile denendi: komutlar projeye (ya da işin worktree'sine) ve `/tmp`'ye yazabildi; ana klasörün başka yerine yazma, oradan ve `~/.config`'ten okuma, ağ ve `.git`'e yazma reddedildi. Projedeki dosyalar, `.env` dahil, okunabilir. Sandbox dışında komut çalıştırma isteği reddedilir ve iş yanıtsız biter. Kendi agy ayarlarınızdaki komut izin (allow) kuralları geçerli kalır ve o komutları sandbox dışına çıkarabilir.
- Sandbox ana klasörü gizlediği için betik, orada kurulu yaygın araçların `bin`, `lib`, `libexec` ve `include` klasörlerine ve worktree'nin deposuna okuma izni verir. Başkalarını `SIDEKICKS_AGY_READ=/klasör[:/klasör]` ile ekleyin. `SIDEKICKS_AGY_SHELL=0` shell'i kapatır; `1` Linux ya da Windows'ta açar, bu denenmedi.
- Shell'i olmayan `challenge` ve `review` işlerinde diff'i betik prompt'a ekler.
- `review`, betiğin yazdığı bir prompt kullanır; sonucu `out<n>.md` dosyasındadır.
- agy, bir aracı reddedilse de 0 koduyla çıkar. Betik sonuç yoksa bunu hata sayar, reddedilen araçları `done` içinde `denied=` olarak yazar.

agy 1.5.20, 1.5.21 ve bash betiğiyle denendi; buna, kendi işlenmemiş değişiklikleri olan bir projeye uygulanan bir worktree işi de dahil. PowerShell tarafındaki agy yolu yalnızca test taklitleriyle çalıştırıldı.

### Sunucular ve konteynerler

Linux sunucuda, konteynerde ya da SSH oturumunda ajanların sandbox'ı açılamayabilir veya dosyaları gizleyebilir: komutlar `bwrap` ya da `landlock` hatasıyla biter veya rapor projenin okunamadığını söyler. Sandbox'ı `SIDEKICKS_SANDBOX=off` ile kapatın; o makinedeki tüm Claude Code oturumları için `~/.claude/settings.json`, tek proje için `.claude/settings.local.json` dosyasında:

```json
{ "env": { "SIDEKICKS_SANDBOX": "off" } }
```

Sonra yeni bir oturum açın. **Bu durumda ajanlar kullanıcınızın tüm yetkisiyle çalışır**: sizin erişebildiğiniz her dosyayı okuyup değiştirebilir, ağı kullanabilir ve sormadan her komutu çalıştırabilir. Yalnız bunun kabul edilebilir olduğu bir makine ya da konteynerde kullanın.

- Codex `danger-full-access` ile çalışır. `read`, `audit`, `challenge` ve `review` işlerinin salt okunurluğu artık yalnız talimata dayanır; sonrasında `git status`'a bakın.
- agy `write` işleri her sistemde, terminal sandbox'ı olmadan shell alır (`SIDEKICKS_AGY_SHELL=0` yine kapatır). Diğer işleri yine shell alamaz ve dosya yazamaz, ama proje dışını okuyabilir. MCP araçları yine reddedilir; yalnız o üç Lore okuma aracı hariç.
- Worktree (`-w`) artık ajanı dosyalarınızdan uzak tutmaz; yalnız çalışması söylenen yerdir.
- `status` bu işleri `sandbox=off` ile gösterir, `doctor` da sandbox'ın kapalı olduğunu söyler.

### Model ve düşünme düzeyi

Varsayılan olarak Codex kendi yapılandırmasındaki modeli kullanır. Tek çağrı için `-m <model> -e low|medium|high|xhigh` (Windows'ta `-Model` / `-Effort`) ile, ya da ortamda `SIDEKICKS_MODEL` / `SIDEKICKS_EFFORT` tanımlayarak değiştirebilirsiniz. agy için değişkenler `SIDEKICKS_AGY_MODEL` / `SIDEKICKS_AGY_EFFORT`, model adları ise `agy models` çıktısındadır. Claude'a büyük işler ve çürütme denetimi için en güçlü modeli, kısa takipler için daha küçük bir modeli kullanması söylenir.

Hâlâ çalışan bir adla ikinci bir `run` ya da `resume` reddedilir. `status`; `running`, `dead` (iş sonuç üretmeden bitti) ya da çıkış kodunu, araç ve süreyle birlikte gösterir.

### Worktree

`run -w <ad> write "<görev>"` (Windows'ta `-Worktree`), bir `write` işine o anki commit'ten açılan kendi git worktree'sini verir: `.sidekicks-runs/<ad>/wt`. Ajan orada düzenleme yapar; böylece birden çok yazma işi ne birbirinin ne de sizin dosyalarınıza dokunur. `resume` aynı worktree'de devam eder. Projedeki işlenmemiş değişiklikler worktree'de yoktur.

Worktree'ler birikmez. Hangi yoldan çıkılırsa çıkılsın worktree ve git kaydı silinir:

- `land <ad>`, işin değiştirdiği her şeyi (yeni dosyalar dahil) projenize işlenmemiş değişiklik olarak uygular ve worktree'yi siler. Bu arada aynı dosyalarda siz de değişiklik yaptıysanız, index'inize dokunmadan üç yönlü birleştirir (`git merge-tree`, git 2.40 ve üstü). Yalnızca gerçek bir çakışmada (iki taraf aynı satırları değiştirdiyse) durur: hiçbir şey değişmez, çakışan dosyalar yazılır, worktree ve `land.patch` saklanır.
- Hiçbir şey değiştirmeyen iş, bitince worktree'sini kendisi siler (`done` içinde `worktree=removed(no-changes)`).
- `land` yerine commit'ini git ile birleştirdiğiniz bir worktree de silinir: kendine ait değişikliği kalmamış ve commit'i projenin o anki dalına geçmiş olmalıdır. Buna `run`, `status` ve `sweep` bakar; Claude Code açıkken eklenti de dakikada bir kontrol eder (macOS ve Linux).
- `clean <ad>` ve `clean --all` worktree'yi iş klasörüyle birlikte siler.

`diff <ad>`, worktree işinin neyi değiştirdiğini gösterir ve yamayı `land.patch` dosyasına yazar; uygulamaz. `status`, worktree'si henüz uygulanmamış işleri işaretler.

`tail <ad> [satır]`, bir işin son olaylarını ve en son ne kadar önce yazdığını gösterir; yavaş bir işi takılmış olandan ayırmaya yarar.

`limits`, her ajanın 5 saatlik ve haftalık limitinin ne kadarının kullanıldığını gösterir; örneğin `codex: 5h=45% week=95% HIGH` (`HIGH` %90'ın üstü demektir). Değerler [ai-limits](../ai-limits/) eklentisiyle aynı yoldan okunur: Codex'in app server'ından ve `agy -p /usage` çıktısından (Gemini grubu). Birkaç saniye sürer ve 2 dakika saklanır. Claude'a iş dağıtmadan önce bunu çalıştırması ve payı olan ajanı seçmesi söylenir. Linux'ta `agy`, token dosyasındaki oturumu yalnız SSH oturumunda okur; SSH değişkenleri yoksa ve dosya varsa betik `SSH_CONNECTION` değişkenini ayarlar. Bu, agy işleri için de geçerlidir.

`cancel <ad>` çalışan bir işi durdurur; `write` işi dosyaları yarım bırakabilir, `git diff` ile bakın. Windows'ta iptal edilen iş genellikle `resume` ile sürdürülemez. `clean <ad>` ya da `clean --all`, çalışmayan işlerin klasörlerini raporlar ve oturum kimlikleriyle birlikte siler.

### Bildirimler

Açık projedeki bir iş sona erince sağ üstte `sidekicks` başlıklı bir bildirim 15 saniye görünür: işin adı ve bittiği, hata ile bittiği (çıkış koduyla) ya da iptal edildiği, ajan, ne kadar sürdüğü ve projeye alınmayı bekleyen bir worktree olup olmadığı. Biten ya da hata veren iş için kısa bir ses de çalar (macOS); istemci destekliyorsa `Sidekicks · <ad>` başlıklı bir sistem bildirimi gönderilir. İşlere 10 saniyede bir bakılır; bu arada başlayıp biten bir iş için bildirim çıkmaz. Hooks modülü çalıştıran bir Claude Code ile macOS ya da Linux gerekir.

Aynı depodaki [ai-limits](../ai-limits/) eklentisi kuruluysa çalışan işler mesaj kutusunun üstünde de görünür.

Codex yalnızca bir git deposunda (ya da güvendiği bir klasörde) çalışır. Başka yerde çalışması için `SIDEKICKS_SKIP_GIT_CHECK=1` tanımlayın; git yoksa bir `write` işini geri alacak geçmiş de yoktur.

## Testler

`bash tests/run.sh` iki betiği de (`pwsh` kuruluysa `sidekicks.ps1`) sahte `codex` ve `agy` ile çalıştırır; hesap gerektirmez. GitHub Actions her push'ta bunu Ubuntu ve macOS üzerinde çalıştırır. Worktree akışı (run, resume, diff, land, clean) ayrıca Codex CLI 0.173 ve agy 1.5.21 ile gerçekten çalıştırıldı.

## Eklenti ne çalıştırır, ne gönderir

- Eklentinin MCP sunucusu ya da kendine ait ağ kodu yoktur. Tek hooks modülü, biten işleri duyurmak için `.sidekicks-runs/` klasörünü 10 saniyede bir küçük bir `/bin/sh` betiğiyle okur; oturum açılınca da betiğin `doctor` komutunu (sürümler ve `codex login status`) çalıştırır. Geri kalan her şey yalnızca Claude betiği çağırdığında çalışır.
- Betik, bilgisayarınızda kurulu `codex` komutunu proje klasörünüzde çalıştırır. Codex, görev metnini ve okuduğu kodu kendi Codex hesabınız üzerinden OpenAI'a gönderir; kendiniz çalıştırdığınızda olduğu gibi.
- `-a agy` ile görev metni ve okunan kod, bunun yerine kendi Antigravity hesabınız üzerinden Google'a gider (seçtiğiniz modelin sağlayıcısına da, agy bunu nasıl yönetiyorsa öyle).
- `-a agy` ile macOS'taki `write` işleri yukarıda anlatılan sandbox içinde komut çalıştırabilir; komut çıktıları da Google'a gider.
- Codex'te `write` işleri Codex'in `workspace-write` kum havuzunu kullanır ve projedeki dosyaları değiştirebilir. `audit`, `challenge` ve `read` işleri `read-only` kum havuzunu kullanır. Yalnız sizin ayarlayabileceğiniz `SIDEKICKS_SANDBOX=off` ile hiç kum havuzu yoktur.
- Eklentinin yazdığı tek dosyalar projenizdeki `.sidekicks-runs/` altındadır.

## Resmi Codex eklentisiyle karşılaştırma

OpenAI, Claude Code için kendi Codex eklentisini yayımlıyor: [openai/codex-plugin-cc](https://github.com/openai/codex-plugin-cc). Bakımını OpenAI yapar ve iş yönetimi daha derli topludur. sidekicks ise aynı anda birden çok iş dağıtan bir lider ajan için tasarlanmış daha hafif bir seçenektir: her işin bir adı vardır ve ayrı ayrı sürdürülebilir, sonuçlar dosyada kalır, bulgular düzenleyebileceğiniz bir şemaya uyar. `challenge` komutunun fikri o eklentideki çürütme incelemesinden alınmıştır. İkisi yan yana kurulabilir.

## Sınırlamalar

- Codex CLI bayrakları sürümden sürüme değişir. Betik `codex exec --json -o --output-schema` ve `codex exec resume` komutlarına göre yazıldı; `/sidekicks:setup` sürümünüzde bunların bulunduğunu kontrol eder.
- Codex, kredisi veya limiti bittiğinde de 0 koduyla çıkabilir. Betik bunu hata günlüğünden anlar ve işi `exit=75 error=limit` ile bitirir; başka sessiz hatalar için Claude yine `git status` bakar.
- Seçilen Codex modeli kapasite sınırındayken Codex beş kez yeniden dener ve her denemeyi olaylara yazar. `status <ad>` bash betiğinde `running, waiting: model at capacity (retry n/5)` gösterir; vazgeçen iş `error=capacity` ile biter. O zaman başka bir model ya da ajan kullanın.

## Lisans

MIT. sidekicks bağımsız bir projedir; OpenAI veya Anthropic ile bağlantılı değildir ve onlar tarafından desteklenmemektedir. Codex, OpenAI'ın bir ürünüdür.
