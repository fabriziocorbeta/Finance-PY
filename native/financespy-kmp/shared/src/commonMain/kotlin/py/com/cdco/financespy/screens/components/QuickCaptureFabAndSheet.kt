package py.com.cdco.financespy.screens.components

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.ArrowDropDown
import androidx.compose.material.icons.filled.CameraAlt
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.DirectionsCar
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.PhotoLibrary
import androidx.compose.material.icons.filled.PictureAsPdf
import androidx.compose.material.icons.filled.SmartToy
import androidx.compose.material.icons.filled.UploadFile
import androidx.compose.material.icons.filled.ZoomIn
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FilterChip
import androidx.compose.material3.FilterChipDefaults
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import py.com.cdco.financespy.api.dto.AccountDto
import py.com.cdco.financespy.api.dto.CategoryDto
import py.com.cdco.financespy.api.dto.MerchantDto
import py.com.cdco.financespy.api.dto.QuickCaptureDraft
import py.com.cdco.financespy.screens.EditableQuickTextItem
import py.com.cdco.financespy.screens.QuickCaptureMode
import py.com.cdco.financespy.screens.QuickCaptureUiState
import py.com.cdco.financespy.screens.QuickCaptureViewModel
import py.com.cdco.financespy.screens.SelectableInvoiceLineItem
import py.com.cdco.financespy.theme.FinancePyColors
import py.com.cdco.financespy.theme.LocalUiVariant
import py.com.cdco.financespy.theme.UiVariant
import py.com.cdco.financespy.theme.components.AppBottomNavOverlayClearance
import py.com.cdco.financespy.theme.components.AppBottomSheet
import py.com.cdco.financespy.theme.components.AppButton
import py.com.cdco.financespy.theme.components.AppTextField
import py.com.cdco.financespy.theme.components.ZoomableInvoicePhotoDialog
import py.com.cdco.financespy.utils.decodeByteArrayToImageBitmap
import py.com.cdco.financespy.utils.formatMoney

private val PurpleCameraAccent = Color(0xFF8B5CF6)
private val TealGalleryAccent = Color(0xFF0EA5E9)
private val EmeraldAiAccent = Color(0xFF10B981)
private val BlueFileAccent = Color(0xFF3B82F6)

@Composable
fun BoxScope.QuickCaptureFloatingMenu(
    expanded: Boolean,
    onExpandedChange: (Boolean) -> Unit,
    onTakePhotoClick: () -> Unit,
    onPickFileClick: () -> Unit,
    onQuickTextClick: () -> Unit,
    onManualClick: () -> Unit,
    onPickGalleryClick: (() -> Unit)? = null
) {
    val variant = LocalUiVariant.current
    val isDark = isSystemInDarkTheme()
    val rotation by animateFloatAsState(targetValue = if (expanded) 45f else 0f)
    val fabShape = if (variant == UiVariant.IOS) CircleShape else RoundedCornerShape(18.dp)

    AnimatedVisibility(
        visible = expanded,
        enter = fadeIn(),
        exit = fadeOut()
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(Color.Black.copy(alpha = 0.52f))
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClick = { onExpandedChange(false) }
                )
        )
    }

    Column(
        modifier = Modifier
            .align(Alignment.BottomEnd)
            .padding(
                bottom = AppBottomNavOverlayClearance + 8.dp,
                end = 16.dp
            ),
        horizontalAlignment = Alignment.End,
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        AnimatedVisibility(
            visible = expanded,
            enter = fadeIn() + slideInVertically(initialOffsetY = { it / 3 }),
            exit = fadeOut() + slideOutVertically(targetOffsetY = { it / 3 })
        ) {
            Column(
                horizontalAlignment = Alignment.End,
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                SpeedDialMenuItem(
                    icon = Icons.Default.CameraAlt,
                    accentColor = PurpleCameraAccent,
                    title = "Toma foto del recibo",
                    subtitle = "La IA lee comercio, RUC, fecha y monto",
                    onClick = {
                        onExpandedChange(false)
                        onTakePhotoClick()
                    }
                )
                if (onPickGalleryClick != null) {
                    SpeedDialMenuItem(
                        icon = Icons.Default.PhotoLibrary,
                        accentColor = TealGalleryAccent,
                        title = "Elegir de galería",
                        subtitle = "Seleccionar foto de la galería",
                        onClick = {
                            onExpandedChange(false)
                            onPickGalleryClick()
                        }
                    )
                }
                SpeedDialMenuItem(
                    icon = Icons.Default.UploadFile,
                    accentColor = BlueFileAccent,
                    title = "Subir factura o PDF",
                    subtitle = "Archivo o comprobante digital PDF",
                    onClick = {
                        onExpandedChange(false)
                        onPickFileClick()
                    }
                )
                SpeedDialMenuItem(
                    icon = Icons.Default.SmartToy,
                    accentColor = EmeraldAiAccent,
                    title = "Escribe varios con IA",
                    subtitle = "\"Almuerzo 25 mil + Uber 12k\"",
                    onClick = {
                        onExpandedChange(false)
                        onQuickTextClick()
                    }
                )
                SpeedDialMenuItem(
                    icon = Icons.Default.Edit,
                    accentColor = FinancePyColors.textSecondary(),
                    title = "Registrar manualmente",
                    subtitle = "Abrir formulario completo",
                    onClick = {
                        onExpandedChange(false)
                        onManualClick()
                    }
                )
            }
        }

        FloatingActionButton(
            onClick = { onExpandedChange(!expanded) },
            shape = fabShape,
            containerColor = FinancePyColors.buttonBgPrimary(),
            contentColor = if (isDark && variant != UiVariant.IOS) FinancePyColors.Black else FinancePyColors.White,
            modifier = Modifier.size(56.dp)
        ) {
            Icon(
                imageVector = Icons.Default.Add,
                contentDescription = if (expanded) "Cerrar menú rápido" else "Cargar gasto",
                modifier = Modifier
                    .size(28.dp)
                    .rotate(rotation)
            )
        }
    }
}

