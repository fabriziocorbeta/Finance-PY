package py.com.cdco.financespy.widgets

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import android.net.Uri
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import py.com.cdco.financespy.MainActivity
import py.com.cdco.financespy.R
import py.com.cdco.financespy.utils.formatMoney

class ExpensesWidgetProvider : AppWidgetProvider() {
    override fun onEnabled(context: Context) {
        super.onEnabled(context)
        InvestmentWidgetRefresher.schedulePeriodicRefresh(context)
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        val snapshot = WidgetDataLoader.loadSnapshot(context)
        for (widgetId in appWidgetIds) {
            val options = appWidgetManager.getAppWidgetOptions(widgetId)
            updateWidget(context, appWidgetManager, widgetId, options, snapshot)
        }
        InvestmentWidgetRefresher.schedulePeriodicRefresh(context)
        InvestmentWidgetRefresher.refreshIfNeededAsync(context, goAsync())
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: Bundle
    ) {
        super.onAppWidgetOptionsChanged(context, appWidgetManager, appWidgetId, newOptions)
        val snapshot = WidgetDataLoader.loadSnapshot(context)
        updateWidget(context, appWidgetManager, appWidgetId, newOptions, snapshot)
    }

    private fun updateWidget(
        context: Context,
        appWidgetManager: AppWidgetManager,
        widgetId: Int,
        options: Bundle,
        snapshot: WidgetSnapshot?
    ) {
        val minWidthDp = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 250)
        val isWide = minWidthDp >= 220
        val layoutId = if (isWide) R.layout.widget_expenses_wide else R.layout.widget_expenses
        val views = RemoteViews(context.packageName, layoutId)

        val percentUsed = snapshot?.budgetPercentUsed ?: 0
        val curr = snapshot?.outflowsCurrency ?: snapshot?.currency ?: "PYG"
        val budgetTotal = snapshot?.budgetTotal ?: 0.0
        val budgetSpent = snapshot?.budgetSpent ?: 0.0
        val budgetRemaining = snapshot?.budgetRemaining ?: 0.0

        views.setImageViewBitmap(
            R.id.widget_budget_ring_img,
            renderCircularRingBitmap(percentUsed)
        )
        views.setTextViewText(R.id.widget_budget_percent, "${percentUsed}%")
        views.setTextViewText(
            R.id.widget_budget_total_label,
            "de ${formatGsStyle(budgetTotal, curr)}"
        )
        views.setTextViewText(
            R.id.widget_expenses_total,
            formatGsStyle(budgetSpent, curr)
        )
        views.setTextViewText(
            R.id.widget_budget_remaining_pill,
            if (isWide) {
                "Meta Restante: ${formatGsStyle(budgetRemaining, curr)}"
            } else {
                "Restante: ${formatGsStyle(budgetRemaining, curr)}"
            }
        )

