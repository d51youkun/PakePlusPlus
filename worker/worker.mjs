
// PakePlusPlus download / source server (Cloudflare Worker).
// GET /          -> Japanese landing page with direct-download button + build status
// GET /download  -> 302 redirect to latest release IPA
// GET /apps.json -> AltStore / LiveContainer source JSON pointing at latest IPA
const REPO = "d51youkun/PakePlusPlus";
const ICON_URL = "https://raw.githubusercontent.com/d51youkun/PakePlusPlus/main/AppIcon1024.png";
const GH_HEADERS = { "User-Agent": "pakeplusplus-worker", "Accept": "application/vnd.github+json" };

// Last-resort fallback so /download never 503s when the anonymous GitHub
// API rate limit (shared egress IPs) is exhausted.
const FALLBACK_VERSIONS = [{
  version: "1",
  date: "2026-12-01T14:00:43Z",
  downloadURL: "https://github.com/" + REPO + "/releases/download/build-1/PakePlusPlus.ipa",
  size: 295487
}];
const CACHE_KEY = "https://cache.local/pakeplusplus-versions-v1";

async function fetchVersions() {
  // 1) fresh edge cache
  try {
    const hit = await caches.default.match(CACHE_KEY);
    if (hit) return await hit.json();
  } catch (e) {}
  // 2) live GitHub API
  try {
    const res = await fetch("https://api.github.com/repos/" + REPO + "/releases?per_page=100", { headers: GH_HEADERS });
    if (!res.ok) throw new Error("github " + res.status);
    const rels = await res.json();
    const versions = [];
    for (const r of rels) {
      const asset = (r.assets || []).find(a => a.name.toLowerCase().endsWith(".ipa"));
      if (!asset) continue;
      const m = /^build-(\d+)$/.exec(r.tag_name || "");
      versions.push({ version: m ? m[1] : String(r.tag_name), date: r.published_at, downloadURL: asset.browser_download_url, size: asset.size });
    }
    versions.sort((a, b) => (parseInt(b.version, 10) || 0) - (parseInt(a.version, 10) || 0));
    if (versions.length) {
      try {
        await caches.default.put(CACHE_KEY, new Response(JSON.stringify(versions), {
          headers: { "content-type": "application/json", "cache-control": "public, max-age=300" }
        }));
      } catch (e) {}
      return versions;
    }
  } catch (e) {}
  // 3) fallback
  return FALLBACK_VERSIONS;
}

async function fetchBuildStatus() {
  try {
    const res = await fetch("https://api.github.com/repos/" + REPO + "/actions/runs?per_page=10", { headers: GH_HEADERS });
    if (!res.ok) throw new Error("github " + res.status);
    const data = await res.json();
    const runs = (data.workflow_runs || []).filter(r => r.name === "Build IPA");
    if (!runs.length) return { known: false };
    const active = runs.find(r => r.status === "in_progress" || r.status === "queued");
    const latest = runs[0];
    return { known: true, building: !!active, activeRun: active ? active.run_number : null,
             latestRun: latest.run_number, latestConclusion: latest.conclusion, url: (active || latest).html_url };
  } catch (e) { return { known: false }; }
}

async function fetchSemver() {
  try {
    const res = await fetch("https://raw.githubusercontent.com/" + REPO + "/main/VERSION", { headers: GH_HEADERS });
    if (!res.ok) throw new Error("ver");
    const t = (await res.text()).trim();
    return /^\d+\.\d+\.\d+$/.test(t) ? t : "1.0.0";
  } catch (e) { return "1.0.0"; }
}

async function loadData(needStatus) {
  const versions = await fetchVersions();
  const status = needStatus ? await fetchBuildStatus() : { known: false };
  const semver = await fetchSemver();
  return { versions, status, semver, ok: versions.length > 0 };
}

