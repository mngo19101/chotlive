package com.chotlive.app

import android.content.Intent
import android.graphics.Color
import android.os.Bundle
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.OnBackPressedCallback
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import com.chotlive.app.ui.RootView
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import com.chotlive.app.net.VtpDraftWatcher

class MainActivity : ComponentActivity() {
    private val app: ChotLiveApp get() = application as ChotLiveApp
    private var dark: Boolean? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        applyBars(false)
        // Mở app là giữ màn hình sáng để không lỡ chốt và in phiếu khi chờ live.
        // Chỉ có tác dụng khi app đang mở; bấm nút nguồn thì máy vẫn tắt như thường.
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        // Ở màn gốc, nút Back đưa app xuống nền thay vì đóng hẳn: đang live thì mở lại là thấy ngay.
        onBackPressedDispatcher.addCallback(this, object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                moveTaskToBack(true)
            }
        })
        handleIntent(intent)
        setContent {
            RootView(app) { applyBars(it) }
        }
    }

    private fun applyBars(isDark: Boolean) {
        if (dark == isDark) return
        dark = isDark
        val style = if (isDark) SystemBarStyle.dark(Color.TRANSPARENT)
        else SystemBarStyle.light(Color.TRANSPARENT, Color.TRANSPARENT)
        enableEdgeToEdge(statusBarStyle = style, navigationBarStyle = style)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleIntent(intent)
    }

    private fun handleIntent(intent: Intent?) {
        if (intent?.getBooleanExtra(EXTRA_OPEN_SUPPORT, false) == true) {
            intent.removeExtra(EXTRA_OPEN_SUPPORT)
            app.openSupportRequest++
        }
    }

    override fun onResume() {
        super.onResume()
        app.client.checkSocket()
        // Làm mới phiên đẩy nháp Viettel Post của mọi tài khoản trên máy.
        app.scope.launch {
            app.vtpDrafts.refreshAll()
            // Nháp bị xoá trên Viettel Post: Viettel Post không báo, app tự hỏi lại.
            VtpDraftWatcher.check(app.store, app.vtpDrafts)
        }
        app.printer.refreshStatus()
        // Kiểm tra lại vài phút một lần khi app đang mở.
        watchJob?.cancel()
        watchJob = app.scope.launch {
            while (true) {
                delay(180_000)
                VtpDraftWatcher.check(app.store, app.vtpDrafts)
            }
        }
    }

    private var watchJob: Job? = null

    override fun onPause() {
        super.onPause()
        watchJob?.cancel()
        watchJob = null
        app.store.save()
    }

    companion object {
        const val EXTRA_OPEN_SUPPORT = "openSupportChat"
    }
}
