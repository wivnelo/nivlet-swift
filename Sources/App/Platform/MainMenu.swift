import AppKit

struct MainMenu {
    private let titles: [String: [String: String]]
    private let language: String

    struct Actions {
        let openSettings: Selector
        let checkForUpdates: Selector
        let reload: Selector
        let showConfiguration: Selector
        let openConsole: Selector
        let showHelp: Selector
    }

    init(translationsURL: URL, language: String) {
        titles = (try? Data(contentsOf: translationsURL)).flatMap { try? JSONDecoder().decode([String: [String: String]].self, from: $0) } ?? [:]
        self.language = language
    }

    func build(_ actions: Actions) -> NSMenu {
        let main = NSMenu()
        main.addItem(submenu(appMenu(actions), title: "Nivlet"))
        main.addItem(submenu(fileMenu(actions), title: localized("File")))
        main.addItem(submenu(editMenu(), title: localized("Edit")))
        let window = windowMenu()
        main.addItem(submenu(window, title: localized("Window")))
        NSApp.windowsMenu = window
        let help = NSMenu(title: localized("Help"))
        help.addItem(item("Nivlet Help", actions.showHelp, key: "?"))
        main.addItem(submenu(help, title: localized("Help")))
        NSApp.helpMenu = help
        return main
    }

