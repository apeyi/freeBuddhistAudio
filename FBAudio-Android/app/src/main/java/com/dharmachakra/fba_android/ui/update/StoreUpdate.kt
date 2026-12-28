package com.dharmachakra.fba_android.ui.update

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import com.dharmachakra.fba_android.BuildConfig
import com.google.android.play.core.appupdate.AppUpdateManagerFactory
import com.google.android.play.core.appupdate.AppUpdateOptions
import com.google.android.play.core.install.model.AppUpdateType
import com.google.android.play.core.install.model.UpdateAvailability

/**
 * Google Play's own full-screen update, inside the app. Where Play can't offer it (a copy that
 * wasn't installed from Play, no Play on the phone, no update out yet) the Play listing opens.
 */
object StoreUpdate {
    fun start(activity: Activity) {
        val manager = AppUpdateManagerFactory.create(activity)
        manager.appUpdateInfo
            .addOnSuccessListener { info ->
                val availability = info.updateAvailability()
                val offered = availability == UpdateAvailability.DEVELOPER_TRIGGERED_UPDATE_IN_PROGRESS ||
                    (availability == UpdateAvailability.UPDATE_AVAILABLE && info.isUpdateTypeAllowed(AppUpdateType.IMMEDIATE))
                val options = AppUpdateOptions.newBuilder(AppUpdateType.IMMEDIATE).build()
                if (offered) {
                    runCatching { manager.startUpdateFlow(info, activity, options) }.onFailure { openListing(activity) }
                } else {
                    openListing(activity)
                }
            }
            .addOnFailureListener { openListing(activity) }
    }

    private fun openListing(activity: Activity) {
        val id = BuildConfig.APPLICATION_ID
        try {
            activity.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=$id")))
        } catch (_: ActivityNotFoundException) {
            runCatching {
                activity.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details?id=$id")))
            }
        }
    }
}
