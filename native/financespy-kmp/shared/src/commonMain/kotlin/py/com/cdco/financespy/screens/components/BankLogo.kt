package py.com.cdco.financespy.screens.components

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import financespy_kmp.shared.generated.resources.Res
import financespy_kmp.shared.generated.resources.bank_amex
import financespy_kmp.shared.generated.resources.bank_atlas
import financespy_kmp.shared.generated.resources.bank_bancop
import financespy_kmp.shared.generated.resources.bank_basa
import financespy_kmp.shared.generated.resources.bank_basa_capital
import financespy_kmp.shared.generated.resources.bank_binance
import financespy_kmp.shared.generated.resources.bank_bnf
import financespy_kmp.shared.generated.resources.bank_bofa
import financespy_kmp.shared.generated.resources.bank_cadiem
import financespy_kmp.shared.generated.resources.bank_chase
import financespy_kmp.shared.generated.resources.bank_citi
import financespy_kmp.shared.generated.resources.bank_continental
import financespy_kmp.shared.generated.resources.bank_coomecipar
import financespy_kmp.shared.generated.resources.bank_eko
import financespy_kmp.shared.generated.resources.bank_familiar
import financespy_kmp.shared.generated.resources.bank_gnb
import financespy_kmp.shared.generated.resources.bank_interfisa
import financespy_kmp.shared.generated.resources.bank_investor
import financespy_kmp.shared.generated.resources.bank_itau_py
import financespy_kmp.shared.generated.resources.bank_mango
import financespy_kmp.shared.generated.resources.bank_mercury
import financespy_kmp.shared.generated.resources.bank_personal_pay
import financespy_kmp.shared.generated.resources.bank_rio
import financespy_kmp.shared.generated.resources.bank_solar
import financespy_kmp.shared.generated.resources.bank_sudameris
import financespy_kmp.shared.generated.resources.bank_takenos
import financespy_kmp.shared.generated.resources.bank_tigo_money
import financespy_kmp.shared.generated.resources.bank_ueno
import financespy_kmp.shared.generated.resources.bank_vision
import financespy_kmp.shared.generated.resources.bank_wise
import financespy_kmp.shared.generated.resources.bank_zimple
import org.jetbrains.compose.resources.DrawableResource
import org.jetbrains.compose.resources.painterResource
import py.com.cdco.financespy.db.AccountEntity

data class BankCatalogEntry(
    val code: String,
    val name: String,
    val accentColor: Color,
    val drawable: DrawableResource,
    val domains: List<String>,
    val aliases: List<String>
)

