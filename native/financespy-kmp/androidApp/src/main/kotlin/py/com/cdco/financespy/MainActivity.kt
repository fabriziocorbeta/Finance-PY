package py.com.cdco.financespy

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.util.Log
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.material.Button
import androidx.compose.material.Text
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.fragment.app.FragmentActivity
import androidx.activity.compose.setContent
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.mutableStateOf
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import androidx.lifecycle.DefaultLifecycleObserver
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.ProcessLifecycleOwner
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import py.com.cdco.financespy.auth.AndroidTokenStorage
import py.com.cdco.financespy.auth.AuthRepository
import py.com.cdco.financespy.api.FinancePyApi
import py.com.cdco.financespy.api.dto.FamilySettingsDto
import py.com.cdco.financespy.cache.AndroidDashboardCache
import py.com.cdco.financespy.db.buildDatabase
import py.com.cdco.financespy.db.initDatabaseBuilder
import py.com.cdco.financespy.navigation.AndroidNavPreferences
import py.com.cdco.financespy.network.ApiClient
import py.com.cdco.financespy.security.AndroidSecurityPreferences
import py.com.cdco.financespy.security.BiometricRefreshTokenGuard
import py.com.cdco.financespy.security.OwnerScope
import py.com.cdco.financespy.sync.OfflineCache
import py.com.cdco.financespy.sync.OfflineCacheKeys
import py.com.cdco.financespy.screens.AccountDetailViewModel
import py.com.cdco.financespy.screens.AccountFormViewModel
import py.com.cdco.financespy.screens.BudgetAllocationEditorViewModel
import py.com.cdco.financespy.screens.BudgetDashboardViewModel
import py.com.cdco.financespy.screens.DashboardViewModel
import py.com.cdco.financespy.screens.DebtsListViewModel
import py.com.cdco.financespy.screens.GoalDetailViewModel
import py.com.cdco.financespy.screens.OnboardingViewModel
import py.com.cdco.financespy.screens.GoalFormViewModel
import py.com.cdco.financespy.screens.GoalsListViewModel
import py.com.cdco.financespy.screens.ProductFormViewModel
import py.com.cdco.financespy.screens.ProductsListViewModel
import py.com.cdco.financespy.screens.PurchaseOrderDetailViewModel
import py.com.cdco.financespy.screens.PurchaseOrderFormViewModel
import py.com.cdco.financespy.screens.PurchaseOrdersListViewModel
import py.com.cdco.financespy.screens.ReceivableDetailViewModel
import py.com.cdco.financespy.screens.FleetListViewModel
import py.com.cdco.financespy.screens.FleetVehicleDetailViewModel
import py.com.cdco.financespy.screens.ReceivableFormViewModel
import py.com.cdco.financespy.screens.ReceivablesListViewModel
import py.com.cdco.financespy.screens.ReportsViewModel
import py.com.cdco.financespy.screens.InvestmentsListViewModel
import py.com.cdco.financespy.screens.InvestmentPerformanceViewModel
import py.com.cdco.financespy.screens.HoldingDetailViewModel
import py.com.cdco.financespy.screens.SaleDetailViewModel
import py.com.cdco.financespy.screens.SaleFormViewModel
import py.com.cdco.financespy.screens.SalesListViewModel
import py.com.cdco.financespy.screens.RuleDetailViewModel
import py.com.cdco.financespy.screens.RuleFormViewModel
import py.com.cdco.financespy.screens.RulesListViewModel
import py.com.cdco.financespy.screens.SettingsViewModel
import py.com.cdco.financespy.screens.UpayImportViewModel
import py.com.cdco.financespy.screens.PdfStatementImportViewModel
import py.com.cdco.financespy.screens.TransactionFormViewModel
import py.com.cdco.financespy.screens.TransactionsViewModel
import py.com.cdco.financespy.sync.SyncEngine
import py.com.cdco.financespy.sync.currentIsoDate
import py.com.cdco.financespy.theme.AndroidUiVariantPreferences
import py.com.cdco.financespy.theme.UiVariant
import py.com.cdco.financespy.wallet.WalletCaptureHandler
import py.com.cdco.financespy.wallet.WalletLocationPreferences
import android.view.MotionEvent

class MainActivity : FragmentActivity() {
    companion object {
        var onCreateStartTime: Long = 0L
    }

    private val isLoggedIn = mutableStateOf<Boolean?>(null)
    private val needsOnboarding = mutableStateOf(false)
    private val isBiometricAuthenticated = mutableStateOf(false)

    // Set by the inactivity timeout. Forces the local device-credential gate
    // even if the biometric toggle is off; cleared on successful unlock.
    private val inactivityLocked = mutableStateOf(false)
    private val biometricUnavailable = mutableStateOf(false)
    private val securityPreferences by lazy { AndroidSecurityPreferences(applicationContext) }
    private val biometricLockEnabled = mutableStateOf(false)
    private val screenCaptureBlockEnabled = mutableStateOf(true)
    private val walletLocationPreferences by lazy { WalletLocationPreferences(applicationContext) }
    private val walletLocationCaptureEnabled = mutableStateOf(false)
    private val localAiPreferences by lazy { py.com.cdco.financespy.ai.LocalAiPreferences(applicationContext) }
    private val localAiEngine by lazy { py.com.cdco.financespy.ai.LocalLiteRtAiEngine(applicationContext, localAiPreferences) }
    private val localAiModelState = mutableStateOf(py.com.cdco.financespy.ai.LocalAiModelState())
    private val uiVariantPreferences by lazy { AndroidUiVariantPreferences(applicationContext) }
    private val uiVariant = mutableStateOf(UiVariant.DEFAULT)
    private val isOffline = mutableStateOf(false)
    private var networkCallback: android.net.ConnectivityManager.NetworkCallback? = null

    // App-level (not Activity-level) observer: fires only when the whole app
    // truly leaves the foreground, not on rotation/config-change recreation
    // (ProcessLifecycleOwner debounces those). Re-arms the gate so returning
    // from background always re-prompts, instead of relying on Activity
    // recreation which doesn't happen when the Activity is merely stopped.
    private val processLifecycleObserver = object : DefaultLifecycleObserver {
        override fun onStop(owner: LifecycleOwner) {
            isBiometricAuthenticated.value = false
        }
    }

