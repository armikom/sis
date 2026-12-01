Vendored from the npm package `zxing-wasm` 3.1.6 (MIT, see LICENSE) — the version `mobile_scanner` 7.5.0 pins:

- `index.js` = `dist/iife/reader/index.js` (unchanged)
- `zxing_reader.wasm` = `dist/reader/zxing_reader.wasm` (unchanged)

`mobile_scanner` uses this reader in browsers without the BarcodeDetector API and would otherwise load both files
from a CDN, which the server's Content-Security-Policy forbids. `lib/features/checkin/web_support_web.dart` loads
`index.js` from here and points the module at the local `.wasm`. Update both files together with the plugin.
