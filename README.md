# 🍑 Peach

**macOS için açık kaynak markdown yazıcı ve okuyucu.** Markdown dosyalarını aç, solda yaz — sağda anında güzel bir sayfaya dönüşsün.

[![Lisans: MIT](https://img.shields.io/badge/lisans-MIT-d9472f)](LICENSE)
[![Platform: macOS 13+](https://img.shields.io/badge/platform-macOS%2013%2B-231f1c)](https://www.apple.com/macos/)

![Peach — açık tema, bölünmüş görünüm](docs/screenshot.png)

<details>
<summary>Koyu tema ekran görüntüsü</summary>

![Peach — koyu tema](docs/screenshot-dark.png)

</details>

## İndirme

En kolay yol: [Releases](../../releases) sayfasından `Peach-<sürüm>.zip` dosyasını indir, aç ve `Peach.app`'i `Applications` klasörüne sürükle.

Uygulama geliştirici imzasıyla (notarization) imzalı değildir; ilk açılışta macOS uyarı gösterirse **Sağ tık → Aç** de yeterli olur. İstersen şu komutu da kullanabilirsin:

```sh
xattr -dr com.apple.quarantine /Applications/Peach.app
```

## Kaynaktan derleme

**Gereksinimler:** macOS 13+, Xcode Command Line Tools (`xcode-select --install`) ve Node.js 18+.

```sh
git clone https://github.com/ardakaano/peach.git
cd peach
./build.sh          # web paketi + Swift derleme + .app paketleme
open Peach.app
```

İlk çalıştırmada `npm install` otomatik yapılır. Simgeyi yeniden üretmek için `FORCE_ICON=1 ./build.sh`.

## Özellikler

- **Üç görünüm:** Yazıcı (⌘1), Bölünmüş (⌘2), Okuyucu (⌘3) — ayırıcıyı sürükleyerek oran ayarı
- **Canlı önizleme:** başlıklar, tablolar, görev listeleri, dipnotlar, alıntılar, kod blokları
- **Kod vurgulama:** highlight.js (JS, Python, Swift, Bash, JSON, HTML/CSS…)
- **Mermaid diyagramları:** `flowchart`, `sequenceDiagram`, `gantt` ve daha fazlası — çevrimdışı, tema uyumlu
- **Callout blokları:** `> [!NOTE]`, `> [!TIP]`, `> [!WARNING]`, `> [!SUCCESS]`, `> [!DANGER]`…
- **Wiki bağlantıları:** `[[Not Adı]]` yazınca aynı klasördeki (gerekirse alt klasörlerdeki) notu açar
- **Dosya işlemleri:** Aç (⌘O), Kaydet (⌘S), Farklı Kaydet (⇧⌘S), Yeni Belge (⌘N), Son Açılanlar
- **Sürükle-bırak:** `.md` dosyasını pencereye bırakmak yeterli
- **Dışa aktarma:** HTML olarak dışa aktar (⇧⌘E) — tek dosya, stiller gömülü, çevrimdışı açılır
- **Tema:** Otomatik / Açık / Koyu (⇧⌘L) — arayüz de markdown önizlemesi de koyu temaya uyum sağlar
- **Editör:** CodeMirror 6 — markdown ve kod bloklarında sözdizimi vurgusu, satır numaraları, arama (⌘F), geri al (⌘Z)
- **Durum çubuğu:** kelime, karakter ve tahmini okuma süresi
- **Türkçe arayüz**, yerel dosyalarla çalışır; hiçbir veri dışarı gönderilmez

### Klavye kısayolları

| İşlem | Kısayol |
| --- | --- |
| Yeni belge | ⌘N |
| Aç | ⌘O |
| Kaydet | ⌘S |
| Farklı kaydet | ⇧⌘S |
| HTML olarak dışa aktar | ⇧⌘E |
| Finder'da göster | ⇧⌘R |
| Yazıcı / Bölünmüş / Okuyucu | ⌘1 / ⌘2 / ⌘3 |
| Tema: otomatik → açık → koyu | ⇧⌘L |
| Editörde ara | ⌘F |
| Yakınlaştır / uzaklaştır / sıfırla | ⌘+ / ⌘- / ⌘0 |

Kaydedilmemiş değişiklik varken dosya açmaya, yeni belgeye veya çıkışa kalkışırsan Peach sorar: **Kaydet / Kaydetme / İptal**.

## Nasıl çalışır?

Peach iki katmanlıdır:

1. **Kabuk (Swift):** `native/main.swift` — AppKit penceresi, menüler, `NSOpenPanel`/`NSSavePanel`, sürükle-bırak ve dosya sistemi işlemleri. Yalnızca sistem çatılarını (`AppKit`, `WebKit`) kullanır; üçüncü taraf Swift bağımlılığı yoktur.
2. **Arayüz (web):** `app/src/` — CodeMirror 6 editörü, markdown-it ile render, highlight.js ve Mermaid. `esbuild` ile tek bir `index.html` dosyasına paketlenir ve `WKWebView` içinde gösterilir.

İki katman arasındaki köprü ince tutulur:

- **Swift → JS:** `window.peach.loadDocument(...)`, `saved(...)`, `setMode('preview')`, `requestSave(false)` gibi çağrılar
- **JS → Swift:** `webkit.messageHandlers.native.postMessage({ type: 'save' | 'change' | 'export' | 'openRelative' | ... })`

Dosya açma, kaydetme ve "kaydedilmemiş değişiklik" akışı tamamen Swift tarafında yönetilir; arayüz sadece istek gönderir ve sonucu bekler.

### Teknolojiler

| Katman | Tercih |
| --- | --- |
| Uygulama kabuğu | Swift 6, AppKit, WKWebView |
| Editör | [CodeMirror 6](https://codemirror.net/) + `@codemirror/lang-markdown` |
| Markdown render | [markdown-it](https://github.com/markdown-it/markdown-it) (+ footnote, task-lists eklentileri) |
| Kod vurgulama | [highlight.js](https://highlightjs.org/) |
| Diyagramlar | [Mermaid](https://mermaid.js.org/) |
| Paketleme | [esbuild](https://esbuild.github.io/) |

## Klasör yapısı

```
peach/
├── build.sh                   ← tek komutla derleme (web + Swift + .app)
├── LICENSE                    ← MIT
├── THIRD_PARTY_NOTICES.md     ← bağımlılık lisansları
├── docs/                      ← ekran görüntüleri
├── app/
│   ├── build.mjs              ← JS+CSS'i tek bir index.html içine gömer
│   ├── package.json
│   └── src/
│       ├── index.html         ← şablon
│       ├── main.js            ← editör, önizleme, markdown eklentileri, köprü
│       ├── preview.css        ← okuma görünümü stilleri (HTML dışa aktarımında da kullanılır)
│       ├── app.css            ← üst çubuk, editör, durum çubuğu
│       └── demo.js            ← `#demo` ile açılan örnek belge
└── native/
    ├── main.swift             ← AppKit + WKWebView kabuğu, dosya ve menü işlemleri
    ├── Info.plist
    └── make_icon.swift        ← uygulama simgesini (🍑) derleme sırasında üretir
```

Derleme çıktıları (`app/dist/`, `Peach.app/`, `native/AppIcon.icns`, `native/icon_1024.png`) depoya dahil edilmez; `./build.sh` bunları üretir.

## Geliştirme

```sh
cd app
node build.mjs          # web paketini yeniden üret (dist/index.html)

# Tarayıcıda hızlı önizleme (tarayıcı köprüsü olmadan da çalışır):
open dist/index.html#demo
```

- Arayüz değişikliklerini görmek için `app/dist/index.html` dosyasını tarayıcıda açmak yeterlidir; `#demo` hash'i örnek belgeyle açar.
- Swift tarafını değiştirdikten sonra `./build.sh` çalıştırman gerekir.
- Yeni markdown özelliği eklemek için `app/src/main.js` içindeki `md` (markdown-it) kurulumuna küçük bir eklenti yazmak genelde yeterli olur; callout'lar ve wiki bağlantıları örnek olarak oradadır.
- Klavye kısayolları `native/main.swift` → `buildMenu()` içinde tanımlıdır.

## Bilinen notlar

- Uygulama yalnızca Apple Silicon (`arm64`) için derlenir; imza ad-hoc'tir (geliştirici kimliği yoktur).
- Markdown kaynağı UTF-8 olarak okunur/yazılır; satır sonları CodeMirror tarafından LF'e normalize edilir.
- Göreli görseller (`![alt](resim.png)`) belgenin bulunduğu klasöre göre çözülür.
- Simge görseli derleme sırasında macOS'un Apple Color Emoji yazı tipinden üretilir; bu yüzden depoda yer almaz (bkz. [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)).

## Katkı

Issue ve pull request'ler açıktır. Büyük değişikliklerden önce bir issue açıp yaklaşımı konuşmak iyi olur. Katkı sağlarken mevcut kod stilini (Türkçe arayüz metinleri, sade bağımlılık seti) korumaya özen göster.

## Lisans

[MIT](LICENSE) © 2026 Arda Kaan Özcan

---

### English

**Peach** is an open-source markdown editor and reader for macOS, built with Swift/AppKit + WKWebView on the shell side and CodeMirror 6, markdown-it, highlight.js and Mermaid on the web side. It opens local `.md` files, shows a live preview (tables, task lists, callouts, footnotes, wiki links, code highlighting, Mermaid diagrams), saves in place, and exports standalone HTML. No network access, no telemetry. Licensed under MIT. See [Releases](../../releases) for the latest app build or run `./build.sh` to build from source.
