# 🍑 Peach

**macOS için açık kaynak markdown yazıcı, okuyucu ve PDF aracı.** Markdown ve `.txt` dosyalarını aç, solda yaz — sağda anında güzel bir sayfaya dönüşsün. PDF'leri ayrı pencerede oku, belgelerini PDF olarak dışa aktar.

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
- **Dosya işlemleri:** Aç (⌘O), Kaydet (⌘S), Farklı Kaydet (⇧⌘S), Yeni Belge (⌘N), Yeni Metin Belgesi (⌥⌘N), Son Açılanlar
- **Düz metin (.txt):** Yeni metin belgesi oluştur, `.txt` dosyalarını aç ve düzenle; okuyucu ham metni girintileriyle gösterir
- **PDF okuyucu:** `.pdf` dosyalarını ayrı bir pencerede açar; sayfa gezinme, yakınlaştırma ve sayfaya sığdırma
- **Sürükle-bırak:** `.md`, `.txt` veya `.pdf` dosyasını pencereye bırakmak yeterli
- **Dışa aktarma:** HTML (⇧⌘E) ve PDF (⇧⌘P) olarak dışa aktar — HTML tek dosya, stiller gömülü, çevrimdışı açılır; PDF A4 sayfalara bölünür, stiller ve Mermaid diyagramları korunur, metin seçilebilir
- **Tema:** Otomatik / Açık / Koyu (⇧⌘L) — arayüz de markdown önizlemesi de koyu temaya uyum sağlar
- **Editör:** CodeMirror 6 — markdown ve kod bloklarında sözdizimi vurgusu, satır numaraları, arama (⌘F), geri al (⌘Z)
- **Durum çubuğu:** kelime, karakter ve tahmini okuma süresi
- **Türkçe arayüz**, yerel dosyalarla çalışır; hiçbir veri dışarı gönderilmez

### Klavye kısayolları

| İşlem | Kısayol |
| --- | --- |
| Yeni belge | ⌘N |
| Yeni metin belgesi (.txt) | ⌥⌘N |
| Aç | ⌘O |
| Kaydet | ⌘S |
| Farklı kaydet | ⇧⌘S |
| HTML olarak dışa aktar | ⇧⌘E |
| PDF olarak dışa aktar | ⇧⌘P |
| Finder'da göster | ⇧⌘R |
| Yazıcı / Bölünmüş / Okuyucu | ⌘1 / ⌘2 / ⌘3 |
| Tema: otomatik → açık → koyu | ⇧⌘L |
| Editörde ara | ⌘F |
| Yakınlaştır / uzaklaştır / sıfırla | ⌘+ / ⌘- / ⌘0 |

Kaydedilmemiş değişiklik varken dosya açmaya, yeni belgeye veya çıkışa kalkışırsan Peach sorar: **Kaydet / Kaydetme / İptal**.

## Nasıl çalışır?

Peach iki katmanlıdır:

1. **Kabuk (Swift):** `native/main.swift` — AppKit penceresi, menüler, `NSOpenPanel`/`NSSavePanel`, sürükle-bırak, dosya sistemi işlemleri ve PDFKit ile PDF okuyucu penceresi. `native/PDFExporter.swift` — dışa aktarılan HTML'i WKWebView'ın yazdırma hattından geçirip A4 sayfalara bölünmüş PDF'e yazar. Yalnızca sistem çatılarını (`AppKit`, `WebKit`, `PDFKit`) kullanır; üçüncü taraf Swift bağımlılığı yoktur.
2. **Arayüz (web):** `app/src/` — CodeMirror 6 editörü, markdown-it ile render, highlight.js ve Mermaid. `esbuild` ile tek bir `index.html` dosyasına paketlenir ve `WKWebView` içinde gösterilir.

İki katman arasındaki köprü ince tutulur:

- **Swift → JS:** `window.peach.loadDocument(...)`, `saved(...)`, `setMode('preview')`, `requestSave(false)` gibi çağrılar
- **JS → Swift:** `webkit.messageHandlers.native.postMessage({ type: 'save' | 'change' | 'export' | 'exportPDF' | 'openRelative' | ... })`

Dosya açma, kaydetme ve "kaydedilmemiş değişiklik" akışı tamamen Swift tarafında yönetilir; arayüz sadece istek gönderir ve sonucu bekler. PDF'ler ana pencereden bağımsız, kendi penceresinde açılır; böylece açık metin belgesi ve kaydedilmemiş değişiklikleri yerinde kalır.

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
    ├── main.swift             ← AppKit + WKWebView kabuğu, PDF okuyucu penceresi, dosya ve menü işlemleri
    ├── PDFExporter.swift      ← HTML → A4 PDF dışa aktarma (WKWebView yazdırma + NSPrintOperation)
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
- `.txt` dosyaları düz metin olarak açılır: editörde markdown vurgulaması yapılmaz, okuyucu ham metni girintileriyle gösterir.
- PDF'ler salt okunur bir görüntüleyici penceresinde açılır. PDF dışa aktarma her zaman A4 ve açık renkli baskı düzeni kullanır; ekrandaki tema ne olursa olsun PDF açık temayla üretilir.
- Simge görseli derleme sırasında macOS'un Apple Color Emoji yazı tipinden üretilir; bu yüzden depoda yer almaz (bkz. [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)).

## Katkı

Issue ve pull request'ler açıktır. Büyük değişikliklerden önce bir issue açıp yaklaşımı konuşmak iyi olur. Katkı sağlarken mevcut kod stilini (Türkçe arayüz metinleri, sade bağımlılık seti) korumaya özen göster.

## Lisans

[MIT](LICENSE) © 2026 Arda Kaan Özcan

---

### English

**Peach** is an open-source markdown editor, reader and PDF tool for macOS, built with Swift/AppKit + WebKit + PDFKit on the shell side and CodeMirror 6, markdown-it, highlight.js and Mermaid on the web side. It opens local `.md` and `.txt` files (plain text stays plain), shows a live preview (tables, task lists, callouts, footnotes, wiki links, code highlighting, Mermaid diagrams), saves in place, views `.pdf` files in a separate reader window with page navigation and zoom, and exports standalone HTML or paginated A4 PDF. No network access, no telemetry. Licensed under MIT. See [Releases](../../releases) for the latest app build or run `./build.sh` to build from source.