    private func appMenu(_ actions: Actions) -> NSMenu {
        let menu = NSMenu(title: "Nivlet")
        menu.addItem(item("About Nivlet", #selector(NSApplication.orderFrontStandardAboutPanel(_:))))
        menu.addItem(item("Check for Updates...", actions.checkForUpdates))
        menu.addItem(.separator())
        menu.addItem(item("Settings…", actions.openSettings, key: ","))
        menu.addItem(.separator())
        let services = NSMenu(title: localized("Services"))
        menu.addItem(submenu(services, title: localized("Services")))
        NSApp.servicesMenu = services
        menu.addItem(.separator())
        menu.addItem(item("Hide Nivlet", #selector(NSApplication.hide(_:)), key: "h"))
        menu.addItem(item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), key: "h", modifiers: [.command, .option]))
        menu.addItem(item("Show All", #selector(NSApplication.unhideAllApplications(_:))))
        menu.addItem(.separator())
        menu.addItem(item("Quit Nivlet", #selector(NSApplication.terminate(_:)), key: "q"))
        return menu
    }

    private func fileMenu(_ actions: Actions) -> NSMenu {
        let menu = NSMenu(title: localized("File"))
        menu.addItem(item("Reload Config", actions.reload, key: "R"))
        menu.addItem(item("Open Config", actions.showConfiguration, key: "o"))
        menu.addItem(.separator())
        menu.addItem(item("Console...", actions.openConsole, key: "r"))
        menu.addItem(.separator())
        menu.addItem(item("Page Setup…", #selector(NSApplication.runPageLayout(_:)), key: "P"))
        menu.addItem(item("Print…", #selector(NSWindow.printWindow(_:)), key: "p"))
        return menu
    }

    private func editMenu() -> NSMenu {
        let menu = NSMenu(title: localized("Edit"))
        menu.addItem(item("Undo", Selector(("undo:")), key: "z"))
        menu.addItem(item("Redo", Selector(("redo:")), key: "Z"))
        menu.addItem(.separator())
        menu.addItem(item("Cut", #selector(NSText.cut(_:)), key: "x"))
        menu.addItem(item("Copy", #selector(NSText.copy(_:)), key: "c"))
        menu.addItem(item("Paste", #selector(NSText.paste(_:)), key: "v"))
        menu.addItem(item("Paste and Match Style", #selector(NSTextView.pasteAsPlainText(_:)), key: "V", modifiers: [.command, .option]))
        menu.addItem(item("Delete", #selector(NSText.delete(_:))))
        menu.addItem(item("Select All", #selector(NSText.selectAll(_:)), key: "a"))
        menu.addItem(.separator())
        menu.addItem(submenu(findMenu(), title: localized("Find")))
        menu.addItem(submenu(spellingMenu(), title: localized("Spelling and Grammar")))
        menu.addItem(submenu(substitutionsMenu(), title: localized("Substitutions")))
        menu.addItem(submenu(transformationsMenu(), title: localized("Transformations")))
        menu.addItem(submenu(speechMenu(), title: localized("Speech")))
        return menu
    }

    private func findMenu() -> NSMenu {
        let menu = NSMenu(title: localized("Find"))
        let actions: [(String, NSTextFinder.Action, String, NSEvent.ModifierFlags)] = [
            ("Find…", .showFindInterface, "f", [.command]), ("Find and Replace…", .showReplaceInterface, "f", [.command, .option]),
            ("Find Next", .nextMatch, "g", [.command]), ("Find Previous", .previousMatch, "G", [.command]),
            ("Use Selection for Find", .setSearchString, "e", [.command]),
        ]
        for (title, action, key, modifiers) in actions {
            let entry = item(title, #selector(NSResponder.performTextFinderAction(_:)), key: key, modifiers: modifiers)
            entry.tag = action.rawValue
            menu.addItem(entry)
        }
        menu.addItem(item("Jump to Selection", #selector(NSResponder.centerSelectionInVisibleArea(_:)), key: "j"))
        return menu
    }

    private func spellingMenu() -> NSMenu {
        let menu = NSMenu(title: localized("Spelling"))
        menu.addItem(item("Show Spelling and Grammar", #selector(NSText.showGuessPanel(_:)), key: ":"))
        menu.addItem(item("Check Document Now", #selector(NSText.checkSpelling(_:)), key: ";"))
        menu.addItem(.separator())
        menu.addItem(item("Check Spelling While Typing", #selector(NSTextView.toggleContinuousSpellChecking(_:))))
        menu.addItem(item("Check Grammar With Spelling", #selector(NSTextView.toggleGrammarChecking(_:))))
        menu.addItem(item("Correct Spelling Automatically", #selector(NSTextView.toggleAutomaticSpellingCorrection(_:))))
        return menu
    }

    private func substitutionsMenu() -> NSMenu {
        let menu = NSMenu(title: localized("Substitutions"))
        menu.addItem(item("Show Substitutions", #selector(NSTextView.orderFrontSubstitutionsPanel(_:))))
        menu.addItem(.separator())
        menu.addItem(item("Smart Copy/Paste", #selector(NSTextView.toggleSmartInsertDelete(_:))))
        menu.addItem(item("Smart Quotes", #selector(NSTextView.toggleAutomaticQuoteSubstitution(_:))))
        menu.addItem(item("Smart Dashes", #selector(NSTextView.toggleAutomaticDashSubstitution(_:))))
        menu.addItem(item("Smart Links", #selector(NSTextView.toggleAutomaticLinkDetection(_:))))
        menu.addItem(item("Data Detectors", #selector(NSTextView.toggleAutomaticDataDetection(_:))))
        menu.addItem(item("Text Replacement", #selector(NSTextView.toggleAutomaticTextReplacement(_:))))
        return menu
    }

    private func transformationsMenu() -> NSMenu {
        let menu = NSMenu(title: localized("Transformations"))
        menu.addItem(item("Make Upper Case", #selector(NSResponder.uppercaseWord(_:))))
        menu.addItem(item("Make Lower Case", #selector(NSResponder.lowercaseWord(_:))))
        menu.addItem(item("Capitalize", #selector(NSResponder.capitalizeWord(_:))))
        return menu
    }

    private func speechMenu() -> NSMenu {
        let menu = NSMenu(title: localized("Speech"))
        menu.addItem(item("Start Speaking", #selector(NSTextView.startSpeaking(_:))))
        menu.addItem(item("Stop Speaking", #selector(NSTextView.stopSpeaking(_:))))
        return menu
    }

    private func windowMenu() -> NSMenu {
        let menu = NSMenu(title: localized("Window"))
        menu.addItem(item("Minimize", #selector(NSWindow.performMiniaturize(_:)), key: "m"))
        menu.addItem(item("Zoom", #selector(NSWindow.performZoom(_:))))
        menu.addItem(item("Close", #selector(NSWindow.performClose(_:)), key: "w"))
        menu.addItem(.separator())
        menu.addItem(item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:))))
        return menu
    }

    private func localized(_ title: String) -> String { titles[title]?[language] ?? title }

    private func item(_ title: String, _ action: Selector, key: String = "", modifiers: NSEvent.ModifierFlags = [.command]) -> NSMenuItem {
        let entry = NSMenuItem(title: localized(title), action: action, keyEquivalent: key)
        if !key.isEmpty { entry.keyEquivalentModifierMask = modifiers }
        return entry
    }

    private func submenu(_ menu: NSMenu, title: String) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        entry.submenu = menu
        return entry
    }
}
