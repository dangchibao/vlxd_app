{{flutter_js}}
{{flutter_build_config}}

async function start() {
  try {
    // Takes a newer release before the app starts; see app-update.js.
    if (await window.vlxdUpdate?.prepare()) return;
  } catch (error) {
    console.warn('Không thể kiểm tra phiên bản mới.', error);
  }
  await _flutter.loader.load();
}

start();
