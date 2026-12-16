package com.altheqa.app;

import com.google.firebase.messaging.FirebaseMessagingService;
import com.google.firebase.messaging.RemoteMessage;

import java.util.Map;

/* بيستقبل الإشعار من جوجل وبيعرضه (حتى لو التطبيق مسكّر) */
public class PushService extends FirebaseMessagingService {
    @Override public void onMessageReceived(RemoteMessage m) {
        Map<String, String> d = m.getData();
        if (d == null || d.isEmpty()) return;
        int id = 0;
        try { id = Integer.parseInt(d.get("id")); } catch (Exception e) { id = (int) (System.currentTimeMillis() / 1000); }
        Push.show(getApplicationContext(), d.get("title"), d.get("body"), d.get("link"), id);
    }
    @Override public void onNewToken(String t) {
        Push.sp(getApplicationContext()).edit().putString("tok", t).apply();
    }
}
