import Foundation

enum HookStatus: Equatable {
    case agentMissing, notInstalled, installed, error(String)
    /// Some of it is missing or was changed.
    case incomplete
}

/// Adds and removes Pocket's hook in each agent's own settings.
/// Nothing here runs by itself: only the buttons in Settings call install and remove.
struct HookInstaller {
    /// Tests pass a temporary folder here.
    var home = FileManager.default.homeDirectoryForCurrentUser
    /// Where the two files to install come from. Tests pass the source folder.
    var resources = Bundle.main.resourceURL

    private var script: URL { home.appending(path: ".pocket/bin/pocket-hook.sh") }
    private var openCodePlugin: URL { home.appending(path: ".config/opencode/plugins/pocket-opencode.js") }

    func status(of kind: AgentKind) -> HookStatus {
        guard exists(settingsFolder(of: kind)) else { return .agentMissing }
        do {
            // Agents run the script directly, so it also has to be allowed to run.
            let canRun = FileManager.default.isExecutableFile(atPath: script.path)
            guard let recipe = HookRecipe.recipe(for: kind) else {
                return !exists(openCodePlugin) ? .notInstalled : canRun ? .installed : .incomplete
            }
            let settings = try SettingsFile(home.appending(path: recipe.file)).read()
            let editor = HookEditor(recipe: recipe, kind: kind, script: script.path)
            var without = settings
            guard editor.remove(from: &without), without != settings else { return .notInstalled }
            return editor.isInstalled(in: settings) && canRun ? .installed : .incomplete
        } catch {
            return .error(error.localizedDescription)
        }
    }

    func install(_ kind: AgentKind) throws {
        try copyResource("pocket-hook.sh", to: script, permissions: 0o755)
        guard let recipe = HookRecipe.recipe(for: kind) else {
            return try copyResource("pocket-opencode.js", to: openCodePlugin, permissions: 0o644)
        }
        try edit(recipe, kind) { editor, settings in editor.add(to: &settings) }
    }

    /// Leaves pocket-hook.sh in place, because agents already open keep calling it until they restart.
    func remove(_ kind: AgentKind) throws {
        guard let recipe = HookRecipe.recipe(for: kind) else {
            guard exists(openCodePlugin) else { return }
            try backUpIfEdited(openCodePlugin, "pocket-opencode.js")
            return try FileManager.default.removeItem(at: openCodePlugin)
        }
        let file = home.appending(path: recipe.file)
        guard exists(file) else { return }
        try edit(recipe, kind) { editor, settings in editor.remove(from: &settings) }
        // Pocket made this file, so take it away again. Unless you added something of your own.
        if recipe.isPocketsOwnFile { try SettingsFile(file).removeIfEmpty() }
    }

    /// Brings Pocket's own files up to date after an app update. Only replaces files that are
    /// already installed and that you haven't changed, and never touches an agent's settings.
    /// If it fails, the old ones still work.
    func updateInstalledFiles() {
        updateIfInstalled("pocket-hook.sh", at: script, permissions: 0o755)
        updateIfInstalled("pocket-opencode.js", at: openCodePlugin, permissions: 0o644)
    }

    // MARK: - Steps

    private func updateIfInstalled(_ name: String, at installed: URL, permissions: Int) {
        let files = FileManager.default
        guard exists(installed), let source = resources?.appending(path: name),
              !files.contentsEqual(atPath: source.path, andPath: installed.path),
              [lastInstalled(name), oldLastInstalled(name)].contains(where: { files.contentsEqual(atPath: $0.path, andPath: installed.path) })
        else { return }
        try? copyResource(name, to: installed, permissions: permissions)
    }

    /// `change` returns false when it can't make sense of the settings.
    private func edit(_ recipe: HookRecipe, _ kind: AgentKind, _ change: (HookEditor, inout OrderedJSON) -> Bool) throws {
        let editor = HookEditor(recipe: recipe, kind: kind, script: script.path)
        let file = SettingsFile(home.appending(path: recipe.file))
        try file.edit { settings in
            guard change(editor, &settings) else { throw HookError.unexpectedLayout(file.url.path) }
        }
    }

    private func copyResource(_ name: String, to destination: URL, permissions: Int) throws {
        guard let source = resources?.appending(path: name), exists(source) else { throw HookError.missingFromApp(name) }
        let files = FileManager.default
        try backUpIfEdited(destination, name)
        let new = try Data(contentsOf: source)
        for (file, permissions) in [(destination, permissions), (lastInstalled(name), 0o600)] {
            try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try new.write(to: file, options: .atomic)
            try files.setAttributes([.posixPermissions: permissions], ofItemAtPath: file.path)
        }
        try? files.removeItem(at: oldLastInstalled(name))
    }

    /// A copy of what Pocket last installed, to tell an older version of its file from one you changed.
    private func lastInstalled(_ name: String) -> URL { home.appending(path: ".pocket/last-installed/\(name)") }

    /// Where versions before 0.2.0 kept that copy. Without it they leave the newer file alone, if one is opened again.
    private func oldLastInstalled(_ name: String) -> URL { home.appending(path: ".pocket/installed/\(name)") }

    private func backUpIfEdited(_ file: URL, _ name: String) throws {
        let files = FileManager.default
        let known = [lastInstalled(name), oldLastInstalled(name), resources?.appending(path: name)].compactMap { $0?.path }
        guard exists(file), !known.contains(where: { files.contentsEqual(atPath: $0, andPath: file.path) }) else { return }
        try SettingsFile(file).backUp()
    }

    /// If this folder is there, the agent has been used on this Mac.
    private func settingsFolder(of kind: AgentKind) -> URL {
        home.appending(path: kind == .opencode ? ".config/opencode" : ".\(kind.rawValue)")
    }

    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path) }
}
