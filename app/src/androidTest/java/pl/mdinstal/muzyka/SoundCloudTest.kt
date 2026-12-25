package pl.mdinstal.muzyka

import android.util.Log
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/** Prawdziwe zapytania do SoundCloud i odtwarzanie tą samą drogą co w aplikacji. */
@RunWith(AndroidJUnit4::class)
class SoundCloudTest {
    private fun log(s: String) { Log.i("SCTEST", s) }

    @Test
    fun searchRelatedPlaylists() {
        val r = ScNp.search("deep house mix")
        log("utwory: ${r.size}, pierwszy: ${r.firstOrNull()}")
        assertTrue(r.isNotEmpty())
        val rel = Suggest.related(r.first().id)
        log("podobne: ${rel.size}")
        assertTrue(rel.isNotEmpty())
        val p = ScNp.searchPlaylists("techno")
        log("playlisty: ${p.size}, pierwsza: ${p.firstOrNull()}")
        val t = YtNp.playlistTracks(p.first().url)
        log("utwory w playliście: ${t.size}, bez tytułu: ${t.count { it.title.isBlank() }}")
        assertTrue(t.isNotEmpty() && t.all { ScNp.isSc(it.id) })
    }

    @Test
    fun playsAndCrossesToNext() {
        val inst = InstrumentationRegistry.getInstrumentation()
        val ctx = inst.targetContext
        val tracks = ScNp.search("house").take(5)
        var played = 0
        for (t in tracks) {
            lateinit var p: ExoPlayer
            inst.runOnMainSync {
                p = ExoPlayer.Builder(ctx).setMediaSourceFactory(DefaultMediaSourceFactory(ctx).setDataSourceFactory(musicDataSource())).build()
                p.setMediaItem(t.toMediaItem())
                p.prepare()
                p.play()
            }
            var pos = 0L
            var dur = 0L
            var err: String? = null
            for (i in 0 until 60) {
                Thread.sleep(500)
                inst.runOnMainSync {
                    pos = p.currentPosition; dur = p.duration
                    err = p.playerError?.let { it.errorCodeName + ": " + it.cause?.message }
                }
                if (pos > 3000 || err != null) break
            }
            // przewinięcie, z którego korzysta crossfade
            var after = 0L
            if (err == null && dur > 30_000) {
                inst.runOnMainSync { p.seekTo(dur - 10_000) }
                for (i in 0 until 40) {
                    Thread.sleep(500)
                    inst.runOnMainSync { after = if (p.playbackState == Player.STATE_READY) p.currentPosition else 0L }
                    if (after > dur - 8_000) break
                }
            }
            inst.runOnMainSync { p.release() }
            log("${t.artist} - ${t.title}: pozycja $pos, długość $dur (wyszukiwarka ${t.durationSec} s), po przewinięciu $after, błąd $err")
            if (pos > 3000 && after > dur - 8_000) played++
        }
        log("zagrało $played z ${tracks.size}")
        assertTrue(played >= 3)
    }
}
