package py.com.cdco.financespy.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.PictureAsPdf
import androidx.compose.material.icons.automirrored.filled.Rule
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material.icons.filled.UploadFile
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.material3.RadioButton
import androidx.compose.material3.RadioButtonDefaults
import py.com.cdco.financespy.ai.LocalAiModelState
import py.com.cdco.financespy.api.dto.FamilyExportDto
import py.com.cdco.financespy.theme.FinancePyColors
import py.com.cdco.financespy.theme.UiVariant
import py.com.cdco.financespy.theme.components.AppButton
import py.com.cdco.financespy.theme.components.AppCard
import py.com.cdco.financespy.theme.components.ButtonVariant
import py.com.cdco.financespy.theme.components.AppBottomNavOverlayClearance
import py.com.cdco.financespy.theme.components.AppSegmentedControl
import py.com.cdco.financespy.theme.components.modalGlassSurface

@Composable
fun SettingsScreen(
    viewModel: SettingsViewModel,
    onBack: () -> Unit,
    onLoggedOut: () -> Unit,
    onOpenNotificationSettings: (() -> Unit)? = null,
    isBiometricLockEnabled: Boolean = false,
    onToggleBiometricLock: ((Boolean) -> Unit)? = null,
    isScreenCaptureBlockEnabled: Boolean = true,
    onToggleScreenCaptureBlock: ((Boolean) -> Unit)? = null,
    isWalletLocationCaptureEnabled: Boolean = false,
    onToggleWalletLocationCapture: ((Boolean) -> Unit)? = null,
    onShareFile: ((ByteArray, String, String) -> Unit)? = null,
    onNavigateToRules: (() -> Unit)? = null,
    onNavigateToNavCustomization: (() -> Unit)? = null,
    onNavigateToUpayImport: (() -> Unit)? = null,
    onNavigateToPdfStatementImport: (() -> Unit)? = null,
    uiVariant: UiVariant = UiVariant.DEFAULT,
    onSelectUiVariant: ((UiVariant) -> Unit)? = null,
    localAiModelState: LocalAiModelState = LocalAiModelState(),
    onToggleLocalAi: ((Boolean) -> Unit)? = null,
    onPickLocalAiModel: (() -> Unit)? = null,
    onClearLocalAiModel: (() -> Unit)? = null,
    onSelectLocalAiBackend: ((String) -> Unit)? = null
) {
    val state by viewModel.uiState.collectAsState()
    val pendingOutboxCount by viewModel.pendingOutboxCount.collectAsState()

    // The view model outlives this screen and only loads in its init, so a
    // failure from an earlier visit stayed on screen (with an empty profile)
    // every time Ajustes was reopened. Retry when entering with a stale error.
    LaunchedEffect(Unit) {
        if (viewModel.uiState.value.error != null) viewModel.loadSettings()
    }
    var showLogoutDialog by remember { mutableStateOf(false) }
    var showPendingOutboxWarning by remember { mutableStateOf(false) }

    if (showLogoutDialog) {
        AlertDialog(
            modifier = Modifier.modalGlassSurface(RoundedCornerShape(28.dp)),
            onDismissRequest = { showLogoutDialog = false },
            title = {
                Text(
                    text = "¿Cerrar sesión?",
                    color = FinancePyColors.textPrimary()
                )
            },
            text = {
                Text(
                    text = "¿Estás seguro de que deseas cerrar sesión? Tendrás que volver a ingresar tus credenciales.",
                    color = FinancePyColors.textSecondary()
                )
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        showLogoutDialog = false
                        // If there's unsynced offline work, warn again before
                        // it's wiped along with everything else on logout --
                        // otherwise go straight through as before.
                        if (pendingOutboxCount > 0) {
                            showPendingOutboxWarning = true
                        } else {
                            viewModel.logout(onLoggedOut)
                        }
                    }
                ) {
                    Text(
                        text = "Confirmar",
                        color = FinancePyColors.destructive()
                    )
                }
            },
            dismissButton = {
                TextButton(
                    onClick = { showLogoutDialog = false }
                ) {
                    Text(
                        text = "Cancelar",
                        color = FinancePyColors.textPrimary()
                    )
                }
            },
            containerColor = Color.Transparent,
            titleContentColor = FinancePyColors.textPrimary(),
            textContentColor = FinancePyColors.textSecondary()
        )
    }

    if (showPendingOutboxWarning) {
        AlertDialog(
            modifier = Modifier.modalGlassSurface(RoundedCornerShape(28.dp)),
            onDismissRequest = { showPendingOutboxWarning = false },
            title = {
                Text(
                    text = "Cambios sin sincronizar",
                    color = FinancePyColors.textPrimary()
                )
            },
            text = {
                val plural = if (pendingOutboxCount == 1) "cambio" else "cambios"
                Text(
                    text = "Tenés $pendingOutboxCount $plural sin sincronizar que se van a perder si cerrás sesión ahora. ¿Continuar de todas formas?",
                    color = FinancePyColors.textSecondary()
                )
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        showPendingOutboxWarning = false
                        viewModel.logout(onLoggedOut)
                    }
                ) {
                    Text(
                        text = "Cerrar sesión igual",
                        color = FinancePyColors.destructive()
                    )
                }
            },
            dismissButton = {
                TextButton(
                    onClick = { showPendingOutboxWarning = false }
                ) {
                    Text(
                        text = "Cancelar",
                        color = FinancePyColors.textPrimary()
                    )
                }
            },
            containerColor = Color.Transparent,
            titleContentColor = FinancePyColors.textPrimary(),
            textContentColor = FinancePyColors.textSecondary()
        )
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(FinancePyColors.surface())
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 8.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            IconButton(onClick = onBack) {
                Icon(
                    imageVector = Icons.AutoMirrored.Filled.ArrowBack,
                    contentDescription = "Volver",
                    tint = FinancePyColors.textPrimary()
                )
            }
            Text(
                text = "Ajustes",
                style = MaterialTheme.typography.titleLarge.copy(fontWeight = FontWeight.Bold),
                color = FinancePyColors.textPrimary()
            )
        }

        if (state.isLoading) {
            Box(
                modifier = Modifier.fillMaxSize(),
                contentAlignment = Alignment.Center
            ) {
                CircularProgressIndicator(color = FinancePyColors.buttonBgPrimary())
            }
        } else {
            LazyColumn(
                modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(start = 16.dp, top = 16.dp, end = 16.dp, bottom = AppBottomNavOverlayClearance),
                verticalArrangement = Arrangement.spacedBy(20.dp)
            ) {
                state.error?.let { err ->
                    item {
                        Column {
                            Text(
                                text = err,
                                style = MaterialTheme.typography.bodyMedium,
                                color = FinancePyColors.destructive()
                            )
                            TextButton(onClick = { viewModel.loadSettings() }) {
                                Text("Reintentar")
                            }
                        }
                    }
                }

                item {
                    Text(
                        text = "Perfil",
                        style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.Bold),
                        color = FinancePyColors.textPrimary()
                    )
                    Spacer(modifier = Modifier.height(8.dp))
                    AppCard {
                        Column(
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(16.dp),
                            verticalArrangement = Arrangement.spacedBy(12.dp)
                        ) {
                            val user = state.currentUser
                            val name = user?.display_name
                                ?: listOfNotNull(user?.first_name, user?.last_name).joinToString(" ").presence()
                                ?: user?.email
                                ?: "Sin información"

                            ProfileItem(label = "Nombre", value = name)
                            ProfileItem(label = "Email", value = user?.email ?: "-")
                            ProfileItem(label = "Rol", value = user?.role?.uppercase() ?: "-")
                        }
                    }
                }

                item {
                    Text(
                        text = "Familia${state.familyName?.let { " ($it)" } ?: ""}",
                        style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.Bold),
                        color = FinancePyColors.textPrimary()
                    )
                    Spacer(modifier = Modifier.height(8.dp))
                }

                if (state.familyMembers.isEmpty()) {
                    item {
                        AppCard {
                            Text(
                                text = "No hay otros miembros registrados",
                                style = MaterialTheme.typography.bodyMedium,
                                color = FinancePyColors.textSecondary(),
                                modifier = Modifier.padding(16.dp)
                            )
                        }
                    }
                } else {
                    items(state.familyMembers) { member ->
                        AppCard {
                            Row(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(16.dp),
                                horizontalArrangement = Arrangement.SpaceBetween,
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                Column(modifier = Modifier.weight(1f)) {
                                    val name = member.display_name
                                        ?: listOfNotNull(member.first_name, member.last_name).joinToString(" ").presence()
                                        ?: member.email

                                    Text(
                                        text = name,
                                        style = MaterialTheme.typography.bodyLarge.copy(fontWeight = FontWeight.SemiBold),
                                        color = FinancePyColors.textPrimary()
                                    )
                                    if (name != member.email) {
                                        Text(
                                            text = member.email,
                                            style = MaterialTheme.typography.bodySmall,
                                            color = FinancePyColors.textSecondary()
                                        )
                                    }
                                }
                                Text(
                                    text = member.role.uppercase(),
                                    style = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.Bold),
                                    color = FinancePyColors.textSecondary(),
                                    modifier = Modifier.padding(start = 8.dp)
                                )
                            }
                        }
                    }
                }

                if (onSelectUiVariant != null) {
                    item {
                        Text(
                            text = "Apariencia",
                            style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.Bold),
                            color = FinancePyColors.textPrimary()
                        )
                        Spacer(modifier = Modifier.height(8.dp))
                        AppCard {
                            Column(
                                modifier = Modifier.fillMaxWidth(),
                                verticalArrangement = Arrangement.spacedBy(12.dp)
                            ) {
                                Text(
                                    text = "Variante de interfaz",
                                    style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.SemiBold),
                                    color = FinancePyColors.textPrimary()
                                )
                                AppSegmentedControl(
                                    options = UiVariant.entries.map { it to it.label },
                                    selected = uiVariant,
                                    onSelect = onSelectUiVariant,
                                    modifier = Modifier.fillMaxWidth()
                                )
                                UiVariant.entries.forEach { option ->
                                    val selected = option == uiVariant
                                    Row(
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .clickable { onSelectUiVariant(option) }
                                            .padding(vertical = 4.dp),
                                        verticalAlignment = Alignment.CenterVertically
                                    ) {
                                        RadioButton(
                                            selected = selected,
                                            onClick = { onSelectUiVariant(option) },
                                            colors = RadioButtonDefaults.colors(
                                                selectedColor = FinancePyColors.buttonBgPrimary(),
                                                unselectedColor = FinancePyColors.textSecondary()
                                            )
                                        )
                                        Spacer(modifier = Modifier.width(8.dp))
                                        Column(modifier = Modifier.weight(1f)) {
                                            Text(
                                                text = option.label,
                                                style = MaterialTheme.typography.bodyMedium.copy(
                                                    fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal
                                                ),
                                                color = FinancePyColors.textPrimary()
                                            )
                                            Text(
                                                text = option.description,
                                                style = MaterialTheme.typography.bodySmall,
                                                color = FinancePyColors.textSecondary()
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                if (onNavigateToRules != null || onNavigateToNavCustomization != null || (onNavigateToUpayImport != null && state.businessModeEnabled) || onNavigateToPdfStatementImport != null) {
                    item {
                        Text(
                            text = "Navegación",
                            style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.Bold),
                            color = FinancePyColors.textPrimary()
                        )
                        Spacer(modifier = Modifier.height(8.dp))
                        AppCard {
                            Column(modifier = Modifier.fillMaxWidth()) {
                                if (onNavigateToRules != null) {
                                    SettingsNavRow(
                                        icon = Icons.AutoMirrored.Filled.Rule,
                                        label = "Reglas",
                                        onClick = onNavigateToRules
                                    )
                                }
                                if (onNavigateToNavCustomization != null) {
                                    SettingsNavRow(
                                        icon = Icons.Filled.Tune,
                                        label = "Personalizar navegación",
                                        onClick = onNavigateToNavCustomization
                                    )
                                }
                                if (onNavigateToUpayImport != null && state.businessModeEnabled) {
                                    SettingsNavRow(
                                        icon = Icons.Filled.UploadFile,
                                        label = "Importar liquidación Upay",
                                        onClick = onNavigateToUpayImport
                                    )
                                }
                                if (onNavigateToPdfStatementImport != null) {
                                    SettingsNavRow(
                                        icon = Icons.Filled.PictureAsPdf,
                                        label = "Importar extracto (PDF)",
                                        onClick = onNavigateToPdfStatementImport
                                    )
                                }
                            }
                        }
                        Spacer(modifier = Modifier.height(16.dp))
                    }
                }

                // Family Data Backup (Admin only)
                if (state.currentUser?.role.equals("admin", ignoreCase = true)) {
                    item {
                        Text(
                            text = "Copia de Seguridad (Backup)",
                            style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.Bold),
                            color = FinancePyColors.textPrimary()
                        )
                        Spacer(modifier = Modifier.height(8.dp))
                        AppCard {
                            Column(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(16.dp),
                                verticalArrangement = Arrangement.spacedBy(12.dp)
                            ) {
                                Text(
                                    text = "Genera una copia de seguridad completa de los datos de tu familia en un archivo ZIP (cuentas, transacciones, reglas, categorías y NDJSON).",
                                    style = MaterialTheme.typography.bodyMedium,
                                    color = FinancePyColors.textSecondary()
                                )

                                AppButton(
                                    text = if (state.isCreatingExport) "Generando backup..." else "Crear nuevo backup",
                                    onClick = { viewModel.createFamilyExport() },
                                    enabled = !state.isCreatingExport,
                                    variant = ButtonVariant.Primary,
                                    modifier = Modifier.fillMaxWidth()
                                )
                            }
                        }
                    }

                    if (state.familyExports.isNotEmpty()) {
                        items(state.familyExports) { export ->
                            FamilyExportItem(
                                export = export,
                                isDownloading = state.downloadingExportId == export.id,
                                onDownload = {
                                    if (onShareFile != null) {
                                        viewModel.downloadAndShareExport(export, onShareFile)
                                    }
                                }
                            )
                        }
                    }
                }

                if (onToggleBiometricLock != null || onToggleScreenCaptureBlock != null || onToggleWalletLocationCapture != null) {
                    item {
                        Text(
                            text = "Seguridad",
                            style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.Bold),
                            color = FinancePyColors.textPrimary()
                        )
                        Spacer(modifier = Modifier.height(8.dp))
                        AppCard {
                            Column(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(16.dp),
                                verticalArrangement = Arrangement.spacedBy(16.dp)
                            ) {
                                if (onToggleBiometricLock != null) {
                                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                        Row(
                                            modifier = Modifier.fillMaxWidth(),
                                            horizontalArrangement = Arrangement.SpaceBetween,
                                            verticalAlignment = Alignment.CenterVertically
                                        ) {
                                            Text(
                                                text = "Bloqueo biométrico al abrir la app",
                                                style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.SemiBold),
                                                color = FinancePyColors.textPrimary(),
                                                modifier = Modifier.weight(1f)
                                            )
                                            Switch(
                                                checked = isBiometricLockEnabled,
                                                onCheckedChange = onToggleBiometricLock,
                                                colors = SwitchDefaults.colors(
                                                    checkedThumbColor = FinancePyColors.surface(),
                                                    checkedTrackColor = FinancePyColors.buttonBgPrimary(),
                                                    uncheckedThumbColor = FinancePyColors.surface(),
                                                    uncheckedTrackColor = FinancePyColors.borderSecondary()
                                                )
                                            )
                                        }
                                        Text(
                                            text = "Pide huella, rostro o PIN del dispositivo cada vez que abrís la app o volvés de segundo plano.",
                                            style = MaterialTheme.typography.bodyMedium,
                                            color = FinancePyColors.textSecondary()
                                        )
                                    }
                                }
                                if (onToggleScreenCaptureBlock != null) {
                                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                        Row(
                                            modifier = Modifier.fillMaxWidth(),
                                            horizontalArrangement = Arrangement.SpaceBetween,
                                            verticalAlignment = Alignment.CenterVertically
                                        ) {
                                            Text(
                                                text = "Bloquear capturas de pantalla",
                                                style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.SemiBold),
                                                color = FinancePyColors.textPrimary(),
                                                modifier = Modifier.weight(1f)
                                            )
                                            Switch(
                                                checked = isScreenCaptureBlockEnabled,
                                                onCheckedChange = onToggleScreenCaptureBlock,
                                                colors = SwitchDefaults.colors(
                                                    checkedThumbColor = FinancePyColors.surface(),
                                                    checkedTrackColor = FinancePyColors.buttonBgPrimary(),
                                                    uncheckedThumbColor = FinancePyColors.surface(),
                                                    uncheckedTrackColor = FinancePyColors.borderSecondary()
                                                )
                                            )
                                        }
                                        Text(
                                            text = "Impide screenshots y grabación de pantalla, y oculta el contenido en la vista de apps recientes. Activado por defecto.",
                                            style = MaterialTheme.typography.bodyMedium,
                                            color = FinancePyColors.textSecondary()
                                        )
                                    }
                                }
                                if (onToggleWalletLocationCapture != null) {
                                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                        Row(
                                            modifier = Modifier.fillMaxWidth(),
                                            horizontalArrangement = Arrangement.SpaceBetween,
                                            verticalAlignment = Alignment.CenterVertically
                                        ) {
                                            Text(
                                                text = "Ubicación en transacciones capturadas",
                                                style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.SemiBold),
                                                color = FinancePyColors.textPrimary(),
                                                modifier = Modifier.weight(1f)
                                            )
                                            Switch(
                                                checked = isWalletLocationCaptureEnabled,
                                                onCheckedChange = onToggleWalletLocationCapture,
                                                colors = SwitchDefaults.colors(
                                                    checkedThumbColor = FinancePyColors.surface(),
                                                    checkedTrackColor = FinancePyColors.buttonBgPrimary(),
                                                    uncheckedThumbColor = FinancePyColors.surface(),
                                                    uncheckedTrackColor = FinancePyColors.borderSecondary()
                                                )
                                            )
                                        }
                                        Text(
                                            text = "Guarda la ubicación del dispositivo (precisa si concedés ubicación precisa, o aproximada según tu elección) al detectar una notificación bancaria. Desactivado por defecto; pedirá permiso de ubicación la primera vez. Para que funcione, elegí \"Permitir todo el tiempo\" cuando el sistema lo pregunte: la notificación llega con la app en segundo plano.",
                                            style = MaterialTheme.typography.bodyMedium,
                                            color = FinancePyColors.textSecondary()
                                        )
                                    }
                                }
                            }
                        }
                    }
                }

                if (localAiModelState.isSupported && onPickLocalAiModel != null) {
                    item {
                        Text(
                            text = "IA Local (LiteRT / Gemma 4)",
                            style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.Bold),
                            color = FinancePyColors.textPrimary()
                        )
                        Spacer(modifier = Modifier.height(8.dp))
                        AppCard {
                            Column(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(16.dp),
                                verticalArrangement = Arrangement.spacedBy(12.dp)
                            ) {
                                Row(
                                    modifier = Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.SpaceBetween,
                                    verticalAlignment = Alignment.CenterVertically
                                ) {
                                    Text(
                                        text = "Usar IA local en el dispositivo",
                                        style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.SemiBold),
                                        color = FinancePyColors.textPrimary(),
                                        modifier = Modifier.weight(1f)
                                    )
                                    Switch(
                                        checked = localAiModelState.isEnabled,
                                        enabled = localAiModelState.modelName != null && !localAiModelState.isImportingModel,
                                        onCheckedChange = { enabled -> onToggleLocalAi?.invoke(enabled) },
                                        colors = SwitchDefaults.colors(
                                            checkedThumbColor = FinancePyColors.surface(),
                                            checkedTrackColor = FinancePyColors.buttonBgPrimary(),
                                            uncheckedThumbColor = FinancePyColors.surface(),
                                            uncheckedTrackColor = FinancePyColors.borderSecondary()
                                        )
                                    )
                                }

                                Text(
                                    text = if (localAiModelState.modelName != null) {
                                        val mb = localAiModelState.modelSizeBytes / (1024L * 1024L)
                                        "Modelo activo: ${localAiModelState.modelName} ($mb MB). Procesa fotos y texto rápido directo en tu teléfono (con respaldo automático al servidor si falla)."
                                    } else {
                                        "Seleccioná un archivo .litertlm o .task (ej. Gemma 4 E4B IT) para analizar facturas y texto rápido directo en tu celular, incluso sin internet."
                                    },
                                    style = MaterialTheme.typography.bodySmall,
                                    color = FinancePyColors.textSecondary()
                                )

                                if (localAiModelState.isImportingModel) {
                                    Row(
                                        verticalAlignment = Alignment.CenterVertically,
                                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                                    ) {
                                        CircularProgressIndicator(modifier = Modifier.size(18.dp), strokeWidth = 2.dp)
                                        Text(
                                            text = "Copiando modelo al almacenamiento interno...",
                                            style = MaterialTheme.typography.bodySmall,
                                            color = FinancePyColors.textSecondary()
                                        )
                                    }
                                }

                                localAiModelState.statusMessage?.let { msg ->
                                    Text(
                                        text = msg,
                                        style = MaterialTheme.typography.bodySmall,
                                        color = FinancePyColors.buttonBgPrimary()
                                    )
                                }

                                if (localAiModelState.modelName != null && onSelectLocalAiBackend != null) {
                                    AppSegmentedControl(
                                        options = listOf("GPU" to "GPU (Rápido)", "CPU" to "CPU (Compatible)"),
                                        selected = localAiModelState.backendMode,
                                        onSelect = onSelectLocalAiBackend,
                                        modifier = Modifier.fillMaxWidth()
                                    )
                                }

                                AppButton(
                                    text = if (localAiModelState.modelName != null) "Cambiar archivo .litertlm / .task" else "Seleccionar modelo (.litertlm / .task)",
                                    onClick = onPickLocalAiModel,
                                    enabled = !localAiModelState.isImportingModel,
                                    modifier = Modifier.fillMaxWidth()
                                )

                                if (localAiModelState.modelName != null && onClearLocalAiModel != null) {
                                    AppButton(
                                        text = "Eliminar modelo local",
                                        variant = ButtonVariant.Secondary,
                                        onClick = onClearLocalAiModel,
                                        enabled = !localAiModelState.isImportingModel,
                                        modifier = Modifier.fillMaxWidth()
                                    )
                                }
                            }
                        }
                    }
                }

                if (onOpenNotificationSettings != null) {
                    item {
                        Text(
                            text = "Captura de Wallet",
                            style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.Bold),
                            color = FinancePyColors.textPrimary()
                        )
                        Spacer(modifier = Modifier.height(8.dp))
                        AppCard {
                            Column(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .padding(16.dp),
                                verticalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                Text(
                                    text = "Permite a FinancePY capturar automáticamente compras enviadas por Google Wallet al recibir la notificación del sistema.",
                                    style = MaterialTheme.typography.bodyMedium,
                                    color = FinancePyColors.textSecondary()
                                )
                                Spacer(modifier = Modifier.height(4.dp))
                                AppButton(
                                    text = "Activar acceso a notificaciones",
                                    onClick = onOpenNotificationSettings,
                                    variant = ButtonVariant.Secondary,
                                    modifier = Modifier.fillMaxWidth()
                                )
                            }
                        }
                    }
                }

                item {
                    Spacer(modifier = Modifier.height(12.dp))
                    AppButton(
                        text = "Cerrar sesión",
                        onClick = { showLogoutDialog = true },
                        variant = ButtonVariant.Destructive,
                        modifier = Modifier.fillMaxWidth()
                    )
                }
            }
        }
    }
}

