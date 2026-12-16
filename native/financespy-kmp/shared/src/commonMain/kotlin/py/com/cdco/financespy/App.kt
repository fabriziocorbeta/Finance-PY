package py.com.cdco.financespy

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.ui.Alignment
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.blur
import androidx.compose.ui.unit.dp
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import py.com.cdco.financespy.ai.LocalAiAnalyzer
import py.com.cdco.financespy.ai.LocalAiModelState
import py.com.cdco.financespy.api.FinancePyApi
import py.com.cdco.financespy.navigation.NavItem
import py.com.cdco.financespy.navigation.NavItems
import py.com.cdco.financespy.navigation.NavPreferences
import py.com.cdco.financespy.navigation.Routes
import py.com.cdco.financespy.screens.NavCustomizationScreen
import py.com.cdco.financespy.screens.NavCustomizationViewModel
import py.com.cdco.financespy.theme.components.AppBottomNav
import py.com.cdco.financespy.theme.components.AppHamburgerMenu
import py.com.cdco.financespy.screens.AccountDetailScreen
import py.com.cdco.financespy.screens.AccountDetailViewModel
import py.com.cdco.financespy.screens.AccountFormScreen
import py.com.cdco.financespy.screens.AccountFormViewModel
import py.com.cdco.financespy.screens.BudgetAllocationEditorScreen
import py.com.cdco.financespy.screens.BudgetAllocationEditorViewModel
import py.com.cdco.financespy.screens.BudgetDashboardScreen
import py.com.cdco.financespy.screens.BudgetDashboardViewModel
import py.com.cdco.financespy.screens.DashboardScreen
import py.com.cdco.financespy.screens.DashboardViewModel
import py.com.cdco.financespy.screens.DebtsListScreen
import py.com.cdco.financespy.screens.DebtsListViewModel
import py.com.cdco.financespy.screens.FleetListScreen
import py.com.cdco.financespy.screens.FleetListViewModel
import py.com.cdco.financespy.screens.FleetVehicleDetailScreen
import py.com.cdco.financespy.screens.FleetVehicleDetailViewModel
import py.com.cdco.financespy.screens.GoalDetailScreen
import py.com.cdco.financespy.screens.GoalDetailViewModel
import py.com.cdco.financespy.screens.GoalFormScreen
import py.com.cdco.financespy.screens.GoalFormViewModel
import py.com.cdco.financespy.screens.GoalsListScreen
import py.com.cdco.financespy.screens.GoalsListViewModel
import py.com.cdco.financespy.screens.LoginScreen
import py.com.cdco.financespy.screens.OnboardingScreen
import py.com.cdco.financespy.screens.OnboardingViewModel
import py.com.cdco.financespy.screens.ReceivableDetailScreen
import py.com.cdco.financespy.screens.ReceivableDetailViewModel
import py.com.cdco.financespy.screens.ReceivableFormScreen
import py.com.cdco.financespy.screens.ReceivableFormViewModel
import py.com.cdco.financespy.screens.ReceivablesListScreen
import py.com.cdco.financespy.screens.ReceivablesListViewModel
import py.com.cdco.financespy.screens.ProductFormScreen
import py.com.cdco.financespy.screens.ProductFormViewModel
import py.com.cdco.financespy.screens.ProductsListScreen
import py.com.cdco.financespy.screens.ProductsListViewModel
import py.com.cdco.financespy.screens.PurchaseOrderDetailScreen
import py.com.cdco.financespy.screens.PurchaseOrderDetailViewModel
import py.com.cdco.financespy.screens.PurchaseOrderFormScreen
import py.com.cdco.financespy.screens.PurchaseOrderFormViewModel
import py.com.cdco.financespy.screens.PurchaseOrdersListScreen
import py.com.cdco.financespy.screens.PurchaseOrdersListViewModel
import py.com.cdco.financespy.screens.ReportsScreen
import py.com.cdco.financespy.screens.ReportsViewModel
import py.com.cdco.financespy.screens.InvestmentsListScreen
import py.com.cdco.financespy.screens.InvestmentsListViewModel
import py.com.cdco.financespy.screens.InvestmentPerformanceScreen
import py.com.cdco.financespy.screens.InvestmentPerformanceViewModel
import py.com.cdco.financespy.screens.HoldingDetailScreen
import py.com.cdco.financespy.screens.HoldingDetailViewModel
import py.com.cdco.financespy.screens.RuleDetailScreen
import py.com.cdco.financespy.screens.SaleDetailScreen
import py.com.cdco.financespy.screens.SaleDetailViewModel
import py.com.cdco.financespy.screens.SaleFormScreen
import py.com.cdco.financespy.screens.SaleFormViewModel
import py.com.cdco.financespy.screens.SalesListScreen
import py.com.cdco.financespy.screens.SalesListViewModel
import py.com.cdco.financespy.screens.RuleDetailViewModel
import py.com.cdco.financespy.screens.RuleFormScreen
import py.com.cdco.financespy.screens.RuleFormViewModel
import py.com.cdco.financespy.screens.RulesListScreen
import py.com.cdco.financespy.screens.RulesListViewModel
import py.com.cdco.financespy.screens.SettingsScreen
import py.com.cdco.financespy.screens.SettingsViewModel
import py.com.cdco.financespy.screens.UpayImportScreen
import py.com.cdco.financespy.screens.UpayImportViewModel
import py.com.cdco.financespy.screens.PdfStatementImportScreen
import py.com.cdco.financespy.screens.PdfStatementImportViewModel
import py.com.cdco.financespy.screens.TransactionFormScreen
import py.com.cdco.financespy.screens.TransactionFormViewModel
import py.com.cdco.financespy.screens.TransactionsScreen
import py.com.cdco.financespy.screens.TransactionsViewModel
import py.com.cdco.financespy.screens.ChatsListScreen
import py.com.cdco.financespy.screens.ChatsListViewModel
import py.com.cdco.financespy.screens.ChatScreen
import py.com.cdco.financespy.screens.ChatViewModel
import py.com.cdco.financespy.screens.QuickCaptureViewModel
import py.com.cdco.financespy.screens.components.QuickCaptureBottomSheet
import py.com.cdco.financespy.screens.components.QuickCaptureFloatingMenu
import py.com.cdco.financespy.api.dto.QuickCaptureDraft
import py.com.cdco.financespy.theme.FinancePyColors
import py.com.cdco.financespy.theme.FinancePyTheme
import py.com.cdco.financespy.theme.UiVariant
import py.com.cdco.financespy.theme.UiVariantPreferences