object BankLogoCatalog {
    val entries: List<BankCatalogEntry> = listOf(
        BankCatalogEntry(
            code = "itau_py",
            name = "Itaú Paraguay",
            accentColor = Color(0xFFEC7000),
            drawable = Res.drawable.bank_itau_py,
            domains = listOf("itau.com.py", "itau.com.br", "itau.com"),
            aliases = listOf("itau paraguay", "banco itau", "itau")
        ),
        BankCatalogEntry(
            code = "sudameris",
            name = "Sudameris Bank",
            accentColor = Color(0xFFD90429),
            drawable = Res.drawable.bank_sudameris,
            domains = listOf("sudameris.com.py"),
            aliases = listOf("sudameris bank", "banco sudameris", "sudameris")
        ),
        BankCatalogEntry(
            code = "ueno",
            name = "ueno bank",
            accentColor = Color(0xFF00D67D),
            drawable = Res.drawable.bank_ueno,
            domains = listOf("ueno.com.py", "uenobank.com.py"),
            aliases = listOf("ueno bank", "banco ueno", "ueno")
        ),
        BankCatalogEntry(
            code = "bnf",
            name = "Banco Nacional de Fomento",
            accentColor = Color(0xFF004B87),
            drawable = Res.drawable.bank_bnf,
            domains = listOf("bnf.gov.py"),
            aliases = listOf("banco nacional de fomento", "bnf")
        ),
        BankCatalogEntry(
            code = "interfisa",
            name = "Interfisa Banco",
            accentColor = Color(0xFF007A3E),
            drawable = Res.drawable.bank_interfisa,
            domains = listOf("interfisa.com.py"),
            aliases = listOf("interfisa banco", "banco interfisa", "interfisa")
        ),
        BankCatalogEntry(
            code = "continental",
            name = "Banco Continental",
            accentColor = Color(0xFF0033A0),
            drawable = Res.drawable.bank_continental,
            domains = listOf("bancontinental.com.py", "continental.com.py"),
            aliases = listOf("banco continental", "bancontinental", "continental")
        ),
        BankCatalogEntry(
            code = "familiar",
            name = "Banco Familiar",
            accentColor = Color(0xFFE63946),
            drawable = Res.drawable.bank_familiar,
            domains = listOf("familiar.com.py"),
            aliases = listOf("banco familiar", "familiar")
        ),
        BankCatalogEntry(
            code = "gnb",
            name = "Banco GNB Paraguay",
            accentColor = Color(0xFF005EB8),
            drawable = Res.drawable.bank_gnb,
            domains = listOf("bancognb.com.py", "gnb.com.py"),
            aliases = listOf("banco gnb paraguay", "banco gnb", "gnb paraguay", "gnb")
        ),
        BankCatalogEntry(
            code = "basa_capital",
            name = "Basa Capital",
            accentColor = Color(0xFF0077C8),
            drawable = Res.drawable.bank_basa_capital,
            domains = listOf("basacapital.com.py"),
            aliases = listOf("basa capital", "basacapital")
        ),
        BankCatalogEntry(
            code = "basa",
            name = "Banco Basa",
            accentColor = Color(0xFF1E3A8A),
            drawable = Res.drawable.bank_basa,
            domains = listOf("bancobasa.com.py", "basa.com.py"),
            aliases = listOf("banco basa", "basa")
        ),
        BankCatalogEntry(
            code = "atlas",
            name = "Banco Atlas",
            accentColor = Color(0xFF0F766E),
            drawable = Res.drawable.bank_atlas,
            domains = listOf("bancoatlas.com.py", "atlas.com.py"),
            aliases = listOf("banco atlas", "atlas")
        ),
        BankCatalogEntry(
            code = "coomecipar",
            name = "Coomecipar",
            accentColor = Color(0xFF16A34A),
            drawable = Res.drawable.bank_coomecipar,
            domains = listOf("coomecipar.coop.py"),
            aliases = listOf("cooperativa coomecipar", "coomecipar ltda", "coomecipar")
        ),
        BankCatalogEntry(
            code = "bancop",
            name = "Bancop",
            accentColor = Color(0xFF15803D),
            drawable = Res.drawable.bank_bancop,
            domains = listOf("bancop.com.py"),
            aliases = listOf("bancop")
        ),
        BankCatalogEntry(
            code = "mango",
            name = "Mango",
            accentColor = Color(0xFF6D28D9),
            drawable = Res.drawable.bank_mango,
            domains = listOf("mango.com.py"),
            aliases = listOf("billetera mango", "mango")
        ),
        BankCatalogEntry(
            code = "eko",
            name = "Eko",
            accentColor = Color(0xFF0284C7),
            drawable = Res.drawable.bank_eko,
            domains = listOf("eko.com.py"),
            aliases = listOf("tarjeta eko", "cuenta eko", "eko")
        ),
        BankCatalogEntry(
            code = "vision",
            name = "Visión Banco",
            accentColor = Color(0xFF0055A5),
            drawable = Res.drawable.bank_vision,
            domains = listOf("visionbanco.com"),
            aliases = listOf("vision banco", "banco vision", "vision")
        ),
        BankCatalogEntry(
            code = "solar",
            name = "Solar Banco",
            accentColor = Color(0xFFF59E0B),
            drawable = Res.drawable.bank_solar,
            domains = listOf("solar.com.py"),
            aliases = listOf("solar banco", "banco solar", "solar")
        ),
        BankCatalogEntry(
            code = "rio",
            name = "Banco Río",
            accentColor = Color(0xFF1D4ED8),
            drawable = Res.drawable.bank_rio,
            domains = listOf("bancorio.com.py"),
            aliases = listOf("banco rio", "bco rio")
        ),
        BankCatalogEntry(
            code = "tigo_money",
            name = "Tigo Money",
            accentColor = Color(0xFF00377B),
            drawable = Res.drawable.bank_tigo_money,
            domains = listOf("tigomoney.com.py", "tigo.com.py"),
            aliases = listOf("tigo money", "tigomoney")
        ),
        BankCatalogEntry(
            code = "personal_pay",
            name = "Personal Pay",
            accentColor = Color(0xFF00B4D8),
            drawable = Res.drawable.bank_personal_pay,
            domains = listOf("personalpay.com.py", "personal.com.py"),
            aliases = listOf("personal pay", "billetera personal")
        ),
        BankCatalogEntry(
            code = "zimple",
            name = "Zimple",
            accentColor = Color(0xFFF97316),
            drawable = Res.drawable.bank_zimple,
            domains = listOf("zimple.com.py"),
            aliases = listOf("zimple")
        ),
        BankCatalogEntry(
            code = "cadiem",
            name = "CADIEM",
            accentColor = Color(0xFF0EA5E9),
            drawable = Res.drawable.bank_cadiem,
            domains = listOf("cadiem.com.py"),
            aliases = listOf("fondo mutuo cadiem", "cadiem")
        ),
        BankCatalogEntry(
            code = "investor",
            name = "Investor Casa de Bolsa",
            accentColor = Color(0xFF1E40AF),
            drawable = Res.drawable.bank_investor,
            domains = listOf("investor.com.py"),
            aliases = listOf("investor casa de bolsa", "investor")
        ),
        BankCatalogEntry(
            code = "takenos",
            name = "Takenos",
            accentColor = Color(0xFF6D28D9),
            drawable = Res.drawable.bank_takenos,
            domains = listOf("takenos.com"),
            aliases = listOf("takenos")
        ),
        BankCatalogEntry(
            code = "amex",
            name = "American Express",
            accentColor = Color(0xFF006FCF),
            drawable = Res.drawable.bank_amex,
            domains = listOf("americanexpress.com", "amex.com"),
            aliases = listOf("american express", "amex")
        ),
        BankCatalogEntry(
            code = "chase",
            name = "Chase",
            accentColor = Color(0xFF117ACA),
            drawable = Res.drawable.bank_chase,
            domains = listOf("chase.com"),
            aliases = listOf("jpmorgan chase", "chase")
        ),
        BankCatalogEntry(
            code = "bofa",
            name = "Bank of America",
            accentColor = Color(0xFFE31837),
            drawable = Res.drawable.bank_bofa,
            domains = listOf("bankofamerica.com"),
            aliases = listOf("bank of america", "bofa")
        ),
        BankCatalogEntry(
            code = "citi",
            name = "Citibank",
            accentColor = Color(0xFF003B70),
            drawable = Res.drawable.bank_citi,
            domains = listOf("citi.com", "citibank.com"),
            aliases = listOf("citibank", "citi")
        ),
        BankCatalogEntry(
            code = "mercury",
            name = "Mercury",
            accentColor = Color(0xFF5E6AD2),
            drawable = Res.drawable.bank_mercury,
            domains = listOf("mercury.com"),
            aliases = listOf("mercury")
        ),
        BankCatalogEntry(
            code = "wise",
            name = "Wise",
            accentColor = Color(0xFF00B9FF),
            drawable = Res.drawable.bank_wise,
            domains = listOf("wise.com", "transferwise.com"),
            aliases = listOf("transferwise", "wise")
        ),
        BankCatalogEntry(
            code = "binance",
            name = "Binance",
            accentColor = Color(0xFFF0B90B),
            drawable = Res.drawable.bank_binance,
            domains = listOf("binance.com"),
            aliases = listOf("binance")
        )
    )