@Composable
private fun SettingsNavRow(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    label: String,
    onClick: () -> Unit
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(
            imageVector = icon,
            contentDescription = label,
            tint = FinancePyColors.textSecondary(),
            modifier = Modifier.size(20.dp)
        )
        Spacer(modifier = Modifier.width(12.dp))
        Text(
            text = label,
            style = MaterialTheme.typography.bodyMedium,
            color = FinancePyColors.textPrimary(),
            modifier = Modifier.weight(1f)
        )
        Icon(
            imageVector = Icons.AutoMirrored.Filled.KeyboardArrowRight,
            contentDescription = null,
            tint = FinancePyColors.textSubdued()
        )
    }
}

@Composable
private fun ProfileItem(label: String, value: String) {
    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(
            text = label,
            style = MaterialTheme.typography.bodyMedium,
            color = FinancePyColors.textSecondary()
        )
        Spacer(modifier = Modifier.width(16.dp))
        Text(
            text = value,
            style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.SemiBold),
            color = FinancePyColors.textPrimary()
        )
    }
}

@Composable
private fun FamilyExportItem(
    export: FamilyExportDto,
    isDownloading: Boolean,
    onDownload: () -> Unit
) {
    AppCard {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = export.filename ?: "Copia de seguridad",
                        style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.SemiBold),
                        color = FinancePyColors.textPrimary()
                    )
                    Text(
                        text = export.created_at.take(19).replace("T", " "),
                        style = MaterialTheme.typography.bodySmall,
                        color = FinancePyColors.textSecondary()
                    )
                }

                val (statusText, statusColor) = when (export.status) {
                    "completed" -> "Completado" to FinancePyColors.success()
                    "failed" -> "Fallido" to FinancePyColors.destructive()
                    "processing" -> "Procesando..." to FinancePyColors.warning()
                    else -> "Pendiente..." to FinancePyColors.textSecondary()
                }

                Surface(
                    color = statusColor.copy(alpha = 0.15f),
                    shape = RoundedCornerShape(12.dp)
                ) {
                    Text(
                        text = statusText,
                        style = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.Bold),
                        color = statusColor,
                        modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp)
                    )
                }
            }

            if (export.downloadable) {
                Spacer(modifier = Modifier.height(4.dp))
                AppButton(
                    text = if (isDownloading) "Descargando..." else "Descargar / Compartir",
                    onClick = onDownload,
                    enabled = !isDownloading,
                    variant = ButtonVariant.Secondary,
                    modifier = Modifier.fillMaxWidth()
                )
            }
        }
    }
}

private fun String.presence(): String? = if (this.isBlank()) null else this
