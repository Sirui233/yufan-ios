// 鱼饭 Scriptable 桌面小组件 · 2×2 方形版（免费方案）
// 1) 把 TOKEN 改成只授权私有摘要仓库的 GitHub Token；真实 Token 只放个人副本，不要提交公开仓库。
// 2) 在 Scriptable 新建脚本并粘贴全部内容；桌面添加 Scriptable 小组件时选 Small / 小尺寸（2×2）。
// 数据仅包含今日热量摘要，不包含食物名称、照片、健康档案或 DeepSeek API Key。

const REPO = "Sirui233/yufan-widget-sync";
const RAW_TOKEN = "__GITHUB_TOKEN__";
// Tolerate accidental whitespace/invisible characters introduced by phone copy & paste.
const TOKEN = String(RAW_TOKEN).replace(/[^A-Za-z0-9_]/g, "");
const SUMMARY_KEY = "yufan.widget.summary.cache.v2";
let lastLoadError = "";

function pad(n) { return String(n).padStart(2, "0"); }
function localToday() {
  const d = new Date();
  return d.getFullYear() + "-" + pad(d.getMonth() + 1) + "-" + pad(d.getDate());
}

async function loadSummary() {
  let cached = null;
  try {
    if (Keychain.contains(SUMMARY_KEY)) cached = JSON.parse(Keychain.get(SUMMARY_KEY));
  } catch (e) {}
  // Never show an old 0% summary as if it were live. Cache is only a short offline fallback.
  let fallback = null;
  if (cached && cached.date === localToday() && cached.updatedAtMs && Date.now() - Number(cached.updatedAtMs) < 10 * 60 * 1000) {
    fallback = cached;
  }
  if (!TOKEN || !TOKEN.startsWith("github_pat_")) {
    lastLoadError = "TOKEN 缺失或格式不对（实际长度 " + TOKEN.length + "，开头 " + TOKEN.slice(0, 11) + "）";
    return fallback;
  }
  if (TOKEN.length < 80) {
    lastLoadError = "TOKEN 不完整（实际长度 " + TOKEN.length + "，开头 " + TOKEN.slice(0, 11) + "）";
    return fallback;
  }
  try {
    const req = new Request("https://api.github.com/repos/" + REPO + "/contents/summary.json?ref=main&t=" + Date.now());
    req.method = "GET";
    req.headers = {
      "Authorization": "Bearer " + TOKEN,
      "Accept": "application/vnd.github.raw+json",
      "Cache-Control": "no-cache, no-store",
      "User-Agent": "YuFan-Scriptable-Widget"
    };
    const raw = await req.loadString();
    const parsed = JSON.parse(raw);
    if (!parsed || typeof parsed.date !== "string" || typeof parsed.percent !== "number") {
      throw new Error("GitHub 返回的不是有效摘要");
    }
    lastLoadError = "";
    Keychain.set(SUMMARY_KEY, JSON.stringify(parsed));
    return parsed;
  } catch (e) {
    lastLoadError = String((e && e.message) ? e.message : e);
    return fallback;
  }
}

function dot(ctx, cx, cy, radius, color) {
  ctx.setFillColor(color);
  ctx.fillEllipse(new Rect(cx - radius, cy - radius, radius * 2, radius * 2));
}

