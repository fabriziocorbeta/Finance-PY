package py.com.cdco.financespy.ai

import android.content.Context
import java.io.File

class LocalAiPreferences(private val context: Context) {
    private val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    fun isEnabled(): Boolean = prefs.getBoolean(KEY_ENABLED, false)

    fun setEnabled(enabled: Boolean) {
        prefs.edit().putBoolean(KEY_ENABLED, enabled).apply()
    }

    fun getModelPath(): String? = prefs.getString(KEY_MODEL_PATH, null)?.takeIf { File(it).exists() }

    fun getModelName(): String? = prefs.getString(KEY_MODEL_NAME, null)

    fun getModelSizeBytes(): Long = prefs.getLong(KEY_MODEL_SIZE, 0L)

    fun getBackendMode(): String = prefs.getString(KEY_BACKEND, BACKEND_GPU) ?: BACKEND_GPU

    fun setBackendMode(mode: String) {
        prefs.edit().putString(KEY_BACKEND, mode).apply()
    }

    fun saveImportedModel(path: String, name: String, sizeBytes: Long) {
        prefs.edit()
            .putString(KEY_MODEL_PATH, path)
            .putString(KEY_MODEL_NAME, name)
            .putLong(KEY_MODEL_SIZE, sizeBytes)
            .putBoolean(KEY_ENABLED, true)
            .apply()
    }

    fun clearModel() {
        val existingPath = prefs.getString(KEY_MODEL_PATH, null)
        if (!existingPath.isNullOrBlank()) {
            runCatching { File(existingPath).delete() }
        }
        prefs.edit()
            .remove(KEY_MODEL_PATH)
            .remove(KEY_MODEL_NAME)
            .remove(KEY_MODEL_SIZE)
            .putBoolean(KEY_ENABLED, false)
            .apply()
    }

    fun toModelState(isImporting: Boolean = false, statusMessage: String? = null): LocalAiModelState {
        val validPath = getModelPath()
        return LocalAiModelState(
            isSupported = true,
            isEnabled = isEnabled() && validPath != null,
            isImportingModel = isImporting,
            modelName = if (validPath != null) getModelName() else null,
            modelSizeBytes = if (validPath != null) getModelSizeBytes() else 0L,
            backendMode = getBackendMode(),
            statusMessage = statusMessage
        )
    }

    companion object {
        private const val PREFS_NAME = "financespy_local_ai_prefs"
        private const val KEY_ENABLED = "local_ai_enabled"
        private const val KEY_MODEL_PATH = "local_ai_model_path"
        private const val KEY_MODEL_NAME = "local_ai_model_name"
        private const val KEY_MODEL_SIZE = "local_ai_model_size"
        private const val KEY_BACKEND = "local_ai_backend"
        const val BACKEND_GPU = "GPU"
        const val BACKEND_CPU = "CPU"
    }
}