        if (isWide) {
            val blockIds = listOf(
                R.id.widget_movement_block_1,
                R.id.widget_movement_block_2,
                R.id.widget_movement_block_3
            )
            val divIds = listOf(
                R.id.widget_movement_div_1,
                R.id.widget_movement_div_2
            )
            val titleIds = listOf(
                R.id.widget_movement_title_1,
                R.id.widget_movement_title_2,
                R.id.widget_movement_title_3
            )
            val iconIds = listOf(
                R.id.widget_movement_icon_1,
                R.id.widget_movement_icon_2,
                R.id.widget_movement_icon_3
            )
            val subIds = listOf(
                R.id.widget_movement_sub_1,
                R.id.widget_movement_sub_2,
                R.id.widget_movement_sub_3
            )
            val dateIds = listOf(
                R.id.widget_movement_date_1,
                R.id.widget_movement_date_2,
                R.id.widget_movement_date_3
            )
            val amtIds = listOf(
                R.id.widget_movement_amt_1,
                R.id.widget_movement_amt_2,
                R.id.widget_movement_amt_3
            )

            val movements = snapshot?.recentMovements ?: emptyList()
            if (movements.isEmpty()) {
                views.setViewVisibility(R.id.widget_expenses_empty, View.VISIBLE)
                blockIds.forEach { views.setViewVisibility(it, View.GONE) }
                divIds.forEach { views.setViewVisibility(it, View.GONE) }
            } else {
                views.setViewVisibility(R.id.widget_expenses_empty, View.GONE)
                blockIds.forEachIndexed { idx, blockId ->
                    val item = movements.getOrNull(idx)
                    if (item != null) {
                        views.setViewVisibility(blockId, View.VISIBLE)
                        if (idx > 0) {
                            views.setViewVisibility(divIds[idx - 1], View.VISIBLE)
                        }
                        views.setTextViewText(titleIds[idx], "${idx + 1}. ${item.title}")
                        views.setTextViewText(subIds[idx], item.subtitle)
                        views.setTextViewText(dateIds[idx], item.dateLabel)
                        val formattedAmt = formatGsStyle(item.amount, item.currency)
                        views.setTextViewText(
                            amtIds[idx],
                            if (item.isIncome) "+$formattedAmt" else formattedAmt
                        )
                        views.setTextColor(
                            amtIds[idx],
                            if (item.isIncome) 0xFF10B981.toInt() else 0xFFF9FAFB.toInt()
                        )
                        views.setImageViewBitmap(
                            iconIds[idx],
                            renderCategoryIconBitmap(item.iconType, idx)
                        )
                    } else {
                        views.setViewVisibility(blockId, View.GONE)
                        if (idx > 0) {
                            views.setViewVisibility(divIds[idx - 1], View.GONE)
                        }
                    }
                }
            }

            // Left column opens Budgets, right column opens Transactions
            val budgetsIntent = Intent(
                Intent.ACTION_VIEW,
                Uri.parse("financespy://widgets/budgets"),
                context,
                MainActivity::class.java
            )
            val budgetsPending = PendingIntent.getActivity(
                context,
                widgetId + 10_000,
                budgetsIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_expenses_left_col, budgetsPending)

            val txIntent = Intent(
                Intent.ACTION_VIEW,
                Uri.parse("financespy://widgets/recent_expenses"),
                context,
                MainActivity::class.java
            )
            val txPending = PendingIntent.getActivity(
                context,
                widgetId + 15_000,
                txIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_expenses_right_col, txPending)
            views.setOnClickPendingIntent(R.id.widget_expenses_root, txPending)
        } else {
            val launchIntent = Intent(
                Intent.ACTION_VIEW,
                Uri.parse("financespy://widgets/budgets"),
                context,
                MainActivity::class.java
            )
            val pendingIntent = PendingIntent.getActivity(
                context,
                widgetId + 10_000,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            views.setOnClickPendingIntent(R.id.widget_expenses_root, pendingIntent)
        }

        appWidgetManager.updateAppWidget(widgetId, views)
    }

    private fun formatGsStyle(amount: Double, currency: String): String {
        val raw = formatMoney(amount, currency)
        return if (raw.startsWith("₲ ")) {
            "Gs. " + raw.removePrefix("₲ ")
        } else if (raw.startsWith("-₲ ")) {
            "-Gs. " + raw.removePrefix("-₲ ")
        } else {
            raw
        }
    }

    private fun renderCircularRingBitmap(percent: Int): Bitmap {
        val sizePx = 220
        val strokePx = 22f
        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val pad = strokePx / 2f + 6f
        val rect = RectF(pad, pad, sizePx - pad, sizePx - pad)

        val trackPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = strokePx
            color = 0xFF272B35.toInt()
        }
        canvas.drawArc(rect, 0f, 360f, false, trackPaint)

