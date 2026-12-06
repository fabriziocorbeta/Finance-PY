package py.com.cdco.financespy.screens.components

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import py.com.cdco.financespy.api.dto.AccountGroupDto
import py.com.cdco.financespy.api.dto.AccountItemDto
import py.com.cdco.financespy.api.dto.ClassificationGroupDto
import py.com.cdco.financespy.api.dto.DashboardBalanceSheetDto
import py.com.cdco.financespy.db.AccountEntity
import py.com.cdco.financespy.theme.FinancePyColors
import py.com.cdco.financespy.theme.LocalUiVariant
import py.com.cdco.financespy.theme.UiVariant
import py.com.cdco.financespy.theme.components.AppCard
import py.com.cdco.financespy.theme.components.AppGroupedListCard
import py.com.cdco.financespy.utils.formatMoney

@Composable
fun BalanceSheetBreakdownCard(
    balanceSheet: DashboardBalanceSheetDto?,
    currency: String = "PYG",
    accountsById: Map<String, AccountEntity> = emptyMap(),
    onAccountClick: (String) -> Unit = {},
    modifier: Modifier = Modifier
) {
    val variant = LocalUiVariant.current
    if (variant == UiVariant.IOS) {
        IosBalanceSheetBreakdownSection(
            balanceSheet = balanceSheet,
            currency = currency,
            accountsById = accountsById,
            onAccountClick = onAccountClick,
            modifier = modifier
        )
        return
    }

    AppCard(modifier = modifier.fillMaxWidth()) {
        Column(modifier = Modifier.padding(16.dp)) {
            Text(
                text = "Balance de situación",
                style = MaterialTheme.typography.titleMedium,
                color = FinancePyColors.textPrimary()
            )

            val classificationGroups = balanceSheet?.classification_groups ?: emptyList()

            Spacer(modifier = Modifier.height(16.dp))

            classificationGroups.forEachIndexed { idx, cg ->
                if (idx > 0) {
                    Spacer(modifier = Modifier.height(20.dp))
                }
                ClassificationGroupSection(
                    classificationGroup = cg,
                    currency = currency,
                    accountsById = accountsById,
                    onAccountClick = onAccountClick
                )
            }
        }
    }
}

