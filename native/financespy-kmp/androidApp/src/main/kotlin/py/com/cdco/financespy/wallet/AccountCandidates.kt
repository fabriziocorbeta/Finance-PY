package py.com.cdco.financespy.wallet

import android.content.Context
import android.util.Log
import kotlinx.coroutines.flow.firstOrNull
import kotlinx.coroutines.runBlocking
import org.json.JSONArray
import org.json.JSONObject
import py.com.cdco.financespy.db.buildDatabase
import py.com.cdco.financespy.db.initDatabaseBuilder
import py.com.cdco.financespy.security.EncryptedPrefsFactory
import java.net.HttpURLConnection
import java.net.URL

// Where AccountMapping gets the accounts to match a notification against.
//
// It used to read ONLY the local Room table. On 2026-12-11 that table had 0
// rows (SyncEngine wiped it after an empty/failed accounts sync) while 172
// entries still referenced 15 accounts, so CardTextMatcher.match() returned
// None for everything and the fortnightly salary SMS (GNB, Gs. 930.000) sat
// in the pending queue forever with a null account. Capture must not depend
// on the UI sync having succeeded, so there are now three sources, in order:
//   1. local Room table (also refreshed into the snapshot below)
//   2. last known snapshot of non-empty accounts (survives a wiped table)
//   3. GET /api/v1/accounts with the capture token (survives a fresh install)
internal object AccountCandidatesProvider {
    private const val TAG = "WalletDebug"

    fun load(context: Context, token: String?): List<CardTextMatcher.Candidate> {
        val snapshots = AccountSnapshotStore(context)

        val local = readLocal(context)
        if (local.isNotEmpty()) {
            snapshots.save(local)
            return local
        }
        Log.w(TAG, "accounts: local table empty, falling back to snapshot/remote")

        val snapshot = snapshots.read()
        if (snapshot.isNotEmpty()) return snapshot

        if (!token.isNullOrBlank()) {
            val remote = AccountsRemoteClient(token).fetch()
            if (remote.isNotEmpty()) {
                snapshots.save(remote)
                return remote
            }
        }
        Log.e(TAG, "accounts: no source available (local empty, no snapshot, remote failed/no token)")
        return emptyList()
    }

    private fun readLocal(context: Context): List<CardTextMatcher.Candidate> = try {
        initDatabaseBuilder(context)
        val db = buildDatabase()
        val accounts = runBlocking { db.accountDao().observeAll().firstOrNull() }.orEmpty()
        accounts.map {
            CardTextMatcher.Candidate(
                id = it.id,
                name = it.name,
                cardIdentifier = it.cardIdentifier,
                institutionName = it.institutionName,
                accountType = it.accountType
            )
        }
    } catch (e: Exception) {
        Log.e(TAG, "accounts: local read failed", e)
        emptyList()
    }
}

internal fun candidatesToJson(candidates: List<CardTextMatcher.Candidate>): String {
    val arr = JSONArray()
    candidates.forEach { c ->
        arr.put(
            JSONObject().apply {
                put("id", c.id)
                put("name", c.name)
                c.cardIdentifier?.let { put("cardIdentifier", it) }
                c.institutionName?.let { put("institutionName", it) }
                c.accountType?.let { put("accountType", it) }
            }
        )
    }
    return arr.toString()
}

internal fun parseCandidatesJson(json: String): List<CardTextMatcher.Candidate> = try {
    val arr = JSONArray(json)
    (0 until arr.length()).map { i ->
        val o = arr.getJSONObject(i)
        CardTextMatcher.Candidate(
            id = o.getString("id"),
            name = o.getString("name"),
            cardIdentifier = o.optString("cardIdentifier").takeIf { it.isNotBlank() },
            institutionName = o.optString("institutionName").takeIf { it.isNotBlank() },
            accountType = o.optString("accountType").takeIf { it.isNotBlank() }
        )
    }
} catch (e: Exception) {
    emptyList()
}

// Parses one page of GET /api/v1/accounts. Returns the candidates and the
// reported total_pages (1 if the pagination block is missing).
internal fun parseAccountsPage(json: String): Pair<List<CardTextMatcher.Candidate>, Int> {
    val root = JSONObject(json)
    val accounts = root.optJSONArray("accounts") ?: JSONArray()
    val candidates = (0 until accounts.length()).map { i ->
        val o = accounts.getJSONObject(i)
        CardTextMatcher.Candidate(
            id = o.getString("id"),
            name = o.optString("name"),
            cardIdentifier = o.optString("card_identifier", "").takeIf { it.isNotBlank() && it != "null" },
            institutionName = o.optString("institution_name", "").takeIf { it.isNotBlank() && it != "null" },
            accountType = o.optString("account_type", "").takeIf { it.isNotBlank() && it != "null" }
        )
    }
    val totalPages = root.optJSONObject("pagination")?.optInt("total_pages", 1) ?: 1
    return candidates to totalPages
}

internal class AccountSnapshotStore(context: Context) {
    private val prefs = EncryptedPrefsFactory.create(context.applicationContext, "wallet_account_snapshot")

    fun save(candidates: List<CardTextMatcher.Candidate>) {
        if (candidates.isEmpty()) return
        prefs.edit().putString(KEY, candidatesToJson(candidates)).apply()
    }

    fun read(): List<CardTextMatcher.Candidate> =
        parseCandidatesJson(prefs.getString(KEY, "[]") ?: "[]")

    private companion object {
        const val KEY = "accounts"
    }
}

internal class AccountsRemoteClient(private val token: String) {
    fun fetch(): List<CardTextMatcher.Candidate> {
        val all = mutableListOf<CardTextMatcher.Candidate>()
        var page = 1
        while (page <= MAX_PAGES) {
            val body = get(page) ?: return all
            val (items, totalPages) = try {
                parseAccountsPage(body)
            } catch (e: Exception) {
                Log.e(TAG, "accounts remote: bad payload page=$page", e)
                return all
            }
            all += items
            if (page >= totalPages) break
            page++
        }
        return all
    }

    private fun get(page: Int): String? {
        var conn: HttpURLConnection? = null
        return try {
            val connection = URL("$BASE_URL/api/v1/accounts?page=$page&per_page=100")
                .openConnection() as HttpURLConnection
            conn = connection
            connection.requestMethod = "GET"
            connection.setRequestProperty("Authorization", "Bearer $token")
            connection.setRequestProperty("Accept", "application/json")
            connection.connectTimeout = 10_000
            connection.readTimeout = 10_000
            val status = connection.responseCode
            if (status == 200) {
                connection.inputStream.bufferedReader().use { it.readText() }
            } else {
                Log.e(TAG, "accounts remote: HTTP $status page=$page")
                null
            }
        } catch (e: Exception) {
            Log.e(TAG, "accounts remote: request failed page=$page", e)
            null
        } finally {
            conn?.disconnect()
        }
    }

    private companion object {
        const val TAG = "WalletDebug"
        const val BASE_URL = "https://finance.cd-co.com.py"
        const val MAX_PAGES = 10
    }
}
