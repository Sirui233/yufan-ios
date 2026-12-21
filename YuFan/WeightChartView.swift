import SwiftUI

struct WeightChartView: View {
    let records: [WeightRecord]
    let targetKg: Double?

    var body: some View {
        GeometryReader { _ in
            Canvas { context, size in
                var ctx = context
                draw(context: &ctx, size: size)
            }
        }
        .frame(height: 230)
    }

    private func draw(context: inout GraphicsContext, size: CGSize) {
        let sorted = records.sorted { $0.date < $1.date }
        let w = size.width
        let h = size.height
        guard w > 10, h > 10 else { return }
        guard !sorted.isEmpty else {
            context.draw(Text("还没有体重记录").font(.system(size: 13)).foregroundColor(Theme.sub),
                         at: CGPoint(x: w / 2, y: h / 2))
            return
        }
        let left: CGFloat = 16
        let right: CGFloat = 20
        let top: CGFloat = 42
        let bottom: CGFloat = h - 30
        let plotW = w - left - right
        let plotH = bottom - top
        guard plotW > 10, plotH > 10 else { return }

        var values = sorted.map { $0.weightKg }
        if let t = targetKg, t.isFinite { values.append(t) }
        var lo = values.min() ?? 0
        var hi = values.max() ?? 1
        if hi - lo < 1 { lo -= 1; hi += 1 }
        let pad = max(1.0, (hi - lo) * 0.15)
        lo -= pad
        hi += pad
        let span = max(0.1, hi - lo)

        func yPos(_ value: Double) -> CGFloat {
            bottom - CGFloat((value - lo) / span) * plotH
        }

        for i in 0..<4 {
            let y = top + plotH * CGFloat(i) / 3.0
            var grid = Path()
            grid.move(to: CGPoint(x: left, y: y))
            grid.addLine(to: CGPoint(x: w - right, y: y))
            context.stroke(grid, with: .color(Theme.borderSoft.opacity(0.75)), lineWidth: 1)
        }

        if let t = targetKg, t.isFinite, t >= lo, t <= hi {
            let y = yPos(t)
            var dash = Path()
            dash.move(to: CGPoint(x: left, y: y))
            dash.addLine(to: CGPoint(x: w - right, y: y))
            context.stroke(dash, with: .color(Theme.confMidTitle), style: StrokeStyle(lineWidth: 1.6, dash: [6, 5]))
            context.draw(Text("目标 \(fmt1(t)) kg").font(.system(size: 11, weight: .medium)).foregroundColor(Theme.confMidTitle),
                         at: CGPoint(x: w - right, y: y - 5), anchor: .bottomTrailing)
        }

        let n = sorted.count
        var pts: [CGPoint] = []
        for (i, rec) in sorted.enumerated() {
            let x: CGFloat
            if n == 1 { x = left + plotW / 2 }
            else { x = left + plotW * CGFloat(i) / CGFloat(n - 1) }
            pts.append(CGPoint(x: x, y: yPos(rec.weightKg)))
        }

        if pts.count >= 2 {
            var line = Path()
            line.move(to: pts[0])
            if pts.count == 2 {
                line.addLine(to: pts[1])
            } else {
                for i in 1..<(pts.count - 1) {
                    let cur = pts[i]
                    let next = pts[i + 1]
                    let mid = CGPoint(x: (cur.x + next.x) / 2, y: (cur.y + next.y) / 2)
                    line.addQuadCurve(to: mid, control: cur)
                }
                if let last = pts.last { line.addLine(to: last) }
            }
            var area = line
            if let last = pts.last, let first = pts.first {
                area.addLine(to: CGPoint(x: last.x, y: bottom))
                area.addLine(to: CGPoint(x: first.x, y: bottom))
                area.closeSubpath()
            }
            context.fill(area, with: .linearGradient(
                Gradient(colors: [Theme.pink.opacity(0.34), Theme.pink.opacity(0.0)]),
                startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: bottom)))
            context.stroke(line, with: .color(Theme.pink), style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
        }

        for (i, p) in pts.enumerated() {
            let latest = i == pts.count - 1
            let outer = CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)
            let inner = CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)
            context.fill(Path(ellipseIn: outer), with: .color(latest ? Theme.pink : Theme.surface))
            context.stroke(Path(ellipseIn: outer), with: .color(latest ? Theme.surface : Theme.pink), lineWidth: 2.4)
            if latest {
                context.fill(Path(ellipseIn: inner), with: .color(Theme.surface))
                let label = fmt1(sorted[i].weightKg)
                let bubbleW: CGFloat = max(54, CGFloat(label.count) * 7 + 24)
                let bubbleRect = CGRect(x: p.x - bubbleW / 2, y: p.y - 45, width: bubbleW, height: 27)
                context.fill(Path(roundedRect: bubbleRect, cornerRadius: 13.5), with: .color(Theme.pink))
                context.draw(Text(label).font(.system(size: 12, weight: .bold)).foregroundColor(.white),
                             at: CGPoint(x: p.x, y: p.y - 31.5))
            }
        }

        let dateFont = Font.system(size: 11)
        let firstLabel = String(sorted.first?.date.suffix(5) ?? "").replacingOccurrences(of: "-", with: "/")
        context.draw(Text(firstLabel).font(dateFont).foregroundColor(Theme.sub),
                     at: CGPoint(x: pts.first?.x ?? left, y: h - 10))
        if pts.count > 1 {
            let lastLabel = String(sorted.last?.date.suffix(5) ?? "").replacingOccurrences(of: "-", with: "/")
            context.draw(Text(lastLabel).font(dateFont).foregroundColor(Theme.sub),
                         at: CGPoint(x: pts.last?.x ?? (w - right), y: h - 10), anchor: .trailing)
        }
    }
}