@Composable
private fun IosBalanceSheetBreakdownSection(
    balanceSheet: DashboardBalanceSheetDto?,
    currency: String,
    accountsById: Map<String, AccountEntity>,
    onAccountClick: (String) -> Unit,
    modifier: Modifier = Modifier
) {
    val classificationGroups = balanceSheet?.classification_groups ?: emptyList()
    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(16.dp)
    ) {
        classificationGroups.forEach { cg ->
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 4.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        text = cg.name.uppercase(),
                        style = MaterialTheme.typography.labelMedium.copy(fontWeight = FontWeight.SemiBold),
                        color = FinancePyColors.textSecondary()
                    )
                    Text(
                        text = formatMoney(cg.total, currency),
                        style = MaterialTheme.typography.labelMedium.copy(fontWeight = FontWeight.SemiBold),
                        color = FinancePyColors.textSecondary()
                    )
                }

                AppGroupedListCard {
                    cg.account_groups.forEachIndexed { idx, group ->
                        IosAccountGroupRow(
                            accountGroup = group,
                            currency = currency,
                            accountsById = accountsById,
                            onAccountClick = onAccountClick
                        )
                        if (idx < cg.account_groups.lastIndex) {
                            HorizontalDivider(
                                modifier = Modifier.padding(start = 36.dp),
                                thickness = 0.5.dp,
                                color = FinancePyColors.borderSecondary()
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun IosAccountGroupRow(
    accountGroup: AccountGroupDto,
    currency: String,
    accountsById: Map<String, AccountEntity>,
    onAccountClick: (String) -> Unit
) {
    var expanded by remember { mutableStateOf(true) }

    val successColor = FinancePyColors.success()
    val destructiveColor = FinancePyColors.destructive()
    val warningColor = FinancePyColors.warning()
    val primaryColor = FinancePyColors.buttonBgPrimary()
    val groupColor = parseColorString(
        accountGroup.color, primaryColor, successColor, destructiveColor, warningColor, primaryColor
    )

    Column(modifier = Modifier.fillMaxWidth()) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .clickable { expanded = !expanded }
                .padding(horizontal = 16.dp, vertical = 12.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.weight(1f)
            ) {
                Box(
                    modifier = Modifier
                        .size(10.dp)
                        .background(groupColor, CircleShape)
                )
                Spacer(modifier = Modifier.width(10.dp))
                Text(
                    text = accountGroup.name,
                    style = MaterialTheme.typography.bodyLarge.copy(fontWeight = FontWeight.Medium),
                    color = FinancePyColors.textPrimary(),
                    maxLines = 1,
                    overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis
                )
            }

            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    text = formatMoney(accountGroup.total, currency),
                    style = MaterialTheme.typography.bodyLarge.copy(fontWeight = FontWeight.SemiBold),
                    color = FinancePyColors.textPrimary()
                )
                Spacer(modifier = Modifier.width(6.dp))
                Icon(
                    imageVector = if (expanded) Icons.Default.KeyboardArrowUp else Icons.Default.KeyboardArrowDown,
                    contentDescription = if (expanded) "Colapsar" else "Expandir",
                    tint = FinancePyColors.textSubdued(),
                    modifier = Modifier.size(18.dp)
                )
            }
        }

        AnimatedVisibility(
            visible = expanded && accountGroup.accounts.isNotEmpty(),
            enter = fadeIn() + expandVertically(),
            exit = fadeOut() + shrinkVertically()
        ) {
            val (topAccounts, subsByParent) = remember(accountGroup.accounts, accountsById) {
                partitionGroupAccounts(accountGroup.accounts, accountsById)
            }
            Column(modifier = Modifier.fillMaxWidth()) {
                topAccounts.forEach { acc ->
                    HorizontalDivider(
                        modifier = Modifier.padding(start = 20.dp),
                        thickness = 0.5.dp,
                        color = FinancePyColors.borderSecondary()
                    )
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable { onAccountClick(acc.id) }
                            .padding(start = 20.dp, end = 16.dp, top = 11.dp, bottom = 11.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        AccountRowIdentity(
                            acc = acc,
                            accountsById = accountsById,
                            groupColor = groupColor,
                            hasLinkedSubaccounts = subsByParent[acc.id]?.isNotEmpty() == true,
                            modifier = Modifier.weight(1f).padding(end = 8.dp)
                        )
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            AccountBalanceWithConverted(
                                account = acc,
                                targetCurrency = currency,
                                primaryStyle = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.Medium),
                                primaryColor = FinancePyColors.textSecondary()
                            )
                            Spacer(modifier = Modifier.width(4.dp))
                            Icon(
                                imageVector = Icons.AutoMirrored.Filled.KeyboardArrowRight,
                                contentDescription = null,
                                tint = FinancePyColors.textSubdued(),
                                modifier = Modifier.size(16.dp)
                            )
                        }
                    }

                    subsByParent[acc.id].orEmpty().forEach { sub ->
                        SubaccountRow(
                            sub = sub,
                            parentName = acc.name,
                            targetCurrency = currency,
                            accountsById = accountsById,
                            groupColor = groupColor,
                            onAccountClick = onAccountClick,
                            showChevron = true
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun ClassificationGroupSection(
    classificationGroup: ClassificationGroupDto,
    currency: String,
    accountsById: Map<String, AccountEntity>,
    onAccountClick: (String) -> Unit
) {
    Column(modifier = Modifier.fillMaxWidth()) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                text = classificationGroup.name,
                style = MaterialTheme.typography.titleSmall.copy(fontWeight = FontWeight.Bold),
                color = FinancePyColors.textPrimary()
            )
            Text(
                text = formatMoney(classificationGroup.total, currency),
                style = MaterialTheme.typography.titleSmall.copy(fontWeight = FontWeight.Bold),
                color = FinancePyColors.textPrimary()
            )
        }

        Spacer(modifier = Modifier.height(8.dp))

        MultiSegmentWeightBar(
            accountGroups = classificationGroup.account_groups,
            modifier = Modifier
                .fillMaxWidth()
                .height(8.dp)
        )

        Spacer(modifier = Modifier.height(12.dp))

        Column(
            modifier = Modifier.fillMaxWidth(),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            classificationGroup.account_groups.forEach { group ->
                AccountGroupExpandableItem(
                    accountGroup = group,
                    currency = currency,
                    accountsById = accountsById,
                    onAccountClick = onAccountClick
                )
            }
        }
    }
}

@Composable
private fun MultiSegmentWeightBar(
    accountGroups: List<AccountGroupDto>,
    modifier: Modifier = Modifier
) {
    val successColor = FinancePyColors.success()
    val destructiveColor = FinancePyColors.destructive()
    val warningColor = FinancePyColors.warning()
    val primaryColor = FinancePyColors.buttonBgPrimary()
    val borderSecondaryColor = FinancePyColors.borderSecondary()

    Box(
        modifier = modifier
            .clip(RoundedCornerShape(4.dp))
            .background(borderSecondaryColor)
    ) {
        Canvas(modifier = Modifier.fillMaxWidth().height(8.dp)) {
            val widthPx = size.width
            val totalWeight = accountGroups.sumOf { it.weight }.let { if (it <= 0) 100.0 else it }

            var currentX = 0f
            accountGroups.forEach { group ->
                val segmentW = ((group.weight / totalWeight) * widthPx).toFloat()
                if (segmentW > 0) {
                    val color = parseColorString(
                        group.color, primaryColor, successColor, destructiveColor, warningColor, primaryColor
                    )
                    drawRoundRect(
                        color = color,
                        topLeft = Offset(currentX, 0f),
                        size = Size(segmentW, size.height),
                        cornerRadius = CornerRadius(2f, 2f)
                    )
                    currentX += segmentW
                }
            }
        }
    }
}

@Composable
private fun AccountGroupExpandableItem(
    accountGroup: AccountGroupDto,
    currency: String,
    accountsById: Map<String, AccountEntity>,
    onAccountClick: (String) -> Unit
) {
    var expanded by remember { mutableStateOf(true) }

    val successColor = FinancePyColors.success()
    val destructiveColor = FinancePyColors.destructive()
    val warningColor = FinancePyColors.warning()
    val primaryColor = FinancePyColors.buttonBgPrimary()

    val groupColor = parseColorString(
        accountGroup.color, primaryColor, successColor, destructiveColor, warningColor, primaryColor
    )

    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(8.dp))
            .background(FinancePyColors.container())
            .padding(12.dp)
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .clickable { expanded = !expanded },
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.weight(1f)
            ) {
                Box(
                    modifier = Modifier
                        .size(10.dp)
                        .background(groupColor, CircleShape)
                )
                Spacer(modifier = Modifier.width(8.dp))
                Text(
                    text = accountGroup.name,
                    style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.SemiBold),
                    color = FinancePyColors.textPrimary(),
                    maxLines = 1,
                    overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false)
                )
                if (accountGroup.weight > 0) {
                    Spacer(modifier = Modifier.width(6.dp))
                    val roundedWeight = (accountGroup.weight * 10).toInt() / 10.0
                    Text(
                        text = "($roundedWeight%)",
                        style = MaterialTheme.typography.labelSmall,
                        color = FinancePyColors.textSecondary(),
                        maxLines = 1
                    )
                }
            }

            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    text = formatMoney(accountGroup.total, currency),
                    style = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.Bold),
                    color = FinancePyColors.textPrimary()
                )
                Spacer(modifier = Modifier.width(4.dp))
                Icon(
                    imageVector = if (expanded) Icons.Default.KeyboardArrowUp else Icons.Default.KeyboardArrowDown,
                    contentDescription = if (expanded) "Colapsar" else "Expandir",
                    tint = FinancePyColors.textSecondary(),
                    modifier = Modifier.size(20.dp)
                )
            }
        }

        AnimatedVisibility(
            visible = expanded,
            enter = fadeIn() + expandVertically(),
            exit = fadeOut() + shrinkVertically()
        ) {
            val (topAccounts, subsByParent) = remember(accountGroup.accounts, accountsById) {
                partitionGroupAccounts(accountGroup.accounts, accountsById)
            }
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(top = 10.dp, start = 8.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                topAccounts.forEach { acc ->
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable { onAccountClick(acc.id) }
                            .padding(vertical = 4.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        AccountRowIdentity(
                            acc = acc,
                            accountsById = accountsById,
                            groupColor = groupColor,
                            hasLinkedSubaccounts = subsByParent[acc.id]?.isNotEmpty() == true,
                            modifier = Modifier.weight(1f).padding(end = 8.dp)
                        )
                        AccountBalanceWithConverted(
                            account = acc,
                            targetCurrency = currency,
                            primaryStyle = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.Medium),
                            primaryColor = FinancePyColors.textSecondary()
                        )
                    }

                    subsByParent[acc.id].orEmpty().forEach { sub ->
                        SubaccountRow(
                            sub = sub,
                            parentName = acc.name,
                            targetCurrency = currency,
                            accountsById = accountsById,
                            groupColor = groupColor,
                            onAccountClick = onAccountClick,
                            showChevron = false
                        )
                    }
                }
            }
        }
    }
}

