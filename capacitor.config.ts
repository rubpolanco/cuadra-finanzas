import type { CapacitorConfig } from '@capacitor/cli';

const config: CapacitorConfig = {
  appId: 'com.techconnectdr.cuadra',
  appName: 'Cuadra',
  webDir: 'www',
  backgroundColor: '#06162f',
  ios: {
    // The web app owns safe-area handling via viewport-fit=cover + env() insets.
    contentInset: 'never',
    allowsLinkPreview: false,
    scrollEnabled: true,
  },
  plugins: {
    SplashScreen: {
      launchShowDuration: 2000,
      backgroundColor: '#06162f',
      showSpinner: false,
      splashFullScreen: true,
      splashImmersive: true,
    },
    StatusBar: {
      style: 'LIGHT',
      backgroundColor: '#06162f',
    },
  },
};

export default config;
