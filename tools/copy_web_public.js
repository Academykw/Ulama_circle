/**
 * Copies the hand-written static pages in web_public/ into build/web/ so they
 * ship alongside the Flutter admin web build.
 *
 * `flutter build web` wipes build/web on every run, deleting these pages. This
 * script restores them and is wired as a Firebase Hosting `predeploy` hook in
 * firebase.json, so `firebase deploy --only hosting` always publishes them.
 *
 * Static pages served: privacy.html, delete-account.html, lecture.html
 * (deep-link landing), .well-known/assetlinks.json (Android App Links) and
 * app-ads.txt (AdMob verification).
 *
 * NOTE: app-ads.txt MUST be reachable as plain text at the domain root. The
 * catch-all rewrite in firebase.json ("**" -> /index.html) otherwise answers
 * /app-ads.txt with the Flutter index.html at HTTP 200, which AdMob reads as a
 * malformed file rather than a missing one. Firebase serves real static files
 * before applying rewrites, so shipping the file here is what fixes it.
 */
const fs = require("fs");
const path = require("path");

const root = path.resolve(__dirname, "..");
const src = path.join(root, "web_public");
const dest = path.join(root, "build", "web");

function copyDir(from, to) {
  fs.mkdirSync(to, { recursive: true });
  for (const entry of fs.readdirSync(from, { withFileTypes: true })) {
    const s = path.join(from, entry.name);
    const d = path.join(to, entry.name);
    if (entry.isDirectory()) {
      copyDir(s, d);
    } else {
      fs.copyFileSync(s, d);
      console.log("  copied", path.relative(root, d));
    }
  }
}

if (!fs.existsSync(src)) {
  console.error("web_public/ not found — nothing to copy.");
  process.exit(1);
}
console.log("Copying static pages from web_public/ into build/web/ ...");
copyDir(src, dest);
console.log("Static pages ready.");
