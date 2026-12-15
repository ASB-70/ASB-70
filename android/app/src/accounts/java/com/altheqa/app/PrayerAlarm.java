package com.altheqa.app;

import android.app.AlarmManager;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Build;
import org.json.JSONArray;

/* (موجود بتطبيق المحاسبة بس) 🕌 أوقات الصلاة: البرنامج بيبعت مواقيت 7 أيام، ومنعمل منبّه لكل صلاة، فبيوصل إشعار حتى لو البرنامج مسكّر.
   المواقيت محفوظة بالجوال، وبعد إعادة تشغيل الجوال أو تحديث التطبيق بترجع تنضبط لحالها */
@android.annotation.SuppressLint({"ScheduleExactAlarm", "MissingPermission"})
public class PrayerAlarm extends BroadcastReceiver {
    static final String PREF = "prayer", CH = "prayer";
    static final int MAX = 40;

    /* list = [[وقت بالميلي ثانية, العنوان, النص], ...] */
    public static void save(Context c, String json) {
        SharedPreferences p = c.getSharedPreferences(PREF, Context.MODE_PRIVATE);
        p.edit().putString("list", json == null ? "[]" : json).apply();
        schedule(c);
    }

    static void schedule(Context c) {
        AlarmManager am = (AlarmManager) c.getSystemService(Context.ALARM_SERVICE);
        if (am == null) return;
        JSONArray a;
        try { a = new JSONArray(c.getSharedPreferences(PREF, Context.MODE_PRIVATE).getString("list", "[]")); } catch (Exception e) { a = new JSONArray(); }
        long now = System.currentTimeMillis();
        int n = 0;
        for (int i = 0; i < a.length() && n < MAX; i++) {
            try {
                JSONArray x = a.getJSONArray(i);
                long t = x.getLong(0);
                if (t <= now) continue;
                PendingIntent pi = pending(c, n, x.getString(1), x.getString(2), t);
                boolean exact = Build.VERSION.SDK_INT < 31 || am.canScheduleExactAlarms();
                if (exact && Build.VERSION.SDK_INT >= 23) am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, t, pi);
                else if (Build.VERSION.SDK_INT >= 23) am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, t, pi);
                else am.setExact(AlarmManager.RTC_WAKEUP, t, pi);
                n++;
            } catch (Exception e) { }
        }
        /* المنبّهات القديمة الزايدة منلغيها */
        for (int k = n; k < MAX; k++) {
            Intent i = new Intent(c, PrayerAlarm.class).setAction("com.altheqa.PRAYER");
            PendingIntent old = PendingIntent.getBroadcast(c, 7000 + k, i, PendingIntent.FLAG_NO_CREATE | PendingIntent.FLAG_IMMUTABLE);
            if (old != null) { am.cancel(old); old.cancel(); }
        }
    }

    private static PendingIntent pending(Context c, int k, String title, String text, long t) {
        Intent i = new Intent(c, PrayerAlarm.class).setAction("com.altheqa.PRAYER")
            .putExtra("title", title).putExtra("text", text).putExtra("t", t);
        return PendingIntent.getBroadcast(c, 7000 + k, i, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
    }

    @Override public void onReceive(Context c, Intent in) {
        String act = in.getAction() == null ? "" : in.getAction();
        if (!act.equals("com.altheqa.PRAYER")) { schedule(c); return; } /* بعد تشغيل الجوال أو تحديث التطبيق */
        long t = in.getLongExtra("t", 0);
        /* إذا الجوال كان طافي ووصل المنبّه متأخر كتير، ما منزعجك بإشعار قديم */
        if (t > 0 && System.currentTimeMillis() - t > 30 * 60 * 1000L) return;
        NotificationManager nm = (NotificationManager) c.getSystemService(Context.NOTIFICATION_SERVICE);
        if (nm == null) return;
        if (Build.VERSION.SDK_INT >= 26 && nm.getNotificationChannel(CH) == null) {
            NotificationChannel ch = new NotificationChannel(CH, "أوقات الصلاة", NotificationManager.IMPORTANCE_HIGH);
            ch.setDescription("تنبيه وقت كل صلاة");
            ch.enableVibration(true);
            ch.setVibrationPattern(new long[]{0, 400, 200, 400});
            nm.createNotificationChannel(ch);
        }
        Intent open = new Intent(c, MainActivity.class).setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        PendingIntent pi = PendingIntent.getActivity(c, 6999, open, PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE);
        String title = in.getStringExtra("title"), text = in.getStringExtra("text");
        Notification.Builder b = Build.VERSION.SDK_INT >= 26 ? new Notification.Builder(c, CH) : new Notification.Builder(c);
        b.setSmallIcon(android.R.drawable.ic_popup_reminder)
            .setContentTitle(title == null ? "🕌 حان وقت الصلاة" : title)
            .setContentText(text == null ? "" : text)
            .setStyle(new Notification.BigTextStyle().bigText(text == null ? "" : text))
            .setContentIntent(pi)
            .setAutoCancel(true)
            .setCategory(Notification.CATEGORY_REMINDER);
        if (Build.VERSION.SDK_INT < 26) b.setPriority(Notification.PRIORITY_HIGH).setDefaults(Notification.DEFAULT_ALL);
        try { nm.notify(7100, b.build()); } catch (Exception e) { }
    }
}
