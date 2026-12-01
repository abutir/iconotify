import Foundation

if let bundleId = Bundle.main.bundleIdentifier {
    if bundleId == Paths.mainBundleId {
        MainApp.run()
    }
    if bundleId.hasPrefix(Paths.helperBundlePrefix) && bundleId.count > Paths.helperBundlePrefix.count {
        exit(Helper.run(arguments: Array(CommandLine.arguments.dropFirst())))
    }
}

exit(Cli.run(arguments: Array(CommandLine.arguments.dropFirst())))
