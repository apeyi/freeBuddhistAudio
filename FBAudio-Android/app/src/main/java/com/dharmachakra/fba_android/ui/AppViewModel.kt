package com.dharmachakra.fba_android.ui

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.dharmachakra.fba_android.data.auth.AuthRepository
import com.dharmachakra.fba_android.data.auth.MembershipRepository
import dagger.hilt.android.lifecycle.HiltViewModel
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import javax.inject.Inject

/** App-wide state needed by the shell (tab bar): membership for download gating. */
@HiltViewModel
class AppViewModel @Inject constructor(
    membership: MembershipRepository,
    private val auth: AuthRepository,
    private val content: com.dharmachakra.fba_android.data.repository.ContentRepository,
    /** Read aloud lives app-wide: its bar shows wherever the listener goes. */
    val readAloud: com.dharmachakra.fba_android.player.ReadAloud,
    updates: com.dharmachakra.fba_android.data.update.UpdateChecker,
) : ViewModel() {
    val isMember: StateFlow<Boolean> = membership.isMember
        .stateIn(viewModelScope, SharingStarted.Eagerly, membership.isMember.value)

    /**
     * FBA no longer serves this version: the update screen takes the app's place. It waits while
     * a text is being read aloud, which has no controls outside the app.
     */
    val updateRequired: StateFlow<Boolean> = combine(updates.required, readAloud.state) { required, reading ->
        required && reading?.speaking != true
    }.stateIn(viewModelScope, SharingStarted.Eagerly, false)

    init {
        // Re-verify the stored session on launch and load the account header
        // (name/email/avatar). refresh() no-ops when not logged in.
        viewModelScope.launch { auth.refresh() }
        // Signing in or out changes what FBA returns (Order-only talks), so drop cached lists.
        viewModelScope.launch {
            auth.sessionChanges.drop(1).collect { content.onSessionChanged() }
        }
    }

    /** The browser has come back from signing in with a one-time code. */
    fun completeSignIn(redirect: android.net.Uri) {
        viewModelScope.launch { auth.completeSignIn(redirect) }
    }
}
