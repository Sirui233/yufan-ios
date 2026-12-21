// 鱼饭 Scriptable 桌面小组件（免费方案）
// 1) 把下面的 REPO / TOKEN 改成你自己的私有摘要仓库和只授权该仓库的 GitHub Token。
// 2) 在 Scriptable 新建脚本并粘贴本文件全部内容；桌面添加 Scriptable 小组件并选择本脚本。
// 数据仅包含今日热量摘要，不包含食物名称、照片、健康档案或 DeepSeek API Key。

const REPO = "Sirui233/yufan-widget-sync";
const TOKEN = "__GITHUB_TOKEN__"; // 仅用于读取该私有仓库，切勿提交真实 Token 到公开仓库
const SUMMARY_KEY = "yufan.widget.summary.cache";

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
  if (!TOKEN || TOKEN === "__GITHUB_TOKEN__") return cached;
  try {
    const req = new Request("https://api.github.com/repos/" + REPO + "/contents/summary.json?ref=main&t=" + Date.now());
    req.method = "GET";
    req.headers = {
      "Authorization": "Bearer " + TOKEN,
      "Accept": "application/vnd.github.raw+json",
      "User-Agent": "YuFan-Scriptable-Widget"
    };
    req.timeoutInterval = 15;
    const raw = await req.loadString();
    if (req.response && req.response.statusCode === 200) {
      const parsed = JSON.parse(raw);
      Keychain.set(SUMMARY_KEY, JSON.stringify(parsed));
      return parsed;
    }
  } catch (e) {}
  return cached;
}

function dot(ctx, cx, cy, radius, color) {
  ctx.setFillColor(color);
  ctx.fillEllipse(new Rect(cx - radius, cy - radius, radius * 2, radius * 2));
}

function makeRing(percentValue) {
  const side = 256;
  const ctx = new DrawContext();
  ctx.size = new Size(side, side);
  ctx.opaque = false;
  const cx = side / 2;
  const cy = side / 2;
  const radius = side * 0.365;
  const stroke = side * 0.072;
  const steps = 150;
  const track = new Color("#FFFFFF", 0.28);
  const progress = new Color("#FFFFFF", 0.98);
  for (let i = 0; i <= steps; i++) {
    const angle = -Math.PI / 2 + (i / steps) * Math.PI * 2;
    dot(ctx, cx + Math.cos(angle) * radius, cy + Math.sin(angle) * radius, stroke / 2, track);
  }
  const p = Math.max(0, Math.min(1, Number(percentValue || 0) / 100));
  const filled = Math.round(steps * p);
  for (let i = 0; i <= filled; i++) {
    const angle = -Math.PI / 2 + (i / steps) * Math.PI * 2;
    dot(ctx, cx + Math.cos(angle) * radius, cy + Math.sin(angle) * radius, stroke / 2, progress);
  }
  ctx.setTextAlignedCenter();
  ctx.setTextColor(new Color("#FFFFFF"));
  ctx.setFont(Font.boldSystemFont(62));
  ctx.drawTextInRect(String(Math.round(Number(percentValue || 0))) + "%", new Rect(0, 82, side, 78));
  ctx.setFont(Font.mediumSystemFont(25));
  ctx.setTextColor(new Color("#FFFFFF", 0.88));
  ctx.drawTextInRect("已吃", new Rect(0, 163, side, 40));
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
  const summary = await loadSummary();
  const fresh = summary && summary.date === localToday();
  const accent = new Color("#FF9ACB");
  const soft = new Color("#D9BCCD");
  const white = new Color("#F7EAF2");

  if (config.widgetFamily === "small") {
    widget.setPadding(15, 15, 14, 15);
    const brand = widget.addText("鱼饭 · 今日");
    brand.font = Font.boldSystemFont(12);
    brand.textColor = accent;
    widget.addSpacer(7);
    if (fresh) {
      const remaining = Number(summary.remaining || 0);
      const title = widget.addText(remaining >= 0 ? "还能吃" : "已超出");
      title.font = Font.mediumSystemFont(12);
      title.textColor = soft;
      widget.addSpacer(1);
      const value = widget.addText(String(Math.abs(Math.round(remaining))) + " kcal");
      value.font = Font.boldSystemFont(28);
      value.textColor = white;
      value.minimumScaleFactor = 0.7;
      value.lineLimit = 1;
      widget.addSpacer(4);
      const detail = widget.addText("已吃 " + Math.round(summary.consumed) + " / " + Math.round(summary.allowance));
      detail.font = Font.mediumSystemFont(11);
      detail.textColor = soft;
    } else {
      const value = widget.addText("--");
      value.font = Font.boldSystemFont(34);
      value.textColor = white;
      widget.addSpacer(4);
      const detail = widget.addText("打开鱼饭同步今日数据");
      detail.font = Font.mediumSystemFont(11);
      detail.textColor = soft;
      detail.lineLimit = 2;
    }
    return widget;
  }

  // Medium (and large fallback): left numbers, right progress ring.
  widget.setPadding(17, 18, 15, 14);
  const row = widget.addStack();
  row.layoutHorizontally();
  row.centerAlignContent();
  const left = row.addStack();
  left.layoutVertically();
  left.size = new Size(170, 0);
  const brand = left.addText("鱼饭 · 今日");
  brand.font = Font.boldSystemFont(12);
  brand.textColor = accent;
  left.addSpacer(5);
  if (fresh) {
    const remaining = Number(summary.remaining || 0);
    const title = left.addText(remaining >= 0 ? "今天还能吃" : "今天已超出");
    title.font = Font.mediumSystemFont(12);
    title.textColor = soft;
    left.addSpacer(1);
    const numberLine = left.addStack();
    numberLine.layoutHorizontally();
    numberLine.bottomAlignContent();
    const value = numberLine.addText(String(Math.abs(Math.round(remaining))));
    value.font = Font.boldSystemFont(36);
    value.textColor = white;
    numberLine.addSpacer(4);
    const unit = numberLine.addText("kcal");
    unit.font = Font.boldSystemFont(12);
    unit.textColor = white;
    left.addSpacer(5);
    const detail = left.addText("已吃 " + Math.round(summary.consumed) + " / 可吃 " + Math.round(summary.allowance) + " kcal");
    detail.font = Font.mediumSystemFont(11);
    detail.textColor = soft;
    detail.minimumScaleFactor = 0.75;
    detail.lineLimit = 1;
    row.addSpacer(4);
    const ring = row.addImage(makeRing(summary.percent));
    ring.imageSize = new Size(108, 108);
  } else {
    const title = left.addText("今日数据未同步");
    title.font = Font.boldSystemFont(20);
    title.textColor = white;
    left.addSpacer(5);
    const hint = left.addText("打开鱼饭并保存同步设置");
    hint.font = Font.mediumSystemFont(12);
    hint.textColor = soft;
    row.addSpacer(4);
    const ring = row.addImage(makeRing(0));
    ring.imageSize = new Size(108, 108);
  }
  return widget;
}

const widget = await buildWidget();
if (config.runsInWidget) {
  Script.setWidget(widget);
} else {
  if (config.widgetFamily === "small") await widget.presentSmall();
  else await widget.presentMedium();
}
Script.complete();