        val clamped = percent.coerceIn(0, 100)
        if (clamped > 0) {
            val sweepAngle = (clamped / 100f) * 360f
            val progressPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = strokePx
                strokeCap = Paint.Cap.ROUND
                shader = LinearGradient(
                    sizePx.toFloat(),
                    0f,
                    0f,
                    sizePx.toFloat(),
                    intArrayOf(
                        0xFF10B981.toInt(), // Emerald
                        0xFF06B6D4.toInt(), // Cyan
                        0xFF2563EB.toInt()  // Royal Blue
                    ),
                    floatArrayOf(0f, 0.55f, 1f),
                    Shader.TileMode.CLAMP
                )
            }
            canvas.drawArc(rect, -90f, sweepAngle, false, progressPaint)
        }
        return bmp
    }

    private fun renderCategoryIconBitmap(iconType: String, index: Int): Bitmap {
        val size = 72
        val bmp = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)

        val (bgColor, strokeColor, fgColor) = when (iconType) {
            "income" -> Triple(0xFF09261E.toInt(), 0xFF065F46.toInt(), 0xFF10B981.toInt())
            "fuel" -> Triple(0xFF2D160B.toInt(), 0xFF7C2D12.toInt(), 0xFFF97316.toInt())
            "coffee" -> Triple(0xFF2A210B.toInt(), 0xFF713F12.toInt(), 0xFFEAB308.toInt())
            else -> when (index % 3) {
                1 -> Triple(0xFF2D160B.toInt(), 0xFF7C2D12.toInt(), 0xFFF97316.toInt())
                2 -> Triple(0xFF2A210B.toInt(), 0xFF713F12.toInt(), 0xFFEAB308.toInt())
                else -> Triple(0xFF09261E.toInt(), 0xFF065F46.toInt(), 0xFF10B981.toInt())
            }
        }

        val cx = size / 2f
        val cy = size / 2f
        val radius = size / 2f - 2f

        val bgPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.FILL
            color = bgColor
        }
        canvas.drawCircle(cx, cy, radius, bgPaint)

        val borderPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 2f
            color = strokeColor
        }
        canvas.drawCircle(cx, cy, radius, borderPaint)

        val iconPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            style = Paint.Style.STROKE
            strokeWidth = 3.5f
            strokeCap = Paint.Cap.ROUND
            strokeJoin = Paint.Join.ROUND
            color = fgColor
        }

        when (iconType) {
            "income" -> {
                // Downward credit arrow into tray (emerald income accreditation)
                canvas.drawLine(36f, 19f, 36f, 41f, iconPaint)
                val arrowHead = Path().apply {
                    moveTo(28f, 33f)
                    lineTo(36f, 41f)
                    lineTo(44f, 33f)
                }
                canvas.drawPath(arrowHead, iconPaint)
                val tray = Path().apply {
                    moveTo(23f, 43f)
                    lineTo(23f, 50f)
                    lineTo(49f, 50f)
                    lineTo(49f, 43f)
                }
                canvas.drawPath(tray, iconPaint)
            }
            "fuel" -> {
                // Fuel pump silhouette
                canvas.drawRoundRect(RectF(23f, 22f, 43f, 50f), 3f, 3f, iconPaint)
                canvas.drawRect(RectF(27f, 26f, 39f, 34f), iconPaint)
                val hose = Path().apply {
                    moveTo(43f, 28f)
                    lineTo(50f, 33f)
                    lineTo(50f, 46f)
                }
                canvas.drawPath(hose, iconPaint)
            }
            "coffee" -> {
                // Coffee cup + saucer
                canvas.drawRoundRect(RectF(22f, 26f, 44f, 44f), 6f, 6f, iconPaint)
                canvas.drawArc(RectF(41f, 29f, 51f, 40f), -90f, 180f, false, iconPaint)
                canvas.drawLine(19f, 49f, 48f, 49f, iconPaint)
            }
            else -> {
                // Shopping bag silhouette
                canvas.drawRoundRect(RectF(22f, 27f, 50f, 50f), 4f, 4f, iconPaint)
                canvas.drawArc(RectF(29f, 19f, 43f, 33f), 180f, 180f, false, iconPaint)
            }
        }
        return bmp
    }
}
