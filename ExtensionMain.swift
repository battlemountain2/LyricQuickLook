import Foundation

@_silgen_name("NSExtensionMain")
private func runExtension(_ argc: Int32, _ argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> Int32

@main
struct ExtensionMain {
    static func main() {
        exit(runExtension(CommandLine.argc, CommandLine.unsafeArgv))
    }
}