// Draws the square widget's main gauge. The ring shows eaten %, while the centre shows remaining kcal.
function makeCompactRing(summary, fresh) {
  const side = 256;
  const ctx = new DrawContext();
  ctx.size = new Size(side, side);
  ctx.opaque = false;
  ctx.respectScreenScale = true;
  const cx = side / 2;
  const cy = side / 2;
  const radius = side * 0.385;
  const stroke = side * 0.070;
  const steps = 160;
  const track = new Color("#FFFFFF", 0.27);
  const progress = new Color("#FFFFFF", 0.98);
  for (let i = 0; i <= steps; i++) {
    const angle = -Math.PI / 2 + (i / steps) * Math.PI * 2;
    dot(ctx, cx + Math.cos(angle) * radius, cy + Math.sin(angle) * radius, stroke / 2, track);
  }
  const percentValue = fresh ? Number(summary.percent || 0) : 0;
  const p = Math.max(0, Math.min(1, percentValue / 100));
  const filled = Math.round(steps * p);
  for (let i = 0; i <= filled; i++) {
    const angle = -Math.PI / 2 + (i / steps) * Math.PI * 2;
    dot(ctx, cx + Math.cos(angle) * radius, cy + Math.sin(angle) * radius, stroke / 2, progress);
  }

  ctx.setTextAlignedCenter();
  if (fresh) {
    const remaining = Number(summary.remaining || 0);
    const main = String(Math.abs(Math.round(remaining)));
    ctx.setTextColor(new Color("#FFFFFF"));
    ctx.setFont(Font.boldSystemFont(main.length >= 4 ? 66 : 74));
    ctx.drawTextInRect(main, new Rect(0, 76, side, 86));
    ctx.setFont(Font.mediumSystemFont(23));
    ctx.setTextColor(new Color("#FFFFFF", 0.90));
    ctx.drawTextInRect(remaining >= 0 ? "kcal 还能吃" : "kcal 已超出", new Rect(0, 157, side, 36));
  } else {
    ctx.setTextColor(new Color("#FFFFFF"));
    ctx.setFont(Font.boldSystemFont(68));
    ctx.drawTextInRect("--", new Rect(0, 78, side, 80));
    ctx.setFont(Font.mediumSystemFont(23));
    ctx.setTextColor(new Color("#FFFFFF", 0.88));
    ctx.drawTextInRect("打开鱼饭同步", new Rect(0, 158, side, 36));
  }
  return ctx.getImage();
}

function paintBackground(widget) {
  const gradient = new LinearGradient();
  gradient.colors = [new Color("#2B1C27"), new Color("#3A2133"), new Color("#241722")];
  gradient.locations = [0, 0.55, 1];
  gradient.startPoint = new Point(0, 0);
  gradient.endPoint = new Point(1, 1);
  widget.backgroundGradient = gradient;
  widget.refreshAfterDate = new Date(Date.now() + 2 * 60 * 1000);
  widget.url = "yufan://today";
}

async function buildWidget() {
  const widget = new ListWidget();
  paintBackground(widget);
  // Compact 2×2 layout for every family; add this as a Small widget on the Home Screen.
  widget.setPadding(12, 13, 11, 13);
  const summary = await loadSummary();
  const fresh = !!(summary && summary.date === localToday());
  const accent = new Color("#FF9ACB");
  const soft = new Color("#D9BCCD");
  const white = new Color("#F7EAF2");

  const top = widget.addStack();
  top.layoutHorizontally();
  top.centerAlignContent();
  const brand = top.addText("鱼饭 · 今日");
  brand.font = Font.boldSystemFont(11.5);
  brand.textColor = accent;
  top.addSpacer();
  if (fresh) {
    // Keep the percentage as a separate compact label so it never truncates at 0%.
    const pct = top.addText(String(Math.round(Number(summary.percent || 0))) + "%");
    pct.font = Font.boldSystemFont(11.5);
    pct.textColor = white;
    top.addSpacer(3);
  }
  // Official interactive control. A single glyph keeps the native pill as narrow as Scriptable allows.
  // It reloads the widget and reruns this render; the rest of the widget still opens yufan://today.
  top.addRefreshButton("↻");

  widget.addSpacer(2);
  const ringRow = widget.addStack();
  ringRow.layoutHorizontally();
  ringRow.centerAlignContent();
  ringRow.addSpacer();
  const ring = ringRow.addImage(makeCompactRing(summary, fresh));
  ring.imageSize = new Size(102, 102);
  ringRow.addSpacer();
  widget.addSpacer(1);

  const detail = widget.addText(fresh
    ? "已吃 " + Math.round(summary.consumed) + " · 可吃 " + Math.round(summary.allowance)
    : "今日数据未同步");
  detail.font = Font.mediumSystemFont(11);
  detail.textColor = soft;
  detail.centerAlignText();
  detail.lineLimit = 1;
  detail.minimumScaleFactor = 0.72;
  return widget;
}

const widget = await buildWidget();
if (config.runsInWidget) {
  Script.setWidget(widget);
} else {
  if (lastLoadError) {
    const alert = new Alert();
    alert.title = "鱼饭同步诊断";
    alert.message = "读取失败：" + lastLoadError + "\n\n请检查手机网络与脚本里的 TOKEN。GitHub 仓库里的摘要已由鱼饭上传。";
    alert.addAction("知道了");
    await alert.presentAlert();
  }
  // Running inside Scriptable always previews the 2×2 square design.
  await widget.presentSmall();
}
Script.complete();
