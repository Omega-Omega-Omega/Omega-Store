import SwiftUI

/// Original, offline cover artwork. The drawing never reads the user's location.
struct RouteArtwork: View {
    var body: some View {
        Canvas { context, size in
            let s = max(size.width / 400, size.height / 308)
            context.translateBy(x: (size.width - 400 * s) / 2, y: (size.height - 308 * s) / 2)
            context.scaleBy(x: s, y: s)
            let bounds = CGRect(x: -80, y: -80, width: 560, height: 468)
            func c(_ hex: UInt32) -> Color {
                Color(red: Double(hex >> 16) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
            }
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
            func line(_ points: [CGPoint]) -> Path {
                Path { path in path.addLines(points) }
            }
            func stroke(_ path: Path, _ color: Color, _ width: CGFloat) {
                context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            context.fill(Path(bounds), with: .linearGradient(Gradient(colors: [c(0x071932), c(0x204B72), c(0x24577A)]),
                                                           startPoint: .zero, endPoint: p(368, 308)))
            // Perspective street blocks, parks and a river running under the bridges.
            var grid = context
            grid.translateBy(x: 210, y: 165)
            grid.rotate(by: .degrees(-28))
            grid.scaleBy(x: 1, y: 0.78)
            for i in -13...13 {
                for j in -25...25 {
                    let park = abs(i * 17 + j * 13) % 23 < 2
                    let rect = CGRect(x: CGFloat(i * 32) + 2, y: CGFloat(j * 15) + 1.5, width: 28, height: 12)
                    grid.fill(Path(roundedRect: rect, cornerRadius: 2.5),
                              with: .color(park ? c(0x09866D).opacity(0.82) : c(0x021932).opacity(0.3 + Double(abs(i*37+j*19)%6)*0.045)))
                }
            }
            for i in -4...4 {
                grid.stroke(line([p(CGFloat(i*96), -440),p(CGFloat(i*96),440)]), with: .color(c(0x487594)), lineWidth: 3)
                grid.stroke(line([p(-440, CGFloat(i*75)),p(440,CGFloat(i*75))]), with: .color(c(0x487594)), lineWidth: 2)
            }
            var river = Path()
            river.move(to: p(-50, 224))
            river.addCurve(to: p(258, 162), control1: p(115, 86), control2: p(158, 254))
            river.addCurve(to: p(487, 34), control1: p(316, 126), control2: p(349, 20))
            stroke(river,c(0x12887D),64)
            stroke(river,c(0x0D5D9D),50)
            stroke(river,c(0x0966AD),43)
            var highway = Path()
            highway.move(to: p(72,360))
            highway.addCurve(to: p(261,179), control1: p(92,216), control2: p(235,248))
            highway.addCurve(to: p(380,-25), control1: p(306,53), control2: p(233,106))
            for path in [highway, line([p(90,24), p(270,350)]), line([p(265,-40),p(460,263)])] {
                stroke(path,c(0x0D2238),13)
                stroke(path,c(0x5B809D),9)
                stroke(path,c(0x334C69),1.5)
            }
            var route = Path()
            route.move(to: p(-28,307))
            route.addLine(to: p(92,243))
            route.addQuadCurve(to: p(117,248), control: p(108,234))
            route.addLine(to: p(137,276))
            route.addQuadCurve(to: p(153,281), control: p(143,286))
            route.addLine(to: p(220,245))
            route.addQuadCurve(to: p(224,228), control: p(233,240))
            route.addLine(to: p(207,195))
            route.addQuadCurve(to: p(214,178), control: p(201,185))
            route.addLine(to: p(322,121))
            route.addQuadCurve(to: p(330,98), control: p(337,114))
            route.addLine(to: p(308,57))
            context.drawLayer { glow in
                glow.addFilter(.blur(radius: 9))
                glow.stroke(route, with: .color(c(0x009AFF)), lineWidth: 20)
            }
            stroke(route,c(0x012E96),14)
            stroke(route,c(0x077CFF),10)
            stroke(route,c(0x4BDFFF),5)
            context.fill(Path(bounds), with: .linearGradient(Gradient(colors: [c(0x031128).opacity(0.96),c(0x031128).opacity(0.58),.clear]),
                                                           startPoint: p(54,34), endPoint: p(190,184)))
            func disc(_ center: CGPoint, _ radius: CGFloat, _ color: Color) {
                context.fill(Path(ellipseIn: CGRect(x: center.x-radius, y: center.y-radius, width: 2*radius, height: 2*radius)),
                             with: .color(color))
            }
            let here = p(253,157)
            disc(here,50,c(0x13C3FF).opacity(0.18))
            disc(here,35,c(0x20CAFF).opacity(0.24))
            disc(here,24,.white)
            disc(here,21,c(0x007AFF))
            var arrow = Path()
            arrow.addLines([p(266,150),p(251,170),p(249,159),p(240,152)])
            arrow.closeSubpath()
            context.fill(arrow,with:.color(.white))
            disc(p(308,62),8,.white)
            disc(p(308,62),5,c(0xFF394C))
            var pin = Path()
            pin.move(to: p(308,62))
            pin.addCurve(to: p(287,32), control1: p(304,52), control2: p(287,47))
            pin.addArc(center: p(308,32), radius:21, startAngle:.degrees(180), endAngle:.degrees(360), clockwise:false)
            pin.addCurve(to: p(308,62), control1:p(329,47), control2:p(312,52))
            context.fill(pin, with: .linearGradient(Gradient(colors:[c(0xFF748B), c(0xF51334)]),startPoint:p(308,12),endPoint:p(308,61)))
            disc(p(308,32),8,.white)
        }.accessibilityHidden(true)
    }
}