private fun partitionGroupAccounts(
    accounts: List<AccountItemDto>,
    accountsById: Map<String, AccountEntity>
): Pair<List<AccountItemDto>, Map<String, List<AccountItemDto>>> {
    val idsInGroup = accounts.map { it.id }.toSet()
    val subsByParent = linkedMapOf<String, MutableList<AccountItemDto>>()
    val topAccounts = mutableListOf<AccountItemDto>()
    for (acc in accounts) {
        val parentId = accountsById[acc.id]?.linkedAccountId
        if (parentId != null && parentId in idsInGroup) {
            subsByParent.getOrPut(parentId) { mutableListOf() }.add(acc)
        } else {
            topAccounts.add(acc)
        }
    }
    return topAccounts to subsByParent
}

@Composable
private fun AccountBalanceWithConverted(
    account: AccountItemDto,
    targetCurrency: String,
    primaryStyle: androidx.compose.ui.text.TextStyle,
    primaryColor: Color
) {
    val primaryText = account.balance_cents?.let { formatMoney(it, account.currency) }
        ?: formatMoney(account.balance, account.currency)
    val convertedText = if (!account.currency.equals(targetCurrency, ignoreCase = true)) {
        account.converted_balance_cents?.let { "≈ ${formatMoney(it, targetCurrency)}" }
            ?: account.converted_balance?.let { "≈ ${formatMoney(it, targetCurrency)}" }
    } else {
        null
    }

    Column(horizontalAlignment = Alignment.End) {
        Text(
            text = primaryText,
            style = primaryStyle,
            color = primaryColor
        )
        if (convertedText != null) {
            Text(
                text = convertedText,
                style = MaterialTheme.typography.labelSmall,
                color = FinancePyColors.textSubdued()
            )
        }
    }
}

