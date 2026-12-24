package app.aves.services.amap

import android.content.Context
import android.graphics.Color
import android.view.View
import android.widget.FrameLayout
import android.widget.TextView
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

class AmapViewFactory(
    private val messenger: BinaryMessenger,
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val creationParams = (args as? Map<*, *>) ?: emptyMap<Any, Any>()
        return if (creationParams["privacyAccepted"] == true) {
            AmapPlatformView(context, messenger, viewId, creationParams)
        } else {
            PrivacyBlockedPlatformView(context)
        }
    }
}

private class PrivacyBlockedPlatformView(context: Context) : PlatformView {
    private val root = FrameLayout(context).apply {
        setBackgroundColor(Color.TRANSPARENT)
        addView(
            TextView(context).apply {
                text = "请先同意隐私政策再加载高德地图"
                gravity = android.view.Gravity.CENTER
            },
            FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT,
            ),
        )
    }

    override fun getView(): View = root

    override fun dispose() = Unit
}
