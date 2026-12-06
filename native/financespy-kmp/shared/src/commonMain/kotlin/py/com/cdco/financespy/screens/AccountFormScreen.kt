package py.com.cdco.financespy.screens

import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import py.com.cdco.financespy.screens.components.BankLogoBadge
import py.com.cdco.financespy.screens.components.BankLogoCatalog
import py.com.cdco.financespy.theme.FinancePyColors

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AccountFormScreen(
    viewModel: AccountFormViewModel,
    onSaved: () -> Unit,
    onCancel: () -> Unit
) {
    val state by viewModel.state.collectAsState()

    Scaffold(
        topBar = {
            TopAppBar(
                title = {
                    Text(
                        if (viewModel.isEditMode) "Editar Cuenta" else "Nueva Cuenta",
                        style = MaterialTheme.typography.titleLarge
                    )
                },
                navigationIcon = {
                    IconButton(onClick = onCancel) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = "Volver")
                    }
                },
                colors = TopAppBarDefaults.topAppBarColors(
                    containerColor = FinancePyColors.container(),
                    titleContentColor = FinancePyColors.textPrimary()
                )
            )
        },
        containerColor = FinancePyColors.surface()
    ) { padding ->
        Column(
            modifier = Modifier
                .fillMaxSize()
                .padding(padding)
                .verticalScroll(rememberScrollState())
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            if (state.error != null) {
                Text(
                    text = state.error ?: "",
                    color = MaterialTheme.colorScheme.error,
                    style = MaterialTheme.typography.bodyMedium
                )
            }

            var typeExpanded by remember { mutableStateOf(false) }
            ExposedDropdownMenuBox(
                expanded = typeExpanded && !viewModel.isEditMode,
                onExpandedChange = { if (!viewModel.isEditMode) typeExpanded = !typeExpanded }
            ) {
                OutlinedTextField(
                    value = state.accountableType.label,
                    onValueChange = {},
                    readOnly = true,
                    enabled = !viewModel.isEditMode,
                    label = { Text("Tipo de cuenta") },
                    trailingIcon = {
                        if (!viewModel.isEditMode) {
                            ExposedDropdownMenuDefaults.TrailingIcon(expanded = typeExpanded)
                        }
                    },
                    modifier = Modifier.menuAnchor(MenuAnchorType.PrimaryNotEditable).fillMaxWidth()
                )
                ExposedDropdownMenu(
                    expanded = typeExpanded,
                    onDismissRequest = { typeExpanded = false }
                ) {
                    AccountableTypeOption.entries.forEach { option ->
                        DropdownMenuItem(
                            text = { Text(option.label) },
                            onClick = {
                                viewModel.selectType(option)
                                typeExpanded = false
                            }
                        )
                    }
                }
            }

            OutlinedTextField(
                value = state.name,
                onValueChange = { viewModel.updateName(it) },
                label = { Text("Nombre") },
                modifier = Modifier.fillMaxWidth(),
                singleLine = true
            )

            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                OutlinedTextField(
                    value = state.balance,
                    onValueChange = { viewModel.updateBalance(it) },
                    label = { Text(if (viewModel.isEditMode) "Saldo actual" else "Saldo inicial") },
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                    modifier = Modifier.weight(1f),
                    singleLine = true
                )
                OutlinedTextField(
                    value = state.currency,
                    onValueChange = { viewModel.updateCurrency(it) },
                    label = { Text("Moneda") },
                    modifier = Modifier.weight(1f),
                    singleLine = true
                )
            }

            OutlinedTextField(
                value = state.institutionName,
                onValueChange = { viewModel.updateInstitutionName(it) },
                label = { Text("Banco / Institución (opcional)") },
                modifier = Modifier.fillMaxWidth(),
                singleLine = true
            )

            // Campos extra según el tipo de cuenta elegido -- solo los que
            // el backend acepta para ese accountable_type (ver
            // PERMITTED_ACCOUNTABLE_ATTRS en Api::V1::AccountsController).
            when (state.accountableType) {
                AccountableTypeOption.CREDIT_CARD -> {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        OutlinedTextField(
                            value = state.availableCredit,
                            onValueChange = { viewModel.updateAvailableCredit(it) },
                            label = { Text("Crédito disponible") },
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                            modifier = Modifier.weight(1f),
                            singleLine = true
                        )
                        OutlinedTextField(
                            value = state.apr,
                            onValueChange = { viewModel.updateApr(it) },
                            label = { Text("TEA (%)") },
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                            modifier = Modifier.weight(1f),
                            singleLine = true
                        )
                    }
                }
                AccountableTypeOption.VEHICLE -> {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        OutlinedTextField(
                            value = state.vehicleMake,
                            onValueChange = { viewModel.updateVehicleMake(it) },
                            label = { Text("Marca") },
                            modifier = Modifier.weight(1f),
                            singleLine = true
                        )
                        OutlinedTextField(
                            value = state.vehicleModel,
                            onValueChange = { viewModel.updateVehicleModel(it) },
                            label = { Text("Modelo") },
                            modifier = Modifier.weight(1f),
                            singleLine = true
                        )
                    }
                    OutlinedTextField(
                        value = state.vehicleYear,
                        onValueChange = { viewModel.updateVehicleYear(it) },
                        label = { Text("Año") },
                        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                        modifier = Modifier.fillMaxWidth(),
                        singleLine = true
                    )
                }
                AccountableTypeOption.LOAN -> {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        OutlinedTextField(
                            value = state.interestRate,
                            onValueChange = { viewModel.updateInterestRate(it) },
                            label = { Text("Tasa de interés (%)") },
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
                            modifier = Modifier.weight(1f),
                            singleLine = true
                        )
                        OutlinedTextField(
                            value = state.termMonths,
                            onValueChange = { viewModel.updateTermMonths(it) },
                            label = { Text("Plazo (meses)") },
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Number),
                            modifier = Modifier.weight(1f),
                            singleLine = true
                        )
                    }
                }
                AccountableTypeOption.DEPOSITORY -> {
                    val depositoryOptions = listOf(
                        "" to "Estándar (Cuenta bancaria / Efectivo)",
                        "checking" to "Cuenta corriente",
                        "savings" to "Caja de ahorro",
                        "scheduled_savings" to "Ahorro Programado"
                    )
                    var subExpanded by remember { mutableStateOf(false) }
                    val selectedSubLabel = depositoryOptions.firstOrNull {
                        it.first == state.depositorySubtype
                    }?.second ?: state.depositorySubtype.ifBlank { "Estándar (Cuenta bancaria / Efectivo)" }

                    ExposedDropdownMenuBox(
                        expanded = subExpanded,
                        onExpandedChange = { subExpanded = !subExpanded }
                    ) {
                        OutlinedTextField(
                            value = selectedSubLabel,
                            onValueChange = {},
                            readOnly = true,
                            label = { Text("Subtipo (opcional)") },
                            trailingIcon = { ExposedDropdownMenuDefaults.TrailingIcon(expanded = subExpanded) },
                            modifier = Modifier.menuAnchor(MenuAnchorType.PrimaryNotEditable).fillMaxWidth()
                        )
                        ExposedDropdownMenu(
                            expanded = subExpanded,
                            onDismissRequest = { subExpanded = false }
                        ) {
                            depositoryOptions.forEach { (code, label) ->
                                DropdownMenuItem(
                                    text = { Text(label) },
                                    onClick = {
                                        viewModel.updateDepositorySubtype(code)
                                        subExpanded = false
                                    }
                                )
                            }
                        }
                    }

                    LinkedBankAccountDropdown(
                        selectedId = state.linkedAccountId,
                        availableBankAccounts = state.availableBankAccounts,
                        onSelect = { viewModel.updateLinkedAccountId(it) }
                    )
                }
                AccountableTypeOption.INVESTMENT -> {
                    val investmentOptions = listOf(
                        "" to "Inversión estándar",
                        "scheduled_savings" to "Ahorro Programado",
                        "brokerage" to "Casa de bolsa / Fondo mutuo",
                        "cda" to "CDA / Plazo fijo"
                    )
                    var invSubExpanded by remember { mutableStateOf(false) }
                    val selectedInvLabel = investmentOptions.firstOrNull {
                        it.first == state.investmentSubtype
                    }?.second ?: state.investmentSubtype.ifBlank { "Inversión estándar" }

                    ExposedDropdownMenuBox(
                        expanded = invSubExpanded,
                        onExpandedChange = { invSubExpanded = !invSubExpanded }
                    ) {
                        OutlinedTextField(
                            value = selectedInvLabel,
                            onValueChange = {},
                            readOnly = true,
                            label = { Text("Subtipo (opcional)") },
                            trailingIcon = { ExposedDropdownMenuDefaults.TrailingIcon(expanded = invSubExpanded) },
                            modifier = Modifier.menuAnchor(MenuAnchorType.PrimaryNotEditable).fillMaxWidth()
                        )
                        ExposedDropdownMenu(
                            expanded = invSubExpanded,
                            onDismissRequest = { invSubExpanded = false }
                        ) {
                            investmentOptions.forEach { (code, label) ->
                                DropdownMenuItem(
                                    text = { Text(label) },
                                    onClick = {
                                        viewModel.updateInvestmentSubtype(code)
                                        invSubExpanded = false
                                    }
                                )
                            }
                        }
                    }

                    LinkedBankAccountDropdown(
                        selectedId = state.linkedAccountId,
                        availableBankAccounts = state.availableBankAccounts,
                        onSelect = { viewModel.updateLinkedAccountId(it) }
                    )
                }
                else -> { /* Crypto y OtherAsset no tienen campos extra en este form */ }
            }

            OutlinedTextField(
                value = state.notes,
                onValueChange = { viewModel.updateNotes(it) },
                label = { Text("Notas (opcional)") },
                modifier = Modifier.fillMaxWidth(),
                minLines = 2
            )

            Spacer(modifier = Modifier.height(8.dp))

            Button(
                onClick = { viewModel.save(onSaved) },
                modifier = Modifier.fillMaxWidth(),
                enabled = !state.isSaving
            ) {
                if (state.isSaving) {
                    CircularProgressIndicator(modifier = Modifier.size(20.dp), strokeWidth = 2.dp)
                } else {
                    Text(if (viewModel.isEditMode) "Guardar cambios" else "Crear Cuenta")
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun LinkedBankAccountDropdown(
    selectedId: String?,
    availableBankAccounts: List<py.com.cdco.financespy.db.AccountEntity>,
    onSelect: (String?) -> Unit
) {
    if (availableBankAccounts.isEmpty()) return

    var expanded by remember { mutableStateOf(false) }
    val selected = availableBankAccounts.firstOrNull { it.id == selectedId }
    ExposedDropdownMenuBox(
        expanded = expanded,
        onExpandedChange = { expanded = !expanded }
    ) {
        OutlinedTextField(
            value = selected?.name ?: "Sin vincular (disponible)",
            onValueChange = {},
            readOnly = true,
            label = { Text("Cuenta bancaria vinculada (Ahorro Programado)") },
            supportingText = {
                Text("Si vinculás un banco, el saldo se muestra como congelado dentro de esa entidad.")
            },
            trailingIcon = { ExposedDropdownMenuDefaults.TrailingIcon(expanded = expanded) },
            modifier = Modifier.menuAnchor(MenuAnchorType.PrimaryNotEditable).fillMaxWidth()
        )
        ExposedDropdownMenu(
            expanded = expanded,
            onDismissRequest = { expanded = false }
        ) {
            DropdownMenuItem(
                text = { Text("Sin vincular") },
                onClick = {
                    onSelect(null)
                    expanded = false
                }
            )
            availableBankAccounts.forEach { bank ->
                DropdownMenuItem(
                    leadingIcon = {
                        val bankEntry = BankLogoCatalog.resolveForAccount(bank)
                        BankLogoBadge(
                            label = bank.name,
                            bankEntry = bankEntry,
                            fallbackColor = bankEntry?.accentColor ?: FinancePyColors.buttonBgPrimary(),
                            size = 24.dp,
                            cornerRadius = 6.dp
                        )
                    },
                    text = { Text("${bank.name} (${bank.currency})") },
                    onClick = {
                        onSelect(bank.id)
                        expanded = false
                    }
                )
            }
        }
    }
}
