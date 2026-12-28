package com.dharmachakra.fba_android.data.update

import android.util.Log
import com.dharmachakra.fba_android.BuildConfig
import com.dharmachakra.fba_android.api.apis.ServiceApi
import com.dharmachakra.fba_android.domain.UpdateRules
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import javax.inject.Inject
import javax.inject.Singleton

/**
 * Asks FBA's `/meta` whether this version is still served, when the app opens and when it comes
 * back to the front. If `/meta` can't be reached, nothing is blocked and the next return to the
 * app asks again. The answer is not kept between launches. The rules are in [UpdateRules].
 */
@Singleton
class UpdateChecker @Inject constructor(
    private val service: ServiceApi,
    private val appScope: CoroutineScope,
) {
    private val _required = MutableStateFlow(false)
    val required: StateFlow<Boolean> = _required

    private val checking = Mutex()
    @Volatile private var lastCheckedAt: Long? = null

    /** Debug builds only (`adb shell am start … --es fbaMinVersion 99.0.0`): stands in for the server's minimum. */
    var debugMinimum: String? = null
        set(value) {
            field = value
            lastCheckedAt = null
        }

    fun onAppActive() = appScope.launch {
        if (!checking.tryLock()) return@launch
        try {
            val now = System.currentTimeMillis()
            if (!UpdateRules.shouldCheck(lastCheckedAt, now, _required.value)) return@launch
            val minimum = runCatching { service.getMeta().minAppVersion.android }
                .onSuccess { lastCheckedAt = now }
                .onFailure { Log.i("UpdateChecker", "Version check skipped: ${it.javaClass.simpleName}") }
                .getOrNull()
            val effective = if (BuildConfig.DEBUG) debugMinimum ?: minimum else minimum
            _required.value = UpdateRules.isUpdateRequired(BuildConfig.VERSION_NAME, effective)
        } finally {
            checking.unlock()
        }
    }
}
