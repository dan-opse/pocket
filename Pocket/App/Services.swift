import Foundation

/// The app's long-lived parts, made once and shared by every view.
final class Services {
    let settings: AppSettings
    let nowPlaying: NowPlayingService
    let audio: AudioLevels
    let agents: AgentMonitor
    let updater: AppUpdater

    init(
        settings: AppSettings = AppSettings(),
        nowPlaying: NowPlayingService = NowPlayingService(),
        audio: AudioLevels = AudioLevels(),
        agents: AgentMonitor = AgentMonitor(),
        updater: AppUpdater = AppUpdater()
    ) {
        self.settings = settings
        self.nowPlaying = nowPlaying
        self.audio = audio
        self.agents = agents
        self.updater = updater
    }
}
