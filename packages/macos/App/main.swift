import AppKit

if CommandLineInterface.isRequested { CommandLineInterface.run() }

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.run()
