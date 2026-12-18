import { cpSync, rmSync, existsSync } from 'node:fs';
import { execSync } from 'node:child_process';
// Rebuild www/ from dist/ (the deployed web build) and copy it into the
// Capacitor iOS project. Run after deploying the web app: npm run sync:ios
if (!existsSync('dist/index.html')) throw new Error('dist/ not found — deploy or copy the web build to dist/ first.');
rmSync('www', { recursive: true, force: true });
cpSync('dist', 'www', { recursive: true });
rmSync('www/_headers', { force: true });
rmSync('www/_redirects', { force: true });
execSync('npx cap copy ios', { stdio: 'inherit' });
console.log('iOS web assets synced.');
