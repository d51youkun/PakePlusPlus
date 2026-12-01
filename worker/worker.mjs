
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
  version: "8",
  date: "2026-12-01T14:28:00Z",
  downloadURL: "https://github.com/" + REPO + "/releases/download/build-8/PakePlusPlus.ipa",
  size: 349085
}];
const CACHE_KEY = "https://cache.local/pakeplusplus-versions-v3";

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
<style>
body{font-family:-apple-system,sans-serif;margin:0 auto;max-width:680px;padding:1.2em 1em 2em;line-height:1.75;color:#111;background:#fff}
h1{font-size:2em;margin:.4em 0 .2em;border-left:10px solid #5B21B6;padding-left:.4em;color:#111}
h2{margin:.2em 0 .5em;font-size:1.25em;color:#111}
p,li{color:#111}
.btn{display:inline-block;background:#5B21B6;color:#fff;padding:1em 2.2em;border-radius:14px;text-decoration:none;font-size:1.25em;font-weight:800;box-shadow:0 4px 14px rgba(91,33,182,.35)}
.card{border:3px solid #111;border-radius:14px;padding:1em 1.2em;margin-bottom:1em}
.card-dl{border-color:#5B21B6;background:#EDE9FE;text-align:center}
.card-feat{border-color:#0369A1;background:#E0F2FE}
.card-src{border-color:#15803D;background:#DCFCE7}
.tag{display:inline-block;color:#fff;font-weight:800;border-radius:8px;padding:.05em .6em;margin-right:.4em}
code{background:#111;color:#fff;padding:.25em .6em;border-radius:6px;word-break:break-all;font-size:1.05em}
a{color:#1D4ED8;font-weight:700}
.small{font-size:.92em}
</style></head>
<body>
<h1>PakePlusPlus</h1>
<p><b>Webサイト・単一HTML・distフォルダを iPhone / iPad アプリに変換する</b>、PakePlus 互換のビルダーアプリです。VIP（スポンサー）機能を含む全機能が無制限・無料で使えます。</p>
<div class="card card-dl">
<p><a class="btn" href="/download">⬇ IPAを直接ダウンロード</a></p>
<p><b>未署名IPA</b>です。AltStore / SideStore / LiveContainer 等で再署名してインストールしてください（iOS 17+、iPhone / iPad 両対応）。</p>
<p><b>${buildLine}</b></p>
</div>
<div class="card card-feat"><h2>🟦 主な機能</h2><ul>
<li><span class="tag" style="background:#2563EB">URL</span><span class="tag" style="background:#EA580C">HTML</span><span class="tag" style="background:#16A34A">dist</span> 3つの形式からアプリ化、プロジェクト無制限。<b>HTMLファイルはそのままIPAにできます</b></li>
<li>カスタムアイコン（角丸対応）、スプラッシュ画面（VIP機能）</li>
<li>没入モード、テーマカラー、画面の向き、端末プレビュー（iPhone / iPad / デスクトップ / カスタム）</li>
<li>カスタムUserAgent、カスタムヘッダー、JS / CSS注入、要素フィルタ、jQuery注入</li>
<li><b>JSプリセット</b>：広告ブロック、日本からアクセス偽装（言語・タイムゾーン・位置情報）、ダークモード、文字拡大</li>
<li>ダウンロード対応、JSブリッジ（window.PakePlus / Tauri互換スタブ）</li>
<li>アプリ内で未署名IPAを直接出力（設定JSONの読み書きにも対応）</li>
<li>非公開プロジェクト（VIP機能）、デバッグコンソール</li>
</ul></div>
<div class="card card-src"><h2>🟩 LiveContainer / AltStore ソース</h2>
<p>下のURLをそのまま LiveContainer や AltStore のソースに追加してください：</p>
<p><code>https://pakeplusplus.by-youhei.workers.dev/apps.json</code></p>
<p><a href="/apps.json">apps.json を開く</a> ／ <a href="https://github.com/${REPO}/releases">GitHub Releases</a> ／ <a href="https://github.com/${REPO}/actions">ビルド状況 (Actions)</a></p>
<p class="small">ソースを追加すれば、以後は LiveContainer / AltStore 側から直接インストール・更新できます。</p></div>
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