    // registerForActivityResult debe llamarse antes de que la Activity entre
    // en STARTED -- por eso es una property de clase (eager), no algo armado
    // dentro de onCreate ni lazy.
    private var upayCsvPickedCallback: ((ByteArray, String) -> Unit)? = null
    private val upayCsvPickerLauncher = registerForActivityResult(ActivityResultContracts.GetContent()) { uri ->
        uri?.let { handleUpayCsvPicked(it) }
    }
    private var pdfFilePickedCallback: ((ByteArray, String) -> Unit)? = null
    private var pdfFilePickErrorCallback: ((String) -> Unit)? = null
    private val pdfFilePickerLauncher = registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri != null) {
            handlePdfFilePicked(uri)
        } else {
            pdfFilePickedCallback = null
            pdfFilePickErrorCallback = null
        }
    }
    private var invoicePhotoPickedCallback: ((ByteArray, String, String) -> Unit)? = null
    private var pendingCameraPhotoFile: java.io.File? = null
    private val invoicePhotoPickerLauncher = registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        uri?.let { handleInvoicePhotoPicked(it) } ?: run { invoicePhotoPickedCallback = null }
    }
    private val invoiceGalleryPickerLauncher = registerForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        uri?.let { handleInvoicePhotoPicked(it) } ?: run { invoicePhotoPickedCallback = null }
    }
    private val invoiceCameraLauncher = registerForActivityResult(ActivityResultContracts.TakePicture()) { success ->
        handleInvoiceCameraCaptured(success)
    }
    private val localAiModelPickerLauncher = registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        uri?.let { handleLocalAiModelPicked(it) }
    }

    // User turning the Settings toggle on is the trigger for the runtime
    // permission request (not app startup) -- the capture itself is
    // best-effort either way, so there's no reason to prompt before the
    // user has actually opted in. If denied, the toggle preference is left
    // as-is (true): Wallet capture then simply never finds the permission
    // granted at capture time and silently skips location, same as if the
    // user had left the toggle off -- no separate "denied" state to track.
    private val locationPermissionLauncher = registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { results ->
        val granted = results[Manifest.permission.ACCESS_FINE_LOCATION] == true ||
            results[Manifest.permission.ACCESS_COARSE_LOCATION] == true
        // The notification that triggers a capture arrives while this app is
        // in the background, so the plain (foreground-only) grant above is
        // not enough -- the fused provider silently refuses a fix for a
        // background app that only holds it. Android requires background
        // location to be requested as ITS OWN separate permission, and only
        // after the foreground one is already granted (requesting both at
        // once is rejected outright on Android 11+), hence chaining it here
        // rather than requesting it alongside foreground location above.
        if (granted && Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            requestBackgroundLocationIfNeeded()
        }
    }

    private val backgroundLocationPermissionLauncher = registerForActivityResult(ActivityResultContracts.RequestPermission()) { _ ->
        // No-op either way: WalletCaptureHandler re-checks permissions itself
        // on every capture (best-effort location, never blocks the
        // capture). If denied, capture keeps working exactly as it did
        // before this permission existed -- just without a location.
    }

    private fun requestBackgroundLocationIfNeeded() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.ACCESS_BACKGROUND_LOCATION
            ) != PackageManager.PERMISSION_GRANTED
        ) {
            backgroundLocationPermissionLauncher.launch(Manifest.permission.ACCESS_BACKGROUND_LOCATION)
        }
    }

    private var pendingLocationCallback: ((Double, Double) -> Unit)? = null
    private val foregroundLocationLauncher = registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { results ->
        val granted = results[Manifest.permission.ACCESS_FINE_LOCATION] == true ||
            results[Manifest.permission.ACCESS_COARSE_LOCATION] == true
        val callback = pendingLocationCallback
        pendingLocationCallback = null
        if (granted && callback != null) {
            fetchCurrentPreciseLocation(callback)
        }
    }

    private fun requestCurrentLocation(onLocation: (Double, Double) -> Unit) {
        val hasFine = ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_FINE_LOCATION) == PackageManager.PERMISSION_GRANTED
        val hasCoarse = ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_COARSE_LOCATION) == PackageManager.PERMISSION_GRANTED
        if (hasFine || hasCoarse) {
            fetchCurrentPreciseLocation(onLocation)
        } else {
            pendingLocationCallback = onLocation
            foregroundLocationLauncher.launch(
                arrayOf(
                    Manifest.permission.ACCESS_FINE_LOCATION,
                    Manifest.permission.ACCESS_COARSE_LOCATION
                )
            )
        }
    }

    @android.annotation.SuppressLint("MissingPermission")
    private fun fetchCurrentPreciseLocation(onLocation: (Double, Double) -> Unit) {
        val hasFine = ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.ACCESS_FINE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        val client = com.google.android.gms.location.LocationServices.getFusedLocationProviderClient(this)
        val cts = com.google.android.gms.tasks.CancellationTokenSource()
        val requestBuilder = com.google.android.gms.location.CurrentLocationRequest.Builder()
        if (hasFine) {
            requestBuilder
                .setPriority(com.google.android.gms.location.Priority.PRIORITY_HIGH_ACCURACY)
                .setGranularity(com.google.android.gms.location.Granularity.GRANULARITY_FINE)
                .setMaxUpdateAgeMillis(10_000L)
                .setDurationMillis(8_000L)
        } else {
            requestBuilder
                .setPriority(com.google.android.gms.location.Priority.PRIORITY_BALANCED_POWER_ACCURACY)
                .setGranularity(com.google.android.gms.location.Granularity.GRANULARITY_COARSE)
                .setDurationMillis(5_000L)
        }
        client.getCurrentLocation(requestBuilder.build(), cts.token)
            .addOnSuccessListener { location ->
                if (location != null) {
                    onLocation(location.latitude, location.longitude)
                } else {
                    client.lastLocation.addOnSuccessListener { last ->
                        if (last != null) {
                            onLocation(last.latitude, last.longitude)
                        }
                    }
                }
            }
    }

    private val tokenStorage by lazy { AndroidTokenStorage(applicationContext) }
    private val navPreferences by lazy { AndroidNavPreferences(applicationContext) }
    private val dashboardCache by lazy { AndroidDashboardCache(applicationContext) }
    private val offlineStore by lazy { py.com.cdco.financespy.cache.AndroidOfflineStore(applicationContext) }
    private val pendingCaptureStore by lazy { py.com.cdco.financespy.wallet.PendingCaptureStore(applicationContext) }
    private val httpClient by lazy { ApiClient.create(tokenStorage) }
    private val authRepository by lazy {
        AuthRepository(
            httpClient,
            tokenStorage,
            wipeLocalData = {
                // Room forbids main-thread queries; logout() runs on
                // lifecycleScope (Main), so hop to IO for the wipe.
                withContext(Dispatchers.IO) {
                    database.clearAllTables()
                    offlineStore.wipeAll()
                    dashboardCache.wipeAll()
                    pendingCaptureStore.wipeAll()
                    OwnerScope.clear(applicationContext)
                    // The wrapped refresh-token copy (if the biometric toggle
                    // was on) is tied to the session token being wiped above --
                    // stale ciphertext with no valid token behind it. The
                    // biometric-lock TOGGLE preference itself is left alone,
                    // same reasoning as securityPreferences below: it gets
                    // re-armed (re-wrapped against the new session's token)
                    // next time the user turns it on from Settings, or when
                    // they log back in while it's still on (see
                    // armBiometricRefreshTokenLock's caller).
                    BiometricRefreshTokenGuard.clear(applicationContext)
                    // Deliberately NOT wiped: securityPreferences (biometric
                    // lock + screen-capture-block toggles). Those are
                    // device-level security posture, not this user's data --
                    // clearing them would silently weaken the lock for
                    // whoever uses the device next, which is the opposite of
                    // what a "wipe on logout" is supposed to achieve.
                }
            }
        )
    }
    private val isDemoMode by lazy { intent.getBooleanExtra("demo_mode", false) }
    private val api: FinancePyApi by lazy {
        if (isDemoMode) py.com.cdco.financespy.api.DemoFinancePyApi() else FinancePyApi(httpClient)
    }
    private val database by lazy { buildDatabase() }
    private val syncEngine by lazy {
        SyncEngine(
            api = api,
            accountDao = database.accountDao(),
            entryDao = database.entryDao(),
            transactionDao = database.transactionDao(),
            ruleDao = database.ruleDao(),
            ruleRunDao = database.ruleRunDao(),
            goalDao = database.goalDao(),
            receivableDao = database.receivableDao(),
            offlineStore = offlineStore,
            currentDateProvider = { currentIsoDate() },
            onSyncFailure = { name, error -> Log.e("FinancePYSync", "sync '$name' failed", error) }
        )
    }
    private val outbox by lazy {
        py.com.cdco.financespy.sync.OfflineOutbox(
            api = api,
            store = offlineStore,
            now = { System.currentTimeMillis() },
            onFlushed = { syncEngine.syncAll() }
        )
    }
    private val dashboardViewModel by lazy {
        DashboardViewModel(
            scope = lifecycleScope,
            syncEngine = syncEngine,
            api = api,
            accountDao = database.accountDao(),
            entryDao = database.entryDao(),
            dashboardCache = dashboardCache
        )
    }
    private val budgetDashboardViewModel by lazy {
        BudgetDashboardViewModel(
            scope = lifecycleScope,
            api = api,
            store = offlineStore
        )
    }
    private val transactionsViewModel by lazy {
        TransactionsViewModel(
            scope = lifecycleScope,
            api = api,
            entryDao = database.entryDao(),
            transactionDao = database.transactionDao(),
            accountDao = database.accountDao(),
            outbox = outbox
        )
    }
    private val rulesListViewModel by lazy {
        RulesListViewModel(
            scope = lifecycleScope,
            ruleDao = database.ruleDao(),
            api = api
        )
    }
    private val goalsListViewModel by lazy {
        GoalsListViewModel(
            scope = lifecycleScope,
            api = api,
            goalDao = database.goalDao()
        )
    }
    private val receivablesListViewModel by lazy {
        ReceivablesListViewModel(
            scope = lifecycleScope,
            api = api,
            receivableDao = database.receivableDao()
        )
    }
    private val debtsListViewModel by lazy {
        DebtsListViewModel(
            scope = lifecycleScope,
            accountDao = database.accountDao()
        )
    }
    private val productsListViewModel by lazy {
        ProductsListViewModel(
            api = api,
            store = offlineStore
        )
    }
    private val salesListViewModel by lazy {
        SalesListViewModel(
            api = api,
            store = offlineStore
        )
    }
    private val purchaseOrdersListViewModel by lazy {
        PurchaseOrdersListViewModel(
            api = api,
            store = offlineStore
        )
    }
    private val fleetListViewModel by lazy {
        FleetListViewModel(
            scope = lifecycleScope,
            api = api,
            store = offlineStore
        )
    }
    private val settingsViewModel by lazy {
        SettingsViewModel(
            scope = lifecycleScope,
            api = api,
            authRepository = authRepository,
            outbox = outbox
        )
    }
    private val reportsViewModel by lazy {
        ReportsViewModel(
            scope = lifecycleScope,
            syncEngine = syncEngine,
            api = api,
            store = offlineStore
        )
    }
    private val investmentsListViewModel by lazy {
        InvestmentsListViewModel(api = api, store = offlineStore)
    }
    private val investmentPerformanceViewModel by lazy {
        InvestmentPerformanceViewModel(api = api, store = offlineStore)
    }
    private val onboardingViewModel by lazy {
        OnboardingViewModel(
            scope = lifecycleScope,
            api = api
        )
    }

    private val appLifecycleObserver by lazy {
        AppLifecycleObserver(applicationContext) {
            inactivityLocked.value = true
            isBiometricAuthenticated.value = false
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        val splashScreen = installSplashScreen()
        splashScreen.setKeepOnScreenCondition { isLoggedIn.value == null }

        onCreateStartTime = System.currentTimeMillis()
        Log.d("ColdStartProfile", "[Optimized] onCreate STARTED at $onCreateStartTime ms")
        super.onCreate(savedInstanceState)

        screenCaptureBlockEnabled.value = securityPreferences.isScreenCaptureBlockEnabled()
        applyScreenCaptureBlock(screenCaptureBlockEnabled.value)
        ProcessLifecycleOwner.get().lifecycle.addObserver(processLifecycleObserver)
        py.com.cdco.financespy.reminders.LoanReminderNotifier.scheduleDaily(this)
        py.com.cdco.financespy.reminders.LoanReminderNotifier.checkAndNotifyAsync(this)
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.TIRAMISU &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) !=
                PackageManager.PERMISSION_GRANTED
        ) {
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 9041)
        }
        biometricLockEnabled.value = securityPreferences.isBiometricLockEnabled()
        walletLocationCaptureEnabled.value = walletLocationPreferences.isLocationCaptureEnabled()
        localAiModelState.value = localAiPreferences.toModelState()
        // Covers users who opted in before ACCESS_BACKGROUND_LOCATION existed
        // in this app: the toggle is already on and foreground location
        // already granted, so nothing else will ever prompt them for the
        // background permission a capture actually needs.
        if (walletLocationCaptureEnabled.value &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_COARSE_LOCATION) ==
                PackageManager.PERMISSION_GRANTED
        ) {
            requestBackgroundLocationIfNeeded()
        }
        uiVariant.value = uiVariantPreferences.getUiVariant()
        registerConnectivityObserver()

        initDatabaseBuilder(applicationContext)

        ProcessLifecycleOwner.get().lifecycle.addObserver(appLifecycleObserver)

        // Deliver queued offline writes: on start/resume and every 30s while
        // the app is visible. flush() stops at the first unreachable result.
        lifecycleScope.launch {
            repeatOnLifecycle(androidx.lifecycle.Lifecycle.State.STARTED) {
                while (true) {
                    if (isLoggedIn.value == true) runCatching { outbox.flush() }
                    kotlinx.coroutines.delay(30_000)
                }
            }
        }

        if (isDemoMode) {
            uiVariant.value = UiVariant.IOS
            isLoggedIn.value = true
            appLifecycleObserver.isLoggedIn = true
            appLifecycleObserver.resetClock()
            screenCaptureBlockEnabled.value = false
            applyScreenCaptureBlock(false)
        }

        lifecycleScope.launch(Dispatchers.IO) {
            if (isDemoMode) return@launch
            val tAuthStart = System.currentTimeMillis()
            val loggedIn = authRepository.isLoggedIn()
            var onboardingNeeded = false
            if (loggedIn) {
                try {
                    // Cap it: with the server down the client's 30s connect
                    // timeout would otherwise pin the splash for 30s.
                    val offlineCache = OfflineCache(offlineStore)
                    val settings = withTimeoutOrNull(4_000L) { api.fetchFamilySettings() }?.also {
                        offlineCache.put(OfflineCacheKeys.FAMILY_SETTINGS, FamilySettingsDto.serializer(), it)
                    } ?: offlineCache.get(OfflineCacheKeys.FAMILY_SETTINGS, FamilySettingsDto.serializer())
                    onboardingNeeded = settings?.current_user?.needs_onboarding == true
                    // Data already fetched above, just reusing it: record who
                    // this device's local caches/outbox belong to now, so a
                    // different family logging in on the same device later
                    // doesn't see this one's offline data (see OwnerScope).
                    settings?.id?.let { OwnerScope.setCurrentOwnerId(applicationContext, it) }
                } catch (e: Exception) {
                    onboardingNeeded = false
                }
            }
            val tAuthEnd = System.currentTimeMillis()
            Log.d("ColdStartProfile", "[Optimized] Auth check on IO completed in ${tAuthEnd - tAuthStart} ms (isLoggedIn=$loggedIn, needsOnboarding=$onboardingNeeded)")
            withContext(Dispatchers.Main) {
                needsOnboarding.value = onboardingNeeded
                isLoggedIn.value = loggedIn
                appLifecycleObserver.isLoggedIn = loggedIn
                if (loggedIn) {
                    appLifecycleObserver.resetClock()
                }
            }
        }

        handleOAuthRedirect(intent)
        handleWidgetDeepLink(intent)

        val tSetContent = System.currentTimeMillis()
        Log.d("ColdStartProfile", "[Optimized] Calling setContent at +${tSetContent - onCreateStartTime} ms from onCreate")

        setContent {
            if (isLoggedIn.value == true && (biometricLockEnabled.value || inactivityLocked.value) && !isBiometricAuthenticated.value) {
                if (biometricUnavailable.value) {
                    Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                        Column(horizontalAlignment = Alignment.CenterHorizontally) {
                            Text("Configure un bloqueo de pantalla (PIN, patrón o huella) en su dispositivo para usar FinancePY.")
                            Button(onClick = {
                                startActivity(Intent(android.provider.Settings.ACTION_SECURITY_SETTINGS))
                            }) {
                                Text("Abrir configuración")
                            }
                        }
                    }
                } else {
                    LaunchedEffect(Unit) {
                        showBiometricPrompt()
                    }
                    Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                        Button(onClick = { showBiometricPrompt() }) {
                            Text("Desbloquear")
                        }
                    }
                }
            } else {
                App(
                isLoggedIn = isLoggedIn.value,
                api = api,
                navPreferences = navPreferences,
                needsOnboarding = needsOnboarding.value,
                onLoginClick = {
                    val url = authRepository.buildAuthorizationUrl()
                    startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                },
                onLoggedOut = {
                    isLoggedIn.value = false
                    appLifecycleObserver.isLoggedIn = false
                },
                onboardingViewModelFactory = { onboardingViewModel },
                dashboardViewModelFactory = { dashboardViewModel },
                budgetDashboardViewModelFactory = { budgetDashboardViewModel },
                budgetAllocationEditorViewModelFactory = { budgetId ->
                    BudgetAllocationEditorViewModel(
                        scope = lifecycleScope,
                        api = api,
                        budgetId = budgetId
                    )
                },
                transactionsViewModelFactory = { transactionsViewModel },
                transactionFormViewModelFactory = { transactionId ->
                    TransactionFormViewModel(scope = lifecycleScope, api = api, transactionId = transactionId, outbox = outbox,
                        entryDao = database.entryDao(), transactionDao = database.transactionDao())
                },
                rulesListViewModelFactory = { rulesListViewModel },
                ruleDetailViewModelFactory = { ruleId ->
                    RuleDetailViewModel(
                        scope = lifecycleScope, ruleId = ruleId, api = api,
                        ruleDao = database.ruleDao(), ruleRunDao = database.ruleRunDao()
                    )
                },
                ruleFormViewModelFactory = { ruleId ->
                    RuleFormViewModel(scope = lifecycleScope, ruleId = ruleId, api = api)
                },
                goalsListViewModelFactory = { goalsListViewModel },
                goalDetailViewModelFactory = { goalId ->
                    GoalDetailViewModel(
                        scope = lifecycleScope, goalId = goalId, api = api, goalDao = database.goalDao(),
                        outbox = outbox
                    )
                },
                goalFormViewModelFactory = { goalId ->
                    GoalFormViewModel(
                        scope = lifecycleScope, goalId = goalId, api = api,
                        goalDao = database.goalDao(), accountDao = database.accountDao(),
                        outbox = outbox
                    )
                },
                receivablesListViewModelFactory = { receivablesListViewModel },
                debtsListViewModelFactory = { debtsListViewModel },
                receivableDetailViewModelFactory = { receivableId ->
                    ReceivableDetailViewModel(
                        scope = lifecycleScope, receivableId = receivableId, api = api,
                        receivableDao = database.receivableDao(),
                        outbox = outbox
                    )
                },
                receivableFormViewModelFactory = { receivableId ->
                    ReceivableFormViewModel(
                        scope = lifecycleScope, receivableId = receivableId, api = api,
                        receivableDao = database.receivableDao(),
                        outbox = outbox
                    )
                },
                productsListViewModelFactory = { productsListViewModel },
                productFormViewModelFactory = { productId ->
                    ProductFormViewModel(productId = productId, api = api, store = offlineStore, outbox = outbox)
                },
                salesListViewModelFactory = { salesListViewModel },
                saleDetailViewModelFactory = { saleId ->
                    SaleDetailViewModel(saleId = saleId, api = api, store = offlineStore, outbox = outbox)
                },
                saleFormViewModelFactory = { saleId ->
                    SaleFormViewModel(saleId = saleId, api = api, accountDao = database.accountDao(), store = offlineStore, outbox = outbox)
                },
                purchaseOrdersListViewModelFactory = { purchaseOrdersListViewModel },
                purchaseOrderDetailViewModelFactory = { poId ->
                    PurchaseOrderDetailViewModel(purchaseOrderId = poId, api = api, store = offlineStore, outbox = outbox)
                },
                purchaseOrderFormViewModelFactory = { poId ->
                    PurchaseOrderFormViewModel(purchaseOrderId = poId, api = api, accountDao = database.accountDao(), store = offlineStore, outbox = outbox)
                },
                fleetListViewModelFactory = { fleetListViewModel },
                fleetVehicleDetailViewModelFactory = { vehicleId ->
                    FleetVehicleDetailViewModel(
                        scope = lifecycleScope,
                        vehicleId = vehicleId,
                        api = api,
                        store = offlineStore,
                        outbox = outbox
                    )
                },
                accountDetailViewModelFactory = { accountId ->
                    AccountDetailViewModel(
                        scope = lifecycleScope,
                        accountId = accountId,
                        accountDao = database.accountDao(),
                        entryDao = database.entryDao(),
                        api = api
                    )
                },
                accountFormViewModelFactory = { accountId ->
                    AccountFormViewModel(
                        scope = lifecycleScope,
                        api = api,
                        accountDao = database.accountDao(),
                        accountId = accountId
                    )
                },
                settingsViewModelFactory = { settingsViewModel },
                isBiometricLockEnabled = biometricLockEnabled.value,
                onToggleBiometricLock = { enabled ->
                    if (enabled) armBiometricRefreshTokenLock() else disarmBiometricRefreshTokenLock()
                },
                isScreenCaptureBlockEnabled = screenCaptureBlockEnabled.value,
                isOffline = isOffline.value,
                onToggleScreenCaptureBlock = { enabled ->
                    securityPreferences.setScreenCaptureBlockEnabled(enabled)
                    screenCaptureBlockEnabled.value = enabled
                    applyScreenCaptureBlock(enabled)
                },
                isWalletLocationCaptureEnabled = walletLocationCaptureEnabled.value,
                onToggleWalletLocationCapture = { enabled ->
                    walletLocationPreferences.setLocationCaptureEnabled(enabled)
                    walletLocationCaptureEnabled.value = enabled
                    if (enabled) {
                        val hasFine = ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.ACCESS_FINE_LOCATION
                        ) == PackageManager.PERMISSION_GRANTED
                        val hasCoarse = ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.ACCESS_COARSE_LOCATION
                        ) == PackageManager.PERMISSION_GRANTED
                        if (!hasFine && !hasCoarse) {
                            // locationPermissionLauncher's own callback chains into the
                            // background request once this one is granted.
                            locationPermissionLauncher.launch(
                                arrayOf(
                                    Manifest.permission.ACCESS_FINE_LOCATION,
                                    Manifest.permission.ACCESS_COARSE_LOCATION
                                )
                            )
                        } else {
                            // Foreground already granted (e.g. re-enabling the toggle) --
                            // nothing will trigger the background request otherwise.
                            requestBackgroundLocationIfNeeded()
                        }
                    }
                },
                uiVariant = uiVariant.value,
                onSelectUiVariant = { selected ->
                    uiVariantPreferences.setUiVariant(selected)
                    uiVariant.value = selected
                },
                reportsViewModelFactory = { reportsViewModel },
                investmentsListViewModelFactory = { investmentsListViewModel },
                investmentPerformanceViewModelFactory = { investmentPerformanceViewModel },
                holdingDetailViewModelFactory = { securityId -> HoldingDetailViewModel(api = api, securityId = securityId, store = offlineStore) },
                upayImportViewModelFactory = {
                    UpayImportViewModel(scope = lifecycleScope, api = api, accountDao = database.accountDao())
                },
                pdfStatementImportViewModelFactory = {
                    PdfStatementImportViewModel(scope = lifecycleScope, api = api, accountDao = database.accountDao())
                },
                onPickPdfFile = { onPicked, onError -> pickPdfFile(onPicked, onError) },
                onPickInvoicePhoto = { onPicked -> pickInvoicePhoto(onPicked) },
                onTakeInvoicePhoto = { onPicked -> takeInvoicePhoto(onPicked) },
                onPickInvoiceFromGallery = { onPicked -> pickInvoiceFromGallery(onPicked) },
                onRequestCurrentLocation = { onLocation -> requestCurrentLocation(onLocation) },
                chatsListViewModelFactory = { py.com.cdco.financespy.screens.ChatsListViewModel(scope = lifecycleScope, api = api, store = offlineStore) },
                chatViewModelFactory = { chatId -> py.com.cdco.financespy.screens.ChatViewModel(scope = lifecycleScope, api = api, chatId = chatId, store = offlineStore) },
                onOpenNotificationSettings = {
                    val intent = Intent("android.settings.ACTION_NOTIFICATION_LISTENER_SETTINGS").apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    startActivity(intent)
                },
                onShareFile = { bytes, filename, mimeType ->
                    shareFile(bytes, filename, mimeType)
                },
                onPickUpayCsv = { onPicked -> pickUpayCsv(onPicked) },
                outbox = outbox,
                deepLinkRoute = pendingDeepLinkRoute.value,
                onDeepLinkConsumed = { pendingDeepLinkRoute.value = null },
                quickActionTrigger = pendingQuickActionTrigger.value,
                onQuickActionConsumed = { pendingQuickActionTrigger.value = null },
                localAiAnalyzer = localAiEngine,
                localAiModelState = localAiModelState.value,
                onToggleLocalAi = { enabled ->
                    localAiPreferences.setEnabled(enabled)
                    localAiModelState.value = localAiPreferences.toModelState()
                },
                onPickLocalAiModel = {
                    localAiModelPickerLauncher.launch(arrayOf("*/*"))
                },
                onClearLocalAiModel = {
                    lifecycleScope.launch {
                        localAiEngine.close()
                        localAiPreferences.clearModel()
                        localAiModelState.value = localAiPreferences.toModelState(statusMessage = "Modelo local eliminado")
                    }
                },
                onSelectLocalAiBackend = { mode ->
                    localAiPreferences.setBackendMode(mode)
                    localAiModelState.value = localAiPreferences.toModelState()
                }
                )
            }
        }
    }


    private fun applyScreenCaptureBlock(enabled: Boolean) {
        if (enabled) {
            window.setFlags(WindowManager.LayoutParams.FLAG_SECURE, WindowManager.LayoutParams.FLAG_SECURE)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
    }

    private fun showBiometricPrompt() {
        // Only reach for the CryptoObject-backed (BIOMETRIC_STRONG-only --
        // Android doesn't allow crypto operations with BIOMETRIC_WEAK) gate
        // when the user opted into the toggle AND there's actually a wrapped
        // token behind it. Otherwise this is either the plain inactivity-lock
        // re-prompt (toggle off) or a first run right after the toggle was
        // turned on but before armBiometricRefreshTokenLock() finished --
        // both fall back to the plain UI-only gate, same as before this
        // change.
        val useCryptoGate = biometricLockEnabled.value && BiometricRefreshTokenGuard.hasWrappedToken(applicationContext)
        if (!useCryptoGate) {
            showPlainBiometricPrompt(disableBiometricLockOnSuccess = false)
            return
        }

        val allowedAuthenticators = BiometricManager.Authenticators.BIOMETRIC_STRONG or BiometricManager.Authenticators.DEVICE_CREDENTIAL
        val canAuthenticate = BiometricManager.from(this).canAuthenticate(allowedAuthenticators)

        if (canAuthenticate != BiometricManager.BIOMETRIC_SUCCESS) {
            // No biometric enrolled AND no device credential (PIN/pattern/password)
            // set -- fail CLOSED, not open. A financial app must never let an
            // unsecured device through the gate silently.
            biometricUnavailable.value = true
            return
        }

        val cipher = try {
            BiometricRefreshTokenGuard.decryptCipher(applicationContext)
        } catch (e: BiometricRefreshTokenGuard.GuardInvalidatedException) {
            // The Keystore key backing the crypto gate was permanently
            // invalidated (e.g. a new fingerprint/face was enrolled on the
            // device). This must NEVER unlock the app by itself -- reset the
            // broken guard and fall back to a plain (non-crypto) biometric/
            // device-credential prompt. Only once that fallback prompt is
            // actually passed do we disable the "biometric lock" toggle and
            // unlock; if it's cancelled or fails, the app stays locked.
            Log.w("FinancePYBiometric", "Biometric key invalidated, resetting guard and requiring a plain re-auth before unlocking", e)
            BiometricRefreshTokenGuard.reset(applicationContext)
            showPlainBiometricPrompt(disableBiometricLockOnSuccess = true)
            return
        }
        val cryptoObject = cipher?.let { BiometricPrompt.CryptoObject(it) }

        val executor = ContextCompat.getMainExecutor(this)
        val biometricPrompt = BiometricPrompt(this, executor,
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                    super.onAuthenticationSucceeded(result)
                    val resultCipher = result.cryptoObject?.cipher
                    if (resultCipher != null) {
                        try {
                            BiometricRefreshTokenGuard.unwrap(applicationContext, resultCipher)
                        } catch (e: Exception) {
                            // Ciphertext doesn't decrypt against this key/IV
                            // anymore. The user DID just pass a real crypto-
                            // gated biometric/device-credential check right
                            // above, so it's safe to unlock here -- this only
                            // resets the now-broken guard, it doesn't skip
                            // authentication like the invalidated-key path
                            // above would.
                            Log.e("FinancePYBiometric", "Wrapped refresh token failed to decrypt", e)
                            handleBiometricKeyInvalidated()
                            return
                        }
                    }
                    isBiometricAuthenticated.value = true
                    inactivityLocked.value = false
                    appLifecycleObserver.onUnlocked()
                }
                override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                    super.onAuthenticationError(errorCode, errString)
                }
            })

        val promptInfo = BiometricPrompt.PromptInfo.Builder()
            .setTitle("Autenticación Requerida")
            .setSubtitle("Desbloquee para acceder a FinanceSpy")
            .setAllowedAuthenticators(allowedAuthenticators)
            .build()

        if (cryptoObject != null) {
            biometricPrompt.authenticate(promptInfo, cryptoObject)
        } else {
            biometricPrompt.authenticate(promptInfo)
        }
    }

    /** Plain (non-CryptoObject) biometric/device-credential prompt. Used both
     * for the normal toggle-off inactivity gate and as the mandatory fallback
     * when the crypto-gated key was invalidated -- in the latter case
     * [disableBiometricLockOnSuccess] is true so the "biometric lock" toggle
     * is only turned off once this prompt is actually passed, never before. */
    private fun showPlainBiometricPrompt(disableBiometricLockOnSuccess: Boolean) {
        val allowedAuthenticators = BiometricManager.Authenticators.BIOMETRIC_WEAK or BiometricManager.Authenticators.DEVICE_CREDENTIAL
        val canAuthenticate = BiometricManager.from(this).canAuthenticate(allowedAuthenticators)

        if (canAuthenticate == BiometricManager.BIOMETRIC_SUCCESS) {
            val executor = ContextCompat.getMainExecutor(this)
            val biometricPrompt = BiometricPrompt(this, executor,
                object : BiometricPrompt.AuthenticationCallback() {
                    override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                        super.onAuthenticationSucceeded(result)
                        if (disableBiometricLockOnSuccess) {
                            securityPreferences.setBiometricLockEnabled(false)
                            biometricLockEnabled.value = false
                        }
                        isBiometricAuthenticated.value = true
                        inactivityLocked.value = false
                        appLifecycleObserver.onUnlocked()
                    }
                    override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                        super.onAuthenticationError(errorCode, errString)
                        // Cancelled or failed: stay locked, don't touch any state.
                    }
                })

            val promptInfo = BiometricPrompt.PromptInfo.Builder()
                .setTitle("Autenticación Requerida")
                .setSubtitle("Desbloquee para acceder a FinanceSpy")
                .setAllowedAuthenticators(allowedAuthenticators)
                .build()

            biometricPrompt.authenticate(promptInfo)
        } else if (disableBiometricLockOnSuccess) {
            // Invalidated-key recovery path but the device now has no
            // biometric enrollment AND no device credential either: there is
            // nothing left to verify the user against. Fail CLOSED (same
            // policy as the normal crypto-gated path), never unlock silently.
            biometricUnavailable.value = true
        } else if (biometricLockEnabled.value) {
            biometricUnavailable.value = true
        } else {
            // Lock came only from the inactivity timeout and the device has
            // no screen lock at all: nothing to verify against, and the
            // user never opted into the strict gate. Don't trap them.
            isBiometricAuthenticated.value = true
            inactivityLocked.value = false
            appLifecycleObserver.onUnlocked()
        }
    }

    /** Enables the biometric-lock toggle only after successfully wrapping the
     * current refresh token behind a fresh biometric/device-credential check
     * -- never flips the toggle on with nothing actually wrapped behind it.
     * On any failure (no key hardware, user cancels, permanently invalidated
     * key) the toggle is simply left as it was; nothing about the existing
     * token storage or session is touched.
     *
     * [onNotArmed] fires whenever this call ends WITHOUT the guard actually
     * getting (re-)armed behind a passed authentication check -- key prep
     * failure, or the prompt being cancelled/failed. Callers that already
     * marked the session as authenticated in anticipation of this call
     * succeeding (see handleOAuthRedirect) use it to walk that back instead
     * of leaving the app unlocked with no real check performed. */
    private fun armBiometricRefreshTokenLock(onNotArmed: (() -> Unit)? = null) {
        val cipher = try {
            BiometricRefreshTokenGuard.encryptCipher()
        } catch (e: BiometricRefreshTokenGuard.GuardInvalidatedException) {
            BiometricRefreshTokenGuard.reset(applicationContext)
            try {
                BiometricRefreshTokenGuard.encryptCipher()
            } catch (e2: Exception) {
                Log.e("FinancePYBiometric", "Could not prepare biometric key after reset", e2)
                onNotArmed?.invoke()
                return
            }
        } catch (e: Exception) {
            Log.e("FinancePYBiometric", "Could not prepare biometric key", e)
            onNotArmed?.invoke()
            return
        }

        val executor = ContextCompat.getMainExecutor(this)
        val prompt = BiometricPrompt(this, executor,
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                    super.onAuthenticationSucceeded(result)
                    val authenticatedCipher = result.cryptoObject?.cipher ?: return
                    lifecycleScope.launch {
                        val refreshToken = withContext(Dispatchers.IO) { tokenStorage.refreshToken() }
                        if (refreshToken == null) {
                            // Nothing to protect (shouldn't happen while
                            // logged in) -- don't enable a lock with an empty
                            // guard behind it.
                            return@launch
                        }
                        withContext(Dispatchers.IO) {
                            BiometricRefreshTokenGuard.storeWrapped(applicationContext, authenticatedCipher, refreshToken)
                        }
                        securityPreferences.setBiometricLockEnabled(true)
                        biometricLockEnabled.value = true
                    }
                }
                override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                    super.onAuthenticationError(errorCode, errString)
                    // Cancelled or failed: leave the toggle exactly as it was.
                    onNotArmed?.invoke()
                }
            })

        val promptInfo = BiometricPrompt.PromptInfo.Builder()
            .setTitle("Proteger FinancePY")
            .setSubtitle("Confirme su identidad para activar el bloqueo biométrico")
            .setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG or BiometricManager.Authenticators.DEVICE_CREDENTIAL)
            .build()

        prompt.authenticate(promptInfo, BiometricPrompt.CryptoObject(cipher))
    }

    private fun disarmBiometricRefreshTokenLock() {
        securityPreferences.setBiometricLockEnabled(false)
        biometricLockEnabled.value = false
        BiometricRefreshTokenGuard.clear(applicationContext)
    }

    /** Recovery path for a Keystore key that can no longer be used (biometric
     * enrollment changed since the toggle was turned on, or the wrapped
     * ciphertext no longer decrypts). Drops back to the un-gated state:
     * the toggle turns itself off and the guard resets, but the session
     * (AndroidTokenStorage's own token copy, Room DB, offline outbox) is
     * left completely untouched -- this failure is scoped to the extra
     * biometric-confirmation layer, not to the underlying auth/session,
     * so there is no reason to force a logout or lose queued offline work
     * over it. The user can re-enable the toggle from Settings, which
     * re-wraps against a fresh key. */
    private fun handleBiometricKeyInvalidated() {
        BiometricRefreshTokenGuard.reset(applicationContext)
        securityPreferences.setBiometricLockEnabled(false)
        biometricLockEnabled.value = false
        inactivityLocked.value = false
        isBiometricAuthenticated.value = true
        appLifecycleObserver.onUnlocked()
    }

    override fun dispatchTouchEvent(ev: MotionEvent?): Boolean {
        if (isLoggedIn.value == true) {
            val locked = appLifecycleObserver.updateInteractionTime()
            if (locked) {
                return true
            }
        }
        return super.dispatchTouchEvent(ev)
    }

    private fun shareFile(bytes: ByteArray, filename: String, mimeType: String) {
        lifecycleScope.launch(Dispatchers.IO) {
            try {
                val file = java.io.File(cacheDir, filename)
                file.writeBytes(bytes)
                val uri = androidx.core.content.FileProvider.getUriForFile(
                    this@MainActivity,
                    "$packageName.fileprovider",
                    file
                )
                val intent = Intent(Intent.ACTION_SEND).apply {
                    type = mimeType
                    putExtra(Intent.EXTRA_STREAM, uri)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                }
                withContext(Dispatchers.Main) {
                    startActivity(Intent.createChooser(intent, "Compartir archivo"))
                }
            } catch (e: Exception) {
                Log.e("FinancePYShare", "Error sharing file", e)
            }
        }
    }

    private fun pickUpayCsv(onPicked: (ByteArray, String) -> Unit) {
        upayCsvPickedCallback = onPicked
        upayCsvPickerLauncher.launch("*/*")
    }

    private fun handleUpayCsvPicked(uri: Uri) {
        val callback = upayCsvPickedCallback ?: return
        lifecycleScope.launch(Dispatchers.IO) {
            try {
                val fileName = contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                    val nameIndex = cursor.getColumnIndex(android.provider.OpenableColumns.DISPLAY_NAME)
                    if (cursor.moveToFirst() && nameIndex >= 0) cursor.getString(nameIndex) else null
                } ?: uri.lastPathSegment ?: "upay.csv"

                val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
                    ?: throw IllegalStateException("No se pudo leer el archivo seleccionado")

                withContext(Dispatchers.Main) {
                    callback(bytes, fileName)
                }
            } catch (e: Exception) {
                Log.e("FinancePYUpayImport", "Error reading picked CSV", e)
            } finally {
                upayCsvPickedCallback = null
            }
        }
    }

    private fun pickPdfFile(onPicked: (ByteArray, String) -> Unit, onError: (String) -> Unit = {}) {
        pdfFilePickedCallback = onPicked
        pdfFilePickErrorCallback = onError
        pdfFilePickerLauncher.launch(arrayOf("application/pdf"))
    }

    private fun handlePdfFilePicked(uri: Uri) {
        val callback = pdfFilePickedCallback ?: return
        val errorCallback = pdfFilePickErrorCallback
        lifecycleScope.launch(Dispatchers.IO) {
            try {
                val fileName = contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                    val nameIndex = cursor.getColumnIndex(android.provider.OpenableColumns.DISPLAY_NAME)
                    if (cursor.moveToFirst() && nameIndex >= 0) cursor.getString(nameIndex) else null
                } ?: uri.lastPathSegment ?: "extracto.pdf"

                val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
                    ?: throw IllegalStateException("No se pudo leer el archivo seleccionado")

                if (bytes.isEmpty()) {
                    throw IllegalStateException("El archivo PDF seleccionado está vacío")
                }

                withContext(Dispatchers.Main) {
                    callback(bytes, fileName)
                }
            } catch (e: Exception) {
                Log.e("FinancePYPdfImport", "Error reading picked PDF", e)
                withContext(Dispatchers.Main) {
                    errorCallback?.invoke(e.message ?: "No se pudo leer el PDF seleccionado")
                }
            } finally {
                pdfFilePickedCallback = null
                pdfFilePickErrorCallback = null
            }
        }
    }

    private fun pickInvoicePhoto(onPicked: (ByteArray, String, String) -> Unit) {
        invoicePhotoPickedCallback = onPicked
        invoicePhotoPickerLauncher.launch(arrayOf("image/*", "application/pdf"))
    }

    private fun pickInvoiceFromGallery(onPicked: (ByteArray, String, String) -> Unit) {
        invoicePhotoPickedCallback = onPicked
        invoiceGalleryPickerLauncher.launch(
            PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)
        )
    }

    private fun takeInvoicePhoto(onPicked: (ByteArray, String, String) -> Unit) {
        invoicePhotoPickedCallback = onPicked
        try {
            val photoFile = java.io.File.createTempFile("factura_cam_", ".jpg", cacheDir)
            pendingCameraPhotoFile = photoFile
            val uri = androidx.core.content.FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                photoFile
            )
            invoiceCameraLauncher.launch(uri)
        } catch (e: Exception) {
            Log.e("FinancePYInvoicePhoto", "Error launching camera for invoice photo", e)
            pendingCameraPhotoFile?.delete()
            pendingCameraPhotoFile = null
            invoicePhotoPickedCallback = null
        }
    }

    private fun handleInvoicePhotoPicked(uri: Uri) {
        val callback = invoicePhotoPickedCallback ?: return
        lifecycleScope.launch(Dispatchers.IO) {
            var tempImageFile: java.io.File? = null
            try {
                val rawFileName = contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                    val nameIndex = cursor.getColumnIndex(android.provider.OpenableColumns.DISPLAY_NAME)
                    if (cursor.moveToFirst() && nameIndex >= 0) cursor.getString(nameIndex) else null
                } ?: uri.lastPathSegment
                val detectedMime = contentResolver.getType(uri)
                    ?: if (rawFileName?.endsWith(".pdf", ignoreCase = true) == true) "application/pdf" else "image/jpeg"
                val isPdf = detectedMime.equals("application/pdf", ignoreCase = true) ||
                    rawFileName?.endsWith(".pdf", ignoreCase = true) == true

                if (isPdf) {
                    val fileName = rawFileName ?: "factura.pdf"
                    val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
                        ?: throw IllegalStateException("No se pudo leer el archivo seleccionado")
                    withContext(Dispatchers.Main) {
                        callback(bytes, fileName, "application/pdf")
                    }
                } else {
                    tempImageFile = java.io.File.createTempFile("factura_pick_", ".tmp", cacheDir)
                    contentResolver.openInputStream(uri)?.use { input ->
                        tempImageFile.outputStream().use { output -> input.copyTo(output) }
                    } ?: throw IllegalStateException("No se pudo leer la imagen seleccionada")

                    val bytes = compressInvoiceImage(tempImageFile)
                    val baseName = rawFileName?.substringBeforeLast('.')?.takeIf { it.isNotBlank() }
                        ?: "factura_${System.currentTimeMillis()}"
                    val fileName = "$baseName.jpg"
                    withContext(Dispatchers.Main) {
                        callback(bytes, fileName, "image/jpeg")
                    }
                }
            } catch (e: Exception) {
                Log.e("FinancePYInvoicePhoto", "Error reading picked invoice photo", e)
            } finally {
                tempImageFile?.delete()
                invoicePhotoPickedCallback = null
            }
        }
    }

    private fun handleInvoiceCameraCaptured(success: Boolean) {
        val callback = invoicePhotoPickedCallback
        val photoFile = pendingCameraPhotoFile
        pendingCameraPhotoFile = null
        if (!success || callback == null || photoFile == null || !photoFile.exists()) {
            photoFile?.delete()
            invoicePhotoPickedCallback = null
            return
        }
        lifecycleScope.launch(Dispatchers.IO) {
            try {
                val bytes = compressInvoiceImage(photoFile)
                val fileName = "factura_${System.currentTimeMillis()}.jpg"
                withContext(Dispatchers.Main) {
                    callback(bytes, fileName, "image/jpeg")
                }
            } catch (e: Exception) {
                Log.e("FinancePYInvoicePhoto", "Error processing captured invoice photo", e)
            } finally {
                photoFile.delete()
                invoicePhotoPickedCallback = null
            }
        }
    }

    private fun compressInvoiceImage(imageFile: java.io.File): ByteArray {
        val maxDimension = 2048
        val bounds = android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds = true }
        android.graphics.BitmapFactory.decodeFile(imageFile.absolutePath, bounds)
        var sampleSize = 1
        val rawMax = maxOf(bounds.outWidth, bounds.outHeight)
        if (rawMax > maxDimension) {
            while (rawMax / sampleSize > maxDimension * 2) {
                sampleSize *= 2
            }
        }
        val decodeOpts = android.graphics.BitmapFactory.Options().apply { inSampleSize = sampleSize }
        val sampled = android.graphics.BitmapFactory.decodeFile(imageFile.absolutePath, decodeOpts)
            ?: throw IllegalStateException("No se pudo decodificar la imagen seleccionada")

        val orientation = try {
            android.media.ExifInterface(imageFile.absolutePath).getAttributeInt(
                android.media.ExifInterface.TAG_ORIENTATION,
                android.media.ExifInterface.ORIENTATION_NORMAL
            )
        } catch (_: Exception) {
            android.media.ExifInterface.ORIENTATION_NORMAL
        }
        val rotationDegrees = when (orientation) {
            android.media.ExifInterface.ORIENTATION_ROTATE_90 -> 90f
            android.media.ExifInterface.ORIENTATION_ROTATE_180 -> 180f
            android.media.ExifInterface.ORIENTATION_ROTATE_270 -> 270f
            else -> 0f
        }

        val currentMax = maxOf(sampled.width, sampled.height)
        val scale = if (currentMax > maxDimension) maxDimension.toFloat() / currentMax.toFloat() else 1f
        val finalBitmap = if (scale < 1f || rotationDegrees != 0f) {
            val matrix = android.graphics.Matrix().apply {
                if (scale < 1f) postScale(scale, scale)
                if (rotationDegrees != 0f) postRotate(rotationDegrees)
            }
            android.graphics.Bitmap.createBitmap(sampled, 0, 0, sampled.width, sampled.height, matrix, true).also {
                if (it !== sampled) sampled.recycle()
            }
        } else {
            sampled
        }

        return java.io.ByteArrayOutputStream().use { out ->
            finalBitmap.compress(android.graphics.Bitmap.CompressFormat.JPEG, 90, out)
            finalBitmap.recycle()
            out.toByteArray()
        }
    }

    override fun onResume() {
        super.onResume()
        WalletCaptureHandler.retryPending(applicationContext)
        // Re-check in case the user just set up a screen lock from the
        // "Abrir configuración" redirect -- otherwise they'd be stuck on
        // that screen forever even after fixing it.
        if (biometricUnavailable.value) {
            biometricUnavailable.value = false
        }
    }

    private fun registerConnectivityObserver() {
        val cm = getSystemService(android.net.ConnectivityManager::class.java) ?: return
        val caps = cm.getNetworkCapabilities(cm.activeNetwork)
        isOffline.value = caps?.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_INTERNET) != true
        val cb = object : android.net.ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: android.net.Network) {
                runOnUiThread { isOffline.value = false }
                if (isLoggedIn.value == true) {
                    lifecycleScope.launch(Dispatchers.IO) { runCatching { outbox.flush() } }
                }
            }

            override fun onLost(network: android.net.Network) {
                val activeCaps = cm.getNetworkCapabilities(cm.activeNetwork)
                val stillOnline = activeCaps?.hasCapability(android.net.NetworkCapabilities.NET_CAPABILITY_INTERNET) == true
                runOnUiThread { isOffline.value = !stillOnline }
            }
        }
        networkCallback = cb
        runCatching { cm.registerDefaultNetworkCallback(cb) }
    }

    private fun handleLocalAiModelPicked(uri: Uri) {
        lifecycleScope.launch(Dispatchers.IO) {
            withContext(Dispatchers.Main) {
                localAiModelState.value = localAiPreferences.toModelState(isImporting = true, statusMessage = null)
            }
            try {
                val fileName = contentResolver.query(uri, null, null, null, null)?.use { cursor ->
                    val nameIndex = cursor.getColumnIndex(android.provider.OpenableColumns.DISPLAY_NAME)
                    if (cursor.moveToFirst() && nameIndex >= 0) cursor.getString(nameIndex) else null
                } ?: uri.lastPathSegment ?: "gemma-4.litertlm"

                val lower = fileName.lowercase()
                if (!lower.endsWith(".litertlm") && !lower.endsWith(".task") && !lower.endsWith(".bin")) {
                    withContext(Dispatchers.Main) {
                        localAiModelState.value = localAiPreferences.toModelState(
                            isImporting = false,
                            statusMessage = "Seleccioná un archivo .litertlm o .task válido"
                        )
                    }
                    return@launch
                }

                val modelsDir = java.io.File(filesDir, "local_ai").apply { mkdirs() }
                // Remove previous model copies before writing the new one
                modelsDir.listFiles()?.forEach { it.delete() }
                val destFile = java.io.File(modelsDir, fileName.replace(Regex("[^a-zA-Z0-9._-]"), "_"))

                contentResolver.openInputStream(uri)?.use { input ->
                    destFile.outputStream().use { output ->
                        input.copyTo(output, bufferSize = 64 * 1024)
                    }
                } ?: throw IllegalStateException("No se pudo leer el archivo seleccionado")

                localAiEngine.close()
                localAiPreferences.saveImportedModel(destFile.absolutePath, fileName, destFile.length())

                withContext(Dispatchers.Main) {
                    localAiModelState.value = localAiPreferences.toModelState(
                        isImporting = false,
                        statusMessage = "Modelo $fileName cargado y activado"
                    )
                }
            } catch (e: Exception) {
                Log.e("FinancePYLocalAI", "Error importing local LiteRT model", e)
                withContext(Dispatchers.Main) {
                    localAiModelState.value = localAiPreferences.toModelState(
                        isImporting = false,
                        statusMessage = "Error al importar modelo: ${e.message ?: "desconocido"}"
                    )
                }
            }
        }
    }

    override fun onDestroy() {
        lifecycleScope.launch { runCatching { localAiEngine.close() } }
        networkCallback?.let { cb ->
            runCatching {
                getSystemService(android.net.ConnectivityManager::class.java)?.unregisterNetworkCallback(cb)
            }
        }
        ProcessLifecycleOwner.get().lifecycle.removeObserver(processLifecycleObserver)
        ProcessLifecycleOwner.get().lifecycle.removeObserver(appLifecycleObserver)
        appLifecycleObserver.cleanUp()
        super.onDestroy()
    }

    private val pendingDeepLinkRoute = mutableStateOf<String?>(null)
    private val pendingQuickActionTrigger = mutableStateOf<String?>(null)

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleOAuthRedirect(intent)
        handleWidgetDeepLink(intent)
    }

    private fun handleWidgetDeepLink(intent: Intent?) {
        val uri = intent?.data ?: return
        if (uri.scheme != "financespy" || uri.host != "widgets") return
        val target = uri.pathSegments.firstOrNull()?.lowercase() ?: return
        when (target) {
            "scan_invoice", "scan_receipt" -> {
                pendingQuickActionTrigger.value = "scan_invoice"
                return
            }
            "quick_text" -> {
                pendingQuickActionTrigger.value = "quick_text"
                return
            }
        }
        pendingDeepLinkRoute.value = when (target) {
            "available", "dashboard" -> py.com.cdco.financespy.navigation.Routes.DASHBOARD
            "budgets", "budget" -> py.com.cdco.financespy.navigation.Routes.BUDGETS
            "recent_expenses", "expenses", "transactions" -> py.com.cdco.financespy.navigation.Routes.TRANSACTIONS
            "sales" -> py.com.cdco.financespy.navigation.Routes.SALES
            "investments", "market", "portfolio" -> py.com.cdco.financespy.navigation.Routes.INVESTMENTS
            else -> null
        }
    }

    private fun handleOAuthRedirect(intent: Intent) {
        val uri = intent.data ?: return
        if (uri.scheme != "financespy" || uri.host != "oauth") return
        val code = uri.getQueryParameter("code") ?: return
        val state = uri.getQueryParameter("state")
        lifecycleScope.launch {
            authRepository.exchangeCode(code, state)
                .onSuccess {
                    val settings = try { api.fetchFamilySettings() } catch (e: Exception) { null }
                    needsOnboarding.value = settings?.current_user?.needs_onboarding == true
                    settings?.id?.let { OwnerScope.setCurrentOwnerId(applicationContext, it) }
                    isLoggedIn.value = true
                    appLifecycleObserver.isLoggedIn = true
                    appLifecycleObserver.resetClock()
                    // logout()'s wipe clears the previous session's wrapped
                    // refresh token (see wipeLocalData above) but leaves the
                    // toggle itself on -- re-arm it against the fresh token
                    // so "biometric lock: on" keeps meaning what it says
                    // instead of silently falling back to the no-CryptoObject
                    // gate until the user happens to revisit Settings.
                    if (biometricLockEnabled.value) {
                        // Mark as already unlocked for this fresh session
                        // BEFORE triggering the re-arm prompt: otherwise the
                        // Compose lock screen's own LaunchedEffect would race
                        // it with a second, competing showBiometricPrompt()
                        // call (isLoggedIn=true + biometricLockEnabled=true +
                        // isBiometricAuthenticated=false is exactly its
                        // trigger condition). The user just came back from a
                        // live OAuth round-trip -- re-gating them immediately
                        // behind another prompt is redundant; the one prompt
                        // that follows is for re-arming the stronger guard,
                        // not for re-proving identity.
                        //
                        // IMPORTANT: this optimistic unlock must not become
                        // permanent unless the re-arm prompt actually
                        // succeeds. If it's cancelled, fails, or the key prep
                        // itself fails, walk isBiometricAuthenticated back to
                        // false so the normal LaunchedEffect gate re-engages
                        // and drives a real (WEAK/DEVICE_CREDENTIAL) prompt --
                        // the user must pass *some* check before the app
                        // stays usable while "biometric lock" is on.
                        isBiometricAuthenticated.value = true
                        armBiometricRefreshTokenLock(onNotArmed = {
                            isBiometricAuthenticated.value = false
                        })
                    }
                }
                .onFailure { e -> Log.e("FinancePYAuth", "exchangeCode failed", e) }
        }
    }
}