@Composable
private fun SpeedDialMenuItem(
    icon: ImageVector,
    accentColor: Color,
    title: String,
    subtitle: String,
    onClick: () -> Unit
) {
    Surface(
        shape = RoundedCornerShape(16.dp),
        color = FinancePyColors.container(),
        shadowElevation = 6.dp,
        modifier = Modifier
            .clip(RoundedCornerShape(16.dp))
            .border(1.dp, FinancePyColors.borderSecondary(), RoundedCornerShape(16.dp))
            .clickable(onClick = onClick)
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 14.dp, vertical = 11.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Box(
                modifier = Modifier
                    .size(38.dp)
                    .clip(RoundedCornerShape(11.dp))
                    .background(accentColor.copy(alpha = 0.18f)),
                contentAlignment = Alignment.Center
            ) {
                Icon(
                    imageVector = icon,
                    contentDescription = null,
                    tint = accentColor,
                    modifier = Modifier.size(20.dp)
                )
            }
            Column {
                Text(
                    text = title,
                    style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.SemiBold),
                    color = FinancePyColors.textPrimary()
                )
                Text(
                    text = subtitle,
                    style = MaterialTheme.typography.labelSmall,
                    color = FinancePyColors.textSecondary()
                )
            }
        }
    }
}

@Composable
fun QuickCaptureBottomSheet(
    viewModel: QuickCaptureViewModel,
    onDismiss: () -> Unit,
    onSaved: () -> Unit,
    onEditDetails: (QuickCaptureDraft) -> Unit,
    onOpenManualEmpty: () -> Unit,
    onRetakePhoto: (() -> Unit)? = null,
    capturedLatitude: Double? = null,
    capturedLongitude: Double? = null
) {
    val state by viewModel.state.collectAsState()
    var showZoomDialog by remember { mutableStateOf(false) }
    val decodedBitmap = remember(state.invoiceBytes) {
        state.invoiceBytes?.let { decodeByteArrayToImageBitmap(it) }
    }

    AppBottomSheet(onDismissRequest = onDismiss) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 18.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Column(modifier = Modifier.weight(1f)) {
                    Text(
                        text = if (state.mode == QuickCaptureMode.INVOICE) {
                            "Escanear factura con IA"
                        } else {
                            "Escribe o pega varios a la vez"
                        },
                        style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.Bold),
                        color = FinancePyColors.textPrimary()
                    )
                    Text(
                        text = if (state.mode == QuickCaptureMode.INVOICE) {
                            "Confirmá con 1 toque o ajustá los detalles"
                        } else {
                            "La IA categoriza cada línea y la deja lista para guardar"
                        },
                        style = MaterialTheme.typography.bodySmall,
                        color = FinancePyColors.textSecondary()
                    )
                }
                IconButton(onClick = onDismiss) {
                    Icon(
                        imageVector = Icons.Default.Close,
                        contentDescription = "Cerrar",
                        tint = FinancePyColors.textSecondary()
                    )
                }
            }

            if (state.mode == QuickCaptureMode.INVOICE) {
                InvoiceQuickCaptureContent(
                    state = state,
                    decodedBitmap = decodedBitmap,
                    onPreviewClick = { if (decodedBitmap != null) showZoomDialog = true },
                    onRetakePhoto = onRetakePhoto,
                    onUpdateName = viewModel::updateName,
                    onUpdateAmount = viewModel::updateAmountText,
                    onUpdateNature = viewModel::updateNature,
                    onUpdateDate = viewModel::updateDate,
                    onSelectAccount = viewModel::updateSelectedAccountId,
                    onSelectCategory = viewModel::updateSelectedCategoryId,
                    onSelectMerchant = viewModel::updateSelectedMerchantId,
                    onToggleLineItem = viewModel::toggleLineItem,
                    onRetry = viewModel::retryInvoiceAnalysis,
                    onSave = {
                        viewModel.saveInvoice(
                            latitude = capturedLatitude,
                            longitude = capturedLongitude,
                            onSaved = onSaved
                        )
                    },
                    onEditDetails = { onEditDetails(viewModel.buildFormDraft()) }
                )
            } else {
                TextQuickCaptureContent(
                    state = state,
                    onUpdateRawText = viewModel::updateRawTextInput,
                    onAnalyzeText = viewModel::analyzeText,
                    onSelectAccount = viewModel::updateSelectedAccountId,
                    onUpdateItemCategory = viewModel::updateParsedItemCategory,
                    onRemoveItem = viewModel::removeParsedItem,
                    onSaveAll = {
                        viewModel.saveTextItems(
                            latitude = capturedLatitude,
                            longitude = capturedLongitude,
                            onSaved = onSaved
                        )
                    },
                    onManualFallback = onOpenManualEmpty
                )
            }

            Spacer(modifier = Modifier.height(8.dp))
        }
    }

    if (showZoomDialog && decodedBitmap != null) {
        ZoomableInvoicePhotoDialog(
            bitmap = decodedBitmap,
            title = state.invoiceFileName ?: "Factura escaneada",
            onDismiss = { showZoomDialog = false }
        )
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun InvoiceQuickCaptureContent(
    state: QuickCaptureUiState,
    decodedBitmap: androidx.compose.ui.graphics.ImageBitmap?,
    onPreviewClick: () -> Unit,
    onRetakePhoto: (() -> Unit)?,
    onUpdateName: (String) -> Unit,
    onUpdateAmount: (String) -> Unit,
    onUpdateNature: (String) -> Unit,
    onUpdateDate: (String) -> Unit,
    onSelectAccount: (String?) -> Unit,
    onSelectCategory: (String?) -> Unit,
    onSelectMerchant: (String?) -> Unit,
    onToggleLineItem: (Int) -> Unit,
    onRetry: () -> Unit,
    onSave: () -> Unit,
    onEditDetails: () -> Unit
) {
    val isPdf = state.invoiceContentType?.contains("pdf", ignoreCase = true) == true ||
        state.invoiceFileName?.endsWith(".pdf", ignoreCase = true) == true

    if (decodedBitmap != null) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(132.dp)
                .clip(RoundedCornerShape(12.dp))
                .clickable(onClick = onPreviewClick)
        ) {
            Image(
                bitmap = decodedBitmap,
                contentDescription = "Factura capturada",
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize()
            )
            Surface(
                modifier = Modifier
                    .align(Alignment.BottomEnd)
                    .padding(8.dp),
                color = Color.Black.copy(alpha = 0.68f),
                shape = RoundedCornerShape(14.dp)
            ) {
                Row(
                    modifier = Modifier.padding(horizontal = 9.dp, vertical = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    Icon(
                        imageVector = Icons.Default.ZoomIn,
                        contentDescription = null,
                        tint = Color.White,
                        modifier = Modifier.size(14.dp)
                    )
                    Text(
                        text = "Ver factura",
                        color = Color.White,
                        style = MaterialTheme.typography.labelSmall
                    )
                }
            }
            if (onRetakePhoto != null && !state.isAnalyzing && !state.isSaving) {
                Surface(
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .padding(8.dp)
                        .clip(RoundedCornerShape(14.dp))
                        .clickable(onClick = onRetakePhoto),
                    color = Color.Black.copy(alpha = 0.68f),
                    shape = RoundedCornerShape(14.dp)
                ) {
                    Row(
                        modifier = Modifier.padding(horizontal = 9.dp, vertical = 4.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp)
                    ) {
                        Icon(
                            imageVector = Icons.Default.CameraAlt,
                            contentDescription = null,
                            tint = Color.White,
                            modifier = Modifier.size(14.dp)
                        )
                        Text(
                            text = "Repetir",
                            color = Color.White,
                            style = MaterialTheme.typography.labelSmall
                        )
                    }
                }
            }
        }
    } else if (isPdf) {
        Surface(
            color = FinancePyColors.container(),
            shape = RoundedCornerShape(12.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Row(
                modifier = Modifier.padding(12.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Icon(
                    imageVector = Icons.Default.PictureAsPdf,
                    contentDescription = null,
                    tint = Color(0xFFEF4444),
                    modifier = Modifier.size(24.dp)
                )
                Text(
                    text = state.invoiceFileName ?: "Factura PDF adjunta",
                    style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.Medium),
                    color = FinancePyColors.textPrimary(),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }
    }

    if (state.isAnalyzing) {
        Surface(
            color = FinancePyColors.container(),
            shape = RoundedCornerShape(14.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Row(
                modifier = Modifier.padding(16.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(14.dp)
            ) {
                CircularProgressIndicator(
                    modifier = Modifier.size(24.dp),
                    strokeWidth = 2.5.dp,
                    color = PurpleCameraAccent
                )
                Column {
                    Text(
                        text = "Procesando con IA...",
                        style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.SemiBold),
                        color = FinancePyColors.textPrimary()
                    )
                    Text(
                        text = "Leyendo comercio, RUC, fecha, monto y categoría",
                        style = MaterialTheme.typography.labelSmall,
                        color = FinancePyColors.textSecondary()
                    )
                }
            }
        }
        return
    }

    if (!state.analysisCompleted && state.error != null) {
        Surface(
            color = MaterialTheme.colorScheme.errorContainer.copy(alpha = 0.35f),
            shape = RoundedCornerShape(12.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Column(
                modifier = Modifier.padding(14.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Text(
                    text = state.error,
                    style = MaterialTheme.typography.bodySmall,
                    color = FinancePyColors.destructive()
                )
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedButton(
                        onClick = onRetry,
                        modifier = Modifier.weight(1f)
                    ) {
                        Text("Reintentar IA")
                    }
                    OutlinedButton(
                        onClick = onEditDetails,
                        modifier = Modifier.weight(1f)
                    ) {
                        Text("Cargar manual")
                    }
                }
            }
        }
        return
    }

    if (!state.taxId.isNullOrBlank() || !state.invoiceNumber.isNullOrBlank() || state.suggestedFuelLog != null || !state.selectedMerchantName.isNullOrBlank() || !state.analysisSourceLabel.isNullOrBlank()) {
        FlowRow(
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp)
        ) {
            state.analysisSourceLabel?.takeIf { it.isNotBlank() }?.let { src ->
                MetadataBadge(text = src, accent = BlueFileAccent, icon = Icons.Default.SmartToy)
            }
            state.selectedMerchantName?.takeIf { it.isNotBlank() }?.let { merch ->
                MetadataBadge(text = "Negocio: $merch", accent = EmeraldAiAccent)
            }
            state.taxId?.takeIf { it.isNotBlank() }?.let { ruc ->
                MetadataBadge(text = "RUC $ruc", accent = PurpleCameraAccent)
            }
            state.invoiceNumber?.takeIf { it.isNotBlank() }?.let { num ->
                MetadataBadge(text = "Fact. $num", accent = BlueFileAccent)
            }
            state.suggestedFuelLog?.let { fl ->
                val totalLiters = fl.lines.sumOf { it.liters }
                val label = if (totalLiters > 0.0) "Combustible · $totalLiters L" else "Combustible detectado"
                MetadataBadge(text = label, accent = EmeraldAiAccent, icon = Icons.Default.DirectionsCar)
            }
        }
    }

    if (state.merchants.isNotEmpty()) {
        QuickMerchantSelector(
            merchants = state.merchants,
            selectedId = state.selectedMerchantId,
            fallbackName = state.selectedMerchantName,
            onSelect = onSelectMerchant
        )
    }

    if (state.lineItems.isNotEmpty()) {
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(
                text = "Ítems detectados (tocá para incluir/excluir)",
                style = MaterialTheme.typography.labelSmall,
                color = FinancePyColors.textSecondary()
            )
            state.lineItems.forEach { entry ->
                SelectableLineItemRow(
                    entry = entry,
                    currency = state.currency,
                    onClick = { onToggleLineItem(entry.index) }
                )
            }
        }
    }

    QuickAccountSelector(
        accounts = state.accounts,
        selectedId = state.selectedAccountId,
        onSelect = onSelectAccount
    )

    AppTextField(
        value = state.name,
        onValueChange = onUpdateName,
        label = "Comercio / Descripción",
        singleLine = true,
        modifier = Modifier.fillMaxWidth()
    )

    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        AppTextField(
            value = state.amountText,
            onValueChange = onUpdateAmount,
            label = "Monto (${state.currency})",
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
            singleLine = true,
            modifier = Modifier.weight(1f)
        )
        FilterChip(
            selected = state.nature == "expense",
            onClick = { onUpdateNature("expense") },
            label = { Text("Gasto") },
            colors = FilterChipDefaults.filterChipColors(
                containerColor = FinancePyColors.container(),
                labelColor = FinancePyColors.textPrimary(),
                selectedContainerColor = FinancePyColors.buttonBgPrimary(),
                selectedLabelColor = FinancePyColors.surface()
            )
        )
        FilterChip(
            selected = state.nature == "income",
            onClick = { onUpdateNature("income") },
            label = { Text("Ingreso") },
            colors = FilterChipDefaults.filterChipColors(
                containerColor = FinancePyColors.container(),
                labelColor = FinancePyColors.textPrimary(),
                selectedContainerColor = EmeraldAiAccent,
                selectedLabelColor = Color.White
            )
        )
    }

    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Box(modifier = Modifier.weight(1.15f)) {
            QuickCategorySelector(
                categories = state.categories,
                selectedId = state.selectedCategoryId,
                onSelect = onSelectCategory
            )
        }
        AppTextField(
            value = state.date,
            onValueChange = onUpdateDate,
            label = "Fecha",
            singleLine = true,
            modifier = Modifier.weight(0.85f)
        )
    }

    state.error?.let { err ->
        Text(
            text = err,
            style = MaterialTheme.typography.bodySmall,
            color = FinancePyColors.destructive()
        )
    }

    Row(
        modifier = Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        OutlinedButton(
            onClick = onEditDetails,
            enabled = !state.isSaving,
            modifier = Modifier.weight(0.9f)
        ) {
            Text("Editar detalles", maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        AppButton(
            text = if (state.isSaving) "Guardando..." else "Guardar gasto",
            onClick = onSave,
            enabled = !state.isSaving,
            modifier = Modifier.weight(1.1f)
        )
    }
}

@Composable
private fun TextQuickCaptureContent(
    state: QuickCaptureUiState,
    onUpdateRawText: (String) -> Unit,
    onAnalyzeText: () -> Unit,
    onSelectAccount: (String?) -> Unit,
    onUpdateItemCategory: (String, String?) -> Unit,
    onRemoveItem: (String) -> Unit,
    onSaveAll: () -> Unit,
    onManualFallback: () -> Unit
) {
    OutlinedTextField(
        value = state.rawTextInput,
        onValueChange = onUpdateRawText,
        placeholder = { Text("Ej: Almuerzo 25 mil + Uber 12k") },
        minLines = 2,
        maxLines = 5,
        shape = RoundedCornerShape(14.dp),
        modifier = Modifier.fillMaxWidth()
    )

    if (state.isAnalyzing) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            modifier = Modifier.padding(vertical = 4.dp)
        ) {
            CircularProgressIndicator(
                modifier = Modifier.size(20.dp),
                strokeWidth = 2.dp,
                color = EmeraldAiAccent
            )
            Text(
                text = "Procesando con IA...",
                style = MaterialTheme.typography.bodyMedium,
                color = FinancePyColors.textSecondary()
            )
        }
    } else if (state.parsedItems.isEmpty()) {
        AppButton(
            text = "Analizar con IA",
            onClick = onAnalyzeText,
            enabled = state.rawTextInput.isNotBlank(),
            modifier = Modifier.fillMaxWidth()
        )
    } else {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                text = "${state.parsedItems.size} movimiento(s) detectado(s)",
                style = MaterialTheme.typography.labelLarge.copy(fontWeight = FontWeight.SemiBold),
                color = EmeraldAiAccent
            )
            TextButton(onClick = onAnalyzeText, enabled = !state.isSaving) {
                Text("Re-analizar")
            }
        }

        QuickAccountSelector(
            accounts = state.accounts,
            selectedId = state.selectedAccountId,
            onSelect = onSelectAccount
        )

        Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
            state.parsedItems.forEach { item ->
                ParsedMovementPreviewCard(
                    item = item,
                    categories = state.categories,
                    onSelectCategory = { catId -> onUpdateItemCategory(item.id, catId) },
                    onRemove = { onRemoveItem(item.id) }
                )
            }
        }

        val buttonText = when {
            state.isSaving -> "Guardando..."
            state.parsedItems.size == 1 -> "Guardar movimiento"
            else -> "Guardar ${state.parsedItems.size} movimientos"
        }
        AppButton(
            text = buttonText,
            onClick = onSaveAll,
            enabled = !state.isSaving,
            modifier = Modifier.fillMaxWidth()
        )
    }

    state.error?.let { err ->
        Text(
            text = err,
            style = MaterialTheme.typography.bodySmall,
            color = FinancePyColors.destructive()
        )
    }

    Box(modifier = Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
        TextButton(onClick = onManualFallback) {
            Text(
                text = "Prefiero registrarlo manualmente",
                style = MaterialTheme.typography.labelMedium.copy(textDecoration = TextDecoration.Underline),
                color = FinancePyColors.textSecondary()
            )
        }
    }
}

