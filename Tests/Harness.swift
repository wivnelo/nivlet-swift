import Foundation

var failureCount = 0

func expect(_ condition: @autoclosure () throws -> Bool, _ label: String = "", file: StaticString = #fileID, line: UInt = #line) {
    if (try? condition()) != true {
        failureCount += 1
        print("  FAIL \(file):\(line) \(label)")
    }
}

func expectFailure(_ key: String, file: StaticString = #fileID, line: UInt = #line, _ body: () throws -> Any?) {
    do {
        _ = try body()
        expect(false, "expected failure \(key)", file: file, line: line)
    } catch let failure as Failure {
        expect(failure.key == key, "got \(failure.key), expected \(key)", file: file, line: line)
    } catch {
        expect(false, "unexpected \(error)", file: file, line: line)
    }
}

func suite(_ name: String, _ body: () throws -> Void) {
    let before = failureCount
    do { try body() } catch {
        failureCount += 1
        print("  FAIL thrown \(error)")
    }
    print("\(failureCount == before ? "PASS" : "FAIL") \(name)")
}
