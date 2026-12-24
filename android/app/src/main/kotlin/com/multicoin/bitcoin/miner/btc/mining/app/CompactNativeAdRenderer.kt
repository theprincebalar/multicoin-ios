package com.multicoin.bitcoin.miner.btc.mining.app

import android.content.Context
import android.view.LayoutInflater
import android.view.View
import android.widget.ImageView
import android.widget.TextView
import com.google.android.gms.ads.nativead.NativeAd
import com.google.android.gms.ads.nativead.NativeAdView
import io.flutter.plugins.googlemobileads.NativeAdFactory

class CompactNativeAdRenderer(private val context: Context) : NativeAdFactory {

    override fun createNativeAd(nativeAd: NativeAd, customOptions: MutableMap<String, Any>?): NativeAdView {
        val adContainer = LayoutInflater.from(context)
            .inflate(R.layout.mc_native_compact, null) as NativeAdView

        val iconHolder = adContainer.findViewById<View>(R.id.mc_ad_icon_box)
        val iconImage = adContainer.findViewById<ImageView>(R.id.mc_ad_icon)
        adContainer.iconView = iconImage
        if (nativeAd.icon == null) {
            iconHolder?.visibility = View.GONE
            iconImage?.visibility = View.GONE
        } else {
            iconImage?.setImageDrawable(nativeAd.icon?.drawable)
            iconImage?.visibility = View.VISIBLE
            iconHolder?.visibility = View.VISIBLE
        }

        val titleView = adContainer.findViewById<TextView>(R.id.mc_ad_title)
        adContainer.headlineView = titleView
        titleView.text = if (!nativeAd.headline.isNullOrBlank()) nativeAd.headline else (nativeAd.advertiser ?: "Sponsored")

        val subtitleView = adContainer.findViewById<TextView>(R.id.mc_ad_subtitle)
        adContainer.bodyView = subtitleView
        if (!nativeAd.body.isNullOrBlank()) {
            subtitleView.text = nativeAd.body
            subtitleView.visibility = View.VISIBLE
        } else if (!nativeAd.advertiser.isNullOrBlank()) {
            subtitleView.text = nativeAd.advertiser
            subtitleView.visibility = View.VISIBLE
        } else {
            subtitleView.visibility = View.GONE
        }

        val ctaView = adContainer.findViewById<TextView>(R.id.mc_ad_cta)
        adContainer.callToActionView = ctaView
        ctaView.text = if (!nativeAd.callToAction.isNullOrBlank()) nativeAd.callToAction else "OPEN"
        ctaView.visibility = View.VISIBLE

        adContainer.setNativeAd(nativeAd)
        return adContainer
    }
}
