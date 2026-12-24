package app.aves.services.amap

import android.content.Context
import android.content.pm.PackageManager
import com.amap.api.location.AMapLocation
import com.amap.api.location.AMapLocationClient
import com.amap.api.location.AMapLocationClientOption
import com.amap.api.maps.CoordinateConverter
import com.amap.api.maps.model.LatLng
import com.amap.api.services.core.AMapException
import com.amap.api.services.core.LatLonPoint
import com.amap.api.services.core.PoiItem
import com.amap.api.services.core.ServiceSettings
import com.amap.api.services.geocoder.GeocodeResult
import com.amap.api.services.geocoder.GeocodeSearch
import com.amap.api.services.geocoder.RegeocodeQuery
import com.amap.api.services.geocoder.RegeocodeResult
import com.amap.api.services.poisearch.PoiResult
import com.amap.api.services.poisearch.PoiSearch
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class AvesAmapPlugin : FlutterPlugin, MethodChannel.MethodCallHandler {
    private lateinit var applicationContext: Context
    private lateinit var servicesChannel: MethodChannel
    private val activeLocationClients = mutableSetOf<AMapLocationClient>()

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        applicationContext = binding.applicationContext
        servicesChannel = MethodChannel(binding.binaryMessenger, SERVICES_CHANNEL).apply {
            setMethodCallHandler(this@AvesAmapPlugin)
        }
        binding.platformViewRegistry.registerViewFactory(
            VIEW_TYPE,
            AmapViewFactory(binding.binaryMessenger),
        )
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        activeLocationClients.forEach {
            it.stopLocation()
            it.onDestroy()
        }
        activeLocationClients.clear()
        servicesChannel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isConfigured" -> result.success(isConfigured())
            "reverseGeocode" -> reverseGeocode(call, result)
            "searchPlaces" -> searchPlaces(call, result)
            "getCurrentLocation" -> getCurrentLocation(call, result)
            else -> result.notImplemented()
        }
    }

    private fun getCurrentLocation(call: MethodCall, methodResult: MethodChannel.Result) {
        try {
            val values = call.arguments as Map<*, *>
            if (values["privacyAccepted"] != true) {
                methodResult.error("AMAP_PRIVACY_REQUIRED", "AMap privacy terms have not been accepted", null)
                return
            }

            // Location SDK privacy state is initialized only in response to the
            // user's explicit current-location action.
            AMapLocationClient.updatePrivacyShow(applicationContext, true, true)
            AMapLocationClient.updatePrivacyAgree(applicationContext, true)

            lateinit var client: AMapLocationClient
            client = AMapLocationClient(applicationContext).apply {
                setLocationOption(
                    AMapLocationClientOption().apply {
                        locationMode = AMapLocationClientOption.AMapLocationMode.Hight_Accuracy
                        isOnceLocation = true
                        isOnceLocationLatest = true
                        isNeedAddress = false
                        // AMap's map coordinate is presentation-only. Ask the
                        // location SDK for raw WGS84 whenever possible.
                        isOffset = false
                        isLocationCacheEnable = true
                        httpTimeOut = 12_000
                    },
                )
                setLocationListener { location ->
                    stopLocation()
                    onDestroy()
                    activeLocationClients.remove(this)

                    if (location == null || location.errorCode != AMapLocation.LOCATION_SUCCESS) {
                        methodResult.error(
                            "AMAP_LOCATION_ERROR",
                            location?.errorInfo ?: "AMap location is unavailable",
                            location?.errorCode,
                        )
                        return@setLocationListener
                    }

                    methodResult.success(
                        mapOf(
                            "latitude" to location.latitude,
                            "longitude" to location.longitude,
                            "coordinateSystem" to location.coordType,
                            "accuracyMeters" to location.accuracy.toDouble(),
                        ),
                    )
                }
            }
            activeLocationClients.add(client)
            client.startLocation()
        } catch (error: Throwable) {
            methodResult.error("AMAP_LOCATION_ERROR", error.message, null)
        }
    }

    private fun reverseGeocode(call: MethodCall, methodResult: MethodChannel.Result) {
        try {
            val values = call.arguments as Map<*, *>
            configureSearchPrivacy(values["privacyAccepted"] == true)
            configureSearchLanguage(values["languageTag"] as? String)

            val latitude = (values["latitudeWgs84"] as Number).toDouble()
            val longitude = (values["longitudeWgs84"] as Number).toDouble()
            val query = RegeocodeQuery(
                LatLonPoint(latitude, longitude),
                200f,
                GeocodeSearch.GPS,
            ).apply {
                extensions = GeocodeSearch.EXTENSIONS_BASE
            }
            GeocodeSearch(applicationContext).apply {
                setOnGeocodeSearchListener(object : GeocodeSearch.OnGeocodeSearchListener {
                    override fun onRegeocodeSearched(result: RegeocodeResult?, resultCode: Int) {
                        if (resultCode != AMapException.CODE_AMAP_SUCCESS) {
                            methodResult.error("AMAP_GEOCODE_ERROR", "AMap reverse geocoding failed", resultCode)
                            return
                        }
                        val address = result?.regeocodeAddress
                        if (address == null) {
                            methodResult.success(null)
                            return
                        }
                        methodResult.success(
                            mapOf(
                                "addressLine" to address.formatAddress,
                                "countryCode" to address.countryCode,
                                "countryName" to address.country,
                                "province" to address.province,
                                "city" to address.city,
                                "district" to address.district,
                                "township" to address.township,
                                "street" to address.streetNumber?.street,
                                "streetNumber" to address.streetNumber?.number,
                            ),
                        )
                    }

                    override fun onGeocodeSearched(result: GeocodeResult?, resultCode: Int) = Unit
                })
                getFromLocationAsyn(query)
            }
        } catch (error: Throwable) {
            methodResult.error("AMAP_GEOCODE_ERROR", error.message, null)
        }
    }

    @Suppress("DEPRECATION")
    private fun searchPlaces(call: MethodCall, methodResult: MethodChannel.Result) {
        try {
            val values = call.arguments as Map<*, *>
            configureSearchPrivacy(values["privacyAccepted"] == true)
            val languageTag = values["languageTag"] as? String
            configureSearchLanguage(languageTag)

            val queryText = (values["query"] as? String)?.trim().orEmpty()
            val city = (values["city"] as? String)?.trim().orEmpty()
            if (queryText.length < 2) {
                methodResult.success(emptyList<Map<String, Any?>>())
                return
            }
            val query = PoiSearch.Query(queryText, "", city).apply {
                pageNum = 0
                pageSize = 20
                setDistanceSort(city.isEmpty())
                extensions = PoiSearch.EXTENSIONS_BASE
            }
            val latitude = (values["latitudeWgs84"] as? Number)?.toDouble()
            val longitude = (values["longitudeWgs84"] as? Number)?.toDouble()
            if (latitude != null && longitude != null) {
                val near = fromWgs84(latitude, longitude)
                query.location = LatLonPoint(near.latitude, near.longitude)
            }

            PoiSearch(applicationContext, query).apply {
                language = if (languageTag?.startsWith("en", ignoreCase = true) == true) PoiSearch.ENGLISH else PoiSearch.CHINESE
                setOnPoiSearchListener(object : PoiSearch.OnPoiSearchListener {
                    override fun onPoiSearched(result: PoiResult?, resultCode: Int) {
                        if (resultCode != AMapException.CODE_AMAP_SUCCESS) {
                            methodResult.error("AMAP_POI_ERROR", "AMap POI search failed", resultCode)
                            return
                        }
                        methodResult.success(result?.pois.orEmpty().map(::poiToMap))
                    }

                    override fun onPoiItemSearched(item: PoiItem?, resultCode: Int) = Unit
                })
                searchPOIAsyn()
            }
        } catch (error: Throwable) {
            methodResult.error("AMAP_POI_ERROR", error.message, null)
        }
    }

    private fun poiToMap(item: PoiItem): Map<String, Any?> {
        val point = item.latLonPoint
        return mapOf(
            "id" to item.poiId,
            "name" to item.title,
            "address" to item.snippet,
            "latitudeGcj02" to point.latitude,
            "longitudeGcj02" to point.longitude,
            "province" to item.provinceName,
            "city" to item.cityName,
            "district" to item.adName,
        )
    }

    private fun configureSearchPrivacy(accepted: Boolean) {
        if (!accepted) throw IllegalStateException("AMap privacy terms have not been accepted")
        ServiceSettings.updatePrivacyShow(applicationContext, true, true)
        ServiceSettings.updatePrivacyAgree(applicationContext, true)
    }

    private fun configureSearchLanguage(languageTag: String?) {
        ServiceSettings.getInstance().language =
            if (languageTag?.startsWith("en", ignoreCase = true) == true) ServiceSettings.ENGLISH else ServiceSettings.CHINESE
    }

    private fun fromWgs84(latitude: Double, longitude: Double): LatLng {
        val source = LatLng(latitude, longitude)
        return CoordinateConverter(applicationContext)
            .from(CoordinateConverter.CoordType.GPS)
            .coord(source)
            .convert() ?: source
    }

    @Suppress("DEPRECATION")
    private fun isConfigured(): Boolean {
        val applicationInfo = applicationContext.packageManager.getApplicationInfo(
            applicationContext.packageName,
            PackageManager.GET_META_DATA,
        )
        val key = applicationInfo.metaData?.getString(AMAP_KEY_METADATA_NAME)
        return !key.isNullOrBlank() && key != "NONE"
    }

    companion object {
        const val VIEW_TYPE = "app.aves/amap_view"
        const val SERVICES_CHANNEL = "app.aves/amap_services"
        const val AMAP_KEY_METADATA_NAME = "com.amap.api.v2.apikey"
    }
}
