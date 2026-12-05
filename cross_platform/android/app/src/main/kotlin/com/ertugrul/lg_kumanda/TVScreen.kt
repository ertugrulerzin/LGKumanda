package com.ertugrul.lg_kumanda

import android.annotation.SuppressLint
import android.app.Activity
import android.app.Presentation
import android.content.Context
import android.graphics.Color
import android.hardware.display.DisplayManager
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.Display
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.webkit.CookieManager
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.FrameLayout
import android.widget.TextView
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * The TV as a second screen: a presentation display appears while the phone casts to the TV
 * (Miracast, Screen Share, Smart View). The page opened in the app is shown there full screen
 * in a web view the app drives; the cast itself stays under the user's control.
 */
class TVScreen(private val activity: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler, DisplayManager.DisplayListener {

    private val channel = MethodChannel(messenger, "lgkumanda/tvscreen")
    private val displays = activity.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager
    private val main = Handler(Looper.getMainLooper())
    private var presentation: Screen? = null
    private var reported: String? = null

    init {
        channel.setMethodCallHandler(this)
        displays.registerDisplayListener(this, main)
    }

    fun dispose() {
        displays.unregisterDisplayListener(this)
        channel.setMethodCallHandler(null)
        presentation?.dismiss()
        presentation = null
    }

    private fun target(): Display? =
        displays.getDisplays(DisplayManager.DISPLAY_CATEGORY_PRESENTATION)
            .firstOrNull { it.displayId != Display.DEFAULT_DISPLAY && it.isValid }

    private fun report() {
        val display = target()
        if (presentation != null && presentation?.display?.displayId != display?.displayId) {
            presentation?.dismiss()
            presentation = null
        }
        val name = display?.name
        if (name != reported) {
            reported = name
            channel.invokeMethod("display", name)
        }
    }

    override fun onDisplayAdded(displayId: Int) = report()
    override fun onDisplayRemoved(displayId: Int) = report()
    override fun onDisplayChanged(displayId: Int) = report()

    /** The screen on the TV, created when the app first shows something there. */
    private fun screen(): Screen? {
        presentation?.let { return it }
        val display = target() ?: return null
        return try {
            Screen(activity, display).also {
                it.setOnDismissListener { _ -> if (presentation === it) presentation = null }
                it.show()
                presentation = it
            }
        } catch (_: Exception) {
            null
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "display" -> result.success(target()?.name.also { reported = it })
            "open" -> {
                val url = call.argument<String>("url")
                val screen = screen()
                if (url == null || !(url.startsWith("https://") || url.startsWith("http://")) || screen == null) {
                    result.error("unavailable", "TV ekranı yok.", null)
                    return
                }
                screen.open(url, call.argument<String>("userAgent"), call.argument<String>("script"))
                result.success(true)
            }
            "html" -> {
                val html = call.argument<String>("html")
                val base = call.argument<String>("baseUrl")
                val screen = screen()
                if (html == null || screen == null) {
                    result.error("unavailable", "TV ekranı yok.", null)
                    return
                }
                screen.html(html, base, call.argument<String>("userAgent"))
                result.success(true)
            }
            "eval" -> {
                val js = call.argument<String>("js")
                val web = presentation?.web
                if (js == null || web == null) {
                    result.success(null)
                    return
                }
                web.evaluateJavascript(js) { value ->
                    // evaluateJavascript hands back JSON; strings arrive quoted.
                    result.success(
                        try {
                            if (value == null || value == "null") null
                            else org.json.JSONTokener(value).nextValue().let { if (it is String) it else value }
                        } catch (_: Exception) {
                            null
                        }
                    )
                }
            }
            "close" -> {
                presentation?.idle()
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    private class Screen(context: Context, display: Display) : Presentation(context, display) {
        lateinit var web: WebView
        private lateinit var hint: TextView
        private var script: String? = null

        @SuppressLint("SetJavaScriptEnabled")
        override fun onCreate(savedInstanceState: Bundle?) {
            super.onCreate(savedInstanceState)
            val root = FrameLayout(context)
            root.setBackgroundColor(Color.BLACK)
            web = WebView(context).apply {
                setBackgroundColor(Color.BLACK)
                settings.javaScriptEnabled = true
                settings.domStorageEnabled = true
                settings.mediaPlaybackRequiresUserGesture = false
                settings.loadWithOverviewMode = true
                settings.useWideViewPort = true
                settings.javaScriptCanOpenWindowsAutomatically = false
                settings.setSupportMultipleWindows(false)
                visibility = View.GONE
                isFocusable = false
                webViewClient = object : WebViewClient() {
                    override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean {
                        val scheme = request.url.scheme ?: return true
                        return scheme !in setOf("http", "https", "about", "data", "blob")
                    }

                    override fun onPageStarted(view: WebView, url: String?, favicon: android.graphics.Bitmap?) {
                        if (!WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)) {
                            script?.let { view.evaluateJavascript(it, null) }
                        }
                    }
                }
            }
            CookieManager.getInstance().setAcceptThirdPartyCookies(web, true)
            hint = TextView(context).apply {
                text = "Kumanda\n\nWeb sayfasını uygulamada aç; burada tam ekran görünür."
                setTextColor(Color.WHITE)
                textSize = 28f
                gravity = Gravity.CENTER
            }
            root.addView(hint, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
            root.addView(web, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
            setContentView(root)
        }

        private fun agent(userAgent: String?) {
            if (!userAgent.isNullOrBlank() && web.settings.userAgentString != userAgent) web.settings.userAgentString = userAgent
        }

        fun open(url: String, userAgent: String?, quiet: String?) {
            agent(userAgent)
            if (quiet != null && script == null) {
                script = quiet
                if (WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)) {
                    WebViewCompat.addDocumentStartJavaScript(web, quiet, setOf("*"))
                }
            }
            hint.visibility = View.GONE
            web.visibility = View.VISIBLE
            web.loadUrl(url)
        }

        fun html(html: String, base: String?, userAgent: String?) {
            agent(userAgent)
            hint.visibility = View.GONE
            web.visibility = View.VISIBLE
            web.loadDataWithBaseURL(base, html, "text/html", "utf-8", null)
        }

        fun idle() {
            web.loadUrl("about:blank")
            web.visibility = View.GONE
            hint.visibility = View.VISIBLE
        }

        override fun onStop() {
            web.loadUrl("about:blank")
            super.onStop()
        }
    }
}