@Composable
fun App(
    isLoggedIn: Boolean?,
    api: FinancePyApi,
    navPreferences: NavPreferences,
    needsOnboarding: Boolean = false,
    onLoginClick: () -> Unit,
    onLoggedOut: () -> Unit,
    onboardingViewModelFactory: () -> OnboardingViewModel,
    dashboardViewModelFactory: () -> DashboardViewModel,
    budgetDashboardViewModelFactory: () -> BudgetDashboardViewModel,
    budgetAllocationEditorViewModelFactory: (String) -> BudgetAllocationEditorViewModel,
    transactionsViewModelFactory: () -> TransactionsViewModel,
    transactionFormViewModelFactory: (String?) -> TransactionFormViewModel,
    rulesListViewModelFactory: () -> RulesListViewModel,
    ruleDetailViewModelFactory: (String) -> RuleDetailViewModel,
    ruleFormViewModelFactory: (String?) -> RuleFormViewModel,
    goalsListViewModelFactory: () -> GoalsListViewModel,
    goalDetailViewModelFactory: (String) -> GoalDetailViewModel,
    goalFormViewModelFactory: (String?) -> GoalFormViewModel,
    receivablesListViewModelFactory: () -> ReceivablesListViewModel,
    receivableDetailViewModelFactory: (String) -> ReceivableDetailViewModel,
    receivableFormViewModelFactory: (String?) -> ReceivableFormViewModel,
    debtsListViewModelFactory: () -> DebtsListViewModel,
    productsListViewModelFactory: () -> ProductsListViewModel,
    productFormViewModelFactory: (String?) -> ProductFormViewModel,
    salesListViewModelFactory: () -> SalesListViewModel,
    saleDetailViewModelFactory: (String) -> SaleDetailViewModel,
    saleFormViewModelFactory: (String?) -> SaleFormViewModel,
    purchaseOrdersListViewModelFactory: () -> PurchaseOrdersListViewModel,
    purchaseOrderDetailViewModelFactory: (String) -> PurchaseOrderDetailViewModel,
    purchaseOrderFormViewModelFactory: (String?) -> PurchaseOrderFormViewModel,
    fleetListViewModelFactory: () -> FleetListViewModel,
    fleetVehicleDetailViewModelFactory: (String) -> FleetVehicleDetailViewModel,
    accountDetailViewModelFactory: (String) -> AccountDetailViewModel,
    accountFormViewModelFactory: (String?) -> AccountFormViewModel,
    settingsViewModelFactory: () -> SettingsViewModel,
    isBiometricLockEnabled: Boolean = false,
    onToggleBiometricLock: ((Boolean) -> Unit)? = null,
    isScreenCaptureBlockEnabled: Boolean = true,
    isOffline: Boolean = false,
    outbox: py.com.cdco.financespy.sync.OfflineOutbox? = null,
    onToggleScreenCaptureBlock: ((Boolean) -> Unit)? = null,
    isWalletLocationCaptureEnabled: Boolean = false,
    onToggleWalletLocationCapture: ((Boolean) -> Unit)? = null,
    uiVariant: UiVariant = UiVariant.DEFAULT,
    onSelectUiVariant: ((UiVariant) -> Unit)? = null,
    uiVariantPreferences: UiVariantPreferences? = null,
    reportsViewModelFactory: () -> ReportsViewModel,
    investmentsListViewModelFactory: () -> InvestmentsListViewModel = { TODO() },
    investmentPerformanceViewModelFactory: () -> InvestmentPerformanceViewModel = { TODO() },
    holdingDetailViewModelFactory: (String) -> HoldingDetailViewModel = { _ -> TODO() },
    upayImportViewModelFactory: () -> UpayImportViewModel,
    pdfStatementImportViewModelFactory: () -> PdfStatementImportViewModel,
    onOpenNotificationSettings: (() -> Unit)? = null,
    onShareFile: ((ByteArray, String, String) -> Unit)? = null,
    onPickUpayCsv: ((onPicked: (ByteArray, String) -> Unit) -> Unit)? = null,
    onPickPdfFile: ((onPicked: (ByteArray, String) -> Unit, onError: (String) -> Unit) -> Unit)? = null,
    onPickInvoicePhoto: ((onPicked: (ByteArray, String, String) -> Unit) -> Unit)? = null,
    onTakeInvoicePhoto: ((onPicked: (ByteArray, String, String) -> Unit) -> Unit)? = null,
    onPickInvoiceFromGallery: ((onPicked: (ByteArray, String, String) -> Unit) -> Unit)? = null,
    onRequestCurrentLocation: ((onLocation: (Double, Double) -> Unit) -> Unit)? = null,
    chatsListViewModelFactory: () -> ChatsListViewModel = { TODO() },
    chatViewModelFactory: (String?) -> ChatViewModel = { _ -> TODO() },
    deepLinkRoute: String? = null,
    onDeepLinkConsumed: (() -> Unit)? = null,
    quickActionTrigger: String? = null,
    onQuickActionConsumed: (() -> Unit)? = null,
    localAiAnalyzer: LocalAiAnalyzer? = null,
    localAiModelState: LocalAiModelState = LocalAiModelState(),
    onToggleLocalAi: ((Boolean) -> Unit)? = null,
    onPickLocalAiModel: (() -> Unit)? = null,
    onClearLocalAiModel: (() -> Unit)? = null,
    onSelectLocalAiBackend: ((String) -> Unit)? = null
) {
    var localUiVariant by remember(uiVariantPreferences) {
        mutableStateOf(uiVariantPreferences?.getUiVariant() ?: uiVariant)
    }
    val activeUiVariant = if (onSelectUiVariant != null) uiVariant else localUiVariant
    val handleSelectUiVariant: (UiVariant) -> Unit = { selected ->
        uiVariantPreferences?.setUiVariant(selected)
        localUiVariant = selected
        onSelectUiVariant?.invoke(selected)
    }

    FinancePyTheme(uiVariant = activeUiVariant) {
        if (isLoggedIn != null) {
            LaunchedEffect(Unit) {
                println("ColdStartProfile: FIRST FRAME RENDERED at ${System.currentTimeMillis()} ms")
            }
        }
        when (isLoggedIn) {
            null -> {}
            false -> LoginScreen(onLoginClick = onLoginClick)
            true -> {
                val navController = rememberNavController()
                val backStackEntry by navController.currentBackStackEntryAsState()
                val currentRoute = backStackEntry?.destination?.route

                LaunchedEffect(deepLinkRoute) {
                    val targetRoute = deepLinkRoute ?: return@LaunchedEffect
                    if (targetRoute != currentRoute) {
                        navController.navigate(targetRoute) {
                            popUpTo(Routes.DASHBOARD) { saveState = true }
                            launchSingleTop = true
                            restoreState = true
                        }
                    }
                    onDeepLinkConsumed?.invoke()
                }

                val settingsVm = remember { settingsViewModelFactory() }
                val settingsState by settingsVm.uiState.collectAsState()
                val isBusinessModeEnabled = settingsState.businessModeEnabled

                val appScope = rememberCoroutineScope()
                val navCustomizationVm = remember(isBusinessModeEnabled) {
                    NavCustomizationViewModel(appScope, navPreferences, api, isBusinessModeEnabled)
                }
                val navCustomizationState by navCustomizationVm.uiState.collectAsState()
                val pool = NavItems.pool(isBusinessModeEnabled)
                val barItems = navCustomizationState.selectedIds.mapNotNull { id -> pool.find { it.id == id } }
                val overflowItems = pool.filter { it.id !in navCustomizationState.selectedIds }

                var showHamburgerMenu by remember { mutableStateOf(false) }
                var showQuickFabMenu by remember { mutableStateOf(false) }
                var showQuickCaptureSheet by remember { mutableStateOf(false) }
                var pendingQuickDraft by remember { mutableStateOf<QuickCaptureDraft?>(null) }
                var quickCapturedLat by remember { mutableStateOf<Double?>(null) }
                var quickCapturedLng by remember { mutableStateOf<Double?>(null) }
                val quickCaptureVm = remember(localAiAnalyzer) { QuickCaptureViewModel(appScope, api, outbox, localAiAnalyzer) }

                fun triggerCameraQuickScan() {
                    val cameraLauncher = onTakeInvoicePhoto
                    if (cameraLauncher != null) {
                        if (isWalletLocationCaptureEnabled && onRequestCurrentLocation != null) {
                            onRequestCurrentLocation { lat, lng ->
                                quickCapturedLat = lat
                                quickCapturedLng = lng
                            }
                        }
                        cameraLauncher { bytes, name, mime ->
                            quickCaptureVm.startInvoiceAnalysis(bytes, name, mime)
                            showQuickCaptureSheet = true
                        }
                    } else if (onPickInvoicePhoto != null) {
                        onPickInvoicePhoto { bytes, name, mime ->
                            quickCaptureVm.startInvoiceAnalysis(bytes, name, mime)
                            showQuickCaptureSheet = true
                        }
                    } else {
                        navController.navigate(Routes.transactionFormCreate())
                    }
                }

                fun triggerFileQuickScan() {
                    val fileLauncher = onPickInvoicePhoto
                    if (fileLauncher != null) {
                        fileLauncher { bytes, name, mime ->
                            quickCaptureVm.startInvoiceAnalysis(bytes, name, mime)
                            showQuickCaptureSheet = true
                        }
                    } else {
                        navController.navigate(Routes.transactionFormCreate())
                    }
                }

                fun triggerGalleryQuickScan() {
                    val galleryLauncher = onPickInvoiceFromGallery ?: onPickInvoicePhoto
                    if (galleryLauncher != null) {
                        galleryLauncher { bytes, name, mime ->
                            quickCaptureVm.startInvoiceAnalysis(bytes, name, mime)
                            showQuickCaptureSheet = true
                        }
                    } else {
                        navController.navigate(Routes.transactionFormCreate())
                    }
                }

                LaunchedEffect(quickActionTrigger) {
                    val trigger = quickActionTrigger ?: return@LaunchedEffect
                    onQuickActionConsumed?.invoke()
                    when (trigger) {
                        "scan_invoice" -> triggerCameraQuickScan()
                        "quick_text" -> {
                            quickCaptureVm.openTextMode()
                            showQuickCaptureSheet = true
                        }
                    }
                }

                val businessRoutes = listOf(Routes.PRODUCTS, Routes.SALES, Routes.PURCHASE_ORDERS, Routes.FLEET)
                val isQuickExpenseFabRoute = currentRoute == Routes.DASHBOARD ||
                    currentRoute == Routes.BUDGETS ||
                    currentRoute == Routes.TRANSACTIONS ||
                    currentRoute == Routes.DEBTS ||
                    currentRoute == Routes.REPORTS
                val isTopLevelRoute = currentRoute == Routes.DASHBOARD ||
                    currentRoute == Routes.BUDGETS ||
                    currentRoute == Routes.TRANSACTIONS ||
                    currentRoute == Routes.RULES ||
                    currentRoute == Routes.GOALS ||
                    currentRoute == Routes.RECEIVABLES ||
                    currentRoute == Routes.DEBTS ||
                    currentRoute == Routes.REPORTS ||
                    (isBusinessModeEnabled && currentRoute in businessRoutes)

                fun navigateToItem(item: NavItem) {
                    if (item.route == currentRoute) {
                        showHamburgerMenu = false
                        return
                    }
                    navController.navigate(item.route) {
                        popUpTo(Routes.DASHBOARD) {
                            saveState = true
                        }
                        launchSingleTop = true
                        restoreState = true
                    }
                    showHamburgerMenu = false
                }

                Surface(
                    modifier = Modifier.fillMaxSize(),
                    color = FinancePyColors.surface()
                ) {
                    Box(
                        modifier = Modifier
                            .fillMaxSize()
                            .background(FinancePyColors.surface())
                    ) {
                        Scaffold(
                            modifier = Modifier
                                .fillMaxSize()
                                .background(FinancePyColors.surface())
                                .statusBarsPadding()
                                .let { mod ->
                                    if (activeUiVariant == UiVariant.IOS) mod else mod.navigationBarsPadding()
                                },
                            containerColor = FinancePyColors.surface(),
                            topBar = {
                                val pending by (outbox?.pendingCount ?: kotlinx.coroutines.flow.MutableStateFlow(0)).collectAsState()
                                val failed by (outbox?.failedCount ?: kotlinx.coroutines.flow.MutableStateFlow(0)).collectAsState()
                                if (isOffline || pending > 0 || failed > 0) {
                                    val bannerColor = if (isOffline && pending == 0 && failed == 0) {
                                        androidx.compose.ui.graphics.Color(0xFF334155)
                                    } else {
                                        androidx.compose.ui.graphics.Color(0xFF8A5A00)
                                    }
                                    val parts = buildList {
                                        if (isOffline) add("Sin conexión · Modo local")
                                        if (pending > 0) add("$pending pendiente(s) de sincronizar")
                                        if (failed > 0) add("$failed con error")
                                    }
                                    androidx.compose.material3.Text(
                                        text = parts.joinToString(" · "),
                                        color = androidx.compose.ui.graphics.Color.White,
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .background(bannerColor)
                                            .padding(horizontal = 16.dp, vertical = 6.dp)
                                    )
                                }
                            }
                            // No bottomBar slot here on purpose -- Scaffold reserves exactly
                            // its height as bottom innerPadding, which clips the NavHost
                            // content above it, leaving nothing behind the bar for its
                            // liquidGlass translucency to show. AppBottomNav is instead
                            // overlaid on top of the content below, in the outer Box, so
                            // screens scroll underneath it like iOS's floating tab bar.
                        ) { innerPadding ->
                        val startDestination = if (needsOnboarding) Routes.ONBOARDING else Routes.DASHBOARD

                        NavHost(
                            navController = navController,
                            startDestination = startDestination,
                            modifier = Modifier
                                .fillMaxSize()
                                .background(FinancePyColors.surface())
                                // Backdrop blur while the overflow sheet is
                                // open, the way iOS defocuses what is behind a
                                // sheet. Blur has to be applied to the content
                                // underneath -- a blur on the sheet itself
                                // would only smear the sheet. Needs API 31+;
                                // on older devices this is a no-op and the
                                // scrim alone provides the separation.
                                .blur(if (showHamburgerMenu) 18.dp else 0.dp)
                                .padding(top = innerPadding.calculateTopPadding())
                        ) {
                        composable(Routes.ONBOARDING) {
                            OnboardingScreen(
                                viewModel = remember { onboardingViewModelFactory() },
                                onComplete = {
                                    navController.navigate(Routes.DASHBOARD) {
                                        popUpTo(Routes.ONBOARDING) { inclusive = true }
                                    }
                                }
                            )
                        }
                        composable(Routes.DASHBOARD) {
                            DashboardScreen(
                                viewModel = remember { dashboardViewModelFactory() },
                                onAccountClick = { accountId -> navController.navigate(Routes.accountDetail(accountId)) },
                                onSettingsClick = { navController.navigate(Routes.SETTINGS) },
                                onAddAccount = { navController.navigate(Routes.accountFormCreate()) }
                            )
                        }
                        composable(Routes.SETTINGS) {
                            SettingsScreen(
                                viewModel = settingsVm,
                                onBack = { navController.popBackStack() },
                                onLoggedOut = onLoggedOut,
                                onOpenNotificationSettings = onOpenNotificationSettings,
                                isBiometricLockEnabled = isBiometricLockEnabled,
                                onToggleBiometricLock = onToggleBiometricLock,
                                isScreenCaptureBlockEnabled = isScreenCaptureBlockEnabled,
                                onToggleScreenCaptureBlock = onToggleScreenCaptureBlock,
                                isWalletLocationCaptureEnabled = isWalletLocationCaptureEnabled,
                                onToggleWalletLocationCapture = onToggleWalletLocationCapture,
                                onShareFile = onShareFile,
                                onNavigateToRules = { navController.navigate(Routes.RULES) },
                                onNavigateToNavCustomization = { navController.navigate(Routes.NAV_CUSTOMIZATION) },
                                onNavigateToUpayImport = { navController.navigate(Routes.UPAY_IMPORT) },
                                onNavigateToPdfStatementImport = { navController.navigate(Routes.PDF_STATEMENT_IMPORT) },
                                uiVariant = activeUiVariant,
                                onSelectUiVariant = handleSelectUiVariant,
                                localAiModelState = localAiModelState,
                                onToggleLocalAi = onToggleLocalAi,
                                onPickLocalAiModel = onPickLocalAiModel,
                                onClearLocalAiModel = onClearLocalAiModel,
                                onSelectLocalAiBackend = onSelectLocalAiBackend
                            )
                        }
                        composable(Routes.UPAY_IMPORT) {
                            val upayImportVm = remember { upayImportViewModelFactory() }
                            UpayImportScreen(
                                viewModel = upayImportVm,
                                onPickCsvFile = { onPicked -> onPickUpayCsv?.invoke(onPicked) },
                                onBack = { navController.popBackStack() }
                            )
                        }
                        composable(Routes.PDF_STATEMENT_IMPORT) {
                            val pdfImportVm = remember { pdfStatementImportViewModelFactory() }
                            PdfStatementImportScreen(
                                viewModel = pdfImportVm,
                                onPickPdfFile = { onPicked, onError -> onPickPdfFile?.invoke(onPicked, onError) },
                                onBack = { navController.popBackStack() }
                            )
                        }
                        composable(Routes.NAV_CUSTOMIZATION) {
                            NavCustomizationScreen(
                                viewModel = navCustomizationVm,
                                onBack = { navController.popBackStack() }
                            )
                        }
                        composable(Routes.BUDGETS) {
                            val budgetDashboardVm = remember { budgetDashboardViewModelFactory() }
                            BudgetDashboardScreen(
                                viewModel = budgetDashboardVm,
                                onNavigateToEditor = { budgetId ->
                                    navController.navigate(Routes.budgetAllocationEditor(budgetId))
                                },
                                onNavigateToCategoryTransactions = { _, _, _ ->
                                    navController.navigate(Routes.TRANSACTIONS)
                                }
                            )
                        }
                        composable(Routes.BUDGET_ALLOCATION_EDITOR) { entry ->
                            val budgetId = entry.arguments?.getString("budgetId") ?: return@composable
                            val editorVm = remember(budgetId) { budgetAllocationEditorViewModelFactory(budgetId) }
                            BudgetAllocationEditorScreen(
                                viewModel = editorVm,
                                onSaved = {
                                    budgetDashboardViewModelFactory().refresh()
                                    navController.popBackStack()
                                },
                                onBack = { navController.popBackStack() }
                            )
                        }
                        composable(Routes.TRANSACTIONS) {
                            TransactionsScreen(
                                viewModel = remember { transactionsViewModelFactory() },
                                onTransactionClick = { transactionId -> navController.navigate(Routes.transactionFormEdit(transactionId)) },
                                onCreateClick = { showQuickFabMenu = true },
                                showCreateFab = false
                            )
                        }
                        composable(Routes.TRANSACTION_FORM) { entry ->
                            val transactionId = entry.arguments?.getString("transactionId")
                            val formVm = remember(transactionId) {
                                transactionFormViewModelFactory(transactionId).also { created ->
                                    if (transactionId == null) {
                                        pendingQuickDraft?.let { draft ->
                                            created.applyQuickDraft(draft)
                                            pendingQuickDraft = null
                                        }
                                    }
                                }
                            }
                            TransactionFormScreen(
                                viewModel = formVm,
                                onSaved = {
                                    transactionsViewModelFactory().refresh()
                                    dashboardViewModelFactory().refresh()
                                    navController.popBackStack()
                                },
                                onCancel = { navController.popBackStack() },
                                onPickInvoicePhoto = onPickInvoicePhoto,
                                onTakeInvoicePhoto = onTakeInvoicePhoto,
                                onRequestCurrentLocation = onRequestCurrentLocation,
                                onPickInvoiceFromGallery = onPickInvoiceFromGallery
                            )
                        }
                        composable(Routes.RULES) {
                            RulesListScreen(
                                viewModel = remember { rulesListViewModelFactory() },
                                onRuleClick = { ruleId -> navController.navigate(Routes.ruleDetail(ruleId)) },
                                onCreateClick = { navController.navigate(Routes.ruleFormCreate()) }
                            )
                        }
                        composable(Routes.GOALS) {
                            GoalsListScreen(
                                viewModel = remember { goalsListViewModelFactory() },
                                onGoalClick = { goalId -> navController.navigate(Routes.goalDetail(goalId)) },
                                onCreateClick = { navController.navigate(Routes.goalFormCreate()) }
                            )
                        }
                        composable(Routes.ACCOUNT_DETAIL) { entry ->
                            val accountId = entry.arguments?.getString("accountId") ?: return@composable
                            AccountDetailScreen(
                                viewModel = remember(accountId) { accountDetailViewModelFactory(accountId) },
                                onImportStatement = { navController.navigate(Routes.PDF_STATEMENT_IMPORT) },
                                onEditAccount = { id -> navController.navigate(Routes.accountFormEdit(id)) },
                                onAccountDeleted = { navController.popBackStack() },
                                onAccountClick = { id -> navController.navigate(Routes.accountDetail(id)) }
                            )
                        }
                        composable(Routes.ACCOUNT_FORM) { entry ->
                            val accountId = entry.arguments?.getString("accountId")
                            AccountFormScreen(
                                viewModel = remember(accountId) { accountFormViewModelFactory(accountId) },
                                onSaved = { navController.popBackStack() },
                                onCancel = { navController.popBackStack() }
                            )
                        }
                        composable(Routes.RULE_DETAIL) { entry ->
                            val ruleId = entry.arguments?.getString("ruleId") ?: return@composable
                            RuleDetailScreen(
                                viewModel = remember(ruleId) { ruleDetailViewModelFactory(ruleId) },
                                onEditClick = { navController.navigate(Routes.ruleFormEdit(ruleId)) },
                                onDeleted = { navController.popBackStack(Routes.RULES, inclusive = false) }
                            )
                        }
                        composable(Routes.RULE_FORM) { entry ->
                            val ruleId = entry.arguments?.getString("ruleId")
                            RuleFormScreen(
                                viewModel = remember(ruleId) { ruleFormViewModelFactory(ruleId) },
                                onSaved = { navController.popBackStack() },
                                onCancel = { navController.popBackStack() }
                            )
                        }
                        composable(Routes.GOAL_DETAIL) { entry ->
                            val goalId = entry.arguments?.getString("goalId") ?: return@composable
                            GoalDetailScreen(
                                viewModel = remember(goalId) { goalDetailViewModelFactory(goalId) },
                                onEditClick = { navController.navigate(Routes.goalFormEdit(goalId)) },
                                onDeleted = { navController.popBackStack(Routes.GOALS, inclusive = false) }
                            )
                        }
                        composable(Routes.GOAL_FORM) { entry ->
                            val goalId = entry.arguments?.getString("goalId")
                            GoalFormScreen(
                                viewModel = remember(goalId) { goalFormViewModelFactory(goalId) },
                                onSaved = { navController.popBackStack() }
                            )
                        }
                        composable(Routes.RECEIVABLES) {
                            ReceivablesListScreen(
                                viewModel = remember { receivablesListViewModelFactory() },
                                onReceivableClick = { receivableId -> navController.navigate(Routes.receivableDetail(receivableId)) },
                                onCreateClick = { navController.navigate(Routes.receivableFormCreate()) }
                            )
                        }
                        composable(Routes.DEBTS) {
                            DebtsListScreen(
                                viewModel = remember { debtsListViewModelFactory() },
                                onAccountClick = { accountId -> navController.navigate(Routes.accountDetail(accountId)) }
                            )
                        }
                        composable(Routes.RECEIVABLE_DETAIL) { entry ->
                            val receivableId = entry.arguments?.getString("receivableId") ?: return@composable
                            ReceivableDetailScreen(
                                viewModel = remember(receivableId) { receivableDetailViewModelFactory(receivableId) },
                                onEditClick = { navController.navigate(Routes.receivableFormEdit(receivableId)) },
                                onDeleted = { navController.popBackStack(Routes.RECEIVABLES, inclusive = false) }
                            )
                        }
                        composable(Routes.RECEIVABLE_FORM) { entry ->
                            val receivableId = entry.arguments?.getString("receivableId")
                            ReceivableFormScreen(
                                viewModel = remember(receivableId) { receivableFormViewModelFactory(receivableId) },
                                onSaved = { navController.popBackStack() }
                            )
                        }
                        composable(Routes.PRODUCTS) {
                            ProductsListScreen(
                                viewModel = remember { productsListViewModelFactory() },
                                onProductClick = { productId -> navController.navigate(Routes.productFormEdit(productId)) },
                                onCreateClick = { navController.navigate(Routes.productFormCreate()) }
                            )
                        }
                        composable(Routes.PRODUCT_FORM) { entry ->
                            val productId = entry.arguments?.getString("productId")
                            ProductFormScreen(
                                viewModel = remember(productId) { productFormViewModelFactory(productId) },
                                onSaved = { navController.popBackStack() },
                                onBack = { navController.popBackStack() }
                            )
                        }
                        composable(Routes.SALES) {
                            SalesListScreen(
                                viewModel = remember { salesListViewModelFactory() },
                                onSaleClick = { saleId -> navController.navigate(Routes.saleDetail(saleId)) },
                                onCreateClick = { navController.navigate(Routes.saleFormCreate()) }
                            )
                        }
                        composable(Routes.SALE_DETAIL) { entry ->
                            val saleId = entry.arguments?.getString("saleId") ?: return@composable
                            SaleDetailScreen(
                                viewModel = remember(saleId) { saleDetailViewModelFactory(saleId) },
                                onEditClick = { navController.navigate(Routes.saleFormEdit(saleId)) },
                                onDeleted = { navController.popBackStack(Routes.SALES, inclusive = false) },
                                onBack = { navController.popBackStack() },
                                onPickInvoicePhoto = onPickInvoicePhoto,
                                onTakeInvoicePhoto = onTakeInvoicePhoto,
                                onPickInvoiceFromGallery = onPickInvoiceFromGallery
                            )
                        }
                        composable(Routes.SALE_FORM) { entry ->
                            val saleId = entry.arguments?.getString("saleId")
                            SaleFormScreen(
                                viewModel = remember(saleId) { saleFormViewModelFactory(saleId) },
                                onSaved = { navController.popBackStack() },
                                onCancel = { navController.popBackStack() },
                                onPickInvoicePhoto = onPickInvoicePhoto,
                                onTakeInvoicePhoto = onTakeInvoicePhoto,
                                onPickInvoiceFromGallery = onPickInvoiceFromGallery
                            )
                        }
                        composable(Routes.PURCHASE_ORDERS) {
                            PurchaseOrdersListScreen(
                                viewModel = remember { purchaseOrdersListViewModelFactory() },
                                onPurchaseOrderClick = { poId -> navController.navigate(Routes.purchaseOrderDetail(poId)) },
                                onCreateClick = { navController.navigate(Routes.purchaseOrderFormCreate()) }
                            )
                        }
                        composable(Routes.PURCHASE_ORDER_DETAIL) { entry ->
                            val poId = entry.arguments?.getString("purchaseOrderId") ?: return@composable
                            PurchaseOrderDetailScreen(
                                viewModel = remember(poId) { purchaseOrderDetailViewModelFactory(poId) },
                                onEditClick = { navController.navigate(Routes.purchaseOrderFormEdit(poId)) },
                                onDeleted = { navController.popBackStack(Routes.PURCHASE_ORDERS, inclusive = false) },
                                onBack = { navController.popBackStack() },
                                onPickInvoicePhoto = onPickInvoicePhoto,
                                onTakeInvoicePhoto = onTakeInvoicePhoto,
                                onPickInvoiceFromGallery = onPickInvoiceFromGallery
                            )
                        }
                        composable(Routes.PURCHASE_ORDER_FORM) { entry ->
                            val poId = entry.arguments?.getString("purchaseOrderId")
                            PurchaseOrderFormScreen(
                                viewModel = remember(poId) { purchaseOrderFormViewModelFactory(poId) },
                                onSaved = { navController.popBackStack() },
                                onCancel = { navController.popBackStack() },
                                onPickInvoicePhoto = onPickInvoicePhoto,
                                onTakeInvoicePhoto = onTakeInvoicePhoto,
                                onPickInvoiceFromGallery = onPickInvoiceFromGallery
                            )
                        }
                        composable(Routes.REPORTS) {
                            ReportsScreen(
                                viewModel = remember { reportsViewModelFactory() },
                                onShareFile = onShareFile,
                                onNavigateToInvestments = { navController.navigate(Routes.INVESTMENTS) }
                            )
                        }
                        composable(Routes.INVESTMENTS) {
                            InvestmentsListScreen(
                                viewModel = remember { investmentsListViewModelFactory() },
                                onAccountClick = { accountId -> navController.navigate(Routes.accountDetail(accountId)) },
                                onHoldingClick = { securityId -> navController.navigate(Routes.holdingDetail(securityId)) },
                                onViewPerformanceClick = { navController.navigate(Routes.INVESTMENT_PERFORMANCE) },
                                onBack = { navController.popBackStack() }
                            )
                        }
                        composable(Routes.INVESTMENT_PERFORMANCE) {
                            InvestmentPerformanceScreen(
                                viewModel = remember { investmentPerformanceViewModelFactory() },
                                onBack = { navController.popBackStack() }
                            )
                        }
                        composable(Routes.HOLDING_DETAIL) { entry ->
                            val securityId = entry.arguments?.getString("securityId") ?: return@composable
                            HoldingDetailScreen(
                                viewModel = remember(securityId) { holdingDetailViewModelFactory(securityId) },
                                onBack = { navController.popBackStack() }
                            )
                        }
                        composable(Routes.FLEET) {
                            FleetListScreen(
                                viewModel = remember { fleetListViewModelFactory() },
                                onVehicleClick = { vehicleId -> navController.navigate(Routes.fleetVehicleDetail(vehicleId)) }
                            )
                        }
                        composable(Routes.FLEET_VEHICLE_DETAIL) { entry ->
                            val vehicleId = entry.arguments?.getString("vehicleId") ?: return@composable
                            FleetVehicleDetailScreen(
                                viewModel = remember(vehicleId) { fleetVehicleDetailViewModelFactory(vehicleId) },
                                onBack = { navController.popBackStack() }
                            )
                        }
                        composable(Routes.CHAT) {
                            ChatsListScreen(
                                viewModel = remember { chatsListViewModelFactory() },
                                onChatClick = { chatId -> navController.navigate(Routes.chatDetail(chatId)) },
                                onNewChatClick = { navController.navigate(Routes.chatDetail("new")) }
                            )
                        }

                        composable(Routes.CHAT_DETAIL) { backStackEntry ->
                            val chatId = backStackEntry.arguments?.getString("chatId")
                            val chatViewModel = remember(chatId) { chatViewModelFactory(chatId) }
                            // Cancela el polling del asistente de ESTA instancia al salir de
                            // la pantalla o al cambiar de chat -- sin esto quedaba corriendo
                            // hasta 3 minutos en background sobre el chat viejo (el
                            // ViewModel lanzaba sus corrutinas en el lifecycleScope de la
                            // Activity, compartido entre todas las instancias).
                            DisposableEffect(chatViewModel) {
                                onDispose { chatViewModel.dispose() }
                            }
                            ChatScreen(
                                viewModel = chatViewModel,
                                onBackClick = { navController.popBackStack() },
                                onNavigateToPdfImport = { navController.navigate(Routes.PDF_STATEMENT_IMPORT) },
                                chatId = chatId
                            )
                        }
                    }

                    if (showHamburgerMenu) {
                        AppHamburgerMenu(
                            items = overflowItems,
                            onItemClick = { item -> navigateToItem(item) },
                            onDismiss = { showHamburgerMenu = false }
                        )
                    }
                }

                    if (isQuickExpenseFabRoute && !showHamburgerMenu) {
                        QuickCaptureFloatingMenu(
                            expanded = showQuickFabMenu,
                            onExpandedChange = { showQuickFabMenu = it },
                            onTakePhotoClick = { triggerCameraQuickScan() },
                            onPickFileClick = { triggerFileQuickScan() },
                            onQuickTextClick = {
                                quickCaptureVm.openTextMode()
                                showQuickCaptureSheet = true
                            },
                            onManualClick = {
                                pendingQuickDraft = null
                                navController.navigate(Routes.transactionFormCreate())
                            },
                            onPickGalleryClick = { triggerGalleryQuickScan() }
                        )
                    }

                    if (isTopLevelRoute) {
                        AppBottomNav(
                            items = barItems,
                            currentRoute = currentRoute,
                            onNavigate = { item ->
                                showQuickFabMenu = false
                                navigateToItem(item)
                            },
                            onMoreClick = if (overflowItems.isNotEmpty()) {
                                {
                                    showQuickFabMenu = false
                                    showHamburgerMenu = true
                                }
                            } else null,
                            modifier = Modifier.align(Alignment.BottomCenter)
                        )
                    }

                    if (showQuickCaptureSheet) {
                        QuickCaptureBottomSheet(
                            viewModel = quickCaptureVm,
                            onDismiss = { showQuickCaptureSheet = false },
                            onSaved = {
                                showQuickCaptureSheet = false
                                transactionsViewModelFactory().refresh()
                                dashboardViewModelFactory().refresh()
                            },
                            onEditDetails = { draft ->
                                showQuickCaptureSheet = false
                                pendingQuickDraft = draft
                                navController.navigate(Routes.transactionFormCreate())
                            },
                            onOpenManualEmpty = {
                                showQuickCaptureSheet = false
                                pendingQuickDraft = null
                                navController.navigate(Routes.transactionFormCreate())
                            },
                            onRetakePhoto = if (onTakeInvoicePhoto != null) {
                                { triggerCameraQuickScan() }
                            } else null,
                            capturedLatitude = quickCapturedLat,
                            capturedLongitude = quickCapturedLng
                        )
                    }
                    }
                }
            }
        }
    }
}