@Composable
private fun ParsedMovementPreviewCard(
    item: EditableQuickTextItem,
    categories: List<CategoryDto>,
    onSelectCategory: (String?) -> Unit,
    onRemove: () -> Unit
) {
    var catMenuExpanded by remember { mutableStateOf(false) }
    val catColor = item.categoryColor?.let { parseHexColor(it) } ?: EmeraldAiAccent
    val numericAmount = item.amountText.replace(",", ".").toDoubleOrNull() ?: 0.0
    val formatted = formatMoney(numericAmount, item.currency)
    val isIncome = item.nature == "income"

    Surface(
        shape = RoundedCornerShape(14.dp),
        color = catColor.copy(alpha = 0.13f),
        modifier = Modifier
            .fillMaxWidth()
            .border(1.dp, catColor.copy(alpha = 0.35f), RoundedCornerShape(14.dp))
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 14.dp, vertical = 10.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(4.dp)
            ) {
                Text(
                    text = item.name,
                    style = MaterialTheme.typography.bodyLarge.copy(fontWeight = FontWeight.Bold),
                    color = FinancePyColors.textPrimary(),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                Box {
                    Row(
                        modifier = Modifier
                            .clip(RoundedCornerShape(6.dp))
                            .background(FinancePyColors.surface().copy(alpha = 0.6f))
                            .clickable { catMenuExpanded = true }
                            .padding(horizontal = 8.dp, vertical = 3.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(5.dp)
                    ) {
                        Box(
                            modifier = Modifier
                                .size(8.dp)
                                .clip(CircleShape)
                                .background(catColor)
                        )
                        Text(
                            text = item.categoryName ?: "Sin categoría",
                            style = MaterialTheme.typography.labelSmall,
                            color = FinancePyColors.textPrimary()
                        )
                        Icon(
                            imageVector = Icons.Default.ArrowDropDown,
                            contentDescription = null,
                            tint = FinancePyColors.textSecondary(),
                            modifier = Modifier.size(14.dp)
                        )
                    }
                    DropdownMenu(
                        expanded = catMenuExpanded,
                        onDismissRequest = { catMenuExpanded = false }
                    ) {
                        DropdownMenuItem(
                            text = { Text("Sin categoría") },
                            onClick = {
                                catMenuExpanded = false
                                onSelectCategory(null)
                            }
                        )
                        categories.forEach { cat ->
                            DropdownMenuItem(
                                text = { Text(cat.name) },
                                onClick = {
                                    catMenuExpanded = false
                                    onSelectCategory(cat.id)
                                }
                            )
                        }
                    }
                }
            }

            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp)
            ) {
                Text(
                    text = if (isIncome) "+$formatted" else formatted,
                    style = MaterialTheme.typography.titleMedium.copy(fontWeight = FontWeight.Bold),
                    color = if (isIncome) EmeraldAiAccent else FinancePyColors.textPrimary()
                )
                IconButton(
                    onClick = onRemove,
                    modifier = Modifier.size(28.dp)
                ) {
                    Icon(
                        imageVector = Icons.Default.Close,
                        contentDescription = "Descartar línea",
                        tint = FinancePyColors.textSecondary(),
                        modifier = Modifier.size(16.dp)
                    )
                }
            }
        }
    }
}

