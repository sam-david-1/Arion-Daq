package com.example.arion_daq

import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.net.Uri
import android.net.wifi.WifiNetworkSpecifier
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.view.WindowManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val channelName = "com.arion.daq/pit_sync"
    private var methodChannel: MethodChannel? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    private var activeCallback: ConnectivityManager.NetworkCallback? = null
    private var boundNetwork: Network? = null
    private var pendingConnectResult: MethodChannel.Result? = null
    private var pendingTimeoutRunnable: Runnable? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        methodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        methodChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "connectToCarWifi" -> {
                    val ssid = call.argument<String>("ssid") ?: "ARION_DAQ"
                    val password = call.argument<String>("password") ?: "arion390"
                    val timeoutMs = call.argument<Int>("timeoutMs") ?: 25000
                    connectToCarWifi(ssid, password, timeoutMs, result)
                }
                "disconnectCarWifi" -> {
                    releaseCarWifi()
                    result.success(true)
                }
                "isBoundToCarWifi" -> {
                    val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
                    val active = boundNetwork != null &&
                        cm.getNetworkCapabilities(boundNetwork)?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
                    result.success(active)
                }
                "setKeepScreenOn" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    runOnUiThread {
                        if (enabled) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                        result.success(true)
                    }
                }
                "shareFiles" -> {
                    val paths = call.argument<List<String>>("paths") ?: emptyList()
                    val subject = call.argument<String>("subject") ?: "ARION DAQ Telemetry"
                    shareFiles(paths, subject, result)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun connectToCarWifi(
        ssid: String,
        password: String,
        timeoutMs: Int,
        result: MethodChannel.Result
    ) {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager

        // Cancel any previous connection request and clear prior binding cleanly.
        releaseCarWifi(notifyPendingCancelled = true)
        pendingConnectResult = result

        val callback = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) {
                cm.bindProcessToNetwork(network)
                boundNetwork = network
                mainHandler.post {
                    cancelConnectTimeout()
                    val res = pendingConnectResult
                    pendingConnectResult = null
                    res?.success(
                        mapOf(
                            "connected" to true,
                            "bound" to true,
                            "ssid" to ssid
                        )
                    )
                }
            }

            override fun onUnavailable() {
                mainHandler.post {
                    cancelConnectTimeout()
                    cleanupCallbackOnly(cm)
                    val res = pendingConnectResult
                    pendingConnectResult = null
                    res?.success(
                        mapOf(
                            "connected" to false,
                            "bound" to false,
                            "reason" to "unavailable",
                            "message" to "Could not join $ssid. Make sure PIT SYNC is active on the display."
                        )
                    )
                }
            }

            override fun onLost(network: Network) {
                if (boundNetwork == network) {
                    cm.bindProcessToNetwork(null)
                    boundNetwork = null
                }
                mainHandler.post {
                    cancelConnectTimeout()
                    val res = pendingConnectResult
                    if (res != null) {
                        pendingConnectResult = null
                        res.success(
                            mapOf(
                                "connected" to false,
                                "bound" to false,
                                "reason" to "lost",
                                "message" to "Lost connection to $ssid."
                            )
                        )
                    } else {
                        methodChannel?.invokeMethod("onWifiLost", null)
                    }
                }
            }
        }

        activeCallback = callback

        try {
            val requestBuilder = NetworkRequest.Builder()
                .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
                .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val specifier = WifiNetworkSpecifier.Builder()
                    .setSsid(ssid)
                    .setWpa2Passphrase(password)
                    .build()
                requestBuilder.setNetworkSpecifier(specifier)
            }

            val request = requestBuilder.build()

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                cm.requestNetwork(request, callback, timeoutMs)
            } else {
                cm.requestNetwork(request, callback)
                val timeoutRunnable = Runnable {
                    val res = pendingConnectResult
                    if (res != null) {
                        pendingConnectResult = null
                        cleanupCallbackOnly(cm)
                        res.success(
                            mapOf(
                                "connected" to false,
                                "bound" to false,
                                "reason" to "timeout",
                                "message" to "Timed out waiting for Wi-Fi $ssid."
                            )
                        )
                    }
                }
                pendingTimeoutRunnable = timeoutRunnable
                mainHandler.postDelayed(timeoutRunnable, timeoutMs.toLong())
            }
        } catch (e: SecurityException) {
            cancelConnectTimeout()
            cleanupCallbackOnly(cm)
            pendingConnectResult = null
            result.error("WIFI_PERMISSION", e.message ?: "Wi-Fi permission denied", null)
        } catch (e: Exception) {
            cancelConnectTimeout()
            cleanupCallbackOnly(cm)
            pendingConnectResult = null
            result.error("WIFI_ERROR", e.message ?: "Failed to request Wi-Fi network", null)
        }
    }

    private fun cancelConnectTimeout() {
        pendingTimeoutRunnable?.let { mainHandler.removeCallbacks(it) }
        pendingTimeoutRunnable = null
    }

    private fun cleanupCallbackOnly(cm: ConnectivityManager) {
        activeCallback?.let { cb ->
            try {
                cm.unregisterNetworkCallback(cb)
            } catch (_: Exception) {
            }
        }
        activeCallback = null
        boundNetwork = null
        try {
            cm.bindProcessToNetwork(null)
        } catch (_: Exception) {
        }
    }

    private fun releaseCarWifi(notifyPendingCancelled: Boolean = false) {
        cancelConnectTimeout()
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        cleanupCallbackOnly(cm)
        if (notifyPendingCancelled) {
            val res = pendingConnectResult
            pendingConnectResult = null
            res?.success(
                mapOf(
                    "connected" to false,
                    "bound" to false,
                    "reason" to "cancelled",
                    "message" to "Wi-Fi connection request cancelled."
                )
            )
        }
    }

    private fun shareFiles(paths: List<String>, subject: String, result: MethodChannel.Result) {
        if (paths.isEmpty()) {
            result.error("SHARE_EMPTY", "No files to share", null)
            return
        }
        try {
            val authority = "${applicationContext.packageName}.pit_sync.fileprovider"
            val uris = ArrayList<Uri>()
            for (path in paths) {
                val file = File(path)
                if (file.exists()) {
                    uris.add(FileProvider.getUriForFile(this, authority, file))
                }
            }
            if (uris.isEmpty()) {
                result.error("SHARE_NOT_FOUND", "No valid files found to share", null)
                return
            }

            val intent = if (uris.size == 1) {
                Intent(Intent.ACTION_SEND).apply {
                    type = "text/csv"
                    putExtra(Intent.EXTRA_STREAM, uris.first())
                    putExtra(Intent.EXTRA_SUBJECT, subject)
                }
            } else {
                Intent(Intent.ACTION_SEND_MULTIPLE).apply {
                    type = "text/csv"
                    putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
                    putExtra(Intent.EXTRA_SUBJECT, subject)
                }
            }
            intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            val chooser = Intent.createChooser(intent, subject)
            startActivity(chooser)
            result.success(true)
        } catch (e: Exception) {
            result.error("SHARE_ERROR", e.message ?: "Failed to share files", null)
        }
    }

    override fun onDestroy() {
        releaseCarWifi(notifyPendingCancelled = true)
        super.onDestroy()
    }
}
