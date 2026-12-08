# grill

[English](README.md)

Bir planı ya da tasarımı yapmadan önce sorgulayın. Claude sizi kendi soru penceresiyle sorguya çeker: alt alta seçenekler, her birinin ne demek olduğu, kendisi hangisini seçerdi ve neden. Birbirine bağlı olmayan sorular birlikte gelir ve cevaplarınız doğrudan gider; ayrıca mesaj göndermeniz gerekmez.

[robmitt/grill-me-skill](https://github.com/robmitt/grill-me-skill) becerisinden esinlenildi; sıfırdan yazıldı.

## Kurulum

```
claude plugin marketplace add meteciftci/claude-desktop-mods
claude plugin install grill@desktop-mods
```

Yeni oturum açın ya da `/reload-plugins` yazın.

## Kullanım

`/grill:me <plan>` yazın ya da düz cümleyle söyleyin: "… planımı sorgula", "bu konuda fikir alışverişi yapalım, derin olsun". Komut her zaman çalışır; düz cümle, Claude'un isteği tanımasına bağlıdır.

**Derinliği** aynı mesajda söylersiniz: `hızlı`, `derin` (varsayılan) ya da `acımasız`; İngilizcesi `quick`, `deep`, `relentless`. Örneğin `/grill:me yeni giriş ekranı, acımasız`. Bakış açısı da böyle: "güvenlik gözüyle".

Her soruda kendi cevabınızı, `sen karar ver`, `sonra`, `harita` ya da `bitir` (`you decide`, `later`, `map`, `finish`) yazabilirsiniz. Sorular ve etiketler yazdığınız dilde gelir.

## Neler var

- **Derinlik** ve **bakış açıları** (genel, güvenlik, kullanıcı, maliyet, bakım).
- **Sen karar ver / sonra / değiştir:** öneriyi kabul edin, soruyu açık bırakın ya da eski bir kararı değiştirin; ona dayananlar yeniden sorulur.
- İstediğinizde **karar haritası**, bir cevap eski bir kararla çakışırsa **çelişki uyarısı**.
- **Karar belgesi:** uygulama adımlarıyla `docs/grill/<ad>.md` dosyasına yazılır. Yarım kalan sonradan sürdürülebilir.
- **İkinci görüş:** Codex ya da Antigravity planı çürütmeye çalışır ([sidekicks](../sidekicks/) eklentisi gerekir).

## Ne çalıştırır, ne saklar

Tek bir beceriden (skill) oluşur: kendine ait kodu, süreci ya da ağ erişimi yoktur. Belge dosyası Claude'un olağan dosya araçlarıyla ve onların izinleriyle yazılır.

## Geliştirme

```
claude plugin validate grill
```
