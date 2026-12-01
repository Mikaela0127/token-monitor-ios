import Observation

// The contract between the app's screens and its data layer. Port of the Android
// `UiState`, `Tab`, `ConnectResult` and `LinkPairResult` (ui/RemoteViewModel.kt,
// data/HubRepository.kt, data/HubLink.kt). Screens read `state` and call the actions;
// they never touch the network or the credential store directly.

/// Bottom navigation tabs.
public enum RemoteTab: Int, Sendable, Hashable, CaseIterable {
    case home
    case tools
    case models
    case analysis
}

/// Outcome of saving a manual hub URL and shared secret.
public enum ConnectResult: Sendable, Hashable {
    case connected
    case invalidUrl
    case missingSecret
    /// Plain http to a host outside the local network: the secret would cross the
    /// internet in clear text.
    case insecureUrl
    case rejected(HubFailure)
    case storeFailed
}

/// Outcome of pairing with a hub by code or by `tokenmonitor://pair` link.
public enum LinkPairResult: Sendable, Hashable {
    case paired
    case invalidCode(attemptsRemaining: Int?)
    case locked
    case inactive
    case expired
    case badRequest
    case unreachable
    case malformed
    case invalidLink
    case hubMismatch
    case storeFailed
}

/// Everything a screen shows. Never holds a credential.
public struct RemoteState: Sendable, Hashable {
    public var ready = false
    public var configured = false
    public var hubUrl = ""
    public var snapshot: StatsSnapshot?
    public var failure: HubFailure?
    public var refreshing = false
    public var busy = false
    public var period: PeriodId = .today
    public var islandEnabled = false
    public var connectResult: ConnectResult?
    public var tab: RemoteTab = .home
    public var linkBinding: HubLinkBinding?
    public var nearby: [DiscoveredHub] = []
    public var discovering = false
    public var selectedHubId: String?
    public var pairingBusy = false
    public var pairingResult: LinkPairResult?
    public var limitLayout = LimitLayout()

    public init() {}
}

/// What the screens can ask for. Port of `RemoteViewModel`'s public functions. The app
/// has one implementation backed by the hub; previews use a fake.
@MainActor
public protocol RemoteModeling: AnyObject, Observable {
    var state: RemoteState { get }

    func onForeground(_ active: Bool)
    /// Saves the URL and shared secret, then connects. The secret goes straight to the
    /// credential store; it is never kept in `state`.
    func connect(url: String, secret: String)
    func refresh()
    func setIsland(_ enabled: Bool)
    func setProviderVisible(key: String, visible: Bool)
    func moveProvider(key: String, delta: Int)
    func setHomeWindow(provider: LimitProvider, window: LimitWindow, visible: Bool)
    func reorderHome(keys: [String])
    func resetProviderOrder()
    func displayChanged()
    func startPairing()
    func stopPairing()
    func selectHub(_ hubId: String)
    func pairWithCode(_ code: String)
    func pairWithLink(_ raw: String)
    func forgetLink()
    func clearPairingResult()
    func selectPeriod(_ id: PeriodId)
    func selectTab(_ tab: RemoteTab)
    func clearConnectResult()
}
