package de.retropeter.goodslist

enum class Action { ADD, EDIT, REMOVE, CHECK, CLEAR, PHOTO, RENAME, RESTORE, RELABEL, FORGET, MOVE, DELETE_LIST }

/** One-shot feedback for the snackbar. */
sealed interface UiMessage {
    data class Skipped(val count: Int) : UiMessage
    data class Removed(val item: Item) : UiMessage
    data class Transferred(val itemId: Long, val target: FollowedList, val operation: String) : UiMessage
    data class Cleared(val count: Int) : UiMessage
    data class Failed(val action: Action, val error: AppError) : UiMessage

    /** A photo was not remembered: the list is at its limit of remembered photos. */
    data object PhotoLimit : UiMessage

    /** A deep link without a usable code. */
    data object InvalidLink : UiMessage
    data object ListGone : UiMessage

    /** Offline changes the server refused (e.g. the item is gone); they were dropped. */
    data class SyncDropped(val count: Int) : UiMessage

    /** "Too many requests": the rest is sent in [seconds]. */
    data class SyncPaused(val seconds: Long) : UiMessage

    /** A change could not be kept on this phone (e.g. storage full). */
    data object NotSaved : UiMessage
}

data class UiEvent(val message: UiMessage, val session: Long? = null)

enum class Screen {
    /** First start (no user name yet). */
    SETTINGS,

    /** No list: create or join one. */
    START,
    LIST,
}

/** Privacy notice of the configured server, shown full-screen. */
data class PrivacyState(
    /** Shown automatically because the notice is new/changed for this server. */
    val required: Boolean,
    val hash: String?,
    val markdown: String? = null,
    val loading: Boolean = true,
    val error: AppError? = null,
    /** The server provides no notice (GOODSLIST_PRIVACY=off). */
    val unavailable: Boolean = false,
)

/** Join confirmation for a deep link. */
data class PendingJoin(
    val code: String,
    /** Resolved API URL; set together with [name]. */
    val apiUrl: String? = null,
    val name: String? = null,
    val error: AppError? = null,
) {
    val loading: Boolean get() = name == null && error == null
}

/** Share dialog: lists of the active server, the selection and its link. */
data class ShareState(
    /** Active list first, then the others in selector order. */
    val candidates: List<FollowedList>,
    /** Selected codes in [candidates] order. */
    val selected: List<String>,
    val link: String? = null,
    val error: AppError? = null,
) {
    val loading: Boolean get() = selected.isNotEmpty() && link == null && error == null
}

/** Join dialog of a bundle link; [lists] = the lists not saved yet. */
data class PendingBundle(
    val apiUrl: String? = null,
    val lists: List<FollowedList>? = null,
    val error: AppError? = null,
) {
    val loading: Boolean get() = lists == null && error == null
}

/** Asks whether to move [lists] (kept only on this phone) to [UiState.uploadServer]. */
data class UploadOffer(
    val lists: List<FollowedList>,
    val busy: Boolean = false,
    val error: AppError? = null,
)

data class UiState(
    val screen: Screen,
    val followedLists: List<FollowedList> = emptyList(),
    val session: Long = 0L,
    val defaultApiUrl: String = "",
    /** Creating or joining a list is running (start screen and list dialog). */
    val listConnectionBusy: Boolean = false,
    val transferBusy: Boolean = false,
    val transferError: AppError? = null,
    val listConnectionError: AppError? = null,
    val apiUrl: String,
    val userName: String,
    val swipeGestures: Boolean = true,
    val largeText: Boolean = false,
    val textSize: TextSize = TextSize.LARGE,
    /** Normalized code of the open list. */
    val code: String? = null,
    val name: String = "",
    /** First load of a list with no saved copy yet: nothing to show until the server answers. */
    val connecting: Boolean = false,
    val refreshing: Boolean = false,
    /** Connection problem, shown as a persistent banner until it recovers. */
    val error: AppError? = null,
    val items: List<Item> = emptyList(),
    /** Remembered photos of the list, newest first. */
    val photos: List<LibraryPhoto> = emptyList(),
    val revision: Long = 0L,
    /** GET /info of [apiUrl]; null while unknown. */
    val info: ServerInfo? = null,
    /** Settings: a server address without scheme is being probed. */
    val settingsBusy: Boolean = false,
    val settingsError: AppError? = null,
    /** Asks whether to trust a server certificate Android does not trust. */
    val certPrompt: ServerCert? = null,
    /** Autocompletion words of [apiUrl] (cached, refreshed when /info says so). */
    val words: List<Word> = emptyList(),
    /** The list vanished (404): the start screen explains it. */
    val listGone: Boolean = false,
    val pendingJoin: PendingJoin? = null,
    val share: ShareState? = null,
    val pendingBundle: PendingBundle? = null,
    val privacy: PrivacyState? = null,
    /** Changes made on this phone that the server does not have yet. */
    val pendingChanges: Int = 0,
    val uploadOffer: UploadOffer? = null,
) {
    /** The open list (or, without one, the default) lives only on this phone. */
    val isLocal: Boolean get() = apiUrl == LOCAL_SERVER

    /** 1 = usual size; large text multiplies list, input mask and add button by this. */
    val textScale: Float get() = if (largeText) textSize.factor else 1f

    /**
     * Where lists kept only on this phone can move: the configured server,
     * else the server of a list that is already on one. Null = none.
     */
    val uploadServer: String?
        get() = defaultApiUrl.takeIf { it.isNotBlank() && it != LOCAL_SERVER }
            ?: followedLists.firstOrNull { !it.identity.isLocal }?.identity?.apiUrl

    val hasServer: Boolean get() = uploadServer != null

    /** Share link of the open list: share_url of the server, else the API URL. */
    val shareLink: String?
        get() = code?.let { ShareLinks.buildLink(info?.shareUrl ?: apiUrl, it) }
}

/**
 * The open item in front of [itemId] in [items] (done items are skipped:
 * the list shows them in their own section), null = it is the first.
 */
fun openItemBefore(items: List<Item>, itemId: Long): Long? {
    val open = items.filterNot { it.done }
    return open.getOrNull(open.indexOfFirst { it.id == itemId } - 1)?.id
}
