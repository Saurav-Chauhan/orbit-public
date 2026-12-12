import fs from "node:fs";
import https from "node:https";

const html = fs.readFileSync(new URL("../install.html", import.meta.url), "utf8");
const manifest = JSON.parse(fs.readFileSync(new URL("../latest.json", import.meta.url), "utf8"));
const request = https.request(
  "https://api.github.com/repos/Saurav-Chauhan/orbit-public/releases?per_page=20",
  {
    headers: {
      "User-Agent": "OrbitReleaseGuideCheck/1",
      "Accept": "application/vnd.github+json",
    },
  },
  (response) => {
    let body = "";
    response.on("data", (chunk) => { body += chunk; });
    response.on("end", () => {
      if (response.statusCode !== 200) throw new Error(`GitHub release lookup failed: ${response.statusCode}`);
      const releases = JSON.parse(body);
      const release = releases.find((entry) => !entry.draft);
      if (!release) throw new Error("No non-draft Orbit releases were found.");
      const version = String(release.tag_name || "").replace(/-test$/, "").replace(/^v/, "");
      if (!html.includes(`Current controlled test · ${version}`)) {
        throw new Error(`install.html is stale; latest public release is ${release.tag_name}.`);
      }
      if (manifest.version !== version || manifest.tag !== release.tag_name) {
        throw new Error(`latest.json is stale; latest public release is ${release.tag_name}.`);
      }
      if (!release.assets.some((asset) => asset.name === `orbit_node-${version}-py3-none-any.whl`)) {
        throw new Error(`Latest release ${release.tag_name} has no portable wheel.`);
      }
      if (!release.assets.some((asset) => asset.name === "orbit-portable.exe")) {
        throw new Error(`Latest release ${release.tag_name} has no Windows portable executable.`);
      }
      if (manifest.portable !== release.assets.find(
        (asset) => asset.name === "orbit-portable.exe"
      ).browser_download_url) {
        throw new Error(`latest.json has the wrong portable executable for ${release.tag_name}.`);
      }
      console.log(`install page matches ${release.tag_name}`);
    });
  },
);
request.on("error", (error) => { throw error; });
request.end();
