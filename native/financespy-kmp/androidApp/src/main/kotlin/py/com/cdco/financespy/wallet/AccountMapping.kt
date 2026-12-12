package py.com.cdco.financespy.wallet

import android.content.Context
import android.util.Log

object AccountMapping {
    private const val TAG = "WalletDebug"

    // Devuelve null tanto cuando no hay candidata como cuando hay varias: en
    // ambos casos WalletCaptureHandler encola la captura y la reintenta, que es
    // preferible a cargarla en la cuenta equivocada. Adivinar costó una compra
    // mal asignada el 2026-10-10 (ver CardTextMatcher).
    //
    // Las cuentas ya no salen solo de la tabla local de Room (ver
    // AccountCandidatesProvider): `token` permite traerlas del servidor si la
    // tabla local quedó vacía y no hay snapshot.
    fun accountIdFor(
        context: Context,
        cardText: String,
        preferDepository: Boolean = false,
        token: String? = null
    ): String? {
        val candidates = AccountCandidatesProvider.load(context, token)
        return when (val result = CardTextMatcher.match(cardText, candidates, preferDepository)) {
            is CardTextMatcher.Result.Matched -> result.accountId
            is CardTextMatcher.Result.Ambiguous -> {
                Log.w(TAG, "mapping: ambiguous cardText=\"$cardText\" candidates=${result.accountIds.size}")
                null
            }
            CardTextMatcher.Result.None -> {
                Log.w(TAG, "mapping: no_match cardText=\"$cardText\" accounts=${candidates.size}")
                null
            }
        }
    }
}