@Composable
private fun MetadataBadge(
    text: String,
    accent: Color,
    icon: ImageVector? = null
) {
    Surface(
        color = accent.copy(alpha = 0.14f),
        shape = RoundedCornerShape(8.dp)
    ) {
        Row(
            modifier = Modifier.padding(horizontal = 8.dp, vertical = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp)
        ) {
            if (icon != null) {
                Icon(
                    imageVector = icon,
                    contentDescription = null,
                    tint = accent,
                    modifier = Modifier.size(13.dp)
                )
            }
            Text(
                text = text,
                style = MaterialTheme.typography.labelSmall.copy(fontWeight = FontWeight.Medium),
                color = accent
            )
        }
    }
}

@Composable
private fun QuickAccountSelector(
    accounts: List<AccountDto>,
    selectedId: String?,
    onSelect: (String?) -> Unit
) {
    var expanded by remember { mutableStateOf(false) }
    val selected = accounts.firstOrNull { it.id == selectedId }

    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(
            text = "Cuenta",
            style = MaterialTheme.typography.labelSmall,
            color = FinancePyColors.textSecondary()
        )
        Box {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(8.dp))
                    .border(1.dp, FinancePyColors.borderSecondary(), RoundedCornerShape(8.dp))
                    .clickable { expanded = true }
                    .padding(horizontal = 12.dp, vertical = 11.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    text = selected?.let { "${it.name} (${it.currency})" } ?: "Seleccioná una cuenta",
                    style = MaterialTheme.typography.bodyMedium,
                    color = FinancePyColors.textPrimary(),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                Icon(
                    imageVector = Icons.Default.ArrowDropDown,
                    contentDescription = null,
                    tint = FinancePyColors.textSecondary()
                )
            }
            DropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
                accounts.forEach { acc ->
                    DropdownMenuItem(
                        text = { Text("${acc.name} (${acc.currency})") },
                        onClick = {
                            expanded = false
                            onSelect(acc.id)
                        }
                    )
                }
            }
        }
    }
}

