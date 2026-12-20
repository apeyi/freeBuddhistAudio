package com.dharmachakra.fba_android.ui

import com.dharmachakra.fba_android.api.infrastructure.ClientException
import com.dharmachakra.fba_android.api.infrastructure.ServerException
import java.net.ConnectException
import java.net.SocketTimeoutException
import java.net.UnknownHostException

/** What to say when FBA's server answers with an error status. Mirrors iOS `httpErrorMessage`. */
fun httpErrorMessage(status: Int): String = when (status) {
    404, 410 -> "We couldn't find that on Free Buddhist Audio."
    429 -> "Free Buddhist Audio is busy just now. Please try again in a moment."
    in 500..599 -> "Free Buddhist Audio isn't responding just now. Please try again in a moment."
    else -> "Something went wrong. Please try again."
}

fun friendlyError(e: Exception): String = when {
    // The API client's own errors carry the status the server sent, not words for a listener.
    e is ClientException -> httpErrorMessage(e.statusCode)
    e is ServerException -> httpErrorMessage(e.statusCode)
    e is UnknownHostException || e is ConnectException || e is SocketTimeoutException -> "Connection error"
    e.message?.contains("Unable to resolve host", ignoreCase = true) == true -> "Connection error"
    e.message?.contains("failed to connect", ignoreCase = true) == true -> "Connection error"
    e.message?.contains("timeout", ignoreCase = true) == true -> "Connection error"
    else -> e.message ?: "Something went wrong"
}
