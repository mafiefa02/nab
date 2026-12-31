import CoreGraphics
import Testing
@testable import Cuplik

struct DisplayTests {
    let lower = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let upper = CGRect(x: 0, y: 900, width: 1920, height: 1080)

    @Test func theEdgeBetweenStackedDisplaysBelongsToOne() {
        for order in [[lower, upper], [upper, lower]] {
            #expect(order.display(at: CGPoint(x: 700, y: 900)) == lower)
            #expect(order.display(at: CGPoint(x: 700, y: 900.5)) == upper)
            #expect(order.display(at: CGPoint(x: 1700, y: 400)) == lower)
        }
    }

    @Test func onlyAChangeToADisplayInUseMatters() {
        let used = [DisplayShape(frame: lower, scale: 2)]
        #expect(used.stillStands(in: used))
        #expect(used.stillStands(in: [DisplayShape(frame: upper, scale: 1)] + used))
        #expect(!used.stillStands(in: [DisplayShape(frame: lower, scale: 1)]))
        #expect(!used.stillStands(in: [DisplayShape(frame: upper, scale: 2)]))
    }

    @Test func aDraggedTextStaysReachable() {
        let bounds = CGRect(x: 0, y: 0, width: 400, height: 300)
        let far = CGRect(x: -500, y: 900, width: 100, height: 22).reachable(in: bounds)
        #expect(far == CGRect(x: -80, y: 280, width: 100, height: 22))
        let small = CGRect(x: 600, y: -90, width: 8, height: 12).reachable(in: bounds)
        #expect(small == CGRect(x: 392, y: 0, width: 8, height: 12))
        let fine = CGRect(x: 10, y: 10, width: 100, height: 22)
        #expect(fine.reachable(in: bounds) == fine)
    }
}
