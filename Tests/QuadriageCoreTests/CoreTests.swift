import CoreGraphics
import Foundation
import Testing
@testable import QuadriageCore

let area = CGRect(x: 0, y: 0, width: 1600, height: 1000)

@Suite struct QuadrillageTests {
    @Test func defaultsAreValidAndDistinct() {
        #expect(Quadrillage.defaults.map(\.zones.count) == [2, 4, 2, 6, 3, 1, 3])
        #expect(Quadrillage.defaults.allSatisfy { $0.isValid && $0.isEnabled })
        #expect(Set(Quadrillage.defaults.map(\.name)).count == Quadrillage.defaults.count)
    }

    @Test func templatesAreValid() {
        for t in Quadrillage.templates { #expect(t.isValid, "\(t.name)") }
    }

    @Test func mergeNeverCutsAnotherZone() {
        var q = Quadrillage(name: "", columnCount: 3, rowCount: 3)
        q.merge(CellSpan(column: 1, row: 1), CellSpan(column: 2, row: 1))
        q.merge(CellSpan(column: 0, row: 0), CellSpan(column: 1, row: 1))
        #expect(q.zones.contains(CellSpan(column: 0, row: 0, columnSpan: 3, rowSpan: 2)))
        #expect(q.isValid)
    }

    @Test func splitUndoesMerge() {
        let original = Quadrillage.quarters
        var q = original
        q.merge(q.zones[0], q.zones[3])
        #expect(q.zones.count == 1)
        q.split(q.zones[0])
        #expect(q == original)
    }

    @Test func changingCountsKeepsTheGridValid() {
        var q = Quadrillage.templates[5]
        for (c, r) in [(5, 4), (1, 3), (3, 1), (8, 8), (2, 2), (0, 99)] {
            q.setColumnCount(c); q.setRowCount(r)
            #expect(q.isValid)
        }
        #expect(q.columns.count == 1 && q.rows.count == 8)
    }

    @Test func dividersSnapAndStayInBounds() {
        var q = Quadrillage.halves
        q.moveColumnDivider(0, to: 0.66)
        #expect(abs(q.columns[0] - 2.0 / 3) < 1e-9)
        q.moveColumnDivider(0, to: 3)
        #expect(abs(q.columns[0] - 0.95) < 1e-9)
        q.moveColumnDivider(4, to: 0.5)
        #expect(q.isValid)
    }

    @Test func corruptedDataIsRejected() throws {
        let json = #"{"id":"6F0E8A4E-0B1B-4B57-9C5B-0E3C2C7B0001","name":"x","isEnabled":true,"columns":[0.5,0.5],"rows":[1],"zones":[{"column":0,"row":0,"columnSpan":3,"rowSpan":1}]}"#
        #expect(try !JSONDecoder().decode(Quadrillage.self, from: Data(json.utf8)).isValid)
    }
}

@Suite struct GeometryTests {
    @Test func topRightQuarter() {
        let q = Quadrillage.quarters
        let rect = q.normalizedRect(of: q.zones[1])
        #expect(ZoneGeometry.frame(for: rect, in: area, gap: 0) == CGRect(x: 800, y: 500, width: 800, height: 500))
    }

    @Test func gapsAreUniform() {
        let q = Quadrillage.halves
        let l = ZoneGeometry.frame(for: q.normalizedRect(of: q.zones[0]), in: area, gap: 10)
        let r = ZoneGeometry.frame(for: q.normalizedRect(of: q.zones[1]), in: area, gap: 10)
        #expect(l.minX == 10 && r.minX - l.maxX == 10 && area.maxX - r.maxX == 10)
        #expect(l.minY == 10 && area.maxY - l.maxY == 10)
    }

    @Test func thirdsTouchOnOddWidths() {
        let odd = CGRect(x: -1441, y: 25, width: 1441, height: 877)
        let q = Quadrillage(name: "", columnCount: 3, rowCount: 1)
        let f = q.zones.map { ZoneGeometry.frame(for: q.normalizedRect(of: $0), in: odd, gap: 0) }
        #expect(f[0].maxX == f[1].minX && f[1].maxX == f[2].minX)
        #expect(f[0].minX == odd.minX && f[2].maxX == odd.maxX)
    }

