package az.playlumio.app;

import android.content.Context;
import com.google.android.gms.ads.*;

/** Local, coarse self-declaration; never a date of birth or an account attribute. */
final class LumiAdSafety {
    enum Age { UNSET, UNKNOWN, MINOR, ADULT }
    static Age parse(String value) {
        try { return Age.valueOf(value); } catch (Exception ignored) { return Age.UNKNOWN; }
    }
    static Age age(Context context) {
        return parse(context.getSharedPreferences("lumi-ad-policy", 0).getString("age_group", "UNSET"));
    }
    static void save(Context context, Age age) {
        context.getSharedPreferences("lumi-ad-policy", 0).edit().putString("age_group", age.name()).apply();
    }
    static boolean fullScreen(Age age) { return age == Age.ADULT; }
    static RequestConfiguration configuration() {
        // Keep the family-safe inventory restriction even for an adult self-declaration.
        return new RequestConfiguration.Builder()
            .setMaxAdContentRating(RequestConfiguration.MAX_AD_CONTENT_RATING_G)
            .setAgeRestrictedTreatment(AgeRestrictedTreatment.CHILD)
            .setPublisherPrivacyPersonalizationState(RequestConfiguration.PublisherPrivacyPersonalizationState.DISABLED)
            .build();
    }
    static void apply() { MobileAds.setRequestConfiguration(configuration()); }
}
