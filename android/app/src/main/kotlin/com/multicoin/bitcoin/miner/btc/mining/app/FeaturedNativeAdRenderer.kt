package com.multicoin.bitcoin.miner.btc.mining.app

import android.content.Context
import android.view.LayoutInflater
import android.view.View
import android.widget.ImageView
import android.widget.TextView
import com.google.android.gms.ads.nativead.MediaView
import com.google.android.gms.ads.nativead.NativeAd
import com.google.android.gms.ads.nativead.NativeAdView
import io.flutter.plugins.googlemobileads.NativeAdFactory

class FeaturedNativeAdRenderer(private val context: Context) : NativeAdFactory {

    override fun createNativeAd(nativeAd: NativeAd, customOptions: MutableMap<String, Any>?): NativeAdView {
        val adContainer = LayoutInflater.from(context)
            .inflate(R.layout.mc_native_featured, null) as NativeAdView

        val titleView = adContainer.findViewById<TextView>(R.id.mc_ad_title)
        if (titleView != null) {
            adContainer.headlineView = titleView
            titleView.text = nativeAd.headline
        }

        val sponsorView = adContainer.findViewById<TextView>(R.id.mc_ad_sponsor)
        if (sponsorView != null) {
            adContainer.advertiserView = sponsorView
            sponsorView.text = nativeAd.advertiser ?: "Sponsored"
            sponsorView.visibility = View.VISIBLE
        }

        val iconCard = adContainer.findViewById<View>(R.id.mc_ad_icon_card)
        val iconImage = adContainer.findViewById<ImageView>(R.id.mc_ad_icon)
        adContainer.iconView = iconImage
        if (nativeAd.icon == null) {
            iconImage?.visibility = View.GONE
            iconCard?.visibility = View.GONE
        } else {
            iconImage?.setImageDrawable(nativeAd.icon?.drawable)
            iconImage?.visibility = View.VISIBLE
            iconCard?.visibility = View.VISIBLE
        }

        val mediaCard = adContainer.findViewById<View>(R.id.mc_ad_media_card)
        val mediaView = adContainer.findViewById<MediaView>(R.id.mc_ad_media)
        adContainer.mediaView = mediaView
        if (nativeAd.mediaContent != null) {
            mediaView?.mediaContent = nativeAd.mediaContent
            mediaView?.visibility = View.VISIBLE
            mediaCard?.visibility = View.VISIBLE
        } else {
            mediaView?.visibility = View.GONE
            mediaCard?.visibility = View.GONE
        }

        val subtitleView = adContainer.findViewById<TextView>(R.id.mc_ad_subtitle)
        adContainer.bodyView = subtitleView
        if (nativeAd.body != null) {
            subtitleView?.text = nativeAd.body
            subtitleView?.visibility = View.VISIBLE
        } else {
            subtitleView?.visibility = View.GONE
        }

        val ctaView = adContainer.findViewById<TextView>(R.id.mc_ad_cta)
        adContainer.callToActionView = ctaView
        if (nativeAd.callToAction != null) {
            ctaView?.text = nativeAd.callToAction
            ctaView?.visibility = View.VISIBLE
        } else {
            ctaView?.visibility = View.GONE
        }

        adContainer.setNativeAd(nativeAd)
        return adContainer
    }
}
