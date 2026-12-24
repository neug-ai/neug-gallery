package app.aves.services.amap

import android.content.Context
import android.graphics.BitmapFactory
import android.os.Bundle
import android.view.View
import com.amap.api.maps.AMap
import com.amap.api.maps.CameraUpdateFactory
import com.amap.api.maps.CoordinateConverter
import com.amap.api.maps.MapsInitializer
import com.amap.api.maps.TextureMapView
import com.amap.api.maps.model.BitmapDescriptorFactory
import com.amap.api.maps.model.CameraPosition
import com.amap.api.maps.model.LatLng
import com.amap.api.maps.model.Marker
import com.amap.api.maps.model.MarkerOptions
import com.amap.api.maps.model.Polyline
import com.amap.api.maps.model.PolylineOptions
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.platform.PlatformView
import kotlin.math.max
import kotlin.math.min

class AmapPlatformView(
    private val context: Context,
    messenger: BinaryMessenger,
    viewId: Int,
    creationParams: Map<*, *>,
) : PlatformView, MethodChannel.MethodCallHandler {
    private val mapView: TextureMapView
    private val map: AMap
    private val channel = MethodChannel(messenger, "app.aves/amap_view_$viewId")
    private val coordinateConverter = CoordinateConverter(context)
    private val mediaMarkers = mutableMapOf<String, RenderedMarker>()
    private val trackPolylines = mutableListOf<Polyline>()
    private var dotMarker: Marker? = null
    private var interactive = true
    private var disposed = false

    init {
        // AMap requires both calls before constructing a MapView. This class is
        // only created after the app-level privacy terms have been accepted.
        MapsInitializer.updatePrivacyShow(context, true, true)
        MapsInitializer.updatePrivacyAgree(context, true)

        mapView = TextureMapView(context)
        mapView.onCreate(Bundle())
        mapView.onResume()
        map = mapView.map
        channel.setMethodCallHandler(this)

        applyUiSettings()
        // The release renderer can finish attaching AMap's native controls
        // after the first UiSettings update. Reapply once the platform view is
        // attached and once the map reports that it has loaded, otherwise the
        // SDK's square +/- panel can show behind Aves' overlay controls.
        mapView.post { applyUiSettings() }
        map.setOnMapLoadedListener { applyUiSettings() }
        map.setOnCameraChangeListener(object : AMap.OnCameraChangeListener {
            override fun onCameraChange(position: CameraPosition?) = Unit

            override fun onCameraChangeFinish(position: CameraPosition?) {
                channel.invokeMethod("onCameraIdle", cameraState())
            }
        })
        map.setOnMapClickListener { point ->
            channel.invokeMethod("onMapTap", point.toChannelMap())
        }
        map.setOnMarkerClickListener { marker ->
            val id = marker.`object` as? String
            if (id != null) channel.invokeMethod("onMarkerTap", id)
            id != null
        }

        val latitude = (creationParams["latitudeWgs84"] as? Number)?.toDouble() ?: 0.0
        val longitude = (creationParams["longitudeWgs84"] as? Number)?.toDouble() ?: 0.0
        val zoom = (creationParams["zoom"] as? Number)?.toFloat() ?: 3f
        val bearing = (creationParams["bearing"] as? Number)?.toFloat() ?: 0f
        val target = fromWgs84(latitude, longitude)
        map.moveCamera(
            CameraUpdateFactory.newCameraPosition(
                CameraPosition.Builder()
                    .target(target)
                    .zoom(zoom)
                    .tilt(0f)
                    .bearing(bearing)
                    .build(),
            ),
        )
    }

    override fun getView(): View = mapView

    override fun dispose() {
        disposed = true
        channel.setMethodCallHandler(null)
        mediaMarkers.clear()
        trackPolylines.clear()
        dotMarker = null
        mapView.onPause()
        mapView.onDestroy()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "getCameraState" -> result.success(cameraState())
                "moveTo" -> {
                    val values = call.arguments as Map<*, *>
                    val currentCamera = map.cameraPosition
                    val requestedZoom = (values["zoom"] as? Number)?.toFloat()
                    map.animateCamera(
                        CameraUpdateFactory.newCameraPosition(
                            CameraPosition.Builder(currentCamera)
                                .target(values.toAmapLatLng())
                                .zoom(requestedZoom ?: currentCamera.zoom)
                                .build(),
                        ),
                    )
                    result.success(null)
                }
                "zoomBy" -> {
                    val delta = (call.arguments as Number).toFloat()
                    val targetZoom = min(20f, max(3f, map.cameraPosition.zoom + delta))
                    map.animateCamera(CameraUpdateFactory.zoomTo(targetZoom))
                    result.success(targetZoom.toDouble())
                }
                "resetRotation" -> {
                    val camera = map.cameraPosition
                    map.animateCamera(
                        CameraUpdateFactory.newCameraPosition(
                            CameraPosition.Builder(camera).bearing(0f).tilt(0f).build(),
                        ),
                    )
                    result.success(null)
                }
                "setInteractive" -> {
                    setInteractive(call.arguments as Boolean)
                    result.success(null)
                }
                "setMarkers" -> {
                    setMarkers(call.arguments as? List<*>)
                    result.success(null)
                }
                "setDot" -> {
                    setDot(call.arguments as? Map<*, *>)
                    result.success(null)
                }
                "setTracks" -> {
                    setTracks(call.arguments as? List<*>)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (error: Throwable) {
            result.error("AMAP_ERROR", error.message, null)
        }
    }

    private fun setInteractive(interactive: Boolean) {
        this.interactive = interactive
        applyUiSettings()
    }

    private fun applyUiSettings() {
        if (disposed) return
        map.uiSettings.apply {
            isCompassEnabled = false
            isScaleControlsEnabled = false
            isZoomControlsEnabled = false
            isTiltGesturesEnabled = false
            isRotateGesturesEnabled = interactive
            isScrollGesturesEnabled = interactive
            isZoomGesturesEnabled = interactive
        }
    }

    private fun setMarkers(rawMarkers: List<*>?) {
        val markers = rawMarkers.orEmpty().mapNotNull { it as? Map<*, *> }
        val requestedIds = markers.mapNotNull { it["id"] as? String }.toSet()
        mediaMarkers.keys.minus(requestedIds).forEach { id ->
            mediaMarkers.remove(id)?.marker?.remove()
        }

        markers.forEach { values ->
            val id = values["id"] as? String ?: return@forEach
            val latitude = (values["latitudeWgs84"] as? Number)?.toDouble() ?: return@forEach
            val longitude = (values["longitudeWgs84"] as? Number)?.toDouble() ?: return@forEach
            val bitmapBytes = values["bitmap"] as? ByteArray ?: return@forEach
            val bitmapHash = bitmapBytes.contentHashCode()
            val rendered = mediaMarkers[id]
            if (rendered == null) {
                val bitmap = BitmapFactory.decodeByteArray(bitmapBytes, 0, bitmapBytes.size) ?: return@forEach
                val marker = map.addMarker(
                    MarkerOptions()
                        .position(fromWgs84(latitude, longitude))
                        .icon(BitmapDescriptorFactory.fromBitmap(bitmap))
                        .anchor(.5f, 1f),
                )
                marker.`object` = id
                mediaMarkers[id] = RenderedMarker(marker, latitude, longitude, bitmapHash)
                return@forEach
            }

            if (rendered.latitudeWgs84 != latitude || rendered.longitudeWgs84 != longitude) {
                rendered.marker.position = fromWgs84(latitude, longitude)
                rendered.latitudeWgs84 = latitude
                rendered.longitudeWgs84 = longitude
            }
            if (rendered.bitmapHash != bitmapHash) {
                val bitmap = BitmapFactory.decodeByteArray(bitmapBytes, 0, bitmapBytes.size) ?: return@forEach
                rendered.marker.setIcon(BitmapDescriptorFactory.fromBitmap(bitmap))
                rendered.bitmapHash = bitmapHash
            }
        }
    }

    private fun setDot(values: Map<*, *>?) {
        val latitude = (values?.get("latitudeWgs84") as? Number)?.toDouble()
        val longitude = (values?.get("longitudeWgs84") as? Number)?.toDouble()
        val bitmapBytes = values?.get("bitmap") as? ByteArray
        if (latitude == null || longitude == null || bitmapBytes == null) {
            dotMarker?.remove()
            dotMarker = null
            return
        }
        val bitmap = BitmapFactory.decodeByteArray(bitmapBytes, 0, bitmapBytes.size) ?: return
        val position = fromWgs84(latitude, longitude)
        val existing = dotMarker
        if (existing == null) {
            dotMarker = map.addMarker(
                MarkerOptions()
                    .position(position)
                    .icon(BitmapDescriptorFactory.fromBitmap(bitmap))
                    .anchor(.5f, .5f)
                    .zIndex(1f),
            )
        } else {
            existing.position = position
            existing.setIcon(BitmapDescriptorFactory.fromBitmap(bitmap))
        }
    }

    private fun setTracks(rawTracks: List<*>?) {
        trackPolylines.forEach(Polyline::remove)
        trackPolylines.clear()
        rawTracks.orEmpty().forEach { rawTrack ->
            val values = rawTrack as? Map<*, *> ?: return@forEach
            val points = (values["points"] as? List<*>)
                .orEmpty()
                .mapNotNull { it as? Map<*, *> }
                .map { it.toAmapLatLng() }
            if (points.size < 2) return@forEach
            val color = (values["color"] as? Number)?.toInt() ?: 0xFF216DFF.toInt()
            trackPolylines.add(
                map.addPolyline(
                    PolylineOptions()
                        .addAll(points)
                        .color(color)
                        .width(8f)
                        .geodesic(true),
                ),
            )
        }
    }

    private fun cameraState(): Map<String, Any> {
        val camera = map.cameraPosition
        val bounds = map.projection.visibleRegion.latLngBounds
        return mapOf(
            "center" to camera.target.toChannelMap(),
            "southwest" to bounds.southwest.toChannelMap(),
            "northeast" to bounds.northeast.toChannelMap(),
            "zoom" to camera.zoom.toDouble(),
            "bearing" to camera.bearing.toDouble(),
        )
    }

    private fun Map<*, *>.toAmapLatLng(): LatLng {
        val latitude = (this["latitudeWgs84"] as Number).toDouble()
        val longitude = (this["longitudeWgs84"] as Number).toDouble()
        return fromWgs84(latitude, longitude)
    }

    private fun fromWgs84(latitude: Double, longitude: Double): LatLng {
        val source = LatLng(latitude, longitude)
        return coordinateConverter
            .from(CoordinateConverter.CoordType.GPS)
            .coord(source)
            .convert() ?: source
    }

    private fun LatLng.toChannelMap(): Map<String, Double> = mapOf(
        "latitude" to latitude,
        "longitude" to longitude,
    )

    private data class RenderedMarker(
        val marker: Marker,
        var latitudeWgs84: Double,
        var longitudeWgs84: Double,
        var bitmapHash: Int,
    )
}