@Composable
private fun QuickCategorySelector(
    categories: List<CategoryDto>,
    selectedId: String?,
    onSelect: (String?) -> Unit
) {
    var expanded by remember { mutableStateOf(false) }
    val selected = categories.firstOrNull { it.id == selectedId }

    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(
            text = "Categoría",
            style = MaterialTheme.typography.labelSmall,
            color = FinancePyColors.textSecondary()
        )
        Box {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(8.dp))
                    .border(1.dp, FinancePyColors.borderSecondary(), RoundedCornerShape(8.dp))
                    .clickable { expanded = true }
                    .padding(horizontal = 10.dp, vertical = 11.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                    modifier = Modifier.weight(1f)
                ) {
                    selected?.let { cat ->
                        Box(
                            modifier = Modifier
                                .size(9.dp)
                                .clip(CircleShape)
                                .background(parseHexColor(cat.color))
                        )
                    }
                    Text(
                        text = selected?.name ?: "Sin categoría",
                        style = MaterialTheme.typography.bodyMedium,
                        color = FinancePyColors.textPrimary(),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
                Icon(
                    imageVector = Icons.Default.ArrowDropDown,
                    contentDescription = null,
                    tint = FinancePyColors.textSecondary()
                )
            }
            DropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
                DropdownMenuItem(
                    text = { Text("Sin categoría") },
                    onClick = {
                        expanded = false
                        onSelect(null)
                    }
                )
                categories.forEach { cat ->
                    DropdownMenuItem(
                        text = { Text(cat.name) },
                        onClick = {
                            expanded = false
                            onSelect(cat.id)
                        }
                    )
                }
            }
        }
    }
}