@Composable
private fun SubaccountRow(
    sub: AccountItemDto,
    parentName: String,
    targetCurrency: String,
    accountsById: Map<String, AccountEntity>,
    groupColor: Color,
    onAccountClick: (String) -> Unit,
    showChevron: Boolean
) {
    val entity = accountsById[sub.id]
    val bankEntry = BankLogoCatalog.resolveForAccount(
        account = entity,
        accountsById = accountsById,
        fallbackName = parentName
    )
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clickable { onAccountClick(sub.id) }
            .padding(start = 24.dp, end = if (showChevron) 16.dp else 0.dp, top = 6.dp, bottom = 6.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.CenterVertically
    ) {
        Row(
            modifier = Modifier.weight(1f).padding(end = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Box(
                modifier = Modifier
                    .width(2.dp)
                    .height(26.dp)
                    .background(Color(0xFFF59E0B).copy(alpha = 0.55f), RoundedCornerShape(1.dp))
            )
            BankLogoBadge(
                label = sub.name,
                bankEntry = bankEntry,
                fallbackColor = bankEntry?.accentColor ?: groupColor,
                size = 22.dp,
                cornerRadius = 6.dp
            )
            Column(modifier = Modifier.weight(1f, fill = false)) {
                Text(
                    text = sub.name,
                    style = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.Medium),
                    color = FinancePyColors.textPrimary(),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                Text(
                    text = "Subcuenta de $parentName · Congelado",
                    style = MaterialTheme.typography.labelSmall,
                    color = Color(0xFFF59E0B),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }
        Row(verticalAlignment = Alignment.CenterVertically) {
            AccountBalanceWithConverted(
                account = sub,
                targetCurrency = targetCurrency,
                primaryStyle = MaterialTheme.typography.bodySmall.copy(fontWeight = FontWeight.SemiBold),
                primaryColor = Color(0xFFF59E0B)
            )
            if (showChevron) {
                Spacer(modifier = Modifier.width(4.dp))
                Icon(
                    imageVector = Icons.AutoMirrored.Filled.KeyboardArrowRight,
                    contentDescription = null,
                    tint = FinancePyColors.textSubdued(),
                    modifier = Modifier.size(16.dp)
                )
            }
        }
    }
}

@Composable
private fun AccountRowIdentity(
    acc: AccountItemDto,
    accountsById: Map<String, AccountEntity>,
    groupColor: Color,
    hasLinkedSubaccounts: Boolean = false,
    modifier: Modifier = Modifier
) {
    val entity = accountsById[acc.id]
    val bankEntry = BankLogoCatalog.resolveForAccount(
        account = entity,
        accountsById = accountsById,
        fallbackName = acc.name
    )
    val linkedBankName = entity?.linkedAccountId?.let { accountsById[it]?.name }

    Row(
        modifier = modifier,
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        BankLogoBadge(
            label = acc.name,
            bankEntry = bankEntry,
            fallbackColor = bankEntry?.accentColor ?: groupColor,
            size = 28.dp,
            cornerRadius = 7.dp
        )
        Column(modifier = Modifier.weight(1f, fill = false)) {
            Text(
                text = acc.name,
                style = MaterialTheme.typography.bodyMedium,
                color = FinancePyColors.textPrimary(),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
            if (entity != null && entity.frozenBalanceCents > 0L) {
                val totalCents = (acc.balance_cents ?: entity.balanceCents) + entity.frozenBalanceCents
                Text(
                    text = "Congelado: ${formatMoney(entity.frozenBalanceCents, acc.currency)} · Total: ${formatMoney(totalCents, acc.currency)}",
                    style = MaterialTheme.typography.labelSmall,
                    color = Color(0xFFF59E0B),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            } else if (hasLinkedSubaccounts) {
                Text(
                    text = "Subcuenta congelada · Total: ${formatMoney(acc.balance, acc.currency)}",
                    style = MaterialTheme.typography.labelSmall,
                    color = Color(0xFFF59E0B),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            } else if (entity != null && entity.isScheduledSavings) {
                val linkedSuffix = linkedBankName?.let { " · Subcuenta de $it" }.orEmpty()
                Text(
                    text = "Congelado$linkedSuffix",
                    style = MaterialTheme.typography.labelSmall,
                    color = Color(0xFFF59E0B),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }
    }
}
