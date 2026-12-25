package pl.mdinstal.muzyka

import org.schabi.newpipe.extractor.MediaFormat
import org.schabi.newpipe.extractor.ServiceList
import org.schabi.newpipe.extractor.playlist.PlaylistInfoItem
import org.schabi.newpipe.extractor.search.SearchInfo
import org.schabi.newpipe.extractor.stream.DeliveryMethod
import org.schabi.newpipe.extractor.stream.StreamInfoItem
import java.io.IOException
import java.util.concurrent.ConcurrentHashMap

/**
 * SoundCloud bez logowania. Utwory mają id „sc:wykonawca/utwor” i poza tym są zwykłymi Track,
 * więc trafiają do tej samej kolejki, playlist i historii co YT Music.
 */
object ScNp {
    private const val PREFIX = "sc:"
    private const val SITE = "https://soundcloud.com/"
    private val urlCache = ConcurrentHashMap<String, Pair<String, Long>>()

    fun isSc(id: String): Boolean = id.startsWith(PREFIX)

    fun isScUrl(url: String): Boolean = Regex("^https?://(www\\.|m\\.)?soundcloud\\.com/").containsMatchIn(url)

    private fun pageUrl(id: String): String = SITE + id.removePrefix(PREFIX)

    internal fun trackOf(it: StreamInfoItem): Track? {
        val path = it.url.substringBefore('?').substringAfter("soundcloud.com/", "").trim('/')
        if (path.count { c -> c == '/' } != 1) return null
        return Track(PREFIX + path, it.name.orEmpty(), it.uploaderName.orEmpty(), thumb(it.thumbnails), it.duration)
    }

    /** Największa okładka do 500 px; oryginały bywają wielomegabajtowe. */
    private fun thumb(l: List<org.schabi.newpipe.extractor.Image>): String =
        (l.filter { it.height in 1..500 }.maxByOrNull { it.height } ?: l.firstOrNull())?.url.orEmpty()

    fun search(query: String): List<Track> {
        YtNp.init()
        val s = ServiceList.SoundCloud
        val qh = s.searchQHFactory.fromQuery(query, listOf("tracks"), "")
        val info = SearchInfo.getInfo(s, qh)
        val out = ArrayList(info.relatedItems)
        var page = info.nextPage
        // jedna strona to tylko 10 wyników
        for (i in 0 until 2) {
            if (!org.schabi.newpipe.extractor.Page.isValid(page)) break
            val more = try { SearchInfo.getMoreItems(s, qh, page) } catch (e: Exception) { break }
            out.addAll(more.items)
            page = more.nextPage
        }
        return out.filterIsInstance<StreamInfoItem>().mapNotNull { trackOf(it) }.distinctBy { it.id }
    }

    fun searchPlaylists(query: String): List<PlHit> {
        YtNp.init()
        val s = ServiceList.SoundCloud
        val info = SearchInfo.getInfo(s, s.searchQHFactory.fromQuery(query, listOf("playlists"), ""))
        return info.relatedItems.filterIsInstance<PlaylistInfoItem>().map {
            PlHit(it.url, it.name.orEmpty(), thumb(it.thumbnails), it.streamCount, it.uploaderName.orEmpty())
        }
    }

    /** Utwory podobne według SoundCloud. */
    fun related(id: String): List<Track> {
        YtNp.init()
        val ex = ServiceList.SoundCloud.getStreamExtractor(pageUrl(id))
        ex.fetchPage()
        return ex.relatedItems?.items.orEmpty().filterIsInstance<StreamInfoItem>().mapNotNull { trackOf(it) }.distinctBy { it.id }
    }

    /** Adres playlisty HLS. SoundCloud podpisuje je na krótko, więc pamiętamy tylko tyle, ile trzeba do crossfade. */
    fun streamUrl(id: String): String {
        urlCache[id]?.let { if (System.currentTimeMillis() - it.second < 5 * 60_000L) return it.first }
        YtNp.init()
        val ex = ServiceList.SoundCloud.getStreamExtractor(pageUrl(id))
        ex.fetchPage()
        val best = ex.audioStreams
            .filter { it.isUrl && it.deliveryMethod == DeliveryMethod.HLS && (it.format == MediaFormat.M4A || it.format == MediaFormat.MP3) }
            .maxByOrNull { it.averageBitrate }
            ?: throw IOException("SoundCloud nie udostępnia tego utworu poza swoją aplikacją")
        urlCache[id] = best.content to System.currentTimeMillis()
        return best.content
    }
}
