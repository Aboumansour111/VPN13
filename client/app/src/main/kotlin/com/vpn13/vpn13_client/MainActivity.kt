package com.vpn13.vpn13_client

import android.Manifest
import android.app.Activity
import android.content.pm.PackageManager
import android.net.VpnService
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import com.vpn13.vpn13_client.core.PermissionBroker
import com.vpn13.vpn13_client.ui.MainViewModel
import com.vpn13.vpn13_client.ui.Vpn13Root

class MainActivity : ComponentActivity() {
    private val viewModel: MainViewModel by viewModels()

    private val vpnPermission = registerForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
        DiagnosticsStore.record(applicationContext, "vpn_permission_dialog", "result_ok=${result.resultCode == Activity.RESULT_OK}")
        PermissionBroker.onVpnResult(result.resultCode == Activity.RESULT_OK)
    }

    private val notificationPermission = registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        PermissionBroker.onNotificationResult(granted)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        PermissionBroker.vpnRequester = {
            val intent = VpnService.prepare(this)
            if (intent == null) PermissionBroker.onVpnResult(true)
            else try {
                vpnPermission.launch(intent)
            } catch (error: Exception) {
                DiagnosticsStore.record(applicationContext, "vpn_permission_request_failed", "error_class=${error.javaClass.simpleName} error=${error.message ?: ""}")
                PermissionBroker.onVpnResult(false)
            }
        }
        PermissionBroker.notificationRequester = {
            if (Build.VERSION.SDK_INT < 33 ||
                checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
            ) PermissionBroker.onNotificationResult(true)
            else notificationPermission.launch(Manifest.permission.POST_NOTIFICATIONS)
        }
        setContent { Vpn13Root(viewModel) }
    }

    override fun onResume() {
        super.onResume()
        XrayVpnService.updateAppVisibility(true)
        viewModel.onForeground(true)
    }

    override fun onPause() {
        XrayVpnService.updateAppVisibility(false)
        viewModel.onForeground(false)
        super.onPause()
    }

    override fun onDestroy() {
        if (isFinishing) {
            PermissionBroker.vpnRequester = null
            PermissionBroker.notificationRequester = null
        }
        super.onDestroy()
    }
}
