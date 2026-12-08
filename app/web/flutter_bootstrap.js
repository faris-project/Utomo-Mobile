{{flutter_js}}
{{flutter_build_config}}

// Indikator #muat di index.html dibuang setelah engine siap, tepat sebelum frame pertama.
_flutter.loader.load({
  onEntrypointLoaded: async function (engineInitializer) {
    const runner = await engineInitializer.initializeEngine();
    document.getElementById('muat')?.remove();
    await runner.runApp();
  },
});
