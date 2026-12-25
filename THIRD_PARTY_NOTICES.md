# Üçüncü taraf bileşenler / Third-party notices

Peach, aşağıdaki açık kaynak kütüphaneleri kullanır. Bunlar `build.sh` sırasında tek bir HTML dosyasına paketlenir. Her biri kendi lisansı altında dağıtılır; tam lisans metinleri `app/node_modules/<paket>/LICENSE*` altında bulunur.

| Bileşen | Sürüm | Lisans | Kullanım amacı |
| --- | --- | --- | --- |
| [CodeMirror 6](https://codemirror.net/) (`@codemirror/*`, `codemirror`) | 6.x | MIT | Editör |
| [Lezer](https://lezer.codemirror.net/) (`@lezer/highlight`) | 1.x | MIT | Sözdizimi vurgulama |
| [markdown-it](https://github.com/markdown-it/markdown-it) | 15.x | MIT | Markdown → HTML |
| [markdown-it-footnote](https://github.com/markdown-it/markdown-it-footnote) | 4.x | MIT | Dipnotlar |
| [markdown-it-task-lists](https://github.com/revin/markdown-it-task-lists) | 2.x | ISC | Görev listeleri |
| [highlight.js](https://highlightjs.org/) | 11.x | BSD-3-Clause | Kod bloğu vurgulama |
| [Mermaid](https://mermaid.js.org/) | 13.x | MIT | Diyagramlar |
| [esbuild](https://esbuild.github.io/) | 0.28.x | MIT | Paketleme (yalnızca derleme sırasında) |

## Notlar

- **Uygulama simgesi:** `native/make_icon.swift`, derleme sırasında sistemdeki Apple Color Emoji yazı tipini kullanarak 🍑 emojisini bir PNG'ye çizer. Emoji görseli Apple'a aittir ve bu depoda yer almaz; simge her makinede yerel olarak üretilir (`.gitignore`).
- **Swift tarafı:** Uygulama kabuğu yalnızca Apple'ın sistem çatılarını (`AppKit`, `WebKit`, `UniformTypeIdentifiers`) kullanır; üçüncü taraf Swift paketi yoktur.
- **Ağ:** Peach hiçbir sunucuya bağlanmaz; tüm işlemler yerelde yapılır.