    @Test func flipIsItsOwnInverse() {
        let r = CGRect(x: 10, y: -300, width: 200, height: 100)
        #expect(ZoneGeometry.flip(r, primaryHeight: 982).minY == 1182)
        #expect(ZoneGeometry.flip(ZoneGeometry.flip(r, primaryHeight: 982), primaryHeight: 982) == r)
    }

    @Test func oversizedWindowStaysOnScreen() {
        let target = CGRect(x: 1200, y: 0, width: 400, height: 500)
        let f = ZoneGeometry.settle(size: CGSize(width: 600, height: 700), target: target, area: area, gap: 0)
        #expect(f == CGRect(x: 1000, y: 0, width: 600, height: 700))
        #expect(area.contains(f))
    }

    @Test func automaticTilesCoverTheScreen() {
        for n in 1...17 {
            for landscape in [true, false] {
                let tiles = ZoneGeometry.automaticTiles(count: n, landscape: landscape)
                #expect(tiles.count == n)
                #expect(abs(tiles.reduce(0) { $0 + $1.width * $1.height } - 1) < 1e-9)
            }
        }
        #expect(ZoneGeometry.automaticTiles(count: 0).isEmpty)
    }

    @Test func normalizeRoundTrip() {
        let screen = CGRect(x: 1600, y: -200, width: 1000, height: 800)
        let f = CGRect(x: 1700, y: 0, width: 500, height: 400)
        #expect(ZoneGeometry.denormalize(ZoneGeometry.normalize(f, in: screen), in: screen) == f)
    }

    @Test func restoredWindowStaysUnderPointer() {
        let f = ZoneGeometry.restored(size: CGSize(width: 400, height: 300),
                                      from: CGRect(x: 100, y: 100, width: 800, height: 900), pointer: CGPoint(x: 700, y: 990))
        #expect(f == CGRect(x: 400, y: 700, width: 400, height: 300))
    }

    @Test func dragKinds() {
        let a = CGRect(x: 100, y: 100, width: 800, height: 600)
        #expect(DragKind.classify(from: a, to: a) == .still)
        #expect(DragKind.classify(from: a, to: a.offsetBy(dx: 12, dy: 0)) == .move)
        #expect(DragKind.classify(from: a, to: CGRect(x: 100, y: 100, width: 850, height: 600)) == .resize)
        #expect(DragKind.classify(from: a, to: CGRect(x: 60, y: 60, width: 840, height: 640)) == .resize)
        // macOS qui détache une fenêtre d'un bord : taille et position changent ensemble.
        #expect(DragKind.classify(from: a, to: CGRect(x: 230, y: 140, width: 500, height: 400)) == .move)
    }
}

@Suite struct PaletteTests {
    func layout(_ grids: [Quadrillage], _ position: PalettePosition = .top, pointer: CGPoint = .zero) -> PaletteLayout {
        PaletteLayout(quadrillages: grids, area: area, thumbnailWidth: 150, position: position, pointer: pointer)
    }

    @Test func everyZoneIsReachableAtItsCenter() {
        let l = layout(Quadrillage.templates)
        for item in l.items {
            for z in item.zones {
                let p = CGPoint(x: l.frame.minX + z.rect.midX, y: l.frame.maxY - z.rect.midY)
                let s = l.selection(at: p)
                #expect(s?.span == z.span && s?.quadrillageID == item.quadrillage.id)
            }
        }
    }

    @Test func staysOnScreenWithManyGrids() {
        let many = (0..<40).map { Quadrillage(name: "\($0)", columnCount: 3, rowCount: 2) }
        for position in PalettePosition.allCases {
            for pointer in [CGPoint.zero, CGPoint(x: 1600, y: 1000), CGPoint(x: 800, y: 500)] {
                #expect(area.contains(layout(many, position, pointer: pointer).frame))
            }
        }
    }

    @Test func outsideSelectsNothing() {
        #expect(layout(Quadrillage.defaults).selection(at: CGPoint(x: 5, y: 5)) == nil)
    }

    @Test func extendCoversBothZones() {
        let l = layout(Quadrillage.defaults)
        func pick(_ i: Int) -> ZoneSelection {
            let z = l.items[1].zones[i].rect
            return l.selection(at: CGPoint(x: l.frame.minX + z.midX, y: l.frame.maxY - z.midY))!
        }
        #expect(l.extend(pick(0), to: pick(2)).rect == CGRect(x: 0, y: 0, width: 0.5, height: 1))
    }
}
