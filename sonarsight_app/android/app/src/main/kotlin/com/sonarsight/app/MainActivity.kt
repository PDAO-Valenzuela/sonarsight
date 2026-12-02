package com.sonarsight.app

import android.content.Intent
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import androidx.core.view.WindowCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
	companion object {
		private const val LAUNCH_CHANNEL = "sonarsight/launch"
	}

	private var pendingVoiceAssistantLaunch = false

	override fun onCreate(savedInstanceState: Bundle?) {
		super.onCreate(savedInstanceState)
		// Draw Flutter under the status bar / display cutout. Without this the
		// engine is laid out at y=statusBarHeight and the strip above stays black.
		WindowCompat.setDecorFitsSystemWindows(window, false)
		if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
			window.attributes = window.attributes.apply {
				layoutInDisplayCutoutMode =
					WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
			}
		}
		window.statusBarColor = Color.TRANSPARENT
		window.navigationBarColor = Color.TRANSPARENT
	}

	override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
		super.configureFlutterEngine(flutterEngine)

		if (isVoiceAssistantIntent(intent)) {
			pendingVoiceAssistantLaunch = true
		}

		MethodChannel(flutterEngine.dartExecutor.binaryMessenger, LAUNCH_CHANNEL)
			.setMethodCallHandler { call, result ->
				when (call.method) {
					"consumeVoiceAssistantLaunch" -> {
						val launchedByAssistant = pendingVoiceAssistantLaunch
						pendingVoiceAssistantLaunch = false
						result.success(launchedByAssistant)
					}
					else -> result.notImplemented()
				}
			}
	}

	override fun onNewIntent(intent: Intent) {
		super.onNewIntent(intent)
		setIntent(intent)
		if (isVoiceAssistantIntent(intent)) {
			pendingVoiceAssistantLaunch = true
		}
	}

	private fun isVoiceAssistantIntent(intent: Intent?): Boolean {
		if (intent == null) return false

		val action = intent.action ?: ""
		if (action.equals(Intent.ACTION_VOICE_COMMAND, ignoreCase = true)) {
			return true
		}

		val categories = intent.categories ?: emptySet()
		return categories.contains(Intent.CATEGORY_VOICE) ||
			categories.contains("android.intent.category.VOICE")
	}
}
