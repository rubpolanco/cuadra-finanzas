'use strict';
/* Native bridge: active only inside the Capacitor shell, no-op on the web. */
(function () {
  const cap = window.Capacitor;
  if (!cap || typeof cap.isNativePlatform !== 'function' || !cap.isNativePlatform()) return;
  const P = cap.Plugins || {};
  const hideSplash = () => { try { void P.SplashScreen?.hide({ fadeInDuration: 300 }); } catch (e) { /* already hidden */ } };
  if (document.readyState === 'complete') setTimeout(hideSplash, 400);
  else window.addEventListener('load', () => setTimeout(hideSplash, 400));
  setTimeout(hideSplash, 3500); // safety net if load already fired
  try { P.App?.addListener?.('appStateChange', ({ isActive }) => { if (isActive) window.dispatchEvent(new Event('cuadra:resume')); }); } catch (e) { /* plugin unavailable */ }
  window.cuadraNative = {
    platform: typeof cap.getPlatform === 'function' ? cap.getPlatform() : 'native',
    haptic: () => { try { void P.Haptics?.impact({ style: 'LIGHT' }); } catch (e) { /* no-op */ } },
    syncStatusBar: theme => {
      try {
        void P.StatusBar?.setStyle({ style: theme === 'light' ? 'DARK' : 'LIGHT' });
        void P.StatusBar?.setBackgroundColor({ color: theme === 'amoled' ? '#000000' : '#06162f' });
      } catch (e) { /* no-op */ }
    },
    shareFile: async (filename, text) => {
      if (!P.Filesystem || !P.Share) return false;
      const written = await P.Filesystem.writeFile({ path: filename, data: text, directory: 'CACHE', encoding: 'utf8' });
      await P.Share.share({ title: filename, files: [written.uri] });
      return true;
    },
    scheduleReminders: async items => {
      if (!P.LocalNotifications || !items?.length) return false;
      const perm = await P.LocalNotifications.requestPermissions();
      if (perm.receive !== 'granted') return false;
      const pending = await P.LocalNotifications.getPending();
      if (pending.notifications.length) await P.LocalNotifications.cancel({ notifications: pending.notifications });
      await P.LocalNotifications.schedule({ notifications: items.map((item, index) => ({ id: 1000 + index, title: item.title, body: item.body, schedule: { at: new Date(item.at), allowWhileIdle: true } })) });
      return true;
    },
  };
  window.cuadraNative.syncStatusBar(document.documentElement.dataset.theme || 'light');
  window.dispatchEvent(new Event('cuadra:native-ready'));
})();