    // Longer aliases matched first ("basa capital" before "basa").
    private val aliasMatchers: List<Pair<Regex, BankCatalogEntry>> by lazy {
        entries.flatMap { entry ->
            (entry.aliases + listOf(entry.name))
                .map { normalizeText(it) }
                .filter { it.isNotBlank() }
                .distinct()
                .map { it to entry }
        }
            .sortedByDescending { it.first.length }
            .map { (alias, entry) ->
                Regex("(^|\\b)${Regex.escape(alias)}(\\b|$)") to entry
            }
    }

    fun match(
        institutionDomain: String? = null,
        institutionName: String? = null,
        name: String? = null
    ): BankCatalogEntry? {
        val domain = normalizeDomain(institutionDomain)
        if (domain.isNotEmpty()) {
            entries.firstOrNull { entry ->
                entry.domains.any { d -> domain == d || domain.endsWith(".$d") }
            }?.let { return it }
        }

        for (candidate in listOf(institutionName, name)) {
            if (candidate.isNullOrBlank()) continue
            val normalized = normalizeText(candidate)
            if (normalized.isEmpty()) continue
            aliasMatchers.firstOrNull { (regex, _) -> regex.containsMatchIn(normalized) }
                ?.let { return it.second }
        }

        return null
    }

    fun resolveForAccount(
        account: AccountEntity?,
        accountsById: Map<String, AccountEntity> = emptyMap(),
        fallbackName: String? = null
    ): BankCatalogEntry? {
        if (account != null) {
            match(
                institutionDomain = account.institutionDomain,
                institutionName = account.institutionName,
                name = account.name
            )?.let { return it }

            val linked = account.linkedAccountId?.let { accountsById[it] }
            if (linked != null) {
                match(
                    institutionDomain = linked.institutionDomain,
                    institutionName = linked.institutionName,
                    name = linked.name
                )?.let { return it }
            }
        }

        return match(name = fallbackName)
    }

