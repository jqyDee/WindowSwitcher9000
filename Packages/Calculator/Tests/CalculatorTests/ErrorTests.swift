import Testing
@testable import Calculator

@Suite("Rejected input")
struct ErrorTests {
    @Test("Only . is a decimal separator", arguments: [
        Failure("3,5", .unexpectedCharacter(",")), Failure("1,000", .unexpectedCharacter(",")),
        Failure("sqrt(2,3)", .unexpectedCharacter(",")), Failure(",5", .unexpectedCharacter(",")),
    ])
    func commas(_ f: Failure) { expectFailure(f) }

    @Test(arguments: [
        Failure("1.2.3", .invalidNumber("1.2.3")), Failure(".", .invalidNumber(".")), Failure("1..2", .invalidNumber("1..2")),
        Failure("1 . 5", .invalidNumber(".")),
    ])
    func malformedNumbers(_ f: Failure) { expectFailure(f) }

    @Test(arguments: [
        Failure("1 & 2", .unexpectedCharacter("&")), Failure("2×3", .unexpectedCharacter("×")),
        Failure("6÷2", .unexpectedCharacter("÷")), Failure("2²", .unexpectedCharacter("²")),
        Failure("x=2", .unexpectedCharacter("=")), Failure("1=1", .unexpectedCharacter("=")),
        Failure("π", .unexpectedCharacter("π")), Failure("$1", .unexpectedCharacter("$")),
        Failure("٣", .unexpectedCharacter("٣")),
    ])
    func unknownCharacters(_ f: Failure) { expectFailure(f) }

    @Test("Incomplete input, as while typing", arguments: [
        Failure("", .unexpectedEnd), Failure("   ", .unexpectedEnd), Failure("1+", .unexpectedEnd),
        Failure("12*(", .unexpectedEnd), Failure("(1+2", .unexpectedEnd), Failure("-", .unexpectedEnd),
        Failure("2^", .unexpectedEnd), Failure("sqrt", .unexpectedEnd), Failure("sqrt(", .unexpectedEnd),
        Failure("sqrt(4", .unexpectedEnd), Failure("(", .unexpectedEnd),
    ])
    func incomplete(_ f: Failure) { expectFailure(f) }

    @Test(arguments: [
        Failure("1+2)", .unexpectedToken(")")), Failure(")", .unexpectedToken(")")), Failure("()", .unexpectedToken(")")),
        Failure("*2", .unexpectedToken("*")), Failure("2**3", .unexpectedToken("*")), Failure("2^^3", .unexpectedToken("^")),
        Failure("2 3", .unexpectedToken("3")), Failure("(1)2", .unexpectedToken("2")), Failure("pi2", .unexpectedToken("2")),
        Failure("sqrt 4", .unexpectedToken("4")), Failure("sin30", .unexpectedToken("30")),
        Failure("sqrt()", .unexpectedToken(")")), Failure("1e3", .unexpectedToken("3")), Failure("/", .unexpectedToken("/")),
    ])
    func misplacedTokens(_ f: Failure) { expectFailure(f) }

    @Test(arguments: [
        Failure("foo", .unknownIdentifier("foo")), Failure("pie", .unknownIdentifier("pie")),
        Failure("sinx", .unknownIdentifier("sinx")), Failure("2x", .unknownIdentifier("x")),
        Failure("max(1)", .unknownIdentifier("max")),
    ])
    func unknownNames(_ f: Failure) { expectFailure(f) }

    @Test("Division by zero", arguments: [
        Failure("1/0", .divisionByZero), Failure("-1/0", .divisionByZero), Failure("0/0", .divisionByZero),
        Failure("7%0", .divisionByZero), Failure("0^-1", .divisionByZero), Failure("1/(1-1)", .divisionByZero),
        Failure("0*(1/0)", .divisionByZero), Failure("sqrt(1/0)", .divisionByZero),
    ])
    func divisionByZero(_ f: Failure) { expectFailure(f) }

    @Test("Values outside a function's domain", arguments: [
        Failure("sqrt(-1)", .undefined("sqrt")), Failure("ln(0)", .undefined("ln")), Failure("ln(-1)", .undefined("ln")),
        Failure("log(0)", .undefined("log")), Failure("tan(90)", .undefined("tan")), Failure("asin(2)", .undefined("asin")),
        Failure("acos(-1.5)", .undefined("acos")), Failure("(-8)^(1/3)", .undefined("^")),
        Failure("1+sqrt(-4)*2", .undefined("sqrt")),
    ])
    func undefined(_ f: Failure) { expectFailure(f) }

    @Test("Results too large", arguments: [
        Failure("10^400", .overflow), Failure("10^300*10^300", .overflow), Failure("10^308+10^308", .overflow),
        Failure("10^300/10^-300", .overflow), Failure("-10^308-10^308", .overflow), Failure("2(10^308*10)", .overflow),
        Failure("10^308 10", .unexpectedToken("10")),
    ])
    func overflow(_ f: Failure) { expectFailure(f) }

    @Test("A syntax error wins over a math error", arguments: [
        Failure("1/0+", .unexpectedEnd), Failure("sqrt(-1", .unexpectedEnd), Failure("1/0 foo", .unknownIdentifier("foo")),
        Failure("1/0)", .unexpectedToken(")")), Failure("ln(0) 2", .unexpectedToken("2")),
        Failure("1/0,5", .unexpectedCharacter(",")),
    ])
    func syntaxBeforeMath(_ f: Failure) { expectFailure(f) }

    @Test func mathErrorsAreTold() {
        #expect([MathError.divisionByZero, .undefined("sqrt"), .overflow].allSatisfy { $0.isMathError })
        #expect(![MathError.unexpectedEnd, .unexpectedCharacter(","), .unknownIdentifier("x"), .noPreviousResult,
                  .invalidNumber("1..2"), .unexpectedToken(")")].contains { $0.isMathError })
        #expect(MathError.undefined("sqrt").message == "sqrt is undefined here")
    }

    @Test func ansWithoutPreviousResult() {
        expectFailure(Failure("ans", .noPreviousResult))
        expectFailure(Failure("1+ans", .noPreviousResult))
    }

    @Test("Every error has a readable message")
    func messages() {
        let errors: [MathError] = [
            .unexpectedCharacter(","), .invalidNumber("1.2.3"), .unexpectedEnd, .unexpectedToken(")"),
            .unknownIdentifier("foo"), .noPreviousResult, .divisionByZero, .undefined("ln"), .overflow,
        ]
        for error in errors { #expect(!error.message.isEmpty) }
        #expect(MathError.unexpectedCharacter(",").message == "Unexpected character ','")
    }
}
