package com.altheqa.app;

import android.app.Application;

/* أول شي بيشتغل بالتطبيق: بيجهّز Firebase من الإعدادات المحفوظة، مشان الإشعار يوصل والتطبيق مسكّر */
public class PushApp extends Application {
    @Override public void onCreate() {
        super.onCreate();
        Push.init(this);
    }
}