function sourceJson(versions, semver) {
  const latest = versions[0];
  return {
    name: "PakePlusPlus Source",
    identifier: "com.pakeplusplus.source",
    subtitle: "PakePlusPlus の最新ビルドを LiveContainer / AltStore へ",
    iconURL: ICON_URL,
    apps: [{
      name: "PakePlusPlus",
      bundleIdentifier: "com.pakeplusplus.app",
      developerName: "d51youkun",
      version: semver,
      versionDate: latest.date,
      downloadURL: latest.downloadURL,
      size: latest.size,
      iconURL: ICON_URL,
      localizedDescription: "WebサイトやHTMLを iPhone/iPad アプリ化する PakePlus 互換ビルダー。VIP機能も含め全機能が無制限に使えます。\n\nバージョン " + semver + "（build " + latest.version + "）",
      tintColor: "6C4CF1",
      versions: versions.map((v, i) => ({
        version: i === 0 ? semver : v.version,
        date: v.date, downloadURL: v.downloadURL, size: v.size,
        localizedDescription: "build " + v.version
      }))
    }],
    news: []
  };
}

function landingHtml(versions, status, semver) {
  const latest = versions[0];
  const buildLine = !status.known ? "ビルド状況は取得できませんでした。"
    : status.building ? "🔨 現在 build " + status.activeRun + " をビルド中です。"
    : "✅ 最新版は build " + latest.version + "（バージョン " + semver + "）です。";
  return `<!doctype html>
<html lang="ja"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>PakePlusPlus — Webをアプリ化</title>
<style>body{font-family:-apple-system,sans-serif;margin:2em auto;max-width:680px;padding:0 1em;line-height:1.7}
.btn{display:inline-block;background:#6C4CF1;color:#fff;padding:1em 2em;border-radius:14px;text-decoration:none;font-size:1.2em;font-weight:bold}
.card{border:1px solid #ddd;border-radius:12px;padding:1em 1.2em;margin-bottom:1em}
code{background:#f0f0f5;padding:.2em .5em;border-radius:6px;word-break:break-all}</style></head>
<body>
<h1>PakePlusPlus</h1>
<p>Webサイト・単一HTML・distフォルダを iPhone / iPad アプリに変換する、PakePlus 互換のビルダーアプリです。VIP（スポンサー）機能を含む全機能が無制限・無料で使えます。</p>
<div class="card" style="text-align:center">
<p><a class="btn" href="/download">⬇ IPAを直接ダウンロード</a></p>
<p>未署名IPAです。AltStore / SideStore / LiveContainer 等で再署名してインストールしてください（iOS 17+、iPhone / iPad 両対応）。</p>
<p>${buildLine}</p>
</div>
<div class="card"><h2>主な機能</h2><ul>
<li>URL / 単一HTML / distフォルダ からアプリ化、プロジェクト無制限</li>
<li>カスタムアイコン（角丸対応）、スプラッシュ画面（VIP機能）</li>
<li>没入モード、テーマカラー、画面の向き、端末プレビュー（iPhone / iPad / デスクトップ / カスタム）</li>
<li>カスタムUserAgent、カスタムヘッダー、JS / CSS注入、要素フィルタ、jQuery注入</li>
<li>ダウンロード対応、JSブリッジ（window.PakePlus / Tauri互換スタブ）</li>
<li>アプリ内で未署名IPAを直接出力（設定JSONの読み書きにも対応）</li>
<li>非公開プロジェクト（VIP機能）、デバッグコンソール</li>
</ul></div>
<div class="card"><h2>LiveContainer / AltStore ソース</h2>
<p>ソースURL: <code>/apps.json</code></p>
<p><a href="/apps.json">apps.json を開く</a> ／ <a href="https://github.com/${REPO}/releases">GitHub Releases</a> ／ <a href="https://github.com/${REPO}/actions">ビルド状況 (Actions)</a></p></div>
</body></html>`;
}

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    const { versions, status, semver } = await loadData(url.pathname === "/");
    if (!versions.length) {
      return new Response("まだリリースがありません。GitHub Actions のビルド完了をお待ちください。", { status: 503, headers: { "content-type": "text/plain; charset=utf-8" } });
    }
    if (url.pathname === "/download") {
      return Response.redirect(versions[0].downloadURL, 302);
    }
    if (url.pathname === "/apps.json") {
      return new Response(JSON.stringify(sourceJson(versions, semver), null, 2), {
        headers: { "content-type": "application/json; charset=utf-8", "cache-control": "public, max-age=120" }
      });
    }
    return new Response(landingHtml(versions, status, semver), {
      headers: { "content-type": "text/html; charset=utf-8", "cache-control": "public, max-age=120" }
    });
  }
};
