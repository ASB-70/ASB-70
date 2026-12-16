package com.altheqa.app;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Build;

import com.google.firebase.FirebaseApp;
import com.google.firebase.FirebaseOptions;
import com.google.firebase.messaging.FirebaseMessaging;

import org.json.JSONObject;

/* 🔔 إشعارات جوجل (Firebase) لتطبيق المحاسبة.
   إعدادات Firebase ما بتنكتب بالمستودع (عام): البرنامج بيجيبها من السيرفر بعد الدخول وبيبعتها لهون مرة وحدة، ومنحفظها بالجهاز. */
public final class Push {
    static final String P = "thiqa-push", CH = "thiqa_notify";
    private Push() {}

    static SharedPreferences sp(Context c) { return c.getSharedPreferences(P, Context.MODE_PRIVATE); }

    /* بيشتغل أول ما يفتح التطبيق (حتى لو انفتح بس لإشعار) */
    public static void init(Context c) {
        try {
            if (!FirebaseApp.getApps(c).isEmpty()) return;
            String cfg = sp(c).getString("cfg", "");
            if (cfg.isEmpty()) return;
            JSONObject o = new JSONObject(cfg);
            FirebaseOptions op = new FirebaseOptions.Builder()
                .setApiKey(o.getString("apiKey"))
                .setApplicationId(o.getString("appId"))
                .setProjectId(o.getString("projectId"))
                .setGcmSenderId(o.getString("senderId"))
                .build();
            FirebaseApp.initializeApp(c, op);
        } catch (Throwable e) { /* بلا إعدادات: ما في إشعارات جوجل، والباقي بيشتغل عادي */ }
    }

    /* من البرنامج: يحفظ الإعدادات ويطلب رقم الجهاز من جوجل */
    public static void setup(Context c, String json) {
        try {
            if (json == null || json.length() < 10) return;
            if (!json.equals(sp(c).getString("cfg", ""))) sp(c).edit().putString("cfg", json).apply();
            init(c);
            if (FirebaseApp.getApps(c).isEmpty()) return;
            FirebaseMessaging.getInstance().setAutoInitEnabled(true);
            FirebaseMessaging.getInstance().getToken().addOnCompleteListener(t -> {
                if (t.isSuccessful() && t.getResult() != null) sp(c).edit().putString("tok", t.getResult()).putString("err", "").apply();
                else sp(c).edit().putString("err", String.valueOf(t.getException())).apply();
            });
        } catch (Throwable e) { sp(c).edit().putString("err", String.valueOf(e)).apply(); }
    }

    public static String token(Context c) { return sp(c).getString("tok", ""); }
    public static String err(Context c) { return sp(c).getString("err", ""); }

    static void show(Context c, String title, String body, String link, int id) {
        NotificationManager nm = (NotificationManager) c.getSystemService(Context.NOTIFICATION_SERVICE);
        if (nm == null) return;
        if (Build.VERSION.SDK_INT >= 26 && nm.getNotificationChannel(CH) == null) {
            NotificationChannel ch = new NotificationChannel(CH, "إشعارات البرنامج", NotificationManager.IMPORTANCE_HIGH);
            ch.setDescription("دفعات، فواتير، موافقات، شات، سعر الصرف، مواعيد الزباين");
            ch.enableVibration(true);
            nm.createNotificationChannel(ch);
        }
        Intent open = new Intent(c, MainActivity.class);
        open.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP | Intent.FLAG_ACTIVITY_CLEAR_TOP);
        open.putExtra("nlink", link == null ? "list" : link);
        PendingIntent pi = PendingIntent.getActivity(c, 9000 + (id % 1000), open, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        Notification.Builder b = Build.VERSION.SDK_INT >= 26 ? new Notification.Builder(c, CH) : new Notification.Builder(c);
        b.setSmallIcon(R.drawable.ic_ntf)
            .setContentTitle(title == null ? "شركة الثقة" : title)
            .setContentText(body == null ? "" : body)
            .setStyle(new Notification.BigTextStyle().bigText(body == null ? "" : body))
            .setAutoCancel(true)
            .setContentIntent(pi)
            .setWhen(System.currentTimeMillis())
            .setShowWhen(true)
            .setColor(0xFF1C3FA0);
        try { b.setLargeIcon(android.graphics.BitmapFactory.decodeResource(c.getResources(), R.mipmap.ic_launcher)); } catch (Throwable e) { /* بلا لوغو كبير */ }
        if (Build.VERSION.SDK_INT < 26) b.setPriority(Notification.PRIORITY_HIGH).setDefaults(Notification.DEFAULT_ALL);
        try { nm.notify(9000 + (id % 100000), b.build()); } catch (SecurityException e) { /* الإذن مسكّر */ }
    }
}
