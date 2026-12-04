package az.playlumio.app;

import android.app.Application;
import android.content.Context;

public final class LumiApplication extends Application {
    @Override protected void attachBaseContext(Context base) {
        super.attachBaseContext(base);
        // Application.onCreate is too late for SDK ContentProviders.
        LumiAdSafety.apply();
    }
}