    private fun normalizeDomain(raw: String?): String =
        raw.orEmpty()
            .trim()
            .lowercase()
            .removePrefix("https://")
            .removePrefix("http://")
            .removePrefix("www.")
            .substringBefore("/")

    private fun normalizeText(raw: String): String {
        val folded = buildString(raw.length) {
            for (ch in raw.lowercase()) {
                when (ch) {
                    'á', 'à', 'ä', 'â', 'ã' -> append('a')
                    'é', 'è', 'ë', 'ê' -> append('e')
                    'í', 'ì', 'ï', 'î' -> append('i')
                    'ó', 'ò', 'ö', 'ô', 'õ' -> append('o')
                    'ú', 'ù', 'ü', 'û' -> append('u')
                    'ñ' -> append('n')
                    in 'a'..'z', in '0'..'9' -> append(ch)
                    else -> append(' ')
                }
            }
        }
        return folded.trim().replace(Regex("\\s+"), " ")
    }
}

@Composable
fun BankLogoBadge(
    label: String,
    bankEntry: BankCatalogEntry?,
    fallbackColor: Color = Color(0xFF475569),
    size: Dp = 32.dp,
    cornerRadius: Dp = 8.dp
) {
    val shape = RoundedCornerShape(cornerRadius)
    if (bankEntry != null) {
        Box(
            modifier = Modifier
                .size(size)
                .clip(shape)
                .background(Color.White)
                .border(0.5.dp, Color.Black.copy(alpha = 0.08f), shape),
            contentAlignment = Alignment.Center
        ) {
            Image(
                painter = painterResource(bankEntry.drawable),
                contentDescription = bankEntry.name,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize()
            )
        }
    } else {
        val initial = label.trim().firstOrNull()?.uppercaseChar()?.toString() ?: "C"
        Box(
            modifier = Modifier
                .size(size)
                .clip(shape)
                .background(fallbackColor.copy(alpha = 0.16f))
                .border(0.5.dp, fallbackColor.copy(alpha = 0.35f), shape),
            contentAlignment = Alignment.Center
        ) {
            Text(
                text = initial,
                style = MaterialTheme.typography.labelMedium.copy(fontWeight = FontWeight.Bold),
                color = fallbackColor
            )
        }
    }
}