@Composable
private fun QuickMerchantSelector(
    merchants: List<MerchantDto>,
    selectedId: String?,
    fallbackName: String?,
    onSelect: (String?) -> Unit
) {
    var expanded by remember { mutableStateOf(false) }
    val selected = merchants.firstOrNull { it.id == selectedId }

    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(
            text = "Negocio / Comerciante",
            style = MaterialTheme.typography.labelSmall,
            color = FinancePyColors.textSecondary()
        )
        Box {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(8.dp))
                    .border(1.dp, FinancePyColors.borderSecondary(), RoundedCornerShape(8.dp))
                    .clickable { expanded = true }
                    .padding(horizontal = 12.dp, vertical = 10.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    text = selected?.name ?: fallbackName ?: "Seleccionar negocio",
                    style = MaterialTheme.typography.bodyMedium,
                    color = FinancePyColors.textPrimary(),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                Icon(
                    imageVector = Icons.Default.ArrowDropDown,
                    contentDescription = null,
                    tint = FinancePyColors.textSecondary()
                )
            }
            DropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
                DropdownMenuItem(
                    text = { Text("(ninguno)") },
                    onClick = {
                        expanded = false
                        onSelect(null)
                    }
                )
                merchants.forEach { merch ->
                    DropdownMenuItem(
                        text = {
                            val label = merch.tax_id?.takeIf { it.isNotBlank() }?.let { "${merch.name} · RUC $it" } ?: merch.name
                            Text(label)
                        },
                        onClick = {
                            expanded = false
                            onSelect(merch.id)
                        }
                    )
                }
            }
        }
    }
}

