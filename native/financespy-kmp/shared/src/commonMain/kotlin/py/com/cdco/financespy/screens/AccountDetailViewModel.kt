package py.com.cdco.financespy.screens

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.launchIn
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.launch
import py.com.cdco.financespy.api.FinancePyApi
import py.com.cdco.financespy.api.dto.BalanceSeriesDto
import py.com.cdco.financespy.api.dto.CreateValuationBody
import py.com.cdco.financespy.db.AccountDao
import py.com.cdco.financespy.db.AccountEntity
import py.com.cdco.financespy.db.EntryDao
import py.com.cdco.financespy.db.EntryEntity
import py.com.cdco.financespy.sync.toEntity
import py.com.cdco.financespy.utils.describeForUser

data class AccountDetailState(
    val account: AccountEntity? = null,
    val linkedAccount: AccountEntity? = null,
    val linkedSavingsAccounts: List<AccountEntity> = emptyList(),
    val accountsById: Map<String, AccountEntity> = emptyMap(),
    val entries: List<EntryEntity> = emptyList(),
    val balanceSeries: BalanceSeriesDto? = null,
    val isLoadingSeries: Boolean = false,
    val seriesPeriod: String = "last_30_days",
    val isAdjusting: Boolean = false,
    val isDeleting: Boolean = false,
    val actionError: String? = null
)

class AccountDetailViewModel(
    private val scope: CoroutineScope,
    private val accountId: String,
    private val accountDao: AccountDao,
    entryDao: EntryDao,
    private val api: FinancePyApi? = null
) {
    private val _state = MutableStateFlow(AccountDetailState())
    val state: StateFlow<AccountDetailState> = _state

    init {
        combine(accountDao.observeAll(), entryDao.observeByAccountId(accountId)) { accounts, entries ->
            val byId = accounts.associateBy { it.id }
            val acct = byId[accountId]
            val linked = acct?.linkedAccountId?.let { byId[it] }
            val linkedSavings = accounts.filter { it.linkedAccountId == accountId }
            _state.value.copy(
                account = acct,
                linkedAccount = linked,
                linkedSavingsAccounts = linkedSavings,
                accountsById = byId,
                entries = entries
            )
        }.onEach { _state.value = it }.launchIn(scope)

        loadBalanceSeries()
    }

    fun loadBalanceSeries(period: String = _state.value.seriesPeriod) {
        if (api == null) return
        _state.value = _state.value.copy(isLoadingSeries = true, seriesPeriod = period)
        scope.launch {
            try {
                val series = api.fetchAccountBalanceSeries(accountId, period)
                _state.value = _state.value.copy(
                    balanceSeries = series,
                    isLoadingSeries = false
                )
            } catch (e: Exception) {
                _state.value = _state.value.copy(isLoadingSeries = false)
            }
        }
    }

    fun changePeriod(period: String) {
        if (_state.value.seriesPeriod != period) {
            loadBalanceSeries(period)
        }
    }

    fun clearActionError() {
        _state.value = _state.value.copy(actionError = null)
    }

    fun adjustBalance(amount: Double, date: String, notes: String?, onSuccess: () -> Unit) {
        val remoteApi = api ?: return
        scope.launch {
            _state.value = _state.value.copy(isAdjusting = true, actionError = null)
            try {
                remoteApi.createValuation(
                    CreateValuationBody(
                        account_id = accountId,
                        amount = amount,
                        date = date,
                        notes = notes?.trim()?.ifBlank { null },
                        upsert = true
                    )
                )
                val refreshed = remoteApi.fetchAllAccounts()
                accountDao.upsertAll(refreshed.map { it.toEntity() })
                _state.value = _state.value.copy(isAdjusting = false)
                loadBalanceSeries()
                onSuccess()
            } catch (e: Exception) {
                _state.value = _state.value.copy(
                    isAdjusting = false,
                    actionError = e.describeForUser()
                )
            }
        }
    }

    fun deleteAccount(onDeleted: () -> Unit) {
        val remoteApi = api ?: return
        scope.launch {
            _state.value = _state.value.copy(isDeleting = true, actionError = null)
            try {
                remoteApi.deleteAccount(accountId)
                accountDao.deleteById(accountId)
                _state.value = _state.value.copy(isDeleting = false)
                onDeleted()
            } catch (e: Exception) {
                _state.value = _state.value.copy(
                    isDeleting = false,
                    actionError = e.describeForUser()
                )
            }
        }
    }
}
