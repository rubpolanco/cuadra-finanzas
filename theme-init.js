'use strict';
/* Runs synchronously in <head> so the correct theme paints on first frame. */
(function () {
  try {
    var params = new URLSearchParams(location.search);
    var choice = params.get('theme') || localStorage.getItem('cuadra-theme') || 'system';
    var theme = choice === 'amoled' ? 'amoled' : (choice === 'dark' || (choice === 'system' && window.matchMedia('(prefers-color-scheme: dark)').matches) ? 'dark' : 'light');
    document.documentElement.dataset.theme = theme;
    document.documentElement.style.colorScheme = theme === 'light' ? 'light' : 'dark';
  } catch (error) { /* default light theme tokens apply */ }
})();
