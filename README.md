
# 5 Cards Jay — Flutter WebView Wrapper

This project packages your HTML-based scoring sheet inside a Flutter app using `webview_flutter`.

## Quick Start

1. Ensure Flutter SDK is installed.
2. Create a new Flutter project (platform folders will be generated):
   ```bash
   flutter create five_cards_jay_flutter_webview
   ```
3. Copy the contents of this zip into the new project, overwriting `lib/`, `pubspec.yaml`, and adding the `assets/` folder.
4. Fetch dependencies:
   ```bash
   flutter pub get
   ```
5. Run the app:
   ```bash
   flutter run
   ```

## How CSV Export Works

To enable CSV export from within your Web app, call the JavaScript channel from your HTML/JS:

```html
<script>
  // Example: send a CSV string to Flutter
  function sendCsvToFlutter(csvString) {
    if (window.SaveCSV) {
      window.SaveCSV.postMessage(csvString);
    } else {
      alert('Flutter bridge not ready');
    }
  }
</script>
```

Hook this up to your existing "Export CSV" function by calling `sendCsvToFlutter(csvData)`.

The Flutter app saves the CSV into the app's documents directory and shows a SnackBar with the path. You can then tap **Share CSV** (FAB) to share the file.

## Notes
- JavaScript is enabled with `JavaScriptMode.unrestricted`.
- The HTML file is loaded from a bundled asset at `assets/index.html`.
- Printing (`window.print`) is not natively available inside the WebView. Consider adding a "download PDF" feature in HTML and sending the PDF bytes to Flutter via a channel, or use a Flutter printing plugin.
- If you need to open external links (e.g., help pages), you may intercept them and open with `url_launcher`.

## Customization
- Replace `assets/index.html` with your latest tested HTML if needed.
- Update app icons via `flutter_launcher_icons`.