@Composable
private fun SelectableLineItemRow(
    entry: SelectableInvoiceLineItem,
    currency: String,
    onClick: () -> Unit
) {
    val lineTotal = entry.item.total ?: ((entry.item.unit_price ?: 0.0) * entry.item.quantity)
    val unitPrice = entry.item.unit_price ?: lineTotal
    val bgColor = if (entry.selected) {
        EmeraldAiAccent.copy(alpha = 0.13f)
    } else {
        FinancePyColors.container()
    }
    val borderColor = if (entry.selected) {
        EmeraldAiAccent.copy(alpha = 0.45f)
    } else {
        FinancePyColors.borderSecondary()
    }

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(10.dp))
            .background(bgColor)
            .border(1.dp, borderColor, RoundedCornerShape(10.dp))
            .clickable(onClick = onClick)
            .padding(horizontal = 10.dp, vertical = 8.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = entry.item.description,
                style = MaterialTheme.typography.bodySmall.copy(
                    fontWeight = if (entry.selected) FontWeight.SemiBold else FontWeight.Normal
                ),
                color = FinancePyColors.textPrimary(),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            val qtyStr = if (entry.item.quantity % 1.0 == 0.0) entry.item.quantity.toInt().toString() else entry.item.quantity.toString()
            Text(
                text = "$qtyStr × ${formatMoney(unitPrice, currency)}",
                style = MaterialTheme.typography.labelSmall,
                color = FinancePyColors.textSecondary()
            )
        }
        Text(
            text = formatMoney(lineTotal, currency),
            style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.Bold),
            color = if (entry.selected) EmeraldAiAccent else FinancePyColors.textSecondary()
        )
    }
}
